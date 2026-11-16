extends Node
## M6 split check: a splitscreen pair joins an online 2v2, and three processes
## give four accounts of the round.
##
## This is M6's done-when. tools/team_check.sh plays a 2v2 as four processes, one
## to a chair, and asks whether four peers agree; this one plays the same 2v2 as
## [b]three[/b] processes, because two of the chairs are two people on one sofa -
## and asks the questions that only exist then:
##
## [br]- Does [b]one peer hold two chairs[/b] at all, and does every peer agree
##   about which two? The mapping is the thing M6 changed shape: an owner is a
##   peer and a slot (see [SeatTable]), and both halves of it travel.
## [br]- Do the pair's two chairs carry [b]different input[/b]? They share one
##   process, one clock and one [RollbackSynchronizer] - so a pair that was
##   quietly driving one rider twice would ride, shoot and look completely
##   normal from the outside.
## [br]- Is a shot resolved for the [b]chair that fired it[/b]? The host used to
##   derive the shooter from the sender, which is unambiguous only while a peer
##   has one chair. With two it would have resolved the second player's shots
##   from the first player's rifle - plausible on both halves of the screen.
## [br]- Does the round wait for [b]both[/b] of them to say they are ready?
##   Readiness was declared by a machine, so a pair would have put one chair on
##   the line and left the other waiting for a key nobody could press.
##
## [b]The pair joins rather than hosts, deliberately.[/b] A pair hosting proves
## the two windows; only a pair at the far end of a link proves the ownership,
## because that is where the seat mapping, the input packets and the shot
## validation all have to carry a slot.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")
const ROUND: RoundTuning = preload("res://resources/tuning/round.tres")

## Ticks between samples. The same cadence as the team check, so the two reports
## can be read against each other.
const SAMPLE_EVERY := 15

## The quickscope cycle, as the other checks size it.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
## Lane B fires out of phase with lane A.
const LANE_B_OFFSET := 43
## Only shoot while closing and inside this.
const FIRE_WITHIN_M := 260.0
## How often a second raises the glass, in ticks, and for how long.
const GLASS_PERIOD := 180
const GLASS_HOLD := 70

## How far apart the pair's two riders must aim at some point in the run, in
## degrees, before their input counts as genuinely separate.
##
## [b]Generous on purpose: this is a liveness check, not a tuning one.[/b] The
## second below sweeps its plate across its arc while its primary tracks a rider,
## so two genuinely separate inputs swing tens of degrees apart. Anything near
## zero means one input stream is being written into both chairs.
##
## [b]Which is nearly what the first version measured.[/b] It gave the pair's two
## players different [i]targets[/i] - and the two chairs of an enemy mount are
## 0.7 m apart, which at 300 m is a tenth of a degree. The check reported 1.1
## degrees and could not tell two players from one; what separates them has to be
## what they are doing, not who they are looking at.
const SEPARATE_AIM_DEG := 5.0

## How far a second swings its plate either side of what it is covering, in
## degrees. Inside the plate's own arc; see [constant Hitboxes.SHIELD_ARC].
const PLATE_SWEEP_DEG := 40.0
## Radians a tick of that swing, so the sweep is a slow one a round can be read
## against rather than a blur.
const PLATE_SWEEP_RATE := 0.02

const DEFAULT_TICKS := 3600
const DEFAULT_TIMEOUT := 240

var _is_server := false
## The chairs this process is sitting in, in slot order. One for an ordinary
## peer; two for the splitscreen pair.
var _seats: Array[int] = [0]
var _port := 47975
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
## Chairs whose trigger is waiting on the tick loop, as target ids.
var _fire_pending: Array[int] = []

## tick -> what this peer believed. Compared against the host's.
var _samples := {}
var _host_samples := {}
var _disagreements := 0
var _side_lagging := 0
var _score_lagging := 0
var _finished_clients := 0

## --- What M6 is actually about ---

## Sample ticks at which this peer saw the pair's two chairs owned by two
## different peers, or by nobody.
var _ownership_faults := 0
## The peer id this peer believes the pair is, and how many chairs it holds.
var _pair_peer := 0
var _pair_chairs := 0
## Worst angle, in degrees, between the two chairs of the pair's aim. Measured on
## every peer: the host receives both input streams, everyone else receives both
## replicated results.
var _aim_spread_deg := 0.0
## Shots this machine asked for, as fire tick -> the target id that asked.
var _asked := {}
## How many triggers this machine pulled at all. A second never pulls one, so a
## peer riding only a second has nothing to attribute and is not at fault for it.
var _asks := 0
## Shots resolved for a chair this machine did not fire from, or for the wrong
## one of its chairs.
var _misattributed := 0
var _attributed := 0
## Tick each chair declared itself ready, and the tick the first round formed.
var _ready_ticks := {}
var _formed_tick := -1
var _formed_before_ready := 0

