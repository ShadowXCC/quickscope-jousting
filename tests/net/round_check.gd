extends Node
## M3's done-when, automated: a full 1v1 round played to a kill, as two real
## processes over a deliberately bad link.
##
## [b]What this adds over tools/shot_check.sh.[/b] That harness proves the host
## resolves a round the way the shooter did; it switches the economy and the
## damage model off to do it, because a harness that aims at the chest and fires
## every 66 ticks would kill its target inside the run and end the round
## mid-measurement. This one switches them on and asks the next question: does a
## round [i]play[/i] - charge, cross, turn, re-arm, close again - and does it end
## with both peers agreeing who died and what the score is.
##
## [b]Why two processes rather than a unit test.[/b] The round is a timeline the
## host schedules and every peer derives its phase from. A unit test can prove
## the arithmetic (tests/sim/round_flow_test.gd does), but it cannot catch the
## thing most likely to be wrong: a client reading a different phase, a
## different pass, or a different side of the tilt from the host because a
## message was late, lost or applied twice. So the host sends what it saw at a
## set of sample ticks and the client compares, which is the same instrument
## tools/ride_check.sh uses on positions.
##
## [b]The sides are checked at every sample[/b], because the turnaround is the
## one place in M3 where a peer could plausibly draw a rider on the wrong half
## of the arena and have everything else still look right.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## Where the aim goes, and it changes with the pass - which is the one place
## this harness plays a part rather than simply riding.
##
## [b]The first pass is shot at the chest, which the horse blocks.[/b] A
## charging rider has its own horse's neck between its chest and the opponent,
## and the neck's top sits above the chest: a level shot at the body is the
## shot the horse is placed to take, at every separation on the ladder. That is
## pinned by tests/sim/hitboxes_test.gd rather than assumed here.
##
## So aiming at the chest on the first pass exercises the half of the damage
## model that blocks and degrades, and leaves both riders alive to ride the
## turnaround. From the second pass the aim goes to the head, which clears the
## neck, and the round resolves. One run then proves both halves - the horse
## really does protect the rider, and a headshot really does end a round - and
## it has to ride a turnaround to get from one to the other.
const CHEST_POINT := Vector3(0.0, 2.05, 0.1)
const HEAD_POINT := Hitboxes.HEAD_CENTRE

## The round is held until the pair are this close, in metres.
##
## With one round a pass there is a single shot to spend, and spending it at the
## top of the approach is both worse play and a worse test: the interesting part
## of a pass is the end of it. It also keeps the harness clear of the
## 400 m threshold, so a drip run does not spend its first round before the
## second has been handed over.
const FIRE_WITHIN_M := 240.0

## The quickscope cycle, in ticks. The bolt is worked with the rifle down, so a
## cycle has to hold a whole unscoped run - 65 ticks for a wounded rider, and
## this leaves 70 - as well as the snap window. tests/net/shot_check.gd carries the derivation.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
## Lane B fires out of phase with lane A, so the two are never resolving a shot
## on the same tick.
const LANE_B_OFFSET := 43

## How often a peer records what it believed, in ticks. Every tick would make the
## comparison message enormous for no gain: the phase changes a dozen times in a
## round.
const SAMPLE_EVERY := 15

const DEFAULT_TICKS := 2400
const DEFAULT_TIMEOUT := 180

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
var _trace := false
var _rules := MatchRules.new()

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

## tick -> [phase, pass, round, side A, side B], this peer's own account.
var _samples := {}
## The host's account, once it has sent it.
var _host_samples := {}
## Sample ticks where this peer and the host disagreed about anything.
var _timeline_disagreements := 0
var _side_disagreements := 0
## Side mismatches on a sample that straddles a swap, where a client is
## legitimately behind rather than wrong. See [method _compare].
var _side_lagging := 0

