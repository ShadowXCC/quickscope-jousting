extends Node
## M4's done-when, automated: a first-to-3 match played start to finish, as two
## real processes over a deliberately bad link, and then played again.
##
## [b]What this adds over tools/round_check.sh.[/b] That harness proves a round
## plays and ends with both peers agreeing who died. This one asks the questions
## that only exist once rounds are strung together:
##
## [br]1. Does the match [b]stop[/b]? Before M4 the host formed another round for
##    ever, so "first to 3" was a line in the design and nothing in the code.
## [br]2. Do both peers stop at the [b]same tick[/b], with the same winner and
##    the same score? The score is the one piece of state in the game that is
##    never re-derived - a rider's position, phase and ammunition are all
##    functions of the tick, but a round win is a decision that happened once and
##    is only accumulated - so nothing downstream would catch it drifting.
## [br]3. Does [b]nothing further happen[/b] afterwards? A round formed after the
##    match ended is the failure that looks most like success: both peers agree,
##    the score is right, and the arena quietly rides on.
## [br]4. Does a [b]rematch[/b] work over the wire? It puts the score back to
##    nothing on every peer and forms a fresh round, which is two more
##    broadcasts that have to land.
##
## [b]Three rounds a pass, and the aim on the head throughout.[/b] The opposite
## of tools/round_check.sh, which gives one round a pass and aims at the chest so
## that a round has to survive a turnaround. Here the subject is the match, so
## each round is made to resolve as early in its first charge as it can: five of
## them have to fit in one run.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## The head clears the horse's neck, so a round that lands ends the round. The
## horse blocking a chest shot is tools/round_check.sh's subject, not this one.
const HEAD_POINT := Hitboxes.HEAD_CENTRE

## Hold fire until the pair are this close, in metres. Well up the approach:
## every round is meant to end on its first charge, so a match of five fits in
## one run. M2 pinned the snap window in metres at 490 m, so a shot from here is
## one the accuracy curve says should land.
const FIRE_WITHIN_M := 420.0

## The quickscope cycle, in ticks. The fire tick sits 13 ticks after the scope
## really comes up - 216 ms, inside the 180-280 ms snap window - so the harness
## is quickscoping rather than holding a scope and hoping, and the unscoped run
## is long enough to work the bolt. tests/net/shot_check.gd carries the derivation.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
## Lane B fires out of phase with lane A, so the two are never resolving a shot
## on the same tick.
const LANE_B_OFFSET := 43

## How often a peer records what it believed, in ticks.
const SAMPLE_EVERY := 15

const DEFAULT_TICKS := 6000
const DEFAULT_TIMEOUT := 300

## Ticks to keep riding after the match ends before asking for a rematch, and
## after the rematch's first round starts before finishing the run. Both are
## about a second: long enough for the broadcast to land at any latency in the
## sweep, short enough not to pad the run.
const REMATCH_AFTER_TICKS := 90
const LINGER_AFTER_REMATCH_TICKS := 120

var _is_server := false
var _port := 47940
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _timeout_sec := DEFAULT_TIMEOUT
var _fps := 60
var _rematch := true
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3)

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

## tick -> [phase, pass, round, wins A, wins B], this peer's own account.
var _samples := {}
var _host_samples := {}
var _timeline_disagreements := 0
var _score_disagreements := 0
## Score mismatches on a sample that straddles a round ending, where a client is
## legitimately behind rather than wrong. See [method _compare].
var _score_lagging := 0

