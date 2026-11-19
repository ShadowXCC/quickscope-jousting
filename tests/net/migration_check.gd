extends Node
## M9's done-when, automated: the host process is killed mid-round and the match
## carries on, with the same score, the same ammunition, the same wounds and the
## same plates.
##
## [b]The one thing this harness cannot do is be the host it kills.[/b] Every
## other check in this directory ends by having the host send what it believed
## and the client compare - and here the host is sent a SIGKILL, so there is
## nobody left to ask. So the host's account is written to its [i]log[/i] as it
## goes: an [code]ACCOUNT[/code] line for every heartbeat that changed it,
## stamped with the tick it went out on and the wall-clock time. The successor
## reports which heartbeat it took over from, and the shell holds it to the line
## for that heartbeat - and separately to having missed nothing the host sent
## long enough before it died to have arrived. See [method _publish_account] and
## tools/migration_check.sh.
##
## [b]The account is in answers, not in ticks, and that distinction is the whole
## measurement.[/b] Every condition in this game is remembered as the tick it
## landed on, and a migration deliberately [i]changes[/i] those ticks - netfox
## restarts its counter, so the new host rebases the lot (see
## [method MatchState.rebase]). Comparing ticks would therefore fail on a correct
## migration and comparing nothing would pass on a broken one. What has to be
## identical is what the ticks are asked: how many wounds this rider is carrying,
## whether that plate is gone, whether this one is dead, how battered the horse
## is. So the account records the answers, and a run that rebased by the wrong
## offset fails on every one of them at once.
##
## [b]There is a control arm, and it is not decoration.[/b] A survivor that
## simply kept running would produce a plausible-looking log: it rides, it has a
## score, it reports PASS. The [code]--no-migrate[/code] run is the same kill
## against a peer that has been told not to take over, and it is required to
## [i]fail[/i] to continue. Without it this check cannot tell a migration from a
## client that did not notice.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## Aim and fire, as tools/round_check.sh does it: the chest on the first pass,
## which the horse is placed to block, and the head from the second, which clears
## the neck. Here the point is not the damage model - that is M3's, and tested -
## but that there [i]is[/i] damage before the host dies. A migration that
## inherits an unhurt pair with a 0:0 score proves nothing at all.
const CHEST_POINT := Vector3(0.0, 2.05, 0.1)
const HEAD_POINT := Hitboxes.HEAD_CENTRE
const FIRE_WITHIN_M := 240.0
## The quickscope cycle, as every other check sizes it: long enough to work the
## bolt with the rifle down. tests/net/shot_check.gd carries the derivation.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
const LANE_B_OFFSET := 43

## How often a peer records what it believed, in ticks. Only samples taken after
## the handover are compared: before it, the peers were in a different epoch and
## the ticks do not line up.
const SAMPLE_EVERY := 15

## Slack on top of the configured delay and jitter before a heartbeat counts as
## gone, in milliseconds. See [method _delivery_window_ms].
##
## [LatencyPeer] releases a held packet in its [code]_poll[/code], once a frame,
## and calls ENet's poll [i]before[/i] it releases - so a packet released this
## frame reaches the socket on the next one. Two frames is 34 ms at the 60 fps
## these runs are capped at; the rest is headroom for a loaded machine, where a
## frame runs long. Generous on purpose: too small and the check fails a correct
## migration, which is the fault this constant was introduced to fix, while too
## large only blunts the freshness bound slightly - and it stays far inside the
## half-second cadence a dropped heartbeat would leave behind.
const DELIVERY_SLACK_MS := 100

const DEFAULT_TICKS := 3600
const DEFAULT_TIMEOUT := 240

var _is_server := false
var _port := 47930
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _timeout_sec := DEFAULT_TIMEOUT
var _fps := 60
var _players := 1
var _rules := MatchRules.new()
## Ticks to keep riding after the handover before reporting. The part of the run
## that is actually about M9.
var _after_ticks := 900

var _sim: MatchSim
var _transport: NetTransport
var _assist: AimAssist