var _rounds_ended := 0
var _wipes := 0
var _outcomes := {}
var _deaths := {}
var _host_deaths := {}
var _death_disagreements := 0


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
	# [b]Said before begin, because begin is what asks.[/b] A joining peer sends
	# the host one request carrying how many players it has, so a pair is seated
	# in one message rather than in two round trips. See
	# [member MatchSim.local_players].
	_sim.local_players = _seats.size()
	_sim.begin(NetClock.is_server)
	# Then each player asks for the chair the command line gave it. The host
	# refuses a chair somebody already holds, which is what makes the request
	# safe to repeat - and refuses to evict this peer's *other* player, which is
	# the thing M6 had to add.
	for slot in _seats.size():
		_sim.request_seat(_seats[slot], slot)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg == "--server":
			_is_server = true
		elif arg == "--client":
			_is_server = false
		elif arg.begins_with("--seats="):
			# "2,3" is the splitscreen pair; "0" is one player.
			var wanted: Array[int] = []
			for part in value.split(",", false):
				wanted.append(int(part.strip_edges()))
			if not wanted.is_empty():
				_seats = wanted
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
	var role_seed := 0 if _seed == 0 else _seed + 7919 * (_seats[0] + 1)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	_sim.round_tuning = ROUND
	_sim.rules = _rules
	# The round waits to be asked for, which is the only way to measure whether
	# it waits for *both* of a pair. Every other check in this directory leaves
	# this off, because a harness with nobody in it wants a filled arena to ride.
	_sim.require_ready = true
	add_child(_sim)
	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.ready_changed.connect(_on_ready_changed)
	_sim.phase_scheduled.connect(_on_phase_scheduled)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_sim.round_ended.connect(_on_round_ended)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


## Every chair claimed: the point the run can be timed from, and the point every
## player says it is ready.
func _on_seat_assigned(_target: int, _peer_id: int) -> void:
	if _filled_tick >= 0 or not _all_seated():
		return
	_filled_tick = NetworkTime.tick
	print("[split:%s] all four chairs filled at tick %d" % [_role(), _filled_tick])
	print("[split:%s] seats: %s" % [_role(), _sim.seats.describe()])
	# One declaration per player, which is the whole of what M6 changed here.
	for slot in _sim.local_riders.size():
		_sim.set_local_ready(true, slot)
	if _is_server:
		_end_tick = _filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


func _on_ready_changed(seats: Dictionary) -> void:
	for target: Variant in seats:
		if bool(seats[target]) and not _ready_ticks.has(int(target)):
			_ready_ticks[int(target)] = NetworkTime.tick


## The first round forming. Recorded so the run can ask whether it waited for
## every chair, including both of the pair's.
func _on_phase_scheduled(entry: RoundFlow.Entry) -> void:
	if _formed_tick >= 0 or entry.phase == RoundFlow.PHASE_FORMING:
		return
	_formed_tick = entry.tick
	var waiting := PackedStringArray()
	for target: int in MatchSim.TARGETS:
		if _sim.seats.is_free(target):
			continue
		if not _sim.is_ready(target):
			waiting.append(str(target))
	if not waiting.is_empty():
		_formed_before_ready += 1
		print("[split:%s] round formed at tick %d with chairs %s not ready" % [
			_role(), _formed_tick, ", ".join(waiting)])


func _all_seated() -> bool:
	for target: int in MatchSim.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null or not rider.is_occupied():
			return false
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[split:%s] finishing at tick %d" % [_role(), _end_tick])


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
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
	var loser := RailsPath.opposing_lane(winner_lane)
	var down := 0
	for seat: int in Hitboxes.SEATS:
		var rider := _sim.rider_for_target(Hitboxes.target_id(loser, seat))
		if rider != null and rider.is_occupied() and not rider.is_alive():
			down += 1
	if down >= _sim.occupants_of(loser) and _sim.occupants_of(loser) > 1:
		_wipes += 1


