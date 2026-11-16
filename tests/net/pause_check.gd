extends Node
## v0.13.1 pause check: a solo match really stops, an online one really does
## not, and the hands come off the controls either way.
##
## This is the done-when for the pause menu, and it is three claims that fail in
## three different ways - none of which a unit test can reach, because all three
## are about netfox's clock and a real session.
##
## 1. [b]Offline is a true freeze.[/b] [method NetClock.freeze] pauses the tree,
##    which stops netfox emitting ticks. The risk is not the stopping, it is the
##    starting: netfox recovers from a pause by reading its tick back off
##    [NetworkTimeSynchronizer], whose clock is wall clock and does not stop for
##    anything. Left alone, a three second pause snaps the counter forward a
##    hundred and eighty ticks [i]without running them[/i] - and because every
##    condition in this simulation is dated by tick and [RoundFlow] is a
##    timeline of scheduled ticks, the phase would jump most of a pass ahead
##    while the riders stood still. So this section pauses for longer than
##    netfox's own [code]stall_threshold[/code], and then asks whether the tick,
##    the distance, the phase and the time elapsed inside that phase are all
##    where they were left. It is also the section that fails loudly if netfox is
##    ever updated.
##
## 2. [b]Online does not freeze.[/b] Two processes; one opens the menu. Stopping
##    the tree there would stop the other player's pass as well, so the branch
##    is taken on [method NetClock.is_solo] and the menu merely covers. What is
##    asserted is that the pauser's own clock keeps running, that its rider
##    keeps coasting with its hands off the controls, and that the two peers
##    still agree about where everybody is.
##
## 3. [b]Input is suppressed, with no edge on resume.[/b] Per-player input is
##    polled rather than read off the event queue, so swallowing the event does
##    nothing: a held trigger under an open menu would still fire and a d-pad
##    walking the menu would still steer the horse. This section holds a real
##    pad's trigger and throttle through a real [LocalPlayer] - synthesised with
##    [method Input.parse_input_event], so the whole path down to
##    [method Input.is_joy_button_pressed] is exercised rather than mocked - and
##    asks for no shot, no throttle, and nothing fired on the way out.
##
## Driven by tools/pause_check.sh. Arguments:
##   --mode=MODE             freeze (default), online, input
##   --server / --client     role, for the online mode
##   --watch                 ride through the window without opening the menu:
##                           the peer the online section is measured against
##   --port=N                ENet port
##   --connect=ADDRESS       where the client dials, default 127.0.0.1
##   --delay=MS              one-way debug-link delay at this end
##   --jitter=MS             extra random delay, 0..MS
##   --loss=PCT              unreliable-packet loss
##   --seed=N                makes that loss reproducible
##   --pause-sec=F           how long to hold the menu open, default 3
##   --ticks=N               ticks to ride before opening it
##   --after=N               ticks to ride afterwards
##   --timeout=N             seconds before giving up and reporting a hang
##   --fps=N                 frame rate to run at

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")
const ROUND: RoundTuning = preload("res://resources/tuning/round.tres")

const DEFAULT_TICKS := 240
const DEFAULT_AFTER := 180
const DEFAULT_TIMEOUT := 90
const DEFAULT_PAUSE_SEC := 3.0

## How far the tick may have moved across a freeze before the freeze is not one.
##
## [b]Two, not zero, and the two have a cause.[/b] The pause is taken and lifted
## between frames, so the tick loop may legitimately run once on the way in and
## once on the way out. The bug this exists to catch moves it by the pause
## length in ticks - a hundred and eighty at three seconds - so a window of two
## costs nothing in sensitivity.
const TICK_SLACK := 2

## How far a frozen rider may have moved, in metres. It is a replicated float
## that nothing wrote, so this is zero with a rounding allowance rather than a
## tolerance for movement.
const DISTANCE_SLACK := 0.001

## Riding flat out is about 18 m/s, so a rider that coasted through an online
## menu must have covered at least this in the window. The claim is "it kept
## riding", not a speed.
const COAST_MIN_M := 5.0