var _failures: PackedStringArray = []
var _done := false
var _deadline_msec := 0
var _session_up := false
var _lanes_filled_tick := -1
var _end_tick := 0
var _run_complete := false
var _my_id := 0
var _final := {}
var _fire_pending := false

## The last account printed, without its stamps, so a line goes out exactly when
## a heartbeat carries something new. See the class note.
var _last_account := ""
## Whether this peer has said it has something worth losing - damage applied, so
## the state a migration has to carry is not all zeroes. The shell waits for this
## before killing the host.
var _armed := false
## When to say so, in [method Time.get_ticks_msec], or -1: one delivery window
## after the first heartbeat carrying damage went out. See [method _publish_account].
var _arm_at_msec := -1
## The tick of the snapshot this peer held when the host went away, in the dead
## host's epoch, or -1 for none. Read in [method _on_host_lost] because
## [method MatchSim.assume_authority] rebases that very object in place.
var _snapshot_tick := -1

## The handover, measured.
var _host_lost_msec := 0
var _handover_msec := -1
var _took_over := false
var _rejoined := false
## The account this peer held just before the host went away, and the one it
## holds once the pass is riding again. On the successor these are the
## before-and-after a migration is judged by - the shell checks the first against
## the dead host's own last line, which is the stronger claim.
var _account_before := {}
var _account_after := {}
var _pass_before := -1
var _pass_after := -1

## tick -> [phase, pass, round, side A, side B], from the handover onwards.
var _samples := {}
## The tick from which this peer's account is worth comparing, or -1.
##
## [b]Reconnecting is not the same as being back in the match.[/b] A survivor's
## session comes up a round trip or more before the new host's republished
## timeline reaches it, and for those ticks it is still reading the match it was
## in before the handover. Sampling from the moment the socket opened therefore
## reported one or two disagreements per run that were nothing of the kind - a
## peer compared against an account it had not been given yet. It is told, and
## from then on it is answerable.
var _comparable_from := -1
var _host_samples := {}
var _timeline_disagreements := 0
var _side_disagreements := 0
var _compared := 0

var _round_results: Array = []
var _outcomes := {}
var _passes_seen := 0
var _match_ended := false
var _match_winner := -1

## What happened after the handover, which is the only part M9 is about.
##
## [b]"The match continues" is a claim about riding on, not about the handover
## completing.[/b] A successor that took over, re-formed and then sat there would
## satisfy every account comparison in this harness. So the re-ridden pass has to
## reach its [i]crossing[/i] - the riders actually passing each other, which is
## most of a pass - and the new host has to have resolved shots after taking
## over, which is the whole shot path working against a rewind history it built
## from nothing.
var _crossed_after := false
var _resolved_at_handover := 0
## The gap the re-ridden pass started from, so how much of it was actually ridden
## is a number rather than an impression.
var _separation_at_reform := -1.0


