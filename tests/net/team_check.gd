extends Node
## M5 team check: a 2v2 round played by four real processes over a deliberately
## bad link, and then four accounts of it compared.
##
## This is M5's done-when. tools/round_check.sh plays a 1v1 round and asks
## whether it resolves; this one puts two riders on each horse and asks the
## questions that only exist then:
##
## [br]- Do [b]four[/b] peers agree about the round, not two? Every seat is a
##   separate process with its own clock, its own prediction and its own input on
##   the wire, and two of them share a mount - so the horse's state has one owner
##   and two people steering their own halves of it.
## [br]- Does the [b]handoff[/b] land on the same tick everywhere? It moves a
##   rider's hitboxes, which is the one thing in this game that a peer learning
##   something late could resolve a shot against wrongly. See
##   [method Mount.reseated_at].
## [br]- Does a round end only when a [b]team[/b] is wiped? Killing one of a pair
##   has to hand the rifle over and carry on, which is docs/DESIGN.md's whole
##   claim about the endgame collapsing into the already-tuned duel.
## [br]- Is the [b]plate[/b] spent exactly once, and does the [b]glass[/b] read
##   the same metres on every peer? The glass is derived from replicated state
##   and never sent, so four peers disagreeing about it would mean the derivation
##   is not a function of the tick after all.
##
## [b]Four processes rather than two with a local pair.[/b] Splitscreen is M6, so
## a local pair does not exist yet - but more to the point, two seats driven from
## one process would never test the case M5 is about: a second whose input
## crosses the network. That is where M3's worst bug lived and where M5 found two
## more.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")
const ROUND: RoundTuning = preload("res://resources/tuning/round.tres")

## Ticks between samples. The same cadence as the round check, so the two
## reports can be read against each other.
const SAMPLE_EVERY := 15

## The quickscope cycle, as tools/round_check.sh sizes it: long enough to work
## the bolt with the rifle down, with the scope earned fresh each time.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
## Lane B fires out of phase with lane A, so the two teams are not trading shots
## on the same tick for the whole run.
const LANE_B_OFFSET := 43

## Only shoot while closing and inside this, so rounds are not spent on a gap
## that is reopening.
const FIRE_WITHIN_M := 260.0

## How often the seconds raise the glass, in ticks, and for how long. Both
## instruments have to be exercised: the glass for the readout, the plate for the
## block, and the handover between them for the freeze.
const GLASS_PERIOD := 180
const GLASS_HOLD := 70

## Ticks of slack beyond the link's own delay, for the input stamp and a
## client's clock lead.
const GLASS_SLACK_TICKS := 6

const DEFAULT_TICKS := 3600
const DEFAULT_TIMEOUT := 240

var _is_server := false
var _seat := 0
var _port := 47970
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _timeout_sec := DEFAULT_TIMEOUT
var _fps := 60
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 1, 2)

var _sim: MatchSim
var _transport: NetTransport
var _assist: AimAssist

var _failures: PackedStringArray = []
var _done := false
var _deadline_msec := 0
var _session_up := false
var _filled_tick := -1
var _end_tick := 0
var _run_complete := false
var _fire_pending := false

## tick -> what this peer believed. Compared against the host's.
var _samples := {}
var _host_samples := {}
var _disagreements := 0
var _side_lagging := 0
var _score_lagging := 0
var _glass_disagreements := 0
## Glass readings that differed because [i]this[/i] peer is the one holding the
## glass, and so is predicting its own aim. Not a fault; see [method _compare].
var _glass_lagging := 0
## Worst gap, in metres, between this peer's reading and the host's.
var _glass_worst := 0.0

## Deaths this peer applied, as target id -> tick. The handoff hangs off these,
## so four peers have to agree about them exactly.
var _deaths := {}
var _host_deaths := {}
## Clients that have finished comparing, counted on the host so it knows when it
## may close the session.
var _finished_clients := 0
var _death_disagreements := 0

var _rounds_ended := 0
var _wipes := 0
var _outcomes := {}
## Readings this peer's own glass produced, if it is holding one.
var _readings := 0