## The pad the input section pretends to be holding.
const PAD := 0

## Ticks to let a stage settle before anything in it is measured.
##
## [b]netfox stamps input two ticks into the future[/b] (rollback/input_delay),
## so what is on [RiderInput] after a tick loop is the input sampled a couple of
## ticks ago - and every measurement here is a worst case over a whole stage, so
## two ticks of the previous stage's throttle would be recorded as this stage's.
## That is not a tolerance for the gate being slow; it is the harness reading a
## pipeline at the right end of it.
const INPUT_SETTLE := 12

var _mode := "freeze"
var _is_server := true
## Whether this peer is the one that opens the menu. The other rides through
## the same window untouched, which is what makes "the other peer's pass keeps
## going" an observation rather than an assumption.
var _pauser := true
var _port := NetTransport.DEFAULT_PORT
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _after_ticks := DEFAULT_AFTER
var _timeout_sec := DEFAULT_TIMEOUT
var _pause_sec := DEFAULT_PAUSE_SEC
var _fps := 60

var _sim: MatchSim
var _transport: NetTransport
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 9, 1, "dummy")

var _failures: PackedStringArray = []
var _done := false
## Set the moment the run is over. [method _finish] awaits the other peer, and
## the frames of that wait would otherwise re-run the whole check - which is
## how a single failure printed four times on the first control run, and how
## ride_check.gd once reported state from 180 ticks past its own finish.
var _finishing := false
var _deadline_msec := 0
var _session_up := false
var _lanes_filled_tick := -1
var _armed_tick := -1
## Ticks netfox has actually emitted, counted rather than inferred: the whole of
## section 1 is a claim about how many of them ran.
var _ticks_seen := 0
## The stage this run is in, so _process can be a state machine rather than a
## pile of flags: riding, holding the menu open, riding again, done.
var _stage := "riding"
var _stage_until_msec := 0
var _opened := false

## Everything measured on the way into the menu and on the way out.
var _before := {}
var _during := {}
var _after := {}

# --- The input section ---
var _device: InputDevice
var _player: LocalPlayer
var _input_stage := ""
var _input_until_tick := -1
## The tick the current stage started on. Nothing is measured for the first
## [constant INPUT_SETTLE] ticks of one; see _drive_input.
var _input_from_tick := -1
var _shots_at_stage := 0
var _throttle_seen := {"free": -1.0, "held": -1.0, "resumed": -1.0}
var _edges_while_suspended := 0
var _shots_while_suspended := 0
var _shots_after_resume := 0


func _ready() -> void:
	_parse_args()
	# [b]The one node in this process that must keep running while the tree is
	# stopped.[/b] Everything else is meant to stop - that is what is being
	# measured - but a harness that froze with its subject could never thaw it,
	# and the run would end as a timeout rather than as a result.
	process_mode = Node.PROCESS_MODE_ALWAYS
	# This harness is not testing host migration, and its run ends with a peer
	# closing its session - which is indistinguishable from a host that was
	# killed. See the same note in tests/net/ride_check.gd.
	NetClock.migration_enabled = false
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	if _fps > 0:
		Engine.max_fps = _fps

	NetClock.session_failed.connect(_on_session_failed)
	_build_sim()

	_transport = _build_transport()
	var err: Error
	if _is_server:
		err = await NetClock.host(_port, 4, _transport)
	else:
		err = await NetClock.join(_connect_to, _port, _transport)
	if err != OK:
		_fail("session would not start: error %d" % err)
		_report()
		return

	_session_up = true
	# A host with nobody in it is the offline case, and saying so here is the
	# cheapest possible guard on the branch the whole check is about.
	if _is_server and _mode != "online" and not NetClock.is_solo():
		_fail("a host on its own does not read as solo")
	_sim.begin(NetClock.is_server)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg == "--server":
			_is_server = true
		elif arg == "--client":
			_is_server = false
		elif arg == "--watch":
			_pauser = false
		elif arg.begins_with("--mode="):
			_mode = value
		elif arg.begins_with("--port="):
			_port = int(value)
		elif arg.begins_with("--connect="):
			_connect_to = value
		elif arg.begins_with("--delay="):
			_delay_ms = float(value)
		elif arg.begins_with("--jitter="):
			_jitter_ms = float(value)
		elif arg.begins_with("--loss="):
			_loss_pct = float(value)
		elif arg.begins_with("--seed="):
			_seed = int(value)
		elif arg.begins_with("--ticks="):
			_run_ticks = int(value)
		elif arg.begins_with("--after="):
			_after_ticks = int(value)
		elif arg.begins_with("--pause-sec="):
			_pause_sec = float(value)
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)