func _ready() -> void:
	_parse_args()
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	if _fps > 0:
		Engine.max_fps = _fps

	NetClock.session_failed.connect(_on_session_failed)
	NetClock.host_lost.connect(_on_host_lost)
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
	_my_id = multiplayer.get_unique_id()
	# Every peer says it, because any of them may be the host that is killed -
	# the chain run kills the successor as well. The shell reads it out of the
	# dead host's log, so the window is defined here and only here.
	print("ACCOUNT window_ms=%d" % _delivery_window_ms())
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
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--team="):
			_rules.team_size = clampi(int(value), 1, Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--players="):
			_players = clampi(int(value), 1, Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--token="):
			NetClock.player_token = value
		elif arg.begins_with("--migrate-port="):
			NetClock.requested_migration_port = int(value)
		elif arg == "--no-migrate":
			NetClock.migration_enabled = false
		elif arg.begins_with("--knights="):
			# M19's field check: named knights of this tier in the chairs nobody takes, drawn by
			# the host once --knights-after people are seated.
			_rules.bot_key = value
			_rules.bot_style = "random"
		elif arg.begins_with("--knights-after="):
			_knights_after = int(value)


func _build_transport() -> NetTransport:
	# The Steam stand-in when the shell asked for it (CARRIER=steam, M23): --fake-steam set SteamLink
	# up, and --connect is the host's SteamID.
	var base: NetTransport = SteamTransport.make() if SteamLink.fake else ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return base
	var role_seed := 0 if _seed == 0 else _seed + (0 if _is_server else 7919)
	return DebugLatencyTransport.wrapping(base, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	_sim.rules = _rules
	# How many people are at this machine is not something a simulation can
	# discover; the pair run is the whole reason this is a flag.
	_sim.local_players = _players
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_sim.phase_scheduled.connect(_on_phase_scheduled)
	_sim.round_ended.connect(_on_round_ended)
	_sim.match_ended.connect(_on_match_ended)
	_sim.reform_ended.connect(_on_reform_ended)
	_sim.match_restored.connect(_on_match_restored)
	_sim.migration.became_host.connect(_on_became_host)
	_sim.migration.migration_finished.connect(_on_migration_finished)
	_sim.migration.migration_failed.connect(_on_migration_failed)
	_sim.rules_published.connect(func(_r: MatchRules) -> void: _say_knights())
	_sim.seat_assigned.connect(func(_t: int, _p: int) -> void: _maybe_seat_knights())
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


## People to wait for before the host draws knights for the empty chairs; 0 for no knights.
var _knights_after := 0
var _knights_seated := false
var _knights_said := ""


## The knights in the chairs as this peer holds them: target -> the id its bot rides as.
func _knights() -> Dictionary:
	var out := {}
	if _sim == null or _sim.rules == null:
		return out
	for target: int in SeatTable.TARGETS:
		if _sim.seats.peer_of(target) == MatchSim.BOT_PEER_ID and _sim.rules.knight_for(target) != null:
			out[str(target)] = _sim.rules.bot_for(target).key()
	return out


func _say_knights() -> void:
	var line := JSON.stringify(_knights(), "", true)
	if line != _knights_said and line != "{}":
		_knights_said = line
		print("KNIGHTS %s" % line)


func _maybe_seat_knights() -> void:
	if _knights_after <= 0 or _knights_seated or not NetClock.is_server or _sim == null:
		return
	var people := 0
	for target: int in SeatTable.TARGETS:
		if _sim.seats.peer_of(target) > 0:
			people += 1
	if people < _knights_after:
		return
	_knights_seated = true
	var filled := _sim.fill_bot_seats()
	print("[migrate:%s] %d knight(s) seated" % [_role(), filled])
	_say_knights()


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	print("[migrate:%s] lanes filled at tick %d" % [_role(), _lanes_filled_tick])
	if _is_server:
		_end_tick = _lanes_filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[migrate:%s] finishing at tick %d" % [_role(), _end_tick])


## The host went away. Noted before anything else happens, because the handover
## is being timed from here.
func _on_host_lost() -> void:
	if _run_complete or _done:
		return
	_host_lost_msec = Time.get_ticks_msec()
	_account_before = _account()
	_pass_before = _sim.pass_index()
	var held: MatchState = _sim.migration.snapshot
	_snapshot_tick = held.tick if held != null else -1
	print("[migrate:%s] host lost at tick %d, pass %d, holding %s from the snapshot of tick %d" % [
		_role(), NetworkTime.tick, _pass_before + 1, JSON.stringify(_account_before),
		_snapshot_tick])
	# The run is measured from the handover, not from the start: the ticks before
	# it belong to an epoch that has ended.
	_end_tick = 0


func _on_became_host() -> void:
	_took_over = true
	print("[migrate:%s] took the match over" % _role())


func _on_migration_finished(as_host: bool) -> void:
	_rejoined = not as_host
	_handover_msec = Time.get_ticks_msec() - _host_lost_msec
	_resolved_at_handover = _sim.shots_resolved
	print("[migrate:%s] back in the match after %d ms as %s" % [
		_role(), _handover_msec, "host" if as_host else "client"])
	# Whoever ended up hosting names the rest of the run, in its own epoch.
	if NetClock.is_server:
		_end_tick = NetworkTime.tick + _after_ticks
		_rpc_set_end_tick.rpc(_end_tick)


func _on_migration_failed(reason: String) -> void:
	# Not a failure of the run: the control arm requires exactly this. The shell
	# decides which runs are allowed to get here.
	print("[migrate:%s] migration failed: %s" % [_role(), reason])
	_report()


## The pass is riding again. The after-picture is taken here rather than on the
## takeover, because this is the moment the match is whole: the survivors are
## back in their chairs and the state they will ride with is settled.
func _on_reform_ended(at_tick: int) -> void:
	_account_after = _account()
	_pass_after = _sim.pass_index()
	_separation_at_reform = _sim.separation()
	if NetClock.is_server:
		_comparable_from = at_tick
	print("[migrate:%s] riding again at tick %d, pass %d, holding %s" % [
		_role(), at_tick, _pass_after + 1, JSON.stringify(_account_after)])


## This peer has been told what match it is in, so from here its account can be
## held against the new host's. See [member _comparable_from].
func _on_match_restored(at_tick: int) -> void:
	_comparable_from = at_tick


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


func _on_phase_scheduled(entry: RoundFlow.Entry) -> void:
	_passes_seen = maxi(_passes_seen, entry.pass_index + 1)
	if _handover_msec >= 0 and entry.phase == RoundFlow.PHASE_CROSS:
		_crossed_after = true


func _on_round_ended(winner_lane: int, wins: Dictionary) -> void:
	_round_results.append([winner_lane,
		int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))])


func _on_match_ended(winner_lane: int, _wins: Dictionary) -> void:
	_match_ended = true
	_match_winner = winner_lane


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	if outcome != Damage.OUTCOME_NONE:
		var label := Damage.outcome_name(outcome)
		_outcomes[label] = int(_outcomes.get(label, 0)) + 1


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session %s, lanes filled %s, tick %d of %d, took over %s, rejoined %s)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, NetworkTime.tick,
				_end_tick, _took_over, _rejoined])
		_report()