func _ready() -> void:
	_parse_args()
	# [b]This harness is not testing host migration, so it opts out of it.[/b]
	# Its run ends with the host closing its session, which is indistinguishable
	# from a host that was killed - so with migration armed the survivors
	# re-formed the match among themselves instead of reporting, and then
	# compared notes about an arena that had been re-seated underneath them. M6's
	# check failed exactly that way the first time M9 was switched on. The
	# handover is checked where it belongs, in tools/migration_check.sh.
	NetClock.migration_enabled = false
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	if _fps > 0:
		Engine.max_fps = _fps

	NetClock.session_failed.connect(_on_session_failed)
	_build_sim()

	_transport = _build_transport()
	var err: Error
	if _is_server:
		err = await NetClock.host(_port, 8, _transport)
	else:
		err = await NetClock.join(_connect_to, _port, _transport)
	if err != OK:
		_fail("session would not start: error %d" % err)
		_report()
		return

	_session_up = true
	_sim.begin(NetClock.is_server)
	# Every peer asks for the chair the command line gave it, so the four
	# processes end up one to a seat whatever order they connected in. The host
	# refuses a chair somebody already holds, which is what makes the request
	# safe to repeat.
	_sim.request_seat(_seat)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg == "--server":
			_is_server = true
		elif arg == "--client":
			_is_server = false
		elif arg.begins_with("--seat="):
			_seat = int(value)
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
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--ammo="):
			var mode := MatchRules.mode_from_key(value)
			if mode < 0:
				_fail("unknown --ammo=%s" % value)
			else:
				_rules.ammo_mode = mode as MatchRules.AmmoMode


func _build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	# A different impairment stream per seat, so four peers are not losing the
	# same packets as each other.
	var role_seed := 0 if _seed == 0 else _seed + 7919 * (_seat + 1)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	# The real MatchSim with the real tuning, the economy and the damage model
	# on, and team_size 2. This is the 2v2 round, played.
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	_sim.round_tuning = ROUND
	_sim.rules = _rules
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_sim.round_ended.connect(_on_round_ended)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


## [b]A side with a rider on it is not a full 2v2.[/b]
## [signal MatchSim.lanes_filled] fires as soon as each side of the tilt has
## somebody on it, which in a 2v2 is after the [i]second[/i] peer joins - so the
## run cannot be timed from it. The first version of this check did, and
## broadcast the end tick to the two peers that had arrived; the other two never
## learned when to stop, rode on after the host closed, and then reported 48
## sample ticks of disagreement about a round they had been playing alone.
func _on_lanes_filled() -> void:
	if _filled_tick < 0:
		print("[team:%s] both sides of the tilt are occupied at tick %d" % [
			_role(), NetworkTime.tick])


## Every chair claimed: the point a 2v2 can actually be timed from.
func _on_seat_assigned(_target: int, _peer_id: int) -> void:
	if _filled_tick >= 0 or not _all_seated():
		return
	_filled_tick = NetworkTime.tick
	print("[team:%s] all four chairs filled at tick %d" % [_role(), _filled_tick])
	if _is_server:
		_end_tick = _filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


func _all_seated() -> bool:
	for target: int in MatchSim.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null or not rider.is_occupied():
			return false
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[team:%s] finishing at tick %d" % [_role(), _end_tick])


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
	# The host closing once it has sent its account is the end of the run, not a
	# failure of it: everything this peer needs to compare is already here.
	if not _host_samples.is_empty():
		_run_complete = true
		_compare()
		_check()
		_report()
		return
	_fail("session failed: %s" % reason)
	_report()


func _on_round_ended(winner_lane: int, _wins: Dictionary) -> void:
	_rounds_ended += 1
	# A round should only end once a whole team is down. Counted rather than
	# asserted here, because the losing team's second death may still be in
	# flight on a client when the result arrives.
	var loser := RailsPath.opposing_lane(winner_lane)
	var down := 0
	for seat: int in Hitboxes.SEATS:
		var rider := _sim.rider_for_target(Hitboxes.target_id(loser, seat))
		if rider != null and rider.is_occupied() and not rider.is_alive():
			down += 1
	var seated := _sim.occupants_of(loser)
	if down >= seated and seated > 1:
		_wipes += 1


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	if outcome != Damage.OUTCOME_NONE:
		var name := Damage.outcome_name(outcome)
		_outcomes[name] = int(_outcomes.get(name, 0)) + 1
	if outcome == Damage.OUTCOME_KILL:
		var target := Hitboxes.target_id(int(shot.get("target", -1)), int(shot.get("seat", -1)))
		if not _deaths.has(target):
			_deaths[target] = int(shot.get("tick", 0))