func _build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	var role_seed := 0 if _seed == 0 else _seed + (0 if _is_server else 7919)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	_sim.round_tuning = ROUND
	_sim.rules = _rules
	# The economy is not what is under test, and a trigger that came up empty
	# would make "no shot" mean nothing in section 3.
	_sim.unlimited_ammo = true
	add_child(_sim)
	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.lanes_filled.connect(_on_lanes_filled)


## The arena is what puts a driver in a bot's chair; this harness has no arena,
## so it does the same job off the same signal. A dummy, because what the other
## lane does is not the subject.
func _on_seat_assigned(target: int, peer_id: int) -> void:
	if peer_id != MatchSim.BOT_PEER_ID or not NetClock.is_server:
		return
	var rider := _sim.rider_for_target(target)
	if rider == null or rider.get_node_or_null("BotRider") != null:
		return
	var bot := BotRider.new()
	bot.name = "BotRider"
	bot.setup(rider, _sim, _rules.bot())
	rider.add_child(bot)


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	print("[pause:%s] both lanes filled at tick %d" % [_role(), _lanes_filled_tick])


func _on_session_failed(reason: String) -> void:
	if _done:
		return
	_fail("session failed: %s" % reason)
	_report()


# --- The run ---

func _on_before_tick_loop() -> void:
	_ticks_seen += 1
	if _sim == null:
		return
	# The host fills whatever chair nobody has taken, once there is a session to
	# fill it in. Online the client's chair is left alone: it asks for its own.
	if _is_server and _lanes_filled_tick < 0 and _ticks_seen > 60 \
			and _sim.bot_seats().is_empty() and (_mode != "online" or multiplayer.get_peers().size() > 0):
		_sim.fill_bot_seats()
	if _armed_tick < 0 and _sim.flow != null and _sim.flow.armed_at(NetworkTime.tick):
		_armed_tick = NetworkTime.tick
		print("[pause:%s] armed at tick %d" % [_role(), _armed_tick])

	# In the input section the rider is driven by a real device through a real
	# LocalPlayer, which is the whole point; everywhere else the harness rides
	# it itself, flat out, so a frozen or coasting rider is easy to read.
	if _mode == "input":
		return
	var rider := _sim.local_rider
	if rider != null and rider.input.is_multiplayer_authority():
		rider.input.throttle = 0.0 if _opened else 1.0
		rider.input.strafe = 0.0
		rider.input.lean = 0.0


func _on_after_tick_loop() -> void:
	if _mode == "input":
		_drive_input()


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session %s, lanes %s, armed %s, stage %s, tick %d)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, _armed_tick >= 0,
				_stage, NetworkTime.tick])
		_report()
		return
	if _mode == "input":
		return
	match _stage:
		"riding":
			_maybe_open()
		"menu":
			_watch_menu()
		"after":
			_maybe_finish()


## Ride until the round is properly under way, then open the menu.
func _maybe_open() -> void:
	if _armed_tick < 0 or NetworkTime.tick < _armed_tick + _run_ticks:
		return
	_open()