## [b]The shot is checked against the chair that asked for it.[/b] Every trigger
## this machine pulls is recorded with the chair it was pulled from; when the
## host's answer comes back, the chair it names has to be that one. On a
## splitscreen pair this is the assertion the milestone turns on - the host used
## to derive the shooter from the sender, which cannot tell a pair's two players
## apart and would have answered with the first chair it found.
func _on_shot_resolved(shot: Dictionary) -> void:
	var shooter := int(shot.get("shooter", -1))
	var fired_at := int(shot.get("requested", -1))
	if _asked.has(fired_at):
		_attributed += 1
		if int(_asked[fired_at]) != shooter:
			_misattributed += 1
			print("[split:%s] tick %d: fired from chair %s, resolved for chair %d" % [
				_role(), fired_at, _asked[fired_at], shooter])
		_asked.erase(fired_at)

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
	# Every chair at this machine, each driven on its own. A pair is two of
	# these, and they are deliberately given different things to do.
	for slot in _sim.local_riders.size():
		var rider := _sim.local_riders[slot]
		if rider != null and rider.input.is_multiplayer_authority():
			_drive(rider, slot, NetworkTime.tick)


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
	for target: int in _fire_pending:
		var rider := _sim.rider_for_target(target)
		if rider == null:
			continue
		# Recorded before the shot, because the host may answer within this call
		# on a listen server.
		_asked[NetworkTime.tick] = target
		if _sim.fire(rider):
			_asks += 1
		else:
			_asked.erase(NetworkTime.tick)
	_fire_pending.clear()


func _record(tick: int) -> void:
	if tick % SAMPLE_EVERY != 0 or _filled_tick < 0:
		return
	var entry := _sim.flow.at(tick)
	var a := _sim.mount_for_lane(RailsPath.LANE_A)
	var b := _sim.mount_for_lane(RailsPath.LANE_B)
	if a == null or b == null:
		return
	_record_ownership()
	_record_aim_spread()
	_samples[tick] = [
		entry.phase, entry.pass_index, entry.round_number, a.side, b.side,
		int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		int(_sim.round_wins.get(RailsPath.LANE_B, 0)),
	]


## [b]One peer, two chairs, and every peer agreeing about it.[/b] Lane B is the
## pair's team, so both its chairs must be held by the same non-zero peer - on
## the host, which decided it, and on both clients, which were told.
func _record_ownership() -> void:
	var primary := _sim.seats.peer_of(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY))
	var second := _sim.seats.peer_of(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND))
	if primary == SeatTable.NOBODY or primary != second:
		_ownership_faults += 1
		return
	_pair_peer = primary
	_pair_chairs = _sim.seats.seats_of(primary).size()


## How far apart the pair's two riders are aiming, at its worst over the run.
##
## [b]Near zero would mean one input stream in two chairs.[/b] The two drivers
## below point at different riders and work their instruments on different
## cycles, so two genuinely separate inputs swing tens of degrees apart. This is
## the only evidence from outside the process that a pair is two players: a pair
## quietly driving one rider twice rides, shoots and replicates perfectly.
func _record_aim_spread() -> void:
	var primary := _sim.rider_for_target(
		Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY))
	var second := _sim.rider_for_target(
		Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND))
	if primary == null or second == null or not primary.is_occupied() or not second.is_occupied():
		return
	var apart := Vector2(
		wrapf(primary.aim_yaw - second.aim_yaw, -PI, PI),
		primary.aim_pitch - second.aim_pitch).length()
	_aim_spread_deg = maxf(_aim_spread_deg, rad_to_deg(apart))


## Ride, aim and work the instruments, deterministically.
##
## [b][param slot] changes what a player does, not just which rider it is.[/b]
## The point of this harness is that one process is filling in two chairs
## separately, so the two are deliberately given different targets and different
## instrument cycles: identical scripts in both chairs would produce identical
## input, and identical input is exactly the failure this is meant to catch.
func _drive(rider: Rider, slot: int, tick: int) -> void:
	if _end_tick <= 0 or _filled_tick < 0:
		return
	var elapsed := tick - _filled_tick
	var carrying := rider.holds_rifle_at(tick)

	if carrying:
		var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
		rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
		rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
		rider.input.lean = 0.0
	else:
		rider.input.throttle = 0.0
		rider.input.strafe = 0.0
		rider.input.lean = 0.0

	var target := _target_for(rider, slot, tick)
	if target != null:
		var aim := _assist.aim_from(rider.mount.heading,
			_led(rider) * rider.sight_offset_at(tick), _led(target) * Hitboxes.HEAD_CENTRE)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	if not carrying:
		# [b]A second swings its plate, which is what makes it visibly a second
		# player.[/b] It covers what its primary is being shot along and sweeps
		# either side of it, on a cycle offset by its slot - so the pair's two
		# chairs are tens of degrees apart for most of the run, and a harness
		# watching from outside can tell two inputs from one.
		rider.input.aim_yaw += deg_to_rad(PLATE_SWEEP_DEG) \
			* sin(float(elapsed + slot * 61) * PLATE_SWEEP_RATE)
		# And the glass up for a spell, then down so the plate can swing again.
		rider.input.scope = ((elapsed + slot * 53) % GLASS_PERIOD) < GLASS_HOLD
		return

	var position := (elapsed + (0 if rider.lane == RailsPath.LANE_A else LANE_B_OFFSET)) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending.append(rider.target_id())