## Rounds this peer saw end, as [winner lane, wins A, wins B].
var _round_results: Array = []
## Round numbers this peer saw put on the line, in order.
var _rounds_started: Array[int] = []
## Matches this peer saw end, as [winner lane, wins A, wins B, tick].
var _match_results: Array = []
## Rounds that started after a match had ended. Must be the rematch's and
## nothing else - see [method _check].
var _rounds_after_the_match := 0
## Tick the match ended on, as the timeline names it, -1 until it does.
##
## [b]The scheduled tick, not the tick this peer heard about it.[/b] The result
## arrives by RPC, so a client learns of it a round trip after the host - but
## both derive the phase from the same timeline entry, and that entry's tick is
## the moment both arenas actually stop. Comparing arrival ticks would fail on
## any link with latency in it, which is every link this harness runs on.
var _match_end_tick := -1
## The score as it stood when the match ended, which a rematch then clears.
var _final_wins := [0, 0]
## Whether this peer saw the score put back to nothing.
var _saw_reset := false
## Tick the rematch's first round started on, -1 until it does.
var _rematch_round_tick := -1
## Whether the host has asked for the rematch yet.
var _rematch_requested := false
## Phase entries seen, for the report.
var _phases: Array = []
var _outcomes := {}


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
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--rounds="):
			_rules.rounds_per_pass = int(value)
		elif arg.begins_with("--ammo="):
			var mode := MatchRules.mode_from_key(value)
			if mode < 0:
				_fail("unknown --ammo=%s" % value)
			else:
				_rules.ammo_mode = mode as MatchRules.AmmoMode
		elif arg == "--no-rematch":
			_rematch = false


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
	_sim.rules = _rules
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_sim.phase_scheduled.connect(_on_phase_scheduled)
	_sim.round_started.connect(_on_round_started)
	_sim.round_ended.connect(_on_round_ended)
	_sim.match_ended.connect(_on_match_ended)
	_sim.match_reset.connect(_on_match_reset)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	print("[match:%s] both lanes filled at tick %d" % [_role(), _lanes_filled_tick])
	if _is_server:
		_end_tick = _lanes_filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[match:%s] finishing at tick %d" % [_role(), _end_tick])


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


func _on_phase_scheduled(entry: RoundFlow.Entry) -> void:
	_phases.append(entry.describe())
	if entry.phase == RoundFlow.PHASE_MATCH_END and _match_end_tick < 0:
		_match_end_tick = entry.tick


func _on_round_started(number: int) -> void:
	_rounds_started.append(number)
	if _match_end_tick >= 0:
		_rounds_after_the_match += 1
		if _rematch_round_tick < 0:
			_rematch_round_tick = NetworkTime.tick
	print("[match:%s] round %d on the line at tick %d" % [_role(), number, NetworkTime.tick])


func _on_round_ended(winner_lane: int, wins: Dictionary) -> void:
	_round_results.append([winner_lane,
		int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))])


func _on_match_ended(winner_lane: int, wins: Dictionary) -> void:
	_final_wins = [int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))]
	_match_results.append([winner_lane, _final_wins[0], _final_wins[1], _match_end_tick])
	print("[match:%s] match to lane %s, ending on tick %d (heard at %d) - %d:%d" % [
		_role(), RailsPath.lane_name(winner_lane) if winner_lane >= 0 else "-",
		_match_end_tick, NetworkTime.tick, _final_wins[0], _final_wins[1]])


func _on_match_reset() -> void:
	_saw_reset = true


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	if outcome != Damage.OUTCOME_NONE:
		var name := Damage.outcome_name(outcome)
		_outcomes[name] = int(_outcomes.get(name, 0)) + 1


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session: %s, lanes filled: %s, tick %d of %d, rounds ended %d, match ended %s)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, NetworkTime.tick,
				_end_tick, _round_results.size(), _match_end_tick >= 0])
		_report()


func _on_before_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	var rider := _sim.local_rider
	if rider != null:
		_drive(rider, tick)

	# The rematch, asked for a moment after the match ends so the scoreboard has
	# been seen by both ends first.
	if _is_server and _rematch and not _rematch_requested and _match_end_tick >= 0 \
			and tick - _match_end_tick >= REMATCH_AFTER_TICKS:
		_rematch_requested = true
		print("[match:%s] asking for a rematch at tick %d" % [_role(), tick])
		_sim.restart_match()

	if _run_complete or _end_tick <= 0:
		return
	# Finished either by running out of ticks or by having seen everything the
	# run is for - a match, a rematch, and a round of it ridden. Ending early
	# keeps the harness honest about what it measured and keeps the suite quick.
	var seen_enough := _match_end_tick >= 0 and (not _rematch or (_saw_reset \
		and _rematch_round_tick >= 0 \
		and tick - _rematch_round_tick >= LINGER_AFTER_REMATCH_TICKS))
	if tick >= _end_tick or seen_enough:
		_run_complete = true
		_capture()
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


func _record(tick: int) -> void:
	if tick % SAMPLE_EVERY != 0 or _lanes_filled_tick < 0:
		return
	var entry := _sim.flow.at(tick)
	_samples[tick] = [entry.phase, entry.pass_index, entry.round_number,
		int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		int(_sim.round_wins.get(RailsPath.LANE_B, 0))]