## What [method TournamentGrounds._open_pause] does, minus the screen.
##
## [b]The branch is the subject, so it is taken here rather than asserted
## about.[/b] A check that called [method NetClock.freeze] unconditionally would
## be testing the freeze and not the decision, and the decision is the half that
## can stop three other people's pass.
func _open() -> void:
	var rider := _sim.local_rider
	var solo := NetClock.is_solo()
	_before = _sample(solo)
	if _pauser:
		_opened = true
		if solo:
			NetClock.freeze()
	_stage = "menu"
	_stage_until_msec = Time.get_ticks_msec() + roundi(_pause_sec * 1000.0)
	print("[pause:%s] %s at tick %d, d=%.3f, %s" % [
		_role(), "menu open" if _pauser else "watching", _before["tick"],
		_before["own_d"], "frozen" if (solo and _pauser) else "the pass rides on"])
	if _mode == "online" and solo:
		_fail("a session with %d peer(s) read as solo" % multiplayer.get_peers().size())
	if _mode == "freeze" and not solo:
		_fail("a session with nobody in it did not read as solo")
	if not _pauser and NetClock.is_frozen():
		_fail("a peer that opened nothing is frozen")
	if rider == null:
		_fail("no local rider to measure")


## Wall-clock time, deliberately: the thing being measured is what a stopped
## tick loop does while real seconds pass, so this cannot be counted in ticks.
func _watch_menu() -> void:
	if _during.is_empty():
		_during = {"ticks": _ticks_seen, "worst_tick": NetworkTime.tick,
			"worst_d": _before.get("own_d", 0.0)}
	# The sample that would catch a freeze leaking: the furthest the tick or the
	# rider ever got while the menu was up, not just where they were at the end.
	if absi(NetworkTime.tick - int(_before["tick"])) > absi(int(_during["worst_tick"]) - int(_before["tick"])):
		_during["worst_tick"] = NetworkTime.tick
	var rider := _sim.local_rider
	if rider != null and absf(rider.distance - float(_before["own_d"])) \
			> absf(float(_during["worst_d"]) - float(_before["own_d"])):
		_during["worst_d"] = rider.distance
	if Time.get_ticks_msec() < _stage_until_msec:
		return

	_during["ticks"] = _ticks_seen - int(_during["ticks"])
	_during["tick"] = NetworkTime.tick
	_during["own_d"] = rider.distance if rider != null else 0.0
	NetClock.thaw()
	_opened = false
	_after["at_thaw"] = _sample(NetClock.is_solo())
	_stage = "after"
	print("[pause:%s] menu closed at tick %d, d=%.3f, %d tick(s) ran while it was up" % [
		_role(), NetworkTime.tick, _after["at_thaw"]["own_d"], int(_during["ticks"])])


func _maybe_finish() -> void:
	if _finishing:
		return
	var at_thaw: Dictionary = _after["at_thaw"]
	if NetworkTime.tick < int(at_thaw["tick"]) + _after_ticks:
		return
	_finishing = true
	_after["settled"] = _sample(NetClock.is_solo())
	_check()
	_finish()


## Everything worth comparing, at this instant.
func _sample(solo: bool) -> Dictionary:
	var rider := _sim.local_rider
	var out := {
		"tick": NetworkTime.tick,
		"solo": solo,
		"ticks_seen": _ticks_seen,
		"own_d": rider.distance if rider != null else 0.0,
		"phase": _sim.flow.phase_at(NetworkTime.tick) if _sim.flow != null else -1,
		"elapsed": _sim.flow.elapsed_at(NetworkTime.tick) if _sim.flow != null else -1,
		"pass": _sim.flow.pass_at(NetworkTime.tick) if _sim.flow != null else -1,
		"round": _sim.flow.round_at(NetworkTime.tick) if _sim.flow != null else -1,
	}
	for lane: int in MatchSim.LANES:
		var other := _sim.rider_for_lane(lane) as Rider
		out[RailsPath.lane_name(lane).to_lower() + "_d"] = other.distance if other != null else 0.0
	return out


# --- Section 3: a real pad under an open menu ---