func _on_before_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	# Every chair at this machine, which is one for an ordinary peer and two for
	# the splitscreen pair. A pair that drove only its first rider would make the
	# run look fine and prove nothing about the second chair coming back.
	for slot in _sim.local_riders.size():
		_drive(_sim.local_riders[slot], tick, slot)

	if not _run_complete and _end_tick > 0 and tick >= _end_tick:
		_run_complete = true
		_capture()
		_finish()


func _on_after_tick_loop() -> void:
	if _sim == null or _run_complete:
		return
	_publish_account()
	# Something has been done to somebody, and the heartbeat that says so has had
	# time to leave this process, so there is now state a migration can be judged
	# on and the shell may kill the host. Not on the tick the damage went out: the
	# survivors cannot have it yet, and a kill then would hand over an account
	# with the damage still in this host's outbox.
	if not _armed and _arm_at_msec >= 0 and Time.get_ticks_msec() >= _arm_at_msec:
		_armed = true
		print("ACCOUNT armed=1 tick=%d" % NetworkTime.tick)
	_record(NetworkTime.tick)
	if not _fire_pending:
		return
	_fire_pending = false
	for rider: Rider in _sim.local_riders:
		if rider.holds_rifle_at(NetworkTime.tick):
			_sim.fire(rider)
			break


# --- The account: what a migration has to carry across ---