## What a rider points at. A pair's two players point at different chairs on
## purpose; see [method _drive].
func _target_for(rider: Rider, slot: int, tick: int) -> Rider:
	var theirs := RailsPath.opposing_lane(rider.lane)
	var order := [Hitboxes.SEAT_SECOND, Hitboxes.SEAT_PRIMARY]
	if slot == 1:
		order.reverse()
	for seat: int in order:
		var found := _sim.rider_for_target(Hitboxes.target_id(theirs, seat))
		if found != null and found.is_occupied() and found.is_alive_at(tick):
			return found
	return _sim.rider_for_target(Hitboxes.target_id(theirs, Hitboxes.SEAT_PRIMARY))


func _led(rider: Rider) -> Transform3D:
	var mount := rider.mount
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	var pose := Hitboxes.pose_of(_sim.rails, mount.side,
		mount.distance + mount.speed * ahead,
		_sim.rails.clamp_lateral(mount.lateral + mount.lateral_velocity * ahead),
		mount.lean, mount.heading)
	return pose * Transform3D(Basis(), rider.seat_offset_at(NetworkTime.tick))


# --- Comparing three accounts of four chairs ---

func _finish() -> void:
	if _is_server:
		_rpc_host_samples.rpc(_samples.duplicate(true), _deaths)
		var waited := get_tree().create_timer(40.0)
		while _finished_clients < 2 and waited.time_left > 0.0:
			await get_tree().process_frame
		if _finished_clients < 2:
			_fail("only %d of 2 clients reported back" % _finished_clients)
		_check()
		_report()
		return
	var wait := get_tree().create_timer(20.0)
	while _host_samples.is_empty() and wait.time_left > 0.0:
		await get_tree().process_frame
	if _host_samples.is_empty():
		_fail("never received the host's account to compare against")
	else:
		_compare()
	_check()
	# Two seconds for the message to actually leave: DebugLatencyTransport holds
	# every send for its one-way delay. See tests/net/team_check.gd.
	_rpc_client_finished.rpc_id(1)
	await get_tree().create_timer(2.0).timeout
	_report()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_finished() -> void:
	if NetClock.is_server:
		_finished_clients += 1


@rpc("authority", "call_remote", "reliable")
func _rpc_host_samples(samples: Dictionary, deaths: Dictionary) -> void:
	_host_samples = samples
	_host_deaths = deaths


## This peer's account against the host's, tick by tick. Behind is not wrong for
## a mount's side (M3) and for the score (M4), and for nothing else.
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
			print("[split:%s] tick %s: phase/pass/round %s, host %s" % [
				_role(), tick, mine.slice(0, 3), theirs.slice(0, 3)])
			continue
		if mine[3] != theirs[3] or mine[4] != theirs[4]:
			if _straddles_swap(int(tick)):
				_side_lagging += 1
			else:
				_disagreements += 1
				print("[split:%s] tick %s: sides %s/%s, host %s/%s" % [
					_role(), tick, mine[3], mine[4], theirs[3], theirs[4]])
			continue
		if mine[5] != theirs[5] or mine[6] != theirs[6]:
			_score_lagging += 1
	if compared == 0:
		_fail("no sample ticks in common with the host")
	else:
		print("[split:%s] %d sample ticks compared, %d disagreed, %d side in flight, %d score in flight"
			% [_role(), compared, _disagreements, _side_lagging, _score_lagging])

	for target: Variant in _host_deaths:
		if not _deaths.has(target):
			continue
		if int(_deaths[target]) != int(_host_deaths[target]):
			_death_disagreements += 1
			print("[split:%s] target %s died at tick %s here, %s on the host" % [
				_role(), target, _deaths[target], _host_deaths[target]])