## Driven on [signal _NetworkTime.after_tick_loop], after [LocalPlayer]'s own
## trigger has had its turn: what is being counted is what the shot path did
## with this tick, which is not known until it has.
func _drive_input() -> void:
	if _armed_tick < 0:
		return
	if _device == null:
		_build_device()
		return
	var tick := NetworkTime.tick
	var settled := tick >= _input_from_tick + INPUT_SETTLE
	var throttle: float = _sim.local_rider.input.throttle
	match _input_stage:
		"off":
			# Nothing held, so the device registers the trigger as released and
			# the press that follows is a genuine edge. Without this the first
			# question about the action is also the first poll, which is
			# answered false by design - and the trigger could never fire at
			# all, which would make every "no shot" below meaningless.
			if tick >= _input_until_tick:
				_hold(true)
				_enter("free", tick, 60)
		"free":
			# The baseline, and the guard on the guard.
			if settled:
				_throttle_seen["free"] = maxf(_throttle_seen["free"], throttle)
			if tick >= _input_until_tick:
				# Released, and given long enough for the poll to see it: the
				# press that follows has to happen under the menu, which is the
				# case a gate at the reader would let through on the next frame.
				_hold(false)
				_enter("release", tick, 10)
		"release":
			if tick >= _input_until_tick:
				_device.suspended = true
				_shots_at_stage = _sim.shots_fired
				_hold(true)
				_enter("suspended", tick, 90)
		"suspended":
			if settled:
				_throttle_seen["held"] = maxf(_throttle_seen["held"], throttle)
			if _device.just_pressed(&"fire"):
				_edges_while_suspended += 1
			_shots_while_suspended = _sim.shots_fired - _shots_at_stage
			if tick >= _input_until_tick:
				_shots_at_stage = _sim.shots_fired
				# Still held, which is the whole of "no edge on resume".
				_device.suspended = false
				_enter("resumed", tick, 60)
		"resumed":
			if settled:
				_throttle_seen["resumed"] = maxf(_throttle_seen["resumed"], throttle)
			_shots_after_resume = _sim.shots_fired - _shots_at_stage
			if tick >= _input_until_tick and not _finishing:
				_finishing = true
				_check_input()
				_finish()


func _enter(stage: String, tick: int, ticks: int) -> void:
	_input_stage = stage
	_input_from_tick = tick
	_input_until_tick = tick + ticks


func _build_device() -> void:
	var rider := _sim.local_rider
	if rider == null:
		return
	# A pad rather than the keyboard, and not for variety: a keyboard player's
	# trigger is already refused while the cursor is loose
	# (LocalPlayer._process), and a headless DisplayServer will not report a
	# captured one - so a keyboard rig here could never fire at all.
	_device = InputDevice.for_pad(PAD)
	add_child(_device)
	_player = LocalPlayer.new()
	_player.name = "HarnessPlayer"
	_player.setup(rider, _sim, _device)
	rider.add_child(_player)
	_hold(false)
	_enter("off", NetworkTime.tick, 20)
	print("[pause:%s] a pad on lane %s at tick %d" % [
		_role(), RailsPath.lane_name(rider.lane), NetworkTime.tick])


## Hold or release the throttle and the trigger on the synthetic pad.
##
## Real events through [method Input.parse_input_event], so the whole path down
## to [method Input.is_joy_button_pressed] and [method Input.get_joy_axis] is
## exercised: that path is exactly what [member InputDevice.suspended] gates,
## and a mocked one would prove nothing about it.
func _hold(down: bool) -> void:
	var button := InputEventJoypadButton.new()
	button.device = PAD
	button.button_index = JOY_BUTTON_RIGHT_SHOULDER
	button.pressed = down
	Input.parse_input_event(button)
	var trigger := InputEventJoypadMotion.new()
	trigger.device = PAD
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0 if down else 0.0
	Input.parse_input_event(trigger)
	Input.flush_buffered_events()