## What this peer believes the match has done to everybody, in answers rather
## than in ticks. See the class note for why that distinction is the whole test.
func _account() -> Dictionary:
	var tick := NetworkTime.tick
	var ammo := []
	var horse := []
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var mount := _sim.mount_for_lane(lane)
		ammo.append(mount.rifle.ammo if mount != null and mount.rifle != null else -1)
		horse.append(mount.horse_hits_at(tick) if mount != null else -1)
	var wounds := []
	var dead := []
	var plate := []
	for target: int in MatchSim.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null:
			wounds.append(-1)
			dead.append(false)
			plate.append(false)
			continue
		wounds.append(rider.wounds_at(tick))
		dead.append(not rider.is_alive_at(tick))
		# Whether the plate is still there, which is the answer the shot path
		# asks; the tick it was ripped away on is the thing that legitimately
		# changes across a handover.
		plate.append(rider.shield_intact_at(tick))
	return {
		"round": _sim.round_number,
		"wins": [int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
			int(_sim.round_wins.get(RailsPath.LANE_B, 0))],
		"ammo": ammo, "horse": horse,
		"wounds": wounds, "dead": dead, "plate": plate,
	}


## Print the account on exactly the ticks a heartbeat went out on, stamped with
## that tick ([code]sent[/code]) and the wall-clock time ([code]at_ms[/code]).
##
## [b]The reference has to be something the host actually sent, not something it
## merely believed.[/b] Printing whenever the account changed looked more exact
## and was less so: the log line and the heartbeat are two different
## observations, and a host killed in the gap between them leaves a last line
## that no successor could ever have received. Measured, that cost one run in six
## a false failure - a round spent after the last heartbeat, so the dead host's
## log claimed ammunition the successor was never told about.
##
## [b]And "went out" is not "arrived", which tying the line to the heartbeat
## alone did not see (v0.13.5).[/b] [LatencyPeer] makes its delay by holding
## each packet in the [i]sender's own process[/i] for the configured one-way
## delay, so the SIGKILL that ends a host destroys every heartbeat still waiting
## to leave: the last 133 ms of them on the 250 ms arm, the last 48 ms on the
## others. The last line in the log was therefore sometimes a snapshot nobody
## had been sent yet, and the successor was failed for not holding it - a
## wound and a round "erased" that it had never been told about. The far arm
## failed that way one run in a handful; the gap is three times wider there.
##
## So the last line is not the reference any more. The successor reports the
## tick of the snapshot it took over from, the shell holds it to the line for
## that tick, and anything newer it missed must have been sent within
## [method _delivery_window_ms] of the kill - which is what still catches a
## heartbeat path that drops things. That the heartbeat is never stale in the
## first place is a separate claim, and it is the one
## [method MatchSim._mark_dirty] exists to keep.
func _publish_account() -> void:
	if _lanes_filled_tick < 0 or _sim.migration.last_heartbeat_tick != NetworkTime.tick:
		return
	# The window opens on the first heartbeat that carries damage - this one, if
	# damage has been applied, since damage forces a heartbeat out on its tick.
	if _arm_at_msec < 0 and _sim.hits_applied > 0:
		_arm_at_msec = Time.get_ticks_msec() + _delivery_window_ms()
	var account := _account()
	var line := JSON.stringify(account)
	if line == _last_account:
		return
	_last_account = line
	account["sent"] = NetworkTime.tick
	# The shell's clock, so it can be set against the moment of the kill.
	account["at_ms"] = int(Time.get_unix_time_from_system() * 1000.0)
	print("ACCOUNT %s" % JSON.stringify(account))


## How long after a heartbeat goes out it can still be inside this process, in
## milliseconds: the link's one-way delay and jitter as [LatencyPeer] holds them,
## plus [constant DELIVERY_SLACK_MS]. Anything sent longer ago than this before a
## kill has left, and a successor can be held to having it.
func _delivery_window_ms() -> int:
	return ceili(maxf(0.0, _delay_ms) + maxf(0.0, _jitter_ms)) + DELIVERY_SLACK_MS