func _on_before_tick_loop() -> void:
	var rider := _sim.local_rider
	if rider != null and rider.input.is_multiplayer_authority():
		_drive(rider, NetworkTime.tick)


func _on_after_tick_loop() -> void:
	_record(NetworkTime.tick)
	if not _run_complete and _end_tick > 0 and NetworkTime.tick >= _end_tick:
		_run_complete = true
		_finish()
		return
	if Time.get_ticks_msec() > _deadline_msec and not _done:
		_fail("timed out after %ds (session %s, filled %s, tick %d of %d)" % [
			_timeout_sec, _session_up, _filled_tick >= 0, NetworkTime.tick, _end_tick])
		_report()
		return
	if not _fire_pending:
		return
	_fire_pending = false
	var rider := _sim.local_rider
	if rider != null:
		_sim.fire(rider)


## What this peer believed at [param tick].
##
## Includes the score, which M4 found is the one piece of state never
## re-derived, and both mounts' sides, which M3 found have to be replicated
## rather than derived. Both are therefore allowed to be [i]behind[/i] on a
## client without being wrong - see [method _check].
func _record(tick: int) -> void:
	if tick % SAMPLE_EVERY != 0 or _filled_tick < 0:
		return
	var entry := _sim.flow.at(tick)
	var a := _sim.mount_for_lane(RailsPath.LANE_A)
	var b := _sim.mount_for_lane(RailsPath.LANE_B)
	if a == null or b == null:
		return
	# The glass, from whichever second is holding one up. Derived on every peer
	# from replicated state and never sent, so four peers must agree.
	var glass := _glass_metres(tick)
	if _owns_a_glass():
		var mine_now := Spyglass.read(_sim.local_rider, _sim.mounts, tick, TUNING)
		if mine_now.found:
			_readings += 1
	_samples[tick] = [
		entry.phase, entry.pass_index, entry.round_number, a.side, b.side,
		int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		int(_sim.round_wins.get(RailsPath.LANE_B, 0)),
		glass,
	]


## The lower lane's second's reading, to a tenth of a metre, or -1.
##
## One team's glass rather than both, because what is being compared is whether
## four peers derive the same number from the same state - and one number that
## has to match everywhere makes that sharper than two that might not both be
## up.
## How far two peers' glass readings may differ before it stops being
## prediction, in metres.
##
## [b]A reading is not a message, and that is why it moves.[/b] It is derived
## from the glass holder's aim and scope and from the pose of whatever it is
## pointed at - and every peer predicts its own riders while receiving everyone
## else's. So a peer that owns either end of that sum is reading state the host
## has not caught up with, and the pair are closing all the while.
##
## [b]Scaled by the link, as every bound in the shot path is.[/b] The gap a peer
## is allowed is how far a closing pair could travel in the time the state has
## been in flight - the round trip, plus a few ticks for the input stamp and the
## clock lead - so it shrinks to almost nothing on a clean link and never hides a
## derivation that is not a function of the tick. A fixed bound sized at 80 ms
## failed honest peers at 250 ms, which is how this came to be written down.
func _glass_slack() -> float:
	var seconds := _delay_ms * 0.002 + float(GLASS_SLACK_TICKS) / NetworkTime.tickrate
	return 2.0 * TUNING.max_speed * seconds


## Whether this peer is the one filling in the sampled glass's aim.
func _owns_glass() -> bool:
	var second := _sim.rider_for_target(
		Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND))
	return second != null and second.input.is_multiplayer_authority()


## Whether the rider this peer is driving is a second, and so has a glass.
func _owns_a_glass() -> bool:
	var rider := _sim.local_rider
	return rider != null and rider.seat == Hitboxes.SEAT_SECOND