func _check_input() -> void:
	if _throttle_seen["free"] < 0.9:
		_fail("the harness pad never reached the throttle (%.2f): nothing below means anything"
			% _throttle_seen["free"])
	if _shots_fired_total() <= 0:
		_fail("the harness pad never fired a shot: nothing below means anything")
	if _throttle_seen["held"] > 0.0:
		_fail("a held throttle still drove the horse under an open menu (%.2f)"
			% _throttle_seen["held"])
	if _edges_while_suspended > 0:
		_fail("%d trigger edge(s) reported under an open menu" % _edges_while_suspended)
	if _shots_while_suspended > 0:
		_fail("%d shot(s) fired under an open menu" % _shots_while_suspended)
	if _shots_after_resume > 0:
		_fail("%d shot(s) fired on the way out of the menu: a held trigger became an edge"
			% _shots_after_resume)
	if _throttle_seen["resumed"] < 0.9:
		_fail("the throttle never came back after the menu closed (%.2f)"
			% _throttle_seen["resumed"])


func _shots_fired_total() -> int:
	return _sim.shots_fired if _sim != null else 0


# --- Sections 1 and 2 ---

func _check() -> void:
	if _armed_tick < 0:
		_fail("the round was never armed")
		return
	var at_thaw: Dictionary = _after["at_thaw"]
	var ran: int = int(_during["ticks"])
	var moved := int(at_thaw["tick"]) - int(_before["tick"])
	var coasted := float(at_thaw["own_d"]) - float(_before["own_d"])

	if bool(_before["solo"]) and _pauser:
		# --- 1. Offline is a true freeze ---
		if ran > TICK_SLACK:
			_fail("%d tick(s) ran during a %.1fs freeze" % [ran, _pause_sec])
		if absi(moved) > TICK_SLACK:
			_fail("the tick moved by %d across a %.1fs freeze: netfox's pause recovery is reading wall clock"
				% [moved, _pause_sec])
		if absf(coasted) > DISTANCE_SLACK:
			_fail("a frozen rider moved %.3f m" % coasted)
		if int(at_thaw["phase"]) != int(_before["phase"]):
			_fail("the phase changed across a freeze: %s became %s" % [
				RoundFlow.PHASE_NAMES.get(_before["phase"], "?"),
				RoundFlow.PHASE_NAMES.get(at_thaw["phase"], "?")])
		# The one that would catch a tick jump that happened to land in the same
		# phase: a timeline is where you are inside it as well as which one.
		if absi(int(at_thaw["elapsed"]) - int(_before["elapsed"])) > TICK_SLACK:
			_fail("%d tick(s) of the phase elapsed across a freeze (%d to %d)" % [
				int(at_thaw["elapsed"]) - int(_before["elapsed"]),
				int(_before["elapsed"]), int(at_thaw["elapsed"])])
		if int(at_thaw["pass"]) != int(_before["pass"]) \
				or int(at_thaw["round"]) != int(_before["round"]):
			_fail("the pass or the round changed across a freeze: %d/%d became %d/%d" % [
				int(_before["round"]), int(_before["pass"]),
				int(at_thaw["round"]), int(at_thaw["pass"])])

		# And then it has to start again, at the right rate.
		#
		# [b]Counted against emitted, which is the assertion that names the
		# bug.[/b] Without the realignment netfox does not jump at the thaw - it
		# jumps on its next loop, so every sample taken at the thaw itself looks
		# perfect. What gives it away is a tick counter that moved further than
		# the number of ticks that actually ran, which is precisely "the clock
		# read wall time and skipped the difference". Measured here, this run
		# reported 180 counted against 4 emitted with the realignment taken out.
		var settled: Dictionary = _after["settled"]
		var counted := int(settled["tick"]) - int(at_thaw["tick"])
		var emitted := int(settled["ticks_seen"]) - int(at_thaw["ticks_seen"])
		if counted - emitted > TICK_SLACK:
			_fail("the tick counter moved %d after the thaw while %d tick(s) ran: the clock jumped the pause instead of resuming from it"
				% [counted, emitted])
		# The same slack as the freeze itself, and for the same reason: the
		# thaw sample is taken between frames, so whether that frame's tick loop
		# falls inside the count or outside it is a matter of a millisecond.
		if emitted < _after_ticks - TICK_SLACK:
			_fail("only %d tick(s) ran in the %d after the thaw" % [emitted, _after_ticks])
		if float(settled["own_d"]) <= float(at_thaw["own_d"]) + 1.0:
			_fail("the rider did not ride on after the thaw (%.2f to %.2f)" % [
				float(at_thaw["own_d"]), float(settled["own_d"])])
		if int(settled["phase"]) == RoundFlow.PHASE_FORMING:
			_fail("the round fell back to forming after a thaw")
	else:
		# --- 2. Online does not freeze ---
		var want := roundi(_pause_sec * NetworkTime.tickrate * 0.5)
		if ran < want:
			_fail("only %d tick(s) ran during a %.1fs online menu; a pass with other people in it must keep riding"
				% [ran, _pause_sec])
		if moved < want:
			_fail("the tick only moved %d during a %.1fs online menu" % [moved, _pause_sec])
		if coasted < COAST_MIN_M:
			_fail("%s only covered %.2f m while the menu was open" % [
				"the pauser's rider" if _pauser else "the watcher's rider", coasted])
		if bool(at_thaw["solo"]):
			_fail("a session with peers in it read as solo")
		if NetClock.is_frozen():
			_fail("an online menu froze the tree")