## Ride, aim and quickscope, deterministically. The riding pattern is
## tools/ride_check.sh's, so prediction is under load throughout.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0 or _lanes_filled_tick < 0:
		return

	var elapsed := tick - _lanes_filled_tick
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	# No lean: a rider that leans puts its own horse's neck in the way, and a
	# round whose shots all land on a horse never reaches a kill. See
	# tools/round_check.sh, which makes the same choice for the same reason.
	rider.input.lean = 0.0

	var target := _opponent(rider)
	if target != null:
		var aim := _assist.aim_from(rider.heading,
			_led(rider) * RIFLE.sight_offset, _led(target) * HEAD_POINT)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	var position := (elapsed + (0 if rider.lane == RailsPath.LANE_A else LANE_B_OFFSET)) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending = true


func _opponent(rider: Rider) -> Rider:
	return _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))


## A rider's pose as it will be by the time this aim reaches the simulation. See
## tests/net/shot_check.gd for why the lead is the input delay and not the
## latency.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


# --- Comparing the two accounts ---

func _finish() -> void:
	if _is_server:
		_rpc_host_samples.rpc(_encode_samples())
		var grace := get_tree().create_timer(4.0)
		var left := [false]
		NetClock.peer_left.connect(func(_id: int) -> void: left[0] = true, CONNECT_ONE_SHOT)
		while not left[0] and grace.time_left > 0.0:
			await get_tree().process_frame
		_check()
		_report()
		return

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
## pass, the round or the score is a peer playing a different match.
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
				print("[match:%s] tick %d: host had %s round %d pass %d, this peer had %s round %d pass %d" % [
					_role(), key,
					RoundFlow.PHASE_NAMES.get(int(theirs[0]), "?"), int(theirs[2]), int(theirs[1]) + 1,
					RoundFlow.PHASE_NAMES.get(int(mine[0]), "?"), int(mine[2]), int(mine[1]) + 1])
		if int(mine[3]) != int(theirs[3]) or int(mine[4]) != int(theirs[4]):
			# [b]The score is the one thing here that is never re-derived.[/b] A
			# round win is accumulated from a broadcast, so a lost or
			# double-applied result stays wrong for the rest of the match - and
			# unlike a rider's side there is no later state to correct it.
			#
			# [b]Behind is not the same as wrong, though.[/b] The result travels
			# as a reliable RPC, so for the half round trip it is in flight the
			# two peers genuinely hold different scores, and a sample landing in
			# that window is the message being in the post rather than anything
			# being lost. That window is harmless by construction: when the
			# match stops is a timeline entry, not a function of the score, so
			# both arenas stop on the same tick whatever each believed on the
			# way there - which is the claim checked above.
			#
			# So a mismatch beside a round ending is counted as lag, and one
			# anywhere else fails.
			if _straddles_a_result(key):
				_score_lagging += 1
			else:
				_score_disagreements += 1
				if _score_disagreements <= 5:
					print("[match:%s] tick %d: host had %d:%d, this peer had %d:%d" % [
						_role(), key, int(theirs[3]), int(theirs[4]), int(mine[3]), int(mine[4])])

	if compared < 20:
		_fail("only %d sample ticks were comparable; not enough to judge agreement" % compared)
	_final["compared"] = compared


## Whether the host's own account has the score changing between the sample
## before [param tick] and the sample after it - that is, whether this sample
## lands in the window where a result is in flight.
func _straddles_a_result(tick: int) -> bool:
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
		"rounds_started": _rounds_started.size(),
		"rounds_ended": _round_results.size(),
		"matches_ended": _match_results.size(),
		"match_end_tick": _match_end_tick,
		"rounds_after_the_match": _rounds_after_the_match,
		"fired": _sim.shots_fired,
		"resolved": _sim.shots_resolved,
		"diverged": _sim.shot_divergences,
		"kills": _sim.kills_applied,
		# The score the match ended at. The live one is back to nothing by the
		# time a run with a rematch in it finishes, which is the rematch
		# working rather than the score being lost.
		"wins_a": _final_wins[0],
		"wins_b": _final_wins[1],
		"rounds_to_win": _sim.rules.rounds_to_win,
		"saw_reset": int(_saw_reset),
		"rematch_round_tick": _rematch_round_tick,
		"compared": 0,
	}