func _glass_metres(tick: int) -> float:
	var second := _sim.rider_for_target(
		Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND))
	if second == null or not second.is_occupied():
		return -1.0
	var reading := Spyglass.read(second, _sim.mounts, tick, TUNING)
	if not reading.found:
		return -1.0
	return snappedf(reading.range_m, 0.1)


## Ride, aim and work the instruments, deterministically.
##
## A primary rides tools/round_check.sh's pattern and quickscopes; a second rides
## nothing - the reins are its primary's - and spends the run alternating the
## glass and the plate.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0 or _filled_tick < 0:
		return
	var elapsed := tick - _filled_tick
	var carrying := rider.holds_rifle_at(tick)

	if carrying:
		var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
		rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
		rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
		# No lean, for the reason tools/round_check.sh gives: a rider that leans
		# on a cycle trades torso hits for horse hits, and a round whose shots
		# all land on a horse never reaches a kill.
		rider.input.lean = 0.0
	else:
		rider.input.throttle = 0.0
		rider.input.strafe = 0.0
		rider.input.lean = 0.0

	var target := _target_for(rider, tick)
	if target != null:
		var aim := _assist.aim_from(rider.mount.heading,
			_led(rider) * rider.sight_offset_at(tick), _led(target) * Hitboxes.HEAD_CENTRE)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	if not carrying:
		# The glass up for a spell, then down so the plate can swing again. Both
		# halves matter: the readout needs the glass, the block needs the plate,
		# and the freeze needs the handover between them.
		rider.input.scope = (elapsed % GLASS_PERIOD) < GLASS_HOLD
		return

	var position := (elapsed + (0 if rider.lane == RailsPath.LANE_A else LANE_B_OFFSET)) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending = true


## What a rider points at.
##
## [b]The screen first, which is the game M5 is meant to produce.[/b] A primary
## aims at the opposing second while it lives - its head is what a round aimed
## at the enemy primary's chest meets anyway - and at the opposing primary once
## it is down. A second points its own glass and plate the same way, which puts
## the plate in the line its primary is being shot along.
func _target_for(rider: Rider, tick: int) -> Rider:
	var theirs := RailsPath.opposing_lane(rider.lane)
	var second := _sim.rider_for_target(Hitboxes.target_id(theirs, Hitboxes.SEAT_SECOND))
	if second != null and second.is_occupied() and second.is_alive_at(tick):
		return second
	var primary := _sim.rider_for_target(Hitboxes.target_id(theirs, Hitboxes.SEAT_PRIMARY))
	if primary != null and primary.is_occupied() and primary.is_alive_at(tick):
		return primary
	return second


## A rider's pose as it will be by the time this aim reaches the simulation. See
## the same method in tests/net/shot_check.gd for why the lead is the input
## delay rather than the latency.
func _led(rider: Rider) -> Transform3D:
	var mount := rider.mount
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	var pose := Hitboxes.pose_of(_sim.rails, mount.side,
		mount.distance + mount.speed * ahead,
		_sim.rails.clamp_lateral(mount.lateral + mount.lateral_velocity * ahead),
		mount.lean, mount.heading)
	return pose * Transform3D(Basis(), rider.seat_offset_at(NetworkTime.tick))


# --- Comparing four accounts ---

func _finish() -> void:
	if _is_server:
		_rpc_host_samples.rpc(_encode_samples(), _deaths)
		# [b]Wait to be told, not for a timer.[/b] Each client says when it has
		# finished comparing, and the host holds the session open until all three
		# have - otherwise the host closes first and the slower clients report
		# "host went away" instead of reporting what they measured. Four Godot
		# processes on one machine do not reach the end tick together.
		var waited := get_tree().create_timer(40.0)
		while _finished_clients < 3 and waited.time_left > 0.0:
			await get_tree().process_frame
		if _finished_clients < 3:
			_fail("only %d of 3 clients reported back" % _finished_clients)
		_check()
		_report()
		return
	# A client waits for the host's account, then compares and says so.
	var wait := get_tree().create_timer(20.0)
	while _host_samples.is_empty() and wait.time_left > 0.0:
		await get_tree().process_frame
	if _host_samples.is_empty():
		_fail("never received the host's account to compare against")
	else:
		_compare()
	_check()
	# [b]Said before the report, and with time to actually leave the machine.[/b]
	# _report closes the session, and a reliable message sent after that has
	# nowhere to go. Worse, DebugLatencyTransport holds every send for its
	# one-way delay and releases it in _poll - so at 125 ms a client that waited
	# only a few frames closed the socket while its own last packet was still
	# sitting in the wrapper, and the host waited out its whole window for three
	# clients that had all finished. Two seconds is more than any delay this
	# design supports.
	_rpc_client_finished.rpc_id(1)
	await get_tree().create_timer(2.0).timeout
	_report()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_finished() -> void:
	if NetClock.is_server:
		_finished_clients += 1