func _finish() -> void:
	# Never leave a frozen tree behind: a report printed under a pause is a
	# report nobody gets, because quit() takes effect at the end of a frame that
	# is not running.
	NetClock.thaw()
	if not _is_server:
		_report()
		return
	var grace := get_tree().create_timer(3.0)
	var left := [false]
	NetClock.peer_left.connect(func(_id: int) -> void: left[0] = true, CONNECT_ONE_SHOT)
	while not left[0] and grace.time_left > 0.0:
		await get_tree().process_frame
	_report()


func _report() -> void:
	if _done:
		return
	_done = true
	NetClock.thaw()

	print("PAUSE mode=%s" % _mode)
	print("PAUSE role=%s" % _role())
	print("PAUSE pauser=%s" % _pauser)
	print("PAUSE tick=%d" % NetworkTime.tick)
	print("PAUSE armed_tick=%d" % _armed_tick)
	print("PAUSE link=%s" % (_transport.describe() if _transport != null else "none"))

	if _mode == "input":
		print("PAUSE shots=%d" % _shots_fired_total())
		print("PAUSE throttle_free=%.3f" % _throttle_seen["free"])
		print("PAUSE throttle_held=%.3f" % _throttle_seen["held"])
		print("PAUSE throttle_resumed=%.3f" % _throttle_seen["resumed"])
		print("PAUSE edges_suspended=%d" % _edges_while_suspended)
		print("PAUSE shots_suspended=%d" % _shots_while_suspended)
		print("PAUSE shots_resumed=%d" % _shots_after_resume)
	else:
		for key: String in ["tick", "own_d", "phase", "elapsed", "pass", "round", "solo"]:
			print("PAUSE before_%s=%s" % [key, _before.get(key, "")])
		var at_thaw: Dictionary = _after.get("at_thaw", {})
		for key: String in ["tick", "own_d", "phase", "elapsed", "pass", "round", "solo"]:
			print("PAUSE after_%s=%s" % [key, at_thaw.get(key, "")])
		print("PAUSE menu_ticks=%s" % _during.get("ticks", ""))
		print("PAUSE menu_worst_tick=%s" % _during.get("worst_tick", ""))
		print("PAUSE pause_sec=%.2f" % _pause_sec)
		var settled: Dictionary = _after.get("settled", {})
		for lane: int in MatchSim.LANES:
			var key := RailsPath.lane_name(lane).to_lower()
			print("PAUSE end_%s_d=%s" % [key, settled.get(key + "_d", "")])
		print("PAUSE end_tick=%s" % settled.get("tick", ""))

	for f in _failures:
		print("PAUSE FAIL %s" % f)
	print("PAUSE result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _role() -> String:
	return "server" if _is_server else "client"


func _fail(msg: String) -> void:
	_failures.append(msg)