## Rounds this peer saw end, as [winner lane, wins A, wins B].
var _round_results: Array = []
## Phase entries this peer saw, in order, for the report.
var _phases: Array = []
## The gap at the first tick of each pass's charge: the pass ladder, measured.
var _pass_gaps := {}
## Outcomes this peer saw applied, by name.
var _outcomes := {}
## Worst and best ammunition count seen on either rider, to catch a count that
## escaped the cap or went negative.
var _ammo_low := 99
var _ammo_high := -1
## Shots the host refused for want of a round in the chamber.
var _dry := 0
## Passes reached, counting from 1.
var _passes_seen := 0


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
		err = await NetClock.host(_port, 4, _transport)
	else:
		err = await NetClock.join(_connect_to, _port, _transport)
	if err != OK:
		_fail("session would not start: error %d" % err)
		_report()
		return

	_session_up = true
	_my_id = multiplayer.get_unique_id()
	_sim.begin(NetClock.is_server)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	# After NetworkRollback's own handler: the rider has to be carrying the
	# state for the tick being fired on. See MatchSim.fire.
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
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)
		elif arg.begins_with("--ammo="):
			var mode := MatchRules.mode_from_key(value)
			if mode < 0:
				_fail("unknown --ammo=%s" % value)
			else:
				_rules.ammo_mode = mode as MatchRules.AmmoMode
		elif arg.begins_with("--rounds="):
			_rules.rounds_per_pass = int(value)
		elif arg == "--trace":
			_trace = true


func _build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	var role_seed := 0 if _seed == 0 else _seed + (0 if _is_server else 7919)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	# The real MatchSim with the real tuning, and - unlike shot_check - the
	# economy and the damage model switched on. That is the whole point: this is
	# the round, played.
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	_sim.rules = _rules
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_sim.phase_scheduled.connect(_on_phase_scheduled)
	_sim.round_ended.connect(_on_round_ended)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	print("[round:%s] both lanes filled at tick %d" % [_role(), _lanes_filled_tick])
	if _is_server:
		_end_tick = _lanes_filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[round:%s] finishing at tick %d" % [_role(), _end_tick])


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


func _on_phase_scheduled(entry: RoundFlow.Entry) -> void:
	_phases.append(entry.describe())
	_passes_seen = maxi(_passes_seen, entry.pass_index + 1)


func _on_round_ended(winner_lane: int, wins: Dictionary) -> void:
	_round_results.append([winner_lane,
		int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))])


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		if String(shot.get("reject", "")) == "empty":
			_dry += 1
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	if outcome != Damage.OUTCOME_NONE:
		var name := Damage.outcome_name(outcome)
		_outcomes[name] = int(_outcomes.get(name, 0)) + 1


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session: %s, lanes filled: %s, tick %d of %d, passes %d, rounds ended %d)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, NetworkTime.tick,
				_end_tick, _passes_seen, _round_results.size()])
		_report()


func _on_before_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	var rider := _sim.local_rider
	if rider != null:
		_drive(rider, tick)

	if not _run_complete and _end_tick > 0 and tick >= _end_tick:
		_run_complete = true
		_capture()
		# _check() runs inside _finish, after the client has compared its
		# account with the host's: the agreement counters are what half the
		# checks are about, and they are zero until then.
		_finish()


func _on_after_tick_loop() -> void:
	if _sim == null or _run_complete:
		return
	_record(NetworkTime.tick)
	if not _fire_pending:
		return
	_fire_pending = false
	var rider := _sim.local_rider
	if rider != null:
		_sim.fire(rider)