## What this peer believed at [param tick], from the handover onwards only.
##
## [b]Samples from before the migration are deliberately not compared.[/b] The
## two peers were counting ticks in an epoch that ended with the old host, so
## their sample keys name different moments; comparing them would report
## disagreements that are only a change of clock. What M9 has to be right about
## is the match [i]after[/i] the handover.
func _record(tick: int) -> void:
	if tick % SAMPLE_EVERY != 0 or _comparable_from < 0 or tick < _comparable_from:
		return
	var entry := _sim.flow.at(tick)
	var a := _sim.rider_for_lane(RailsPath.LANE_A) as Rider
	var b := _sim.rider_for_lane(RailsPath.LANE_B) as Rider
	if a == null or b == null:
		return
	_samples[tick] = [entry.phase, entry.pass_index, entry.round_number, a.side, b.side]


# --- Riding, aiming and firing ---

func _drive(rider: Rider, tick: int, slot: int) -> void:
	if _lanes_filled_tick < 0:
		return
	var elapsed := tick - _lanes_filled_tick
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23) + slot * 11
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	# No lean, for the reason tools/round_check.sh gives: a rider that leans puts
	# its own horse's neck in front of the shot, and a run whose shots all land on
	# a horse never produces a wound - which is the state this check needs to
	# exist before it kills anything.
	rider.input.lean = 0.0

	var entry := _sim.flow.at(tick)
	var aim_point := CHEST_POINT if entry.pass_index == 0 else HEAD_POINT
	var target := _opponent(rider)
	if target != null:
		var aim := _assist.aim_from(rider.heading,
			_led(rider) * RIFLE.sight_offset, _led(target) * aim_point)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	var position := (elapsed + (0 if rider.lane == RailsPath.LANE_A else LANE_B_OFFSET)) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending = true


## The nearest living opponent, which in a 2v2 is whichever of the two chairs is
## still up: a harness that kept aiming at a body would stop producing damage
## halfway through the run.
func _opponent(rider: Rider) -> Rider:
	var lane := RailsPath.opposing_lane(rider.lane)
	var tick := NetworkTime.tick
	for seat: int in Hitboxes.SEATS:
		var candidate := _sim.rider_for_target(Hitboxes.target_id(lane, seat))
		if candidate != null and candidate.is_occupied() and candidate.is_alive_at(tick):
			return candidate
	return _sim.rider_for_lane(lane) as Rider


func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


# --- Comparing what the survivors ended up believing ---

func _finish() -> void:
	if NetClock.is_server:
		# Said before anything is torn down, so no survivor mistakes the end of
		# the run for a second host death. See _rpc_host_samples.
		_rpc_host_samples.rpc(_samples)
		# Linger so no survivor is orphaned mid-report.
		var grace := get_tree().create_timer(4.0)
		while grace.time_left > 0.0:
			await get_tree().process_frame
		_check()
		_report()
		return
	# A fallback only: the host's account normally arrives first and finishes the
	# run from _rpc_host_samples. This covers a host that went away without
	# saying anything, which is what the control arm does on purpose.
	var wait := get_tree().create_timer(6.0)
	while _host_samples.is_empty() and wait.time_left > 0.0:
		await get_tree().process_frame
	_compare()
	_check()
	_report()


## The host's account, and also its goodbye.
##
## [b]Disarms migration on the way in, which is not tidiness.[/b] The first run
## of this check had all three survivors take the match over, one after another:
## the peer that took over rode out its share of the run, reported, and closed
## its session - and a host that closes its session looks exactly like a host
## that was killed. So the others migrated again, and again, each one riding a
## fifth of a match alone and reporting PASS.
##
## Nothing was wrong with the migration; the harness was ending the run in the
## one way the thing it is testing cannot distinguish from a fault. So the end of
## the run is announced, and an announced end is not a lost host.
@rpc("authority", "call_remote", "reliable")
func _rpc_host_samples(data: Dictionary) -> void:
	_host_samples = data
	NetClock.migration_enabled = false
	# [b]And finish here, rather than waiting for this peer's own end tick.[/b]
	# The new host names the end of the run in its own epoch and then closes its
	# session, and a closed session is indistinguishable from a killed one. Every
	# peer is on the same clock so they all reach that tick within a frame or
	# two of each other - but "within a frame or two" over a 5% loss link is a
	# race, and the side that loses it reports a failed session for a run that
	# had finished. Being told is deterministic; arriving at the same number is
	# not.
	if not _run_complete:
		_run_complete = true
		_capture()
		_compare()
		_check()
		_report()