func _check() -> void:
	if _lanes_filled_tick < 0:
		_fail("both lanes were never filled")
		return

	var target := _sim.rules.rounds_to_win

	# 1. M4's done-when: the match ran to an end.
	if _match_results.is_empty():
		_fail("the match never ended in %d ticks: %d round(s) were won, needing %d (score %d:%d)"
			% [_run_ticks, _round_results.size(), target,
				int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
				int(_sim.round_wins.get(RailsPath.LANE_B, 0))])
		return

	# 2. Once, not twice. A second declaration would mean the terminal phase was
	#    left and re-entered, or that a later round credited a score again.
	if _match_results.size() > 1:
		_fail("the match ended %d times" % _match_results.size())

	# 3. The winner reached the target and the loser did not. The draw the pass
	#    ladder exists to rule out would show up here as both.
	var result: Array = _match_results[0]
	var winner := int(result[0])
	var wins_a := int(result[1])
	var wins_b := int(result[2])
	if winner < 0:
		_fail("the match ended with no winner, which is the draw the design rules out")
	var won := wins_a if winner == RailsPath.LANE_A else wins_b
	var lost := wins_b if winner == RailsPath.LANE_A else wins_a
	if won != target:
		_fail("the match was won with %d round(s), not the %d the rules ask for" % [won, target])
	if lost >= target:
		_fail("both lanes reached %d rounds: %d:%d is a draw" % [target, wins_a, wins_b])

	# 4. The rounds add up: no round ended without the score moving, and the
	#    match cannot have run longer than its longest.
	if _round_results.size() != wins_a + wins_b:
		_fail("%d round(s) ended but the score adds to %d" % [_round_results.size(), wins_a + wins_b])
	if _round_results.size() > _sim.rules.max_rounds():
		_fail("%d rounds were ridden in a best of %d" % [
			_round_results.size(), _sim.rules.max_rounds()])

	# 5. Nothing happened afterwards except the rematch. A round formed after a
	#    decided match is the failure that looks most like success.
	var allowed := 1 if _rematch else 0
	if _rounds_after_the_match > allowed:
		_fail("%d round(s) started after the match ended, expecting %d"
			% [_rounds_after_the_match, allowed])

	# 6. The rematch, over the wire: the score back to nothing on this peer, and
	#    a fresh round actually ridden.
	if _rematch:
		if not _saw_reset:
			_fail("the rematch never reached this peer: the score was not put back")
		if _rematch_round_tick < 0:
			_fail("no round was put on the line after the rematch")
		if _rematch_round_tick >= 0 and _rounds_started.size() >= 2 \
				and _rounds_started[_rounds_started.size() - 1] != 1:
			_fail("the rematch started round %d rather than round 1"
				% _rounds_started[_rounds_started.size() - 1])

	# 7. Hit registration must still be honest across a whole match, which is
	#    several times the exposure tools/shot_check.sh gives it.
	if _sim.shot_divergences > 0:
		_fail("%d shots were resolved differently from what the shooter predicted"
			% _sim.shot_divergences)

	# 8. Both peers must have been playing the same match, and keeping the same
	#    score.
	if _timeline_disagreements > 0:
		_fail("%d sample ticks disagreed about the phase, pass or round" % _timeline_disagreements)
	if _score_disagreements > 0:
		_fail("%d sample ticks disagreed about the score" % _score_disagreements)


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

	print("MATCH role=%s" % _role())
	print("MATCH unique_id=%d" % _my_id)
	print("MATCH link=%s" % (_transport.describe() if _transport != null else "none"))
	print("MATCH rules=%s" % _rules.describe())
	print("MATCH rtt_ms=%.2f" % _final.get("rtt_ms", 0.0))
	for field: String in ["tick", "rounds_started", "rounds_ended", "matches_ended",
			"match_end_tick", "rounds_after_the_match", "fired", "resolved", "diverged",
			"kills", "wins_a", "wins_b", "rounds_to_win", "saw_reset",
			"rematch_round_tick", "compared"]:
		print("MATCH %s=%d" % [field, int(_final.get(field, 0))])
	print("MATCH timeline_disagreements=%d" % _timeline_disagreements)
	print("MATCH score_disagreements=%d" % _score_disagreements)
	print("MATCH score_lagging=%d" % _score_lagging)
	print("MATCH outcomes=%s" % JSON.stringify(_outcomes))
	print("MATCH results=%s" % JSON.stringify(_round_results))
	for line: String in _phases:
		print("MATCH phase %s" % line)

	for f in _failures:
		print("MATCH FAIL %s" % f)
	print("MATCH result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	await get_tree().process_frame
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)