## What this peer believed at [param tick]. The host also sends these, and a
## client compares: see [method _rpc_host_samples].
func _record(tick: int) -> void:
	if tick % SAMPLE_EVERY != 0 or _lanes_filled_tick < 0:
		return
	var entry := _sim.flow.at(tick)
	var a := _sim.rider_for_lane(RailsPath.LANE_A) as Rider
	var b := _sim.rider_for_lane(RailsPath.LANE_B) as Rider
	if a == null or b == null:
		return
	_samples[tick] = [entry.phase, entry.pass_index, entry.round_number, a.side, b.side]

	for rider: Rider in [a, b]:
		_ammo_low = mini(_ammo_low, rider.rifle.ammo)
		_ammo_high = maxi(_ammo_high, rider.rifle.ammo)

	# The gap the pass began at, recorded once per pass per round, and only from
	# a sample close enough to the charge to be describing its start. The tick
	# is carried with it so a figure that looks wrong can be placed.
	if entry.phase == RoundFlow.PHASE_CHARGE:
		var key := "%d.%d" % [entry.round_number, entry.pass_index]
		if not _pass_gaps.has(key) and tick - entry.tick < SAMPLE_EVERY:
			_pass_gaps[key] = [tick, snappedf(_sim.separation(), 0.1)]


## Ride, aim and quickscope, deterministically. The riding pattern is
## tools/ride_check.sh's, so prediction is under load throughout; the aim is put
## on the opponent's chest as this peer sees it, so a round that fails to land is
## the resolver's doing and not the harness's marksmanship.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0 or _lanes_filled_tick < 0:
		return

	var elapsed := tick - _lanes_filled_tick
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	# No lean, deliberately, and it is the one place this harness departs from
	# tools/ride_check.sh's pattern. Leaning brings the horse's neck between the
	# shot and the rider - that is what it is for - so riders that lean on a
	# cycle trade torso hits for horse hits, and a round whose shots all land on
	# a horse never reaches a kill. Cover is tested where it can be stated
	# exactly: tests/sim/damage_test.gd for the table,
	# tests/sim/lag_compensation_test.gd and tests/sim/turnaround_test.gd for the
	# tilt. What is under test here is the round, so the riders stay up.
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
	# Closing only: a round spent on the way out of a pass is a round wasted,
	# and the gap reopens past the threshold before the turn.
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending = true


func _opponent(rider: Rider) -> Rider:
	return _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))


## A rider's pose as it will be by the time this aim reaches the simulation. See
## the same method in tests/net/shot_check.gd for why the lead is the input
## delay rather than the latency.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


# --- Comparing the two accounts ---

func _finish() -> void:
	if _is_server:
		# Send what the host believed, then linger so the client is never
		# orphaned mid-report.
		_rpc_host_samples.rpc(_encode_samples())
		var grace := get_tree().create_timer(4.0)
		var left := [false]
		NetClock.peer_left.connect(func(_id: int) -> void: left[0] = true, CONNECT_ONE_SHOT)
		while not left[0] and grace.time_left > 0.0:
			await get_tree().process_frame
		_check()
		_report()
		return

	# The client waits briefly for the host's account before judging.
	var wait := get_tree().create_timer(4.0)
	while _host_samples.is_empty() and wait.time_left > 0.0:
		await get_tree().process_frame
	_compare()
	_check()
	_report()


func _encode_samples() -> Dictionary:
	var out := {}
	for tick: int in _samples:
		out[tick] = _samples[tick]
	return out


@rpc("authority", "call_remote", "reliable")
func _rpc_host_samples(data: Dictionary) -> void:
	_host_samples = data