## Every tick both the new host and this peer recorded after the handover. A
## disagreement about the phase, the pass, the round or either rider's side is a
## peer riding a different match from the one the new host is running.
func _compare() -> void:
	if _host_samples.is_empty():
		# Not a failure in itself: a peer whose migration failed never gets an
		# account to compare with, and the control arm is exactly that run.
		return
	for tick: Variant in _host_samples:
		if not _samples.has(int(tick)):
			continue
		var theirs: Array = _host_samples[tick]
		var mine: Array = _samples[int(tick)]
		_compared += 1
		if mine[0] != theirs[0] or mine[1] != theirs[1] or mine[2] != theirs[2]:
			_timeline_disagreements += 1
			if _timeline_disagreements <= 4:
				print("[migrate:%s] tick %s: host %s, this peer %s" % [
					_role(), tick, theirs.slice(0, 3), mine.slice(0, 3)])
		if mine[3] != theirs[3] or mine[4] != theirs[4]:
			_side_disagreements += 1


func _capture() -> void:
	_final = {
		"tick": NetworkTime.tick,
		"rtt_ms": NetworkTime.remote_rtt * 1000.0,
		"passes": _passes_seen,
		"rounds_ended": _round_results.size(),
		"fired": _sim.shots_fired if _sim != null else 0,
		"resolved": _sim.shots_resolved if _sim != null else 0,
		"diverged": _sim.shot_divergences if _sim != null else 0,
		"hits_applied": _sim.hits_applied if _sim != null else 0,
		"kills": _sim.kills_applied if _sim != null else 0,
		"wins_a": int(_sim.round_wins.get(RailsPath.LANE_A, 0)) if _sim != null else 0,
		"wins_b": int(_sim.round_wins.get(RailsPath.LANE_B, 0)) if _sim != null else 0,
		"heartbeats_sent": _sim.migration.heartbeats_sent if _sim != null else 0,
		"heartbeats_seen": _sim.migration.heartbeats_seen if _sim != null else 0,
		"migrations": _sim.migration.migrations if _sim != null else 0,
		"takeovers": _sim.migration.takeovers if _sim != null else 0,
		"dialled": _sim.migration.candidates_dialled if _sim != null else 0,
		"refused": _sim.migration.candidates_refused if _sim != null else 0,
	}


## The claims this peer can judge for itself. Everything about the dead host's
## account is the shell's, since this process never saw it.
func _check() -> void:
	if _handover_msec < 0:
		# No migration happened here. Legitimate for the control arm and for a
		# run where this peer was never a survivor; the shell decides.
		return
	if _took_over:
		if _account_after.is_empty():
			_fail("took the match over but the pass never re-formed")
		if _sim.migration.snapshot == null:
			_fail("took over with no snapshot to take over from")
	if _timeline_disagreements > 0:
		_fail("%d sample tick(s) where this peer and the new host disagreed about the match"
			% _timeline_disagreements)
	if _side_disagreements > 0:
		_fail("%d sample tick(s) where the two disagreed about a rider's side of the tilt"
			% _side_disagreements)
	# [b]What this peer believed while the host was dying is deliberately not
	# compared with what it was then told.[/b] It reads like the same claim the
	# shell makes and it is not one at all: ENet declares a host dead up to two
	# seconds after it stopped answering, and this peer went on ticking through
	# all of it with nobody authoritative - so its own account at that moment can
	# be behind the dead host's last snapshot or ahead of it, depending on which
	# resolutions were in flight. Asserted anyway, it failed one run in six on an
	# ammunition count that was simply in transit.
	#
	# The claim worth making needs a reference that is well defined, and only one
	# is: the last snapshot the host actually sent. That comparison is the
	# shell's, because the dead host's log is the only place it survives. These
	# two accounts are still reported, because the pair of them is what shows how
	# much a handover costs.
	# The pass is either re-ridden or the next one is, and nothing else is legal:
	# a ride-out or a turnaround cannot be re-ridden, so those re-form on the next
	# line. See MatchSim.assume_authority.
	if _pass_before >= 0 and _pass_after >= 0:
		if _pass_after < _pass_before or _pass_after > _pass_before + 1:
			_fail("re-formed on pass %d having been on pass %d" % [
				_pass_after + 1, _pass_before + 1])