## Whether a swap is close enough to this tick to explain a side disagreement.
## The same allowance the team check makes, and for the same reason.
func _straddles_swap(tick: int) -> bool:
	var window := SAMPLE_EVERY + roundi(_delay_ms * 0.002 * NetworkTime.tickrate) + 4
	for entry: RoundFlow.Entry in _sim.flow.entries:
		if entry.phase == RoundFlow.PHASE_TURN and absi(entry.tick - tick) <= window:
			return true
	return false


func _check() -> void:
	if _filled_tick < 0:
		_fail("the arena never filled")
		return
	if _ownership_faults > 0:
		_fail("%d sample ticks where lane B's two chairs were not one peer's" % _ownership_faults)
	if _pair_chairs != 2:
		_fail("the pair held %d chair(s), expected 2" % _pair_chairs)
	if _aim_spread_deg < SEPARATE_AIM_DEG:
		_fail("the pair's two chairs never aimed more than %.1f degrees apart: one input in two chairs?"
			% _aim_spread_deg)
	if _misattributed > 0:
		_fail("%d shot(s) were resolved for a chair that did not fire them" % _misattributed)
	# Only where there was a trigger to pull. A peer riding a second never fires
	# one - the rifle is its primary's - so it has nothing to attribute, and
	# demanding a shot of it would fail the very role the milestone is about.
	if _asks > 0 and _attributed == 0:
		_fail("pulled %d trigger(s) and matched none of them to a chair" % _asks)
	if _formed_before_ready > 0:
		_fail("a round formed with a chair that had not declared itself ready")
	if _ready_ticks.size() < MatchSim.TARGETS.size():
		_fail("only %d of %d chairs ever declared themselves ready" % [
			_ready_ticks.size(), MatchSim.TARGETS.size()])
	if _disagreements > 0:
		_fail("%d sample ticks disagreed with the host" % _disagreements)
	if _death_disagreements > 0:
		_fail("%d deaths were dated differently from the host" % _death_disagreements)


func _fail(reason: String) -> void:
	_failures.append(reason)
	print("SPLIT FAIL %s: %s" % [_role(), reason])


func _role() -> String:
	if _is_server:
		return "host"
	return "pair" if _seats.size() > 1 else "client"


func _report() -> void:
	if _done:
		return
	_done = true
	var chairs := PackedStringArray()
	for target: int in _seats:
		chairs.append("%s%s" % [
			RailsPath.lane_name(Hitboxes.lane_of_target(target)),
			Hitboxes.seat_name(Hitboxes.seat_of_target(target)).substr(0, 3)])
	print("SPLIT role=%s" % _role())
	print("SPLIT chairs=%s" % ",".join(chairs))
	print("SPLIT filled=%d" % _filled_tick)
	print("SPLIT samples=%d" % _samples.size())
	print("SPLIT disagreed=%d" % _disagreements)
	print("SPLIT side_lagging=%d" % _side_lagging)
	print("SPLIT score_lagging=%d" % _score_lagging)
	print("SPLIT pair_peer=%d" % _pair_peer)
	print("SPLIT pair_chairs=%d" % _pair_chairs)
	print("SPLIT ownership_faults=%d" % _ownership_faults)
	print("SPLIT aim_spread=%.1f" % _aim_spread_deg)
	print("SPLIT asked=%d" % _asks)
	print("SPLIT attributed=%d" % _attributed)
	print("SPLIT misattributed=%d" % _misattributed)
	print("SPLIT ready_chairs=%d" % _ready_ticks.size())
	print("SPLIT formed=%d" % _formed_tick)
	print("SPLIT formed_early=%d" % _formed_before_ready)
	print("SPLIT rounds=%d" % _rounds_ended)
	print("SPLIT wipes=%d" % _wipes)
	print("SPLIT deaths=%d" % _deaths.size())
	print("SPLIT outcomes=%s" % str(_outcomes))
	print("SPLIT wins_a=%d" % int(_sim.round_wins.get(RailsPath.LANE_A, 0)))
	print("SPLIT wins_b=%d" % int(_sim.round_wins.get(RailsPath.LANE_B, 0)))
	print("SPLIT diverged=%d" % _sim.shot_divergences)
	print("SPLIT claims_refused=%d" % _sim.shot_rejections)
	for failure in _failures:
		print("SPLIT FAIL %s" % failure)
	NetClock.close()
	get_tree().quit(1 if not _failures.is_empty() else 0)