func _encode_samples() -> Dictionary:
	# Dictionaries of arrays cross the wire as-is; keys stay ints.
	return _samples.duplicate(true)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_samples(samples: Dictionary, deaths: Dictionary) -> void:
	_host_samples = samples
	_host_deaths = deaths


## This peer's account against the host's, tick by tick.
##
## [b]Behind is not wrong, for two fields and two only.[/b] M3 established it for
## a mount's side, which arrives with the distance it indexes, and M4 for the
## score, which travels as a reliable message and is genuinely different on two
## peers while it is in flight. Everything else has to match exactly: the phase,
## the pass and the round are functions of a timeline every peer holds, and the
## glass is a function of state every peer holds.
func _compare() -> void:
	var compared := 0
	for tick: Variant in _host_samples:
		if not _samples.has(tick):
			continue
		compared += 1
		var mine: Array = _samples[tick]
		var theirs: Array = _host_samples[tick]
		if mine[0] != theirs[0] or mine[1] != theirs[1] or mine[2] != theirs[2]:
			_disagreements += 1
			print("[team:%s] tick %s: phase/pass/round %s, host %s" % [
				_role(), tick, mine.slice(0, 3), theirs.slice(0, 3)])
			continue
		if mine[3] != theirs[3] or mine[4] != theirs[4]:
			# A swap in flight: the side arrives with the distance it indexes.
			if _straddles_swap(int(tick)):
				_side_lagging += 1
			else:
				_disagreements += 1
				print("[team:%s] tick %s: sides %s/%s, host %s/%s" % [
					_role(), tick, mine[3], mine[4], theirs[3], theirs[4]])
			continue
		if mine[5] != theirs[5] or mine[6] != theirs[6]:
			# A result in flight. Harmless by construction: when the match stops
			# is a timeline entry, not a function of the score (M4).
			_score_lagging += 1
			continue
		# Both readings have to be of something, or there is nothing to compare:
		# the glass goes up and down through the run by design.
		if float(mine[7]) < 0.0 or float(theirs[7]) < 0.0:
			if (float(mine[7]) < 0.0) != (float(theirs[7]) < 0.0):
				_glass_lagging += 1
			continue
		var gap := absf(float(mine[7]) - float(theirs[7]))
		var slack := _glass_slack()
		_glass_worst = maxf(_glass_worst, gap)
		# [b]The peer holding the glass is reading its own prediction, and that
		# is not a disagreement.[/b] Its aim and its scope are its own input,
		# several ticks ahead of the host's copy, so the number in front of that
		# player is its own the way its own rifle's sway is - and the wander is a
		# sine of the tick, so a few ticks of lead moves it on top of the closing.
		# What has to agree with the host is the reading every [i]other[/i] peer
		# derives, because that is the readout a primary acts on.
		if _owns_glass():
			_glass_lagging += 1
		elif gap > slack:
			_glass_disagreements += 1
			print("[team:%s] tick %s: glass read %.1f m, host %.1f m (%.1f m apart)" % [
				_role(), tick, float(mine[7]), float(theirs[7]), gap])
		elif gap > 0.0:
			_glass_lagging += 1
	if compared == 0:
		_fail("no sample ticks in common with the host")
	else:
		print("[team:%s] %d sample ticks compared, %d disagreed, %d side in flight, %d score in flight"
			% [_role(), compared, _disagreements, _side_lagging, _score_lagging])

	# The deaths, which the handoff is derived from. These have to match
	# exactly: a peer that disagreed about a death tick would reseat a rider at
	# a different moment and resolve shots against a pose nobody else had.
	for target: Variant in _host_deaths:
		if not _deaths.has(target):
			continue
		if int(_deaths[target]) != int(_host_deaths[target]):
			_death_disagreements += 1
			print("[team:%s] target %s died at tick %s here, %s on the host" % [
				_role(), target, _deaths[target], _host_deaths[target]])