## How much of the re-ridden pass was ridden, in metres of gap closed. Zero
## where there was no re-form to measure from.
func _closed_m() -> int:
	if _separation_at_reform < 0.0 or _sim == null:
		return 0
	return maxi(0, roundi(_separation_at_reform - _sim.separation()))


func _fail(reason: String) -> void:
	_failures.append(reason)


func _role() -> String:
	if _took_over:
		return "new host"
	return "host" if _is_server else "client"


func _report() -> void:
	if _done:
		return
	_done = true
	if _final.is_empty():
		_capture()

	print("MIGRATE role=%s" % _role())
	print("MIGRATE token=%s" % NetClock.player_token)
	print("MIGRATE unique_id=%d" % _my_id)
	print("MIGRATE link=%s" % (_transport.describe() if _transport != null else "none"))
	print("MIGRATE rules=%s" % _rules.describe())
	print("MIGRATE rtt_ms=%.2f" % _final.get("rtt_ms", 0.0))
	print("MIGRATE took_over=%d" % (1 if _took_over else 0))
	print("MIGRATE rejoined=%d" % (1 if _rejoined else 0))
	print("MIGRATE handover_ms=%d" % _handover_msec)
	print("MIGRATE armed=%d" % (1 if _armed else 0))
	print("MIGRATE match_ended=%d" % (1 if _match_ended else 0))
	print("MIGRATE match_winner=%d" % _match_winner)
	print("MIGRATE pass_before=%d" % _pass_before)
	print("MIGRATE pass_after=%d" % _pass_after)
	print("MIGRATE snapshot_tick=%d" % _snapshot_tick)
	print("MIGRATE before=%s" % JSON.stringify(_account_before))
	print("MIGRATE after=%s" % JSON.stringify(_account_after))
	print("MIGRATE seats=%s" % (_sim.seats.describe() if _sim != null else "none"))
	print("MIGRATE knights=%s" % JSON.stringify(_knights(), "", true))
	print("MIGRATE outcomes=%s" % JSON.stringify(_outcomes))
	for field: String in ["tick", "passes", "rounds_ended", "fired", "resolved",
			"diverged", "hits_applied", "kills", "wins_a", "wins_b",
			"heartbeats_sent", "heartbeats_seen", "migrations", "takeovers",
			"dialled", "refused"]:
		print("MIGRATE %s=%d" % [field, int(_final.get(field, 0))])
	# Printed from the live counters rather than out of the captured summary:
	# the comparison runs after the capture, so reading these out of _final
	# reported zero compared ticks for a run that had compared ninety-five.
	print("MIGRATE compared=%d" % _compared)
	print("MIGRATE samples=%d" % _samples.size())
	print("MIGRATE host_samples=%d" % _host_samples.size())
	print("MIGRATE crossed_after=%d" % (1 if _crossed_after else 0))
	print("MIGRATE closed_m=%d" % _closed_m())
	print("MIGRATE resolved_after=%d" % maxi(0,
		(_sim.shots_resolved if _sim != null else _resolved_at_handover) - _resolved_at_handover))
	print("MIGRATE timeline_disagreements=%d" % _timeline_disagreements)
	print("MIGRATE side_disagreements=%d" % _side_disagreements)

	for f in _failures:
		print("MIGRATE FAIL %s" % f)
	print("MIGRATE result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	await get_tree().process_frame
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)