## Every tick both peers recorded, compared. A disagreement about the phase, the
## pass, the round or either rider's side is a peer playing a different match.
func _compare() -> void:
	if _host_samples.is_empty():
		_fail("the host's account never arrived, so the two could not be compared")
		return
	var compared := 0
	for tick: Variant in _host_samples:
		var key := int(tick)
		if not _samples.has(key):
			continue
		compared += 1
		var theirs: Array = _host_samples[tick]
		var mine: Array = _samples[key]
		if int(mine[0]) != int(theirs[0]) or int(mine[1]) != int(theirs[1]) \
				or int(mine[2]) != int(theirs[2]):
			_timeline_disagreements += 1
			if _timeline_disagreements <= 5:
				print("[round:%s] tick %d: host had %s round %d pass %d, this peer had %s round %d pass %d" % [
					_role(), key,
					RoundFlow.PHASE_NAMES.get(int(theirs[0]), "?"), int(theirs[2]), int(theirs[1]) + 1,
					RoundFlow.PHASE_NAMES.get(int(mine[0]), "?"), int(mine[2]), int(mine[1]) + 1])
		if int(mine[3]) != int(theirs[3]) or int(mine[4]) != int(theirs[4]):
			# [b]Behind is not the same as wrong, and the difference is the whole
			# reason the side is replicated rather than derived.[/b]
			#
			# A rider's side indexes its distance, so the two have to come from
			# the same snapshot - which means a client's view of a [i]remote[/i]
			# rider carries the side the host sent, a tick or two old, exactly as
			# it carries the distance. At the one instant the side changes, the
			# client is therefore briefly behind. Deriving it from the timeline
			# instead would make this comparison pass and pair a present-tick
			# side with a stale distance, which is the half-swapped rider M3
			# spent its worst bug on.
			#
			# So a mismatch on a sample that straddles a swap is counted as lag;
			# anywhere else it is a peer believing something else, and fails.
			if _straddles_a_swap(key):
				_side_lagging += 1
			else:
				_side_disagreements += 1
				if _side_disagreements <= 5:
					print("[round:%s] tick %d: host had sides %d/%d, this peer had %d/%d" % [
						_role(), key, int(theirs[3]), int(theirs[4]), int(mine[3]), int(mine[4])])

	if compared < 20:
		_fail("only %d sample ticks were comparable; not enough to judge agreement" % compared)
	_final["compared"] = compared


## Whether the host's own account has a rider changing sides between the sample
## before [param tick] and the sample after it - that is, whether this sample
## lands in the window where a swap is in flight.
func _straddles_a_swap(tick: int) -> bool:
	var here: Array = _host_samples.get(tick, [])
	if here.is_empty():
		return false
	for step: int in [-SAMPLE_EVERY, SAMPLE_EVERY]:
		var near: Array = _host_samples.get(tick + step, [])
		if near.is_empty():
			continue
		if int(near[3]) != int(here[3]) or int(near[4]) != int(here[4]):
			return true
	return false


func _capture() -> void:
	_final = {
		"tick": NetworkTime.tick,
		"rtt_ms": NetworkTime.remote_rtt * 1000.0,
		"passes": _passes_seen,
		"rounds_ended": _round_results.size(),
		"fired": _sim.shots_fired,
		"resolved": _sim.shots_resolved,
		"diverged": _sim.shot_divergences,
		"rejected": _sim.shot_rejections,
		"hits_applied": _sim.hits_applied,
		"kills": _sim.kills_applied,
		"dry": _sim.shots_dry,
		"ammo_low": _ammo_low,
		"ammo_high": _ammo_high,
		"wins_a": int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		"wins_b": int(_sim.round_wins.get(RailsPath.LANE_B, 0)),
		"compared": 0,
	}