## Whether a sample sits within one sample of a side swap, where a client is
## legitimately a tick or two behind the host. See M3's note in docs/DESIGN.md.
func _straddles_swap(tick: int) -> bool:
	for offset in [-SAMPLE_EVERY, 0, SAMPLE_EVERY]:
		var entry := _sim.flow.at(tick + offset)
		if entry.phase == RoundFlow.PHASE_TURN or entry.phase == RoundFlow.PHASE_ROUND_START:
			return true
	return false


func _check() -> void:
	if _filled_tick < 0:
		_fail("the arena never filled: a 2v2 needs four riders in four chairs")
	if _disagreements > 0:
		_fail("%d sample ticks disagreed with the host about the round" % _disagreements)
	if _glass_disagreements > 0:
		_fail("%d glass readings were further from the host's than %.1f m of prediction explains"
			% [_glass_disagreements, _glass_slack()])
	if _readings == 0 and _owns_a_glass():
		_fail("this peer's glass never read anything: the spyglass was not exercised")
	if _death_disagreements > 0:
		_fail("%d deaths were dated differently from the host: the handoff would land at different ticks"
			% _death_disagreements)
	if _sim.shot_divergences > 0:
		_fail("%d shots resolved differently from what this peer predicted"
			% _sim.shot_divergences)
	if _sim.claims_refused > 0:
		_fail("the host refused %d of the shooters' accounts of their own state"
			% _sim.claims_refused)
	if _rounds_ended == 0:
		_fail("no round ever ended: the 2v2 never reached a wipe")
	elif _wipes < _rounds_ended:
		_fail("%d of %d rounds ended without the losing team being wiped out"
			% [_rounds_ended - _wipes, _rounds_ended])
	if int(_outcomes.get("shield", 0)) == 0:
		_fail("no round was ever stopped by a plate: the shield was not exercised")


func _fail(message: String) -> void:
	_failures.append(message)
	print("[team:%s] FAIL %s" % [_role(), message])


func _role() -> String:
	return "%s%d" % ["S" if _is_server else "C", _seat]


## One block of key=value lines a shell script can read, as every other check in
## this directory reports.
func _report() -> void:
	if _done:
		return
	_done = true
	var fields := {
		"role": _role(),
		"seat": _seat,
		"filled": _filled_tick,
		"samples": _samples.size(),
		"disagreed": _disagreements,
		"side_lagging": _side_lagging,
		"score_lagging": _score_lagging,
		"glass_disagreed": _glass_disagreements,
		"glass_lagging": _glass_lagging,
		"glass_worst": snappedf(_glass_worst, 0.01),
		"readings": _readings,
		"deaths": _deaths.size(),
		"death_disagreed": _death_disagreements,
		"rounds": _rounds_ended,
		"wipes": _wipes,
		"diverged": _sim.shot_divergences,
		"clamp_diverged": _sim.shot_clamped_divergences,
		"claims_refused": _sim.claims_refused,
		"fired": _sim.shots_fired,
		"resolved": _sim.shots_resolved,
		"kills": _sim.kills_applied,
		"shield_blocks": int(_outcomes.get("shield", 0)),
		"outcomes": JSON.stringify(_outcomes),
		"wins_a": int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		"wins_b": int(_sim.round_wins.get(RailsPath.LANE_B, 0)),
	}
	for key: String in fields:
		print("TEAM %s=%s" % [key, fields[key]])
	for message: String in _failures:
		print("TEAM FAIL %s" % message)
	print("TEAM %s" % ("PASS" if _failures.is_empty() else "FAIL"))
	NetClock.close()
	# A moment for the close to go out before the process ends, so the other
	# three see a clean disconnect rather than a timeout.
	await get_tree().create_timer(0.4).timeout
	get_tree().quit(0 if _failures.is_empty() else 1)