func _check() -> void:
	if _lanes_filled_tick < 0:
		_fail("both lanes were never filled")
		return

	# 1. M3's done-when: a round played to a kill.
	if _sim.kills_applied == 0:
		# The run length is named because it is the usual cause: a pair with
		# three horse hits apiece rides at half the closing rate, which the drip
		# supply rules make easy to arrange. See tools/round_check.sh.
		_fail("nobody died in %d ticks across %d passes: the round never resolved (a longer --ticks may be needed under a drip rule)"
			% [_run_ticks, _passes_seen])
	if _round_results.is_empty():
		_fail("no round ended, so no kill was ever turned into a result")

	# 2. The round has to have been a round - several passes, not one long
	#    charge. The ladder only means anything if the turnaround works.
	if _passes_seen < 2:
		_fail("only %d pass(es) were ridden: the turnaround never completed" % _passes_seen)

	# 3. A win has to be recorded, and to somebody.
	for result: Array in _round_results:
		if int(result[0]) < 0:
			_fail("a round ended with no winner, which is the draw the design rules out")
		if int(result[1]) + int(result[2]) == 0:
			_fail("a round ended without the score moving")

	# 4. Damage has to have been applied, or the round ended by some other
	#    route than the damage model.
	if _sim.hits_applied == 0:
		_fail("no hit was ever applied, yet the round ended")
	# And both halves of it: the horse blocking on the first pass, a head shot
	# ending it afterwards. See CHEST_POINT.
	if int(_outcomes.get("horse", 0)) == 0:
		_fail("no shot was ever blocked by a horse, so the first pass did not land as aimed")
	if int(_outcomes.get("kill", 0)) == 0:
		_fail("no kill was ever applied")

	# 5. The economy has to have held its bounds. A count past a full chamber or
	#    below zero would mean an award or a spend applied twice. A full chamber,
	#    not the cap (v0.20.2): the cap is seven and nothing without gear reaches it.
	if _ammo_high > _sim.chamber_size():
		_fail("a rider held %d rounds, past a full chamber of %d" % [_ammo_high, _sim.chamber_size()])
	if _ammo_low < 0:
		_fail("a rider held %d rounds" % _ammo_low)

	# 6. Hit registration must still be honest with the economy and the damage
	#    model switched on - this is M2's headline, re-run in M3's conditions.
	if _sim.shot_divergences > 0:
		_fail("%d shots were resolved differently from what the shooter predicted"
			% _sim.shot_divergences)

	# 7. Both peers must have been playing the same match.
	if _timeline_disagreements > 0:
		_fail("%d sample ticks disagreed about the phase, pass or round" % _timeline_disagreements)
	if _side_disagreements > 0:
		_fail("%d sample ticks disagreed about which side of the tilt a rider was on, away from any swap"
			% _side_disagreements)

	# 8. The pass ladder has to descend [b]within a round[/b], and start again at
	#    the top of a new one. Measured gaps, not the specified ones: riders
	#    control their own throttle, so a pass begins at roughly the separation
	#    the ladder asks for and the tolerance is generous. What must not happen
	#    is a pass starting wider than the one before it in the same round -
	#    which would hand the ammunition thresholds back out and undo the
	#    escalation.
	var keys := _pass_gaps.keys()
	keys.sort()
	var previous := {}
	for key: String in keys:
		var round_number := int(key.split(".")[0])
		var gap := float((_pass_gaps[key] as Array)[1])
		if previous.has(round_number) and gap > float(previous[round_number]) + 60.0:
			_fail("round %d: a pass began %.0f m apart, wider than the %.0f m of the pass before it"
				% [round_number, gap, float(previous[round_number])])
		previous[round_number] = gap


func _fail(reason: String) -> void:
	_failures.append(reason)


func _role() -> String:
	return "server" if _is_server else "client"


func _report() -> void:
	if _done:
		return
	_done = true
	if _final.is_empty():
		_capture()

	print("ROUND role=%s" % _role())
	print("ROUND unique_id=%d" % _my_id)
	print("ROUND link=%s" % (_transport.describe() if _transport != null else "none"))
	print("ROUND rules=%s" % _rules.describe())
	print("ROUND rtt_ms=%.2f" % _final.get("rtt_ms", 0.0))
	for field: String in ["tick", "passes", "rounds_ended", "fired", "resolved", "diverged",
			"rejected", "hits_applied", "kills", "dry", "ammo_low", "ammo_high",
			"wins_a", "wins_b", "compared"]:
		print("ROUND %s=%d" % [field, int(_final.get(field, 0))])
	print("ROUND timeline_disagreements=%d" % _timeline_disagreements)
	print("ROUND side_disagreements=%d" % _side_disagreements)
	print("ROUND side_lagging=%d" % _side_lagging)
	print("ROUND outcomes=%s" % JSON.stringify(_outcomes))
	print("ROUND gaps=%s" % JSON.stringify(_pass_gaps))
	for line: String in _phases:
		print("ROUND phase %s" % line)

	for f in _failures:
		print("ROUND FAIL %s" % f)
	print("ROUND result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	# Stop the clock, then drop the replicated nodes, then the link.
	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	await get_tree().process_frame
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)
