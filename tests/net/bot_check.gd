extends Node
## M7 bot check: practice, played as a match, with the bots doing the playing.
##
## This is M7's done-when. The milestone is "all three practice tiers usable;
## bots fill offline match slots", and the thing worth proving is that none of
## that is a second code path:
##
## [br]- Does a bot [b]fill every empty chair[/b], through the ordinary seat
##   mapping, and does the round form without anybody pressing anything?
## [br]- Does a [b]dummy[/b] hold its line and never fire, and a [b]mobile[/b]
##   target weave and never fire? Those are the first two tiers, and each is a
##   promise about what it will not do.
## [br]- Does the [b]firing[/b] bot shoot through the whole shot path - the snap
##   window, the bolt, the ammunition, the rewind - and actually kill a rider?
## [br]- Do the [b]tiers differ[/b], measurably, over the same seeded run? A tier
##   that is not harder than the one below it is a name, not a difficulty.
## [br]- Does a [b]bot second screen its primary[/b], which was M7's decision for
##   the second chair?
## [br]- Does a [b]standing dummy[/b] resolve as a body with a zone and a range
##   and no consequence, with the shooter's prediction and the host's resolution
##   agreeing - M2's property, extended to a target M2 never had?
## [br]- And over a real link, do [b]two peers agree[/b] about a chair a bot is
##   driving? A bot writes input and the host owns it, so this is the claim that
##   nothing downstream can tell a bot from a person.
##
## Three modes, because those questions need different arrangements:
##
## [br]- [code]--mode=solo[/code]: one process. A lone host, every other chair a
##   bot. This is the offline case the milestone names.
## [br]- [code]--mode=range[/code]: one process, shooting the standing dummies.
## [br]- [code]--mode=pair[/code]: two processes playing a 2v2 over an impaired
##   link, each with a bot beside them as their second.
##
## [b]The rider this harness drives can be passive, and for the tier comparison
## it has to be.[/b] A hit rate is only comparable between tiers if the thing
## being shot at behaved the same way each time - and a harness that shoots back
## kills the bot early in every round, which is a different number of
## opportunities per tier. So [code]--passive[/code] rides the pattern and never
## pulls the trigger, and the duel is checked separately with it switched off.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")
const ROUND: RoundTuning = preload("res://resources/tuning/round.tres")

## Ticks between samples, matching the other checks so the reports read against
## each other.
const SAMPLE_EVERY := 15

## The harness rider's own quickscope cycle, as every other check sizes it.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
const FIRE_WITHIN_M := 300.0
## Where the harness aims: the head, so its own shots can end a round.
const HEAD_POINT := Vector3(0.0, 2.86, 0.1)

## How much lateral movement counts as a weave, in metres, and how little counts
## as holding a line. Generous both ways: this is a liveness check, not tuning.
const WEAVE_M := 2.0
const HOLD_M := 0.6

## How far a client's picture of a bot may be from the host's, in radians, at the
## nearest tick inside the link's window. A tenth of a radian is about six
## degrees: tight enough that a chair nobody is driving fails it, loose enough
## that a 30 Hz snapshot of a plate crossing its arc does not.
const BOT_STATE_TOLERANCE := 0.1

## How much of the plate's arc a client has to see it move across before the bot
## counts as visibly driven from the other end, in radians.
const PLATE_SEEN_RAD := 0.15

var _is_server := true
var _mode := "solo"
var _port := 47977
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := 3600
var _timeout_sec := 240
var _fps := 60
var _passive := false
## How close the harness lets the gap come before it fires, in metres ([constant FIRE_WITHIN_M]
## unless --fire-within says). The duel arm says 500 (v0.20.2): a champion kills from the 500 m line
## in under three seconds, and at five rounds a pass it no longer runs dry before the gap reaches
## 300 m, so a harness that waited never fired at all and its rifle went unmeasured.
var _fire_within_m := FIRE_WITHIN_M
## Suspend the ammunition economy, keeping the bolt. See
## [member MatchSim.unlimited_ammo].
##
## [b]Which the tier comparison needs, and nothing else does.[/b] A pass hands
## out five rounds (v0.20.2; it was three), so a bot's whole sample for a pass is
## five shots however long the run is - and five shots is not a hit rate, it is
## an anecdote. Suspending the supply leaves the bolt as
## the limit, which is what makes a tier's accuracy measurable in ninety seconds.
## tools/shot_check.sh uses the same switch for the same reason.
var _unlimited := false
## A shorter pass ladder for the comparison runs, or empty for the real one.
##
## [b]Also only for the comparison.[/b] The claim being measured is about the
## bots and not about the arena, and the real ladder opens at 500 m - which is
## outside every tier's engage range but a champion's, so most of a run would be
## spent closing rather than shooting.
var _separations := PackedFloat32Array()
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 9, 1, "knight")

var _sim: MatchSim
var _transport: NetTransport
var _assist: AimAssist
var _bots: Array[BotRider] = []

var _failures: PackedStringArray = []
var _done := false
var _run_complete := false
var _deadline_msec := 0
var _session_up := false
var _my_id := 0
var _filled_tick := -1
var _end_tick := 0

## --- What the bots did ---

## Shots the bots fired and landed, by target id, as the host resolved them.
var _bot_shots := {}
var _bot_hits := {}
## Kills the bots took off a rider, and kills taken off the bots.
var _bot_kills := 0
var _player_kills := 0
## Zones the bots landed, for the report.
var _bot_zones := {}
## Scope times the bots fired at, in milliseconds: the window, measured.
var _bot_windows: Array[float] = []
## How far each bot mount wandered across its lane, as [nearest, furthest].
var _lateral := {}
## Whether any bot ever held the rifle. In a 2v2 whose only free chairs were the
## seconds, no bot has one until a primary dies - so "it never fired" is the
## right behaviour there and a failure anywhere else.
var _bot_held_rifle := false
## Plate positions a bot second was holding when an enemy rifle was up, in
## degrees of pitch. The screen, measured rather than asserted.
var _plate_pitch: Array[float] = []
## Sample ticks at which a bot second's plate stood between the enemy's muzzle
## and the point that bot had taken as its job, and at which it did not.
##
## [b]Measured against the job the bot took, not against the shot the enemy
## happened to take.[/b] One plate covers one of two things (docs/DESIGN.md's M5
## note, and [method BotRider._choose_a_job]), so a plate that is exactly where
## it meant to be still lets through every round aimed at the other one. Whether
## the bot guessed right is luck and is counted separately below; whether the
## plate is where the bot put it is the code, and that is what this asserts on.
var _screened := 0
var _unscreened := 0
## Sample ticks at which the plate also happened to be in the way of the shot the
## enemy was actually lining up. Reported, never asserted on: see above.
var _blocked_the_actual_shot := 0
## Sample ticks at which a rifle was up but this second was reading a range
## rather than screening. Reported, for the same reason.
var _glass_up := 0
## Sample ticks at which the rifle was somewhere the plate's arc cannot reach -
## behind the pair, after the crossing.
var _out_of_arc := 0
## Bot rounds fired with the aim held at its own clamp, 170 degrees off the heading, at a target
## past it (v0.20.2): the shot went where the clamp left the rifle. Every bot waits for the arc since
## v0.20.2 (only the ambusher did at M19), so this is asserted to be nought.
var _clamped := 0
## Bot rounds with the aim at the clamp but the target inside the arc: a loose tier's wander, close
## behind, pushed the rifle to the stop. A real aim, so reported and never asserted on.
var _clamp_edge := 0

## --- The range ---

var _dummy_hits := 0
var _dummy_zones := {}
## Worst gap, in metres, between the range a hit on a dummy came back with and
## the distance from that shot's own origin to the dummy the hit names.
##
## [b]Not the range the post advertises.[/b] A post advertises the gap from the
## mark a rider holds at the start of a round, and by the time anybody shoots at
## it they have ridden a long way off that mark - so the two numbers differ by
## however far the horse has gone, which is tens of metres and perfectly
## correct. tests/sim/practice_range_test.gd is where the advertised number
## belongs, because that is a question about where a dummy stands. What this
## measures is that the hit names the dummy it actually landed on: the index, the
## geometry and the reported range all describing one event.
var _worst_range_error := 0.0
## Ranges the dummies were hit at, for the report.
var _dummy_ranges: Array[float] = []

## --- Two accounts of the same match ---

## tick -> [phase, pass, round, wins A, wins B, bot aim, bot plate]
var _samples := {}
var _host_samples := {}
var _disagreements := 0
var _bot_disagreements := 0
var _compared := 0
## Plate positions this peer saw on a bot it is not driving, for the check that
## the bot was visibly doing something at the far end.
var _plate_seen: Array[float] = []
var _final := {}
var _fire_pending := false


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

	if _is_server and _mode != "pair":
		# Offline practice: every other chair, filled at once. In the paired mode
		# the client has to arrive first or the bots take its chair.
		_fill()


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg == "--server":
			_is_server = true
		elif arg == "--client":
			_is_server = false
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
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--team="):
			_rules.team_size = clampi(int(value), 1, Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--ammo="):
			var ammo := MatchRules.mode_from_key(value)
			if ammo < 0:
				_fail("unknown --ammo=%s" % value)
			else:
				_rules.ammo_mode = ammo as MatchRules.AmmoMode
		elif arg.begins_with("--bot="):
			# A knight by id too (M19), which rides its tier with its style laid over.
			if not BotDifficulty.KEYS.has(value) and not Roster.has(value):
				_fail("unknown --bot=%s" % value)
			else:
				_rules.bot_key = value
		elif arg == "--range" or arg.begins_with("--range="):
			_rules.practice_range = not arg.contains("=") or value == "on"
		elif arg == "--passive":
			_passive = true
		elif arg == "--unlimited-ammo":
			_unlimited = true
		elif arg == "--straight":
			_straight = true
		elif arg.begins_with("--fire-within="):
			_fire_within_m = maxf(0.0, float(value))
		elif arg.begins_with("--pattern-offset="):
			_pattern_offset = maxi(0, int(value))
		elif arg.begins_with("--separations="):
			_separations = PackedFloat32Array()
			for part in value.split(",", false):
				_separations.append(maxf(20.0, float(part)))


func _build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	var role_seed := 0 if _seed == 0 else _seed + (0 if _is_server else 7919)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = _arena_layout()
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	_sim.round_tuning = ROUND
	_sim.rules = _rules
	_sim.unlimited_ammo = _unlimited
	add_child(_sim)
	# The arena is what attaches a bot in the game (see
	# TournamentGrounds._on_seat_assigned); this harness has no arena, so it does
	# the same job from the same signal.
	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


## The arena, or a copy of it with a shorter ladder. Duplicated rather than
## edited: [constant LAYOUT] is the shipped resource, and a harness that wrote
## into it would change the arena for anything else loading it in the same
## process.
func _arena_layout() -> ArenaLayout:
	if _separations.is_empty():
		return LAYOUT
	var layout: ArenaLayout = LAYOUT.duplicate(true)
	layout.pass_separations = _separations
	return layout


func _fill() -> void:
	if _sim == null or _sim.bot_seats().size() > 0:
		return
	var filled := _sim.fill_bot_seats()
	print("[bot:%s] %d chair(s) filled with %s" % [_role(), filled, _rules.bot().key()])
	if filled == 0:
		_fail("no chair was free for a bot")


func _on_seat_assigned(target: int, peer_id: int) -> void:
	# [b]In the paired mode the bots wait for the other player.[/b] Filling on
	# arrival would hand the client's chair to a bot before it had asked for one,
	# and the run would be a lone host against three bots - which is the solo
	# mode with extra steps. So the remaining chairs are filled once a second
	# peer is actually in one.
	if _is_server and _mode == "pair" and peer_id > 0 \
			and peer_id != multiplayer.get_unique_id():
		_fill.call_deferred()
	if peer_id != MatchSim.BOT_PEER_ID or not NetClock.is_server:
		return
	var rider := _sim.rider_for_target(target)
	if rider == null or rider.get_node_or_null("BotRider") != null:
		return
	var bot := BotRider.new()
	bot.name = "BotRider"
	bot.setup(rider, _sim, _rules.bot())
	rider.add_child(bot)
	_bots.append(bot)
	print("[bot:%s] lane %s %s is a %s" % [_role(),
		RailsPath.lane_name(Hitboxes.lane_of_target(target)),
		Hitboxes.seat_name(Hitboxes.seat_of_target(target)), _rules.bot().key()])


func _on_lanes_filled() -> void:
	if _filled_tick >= 0:
		return
	_filled_tick = NetworkTime.tick
	print("[bot:%s] every chair filled at tick %d" % [_role(), _filled_tick])
	if _is_server:
		_end_tick = _filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


## Every resolved shot, counted by who fired it. The host and the client both
## see this, and only the host's account is used for the bots' own numbers -
## which is the honest side to count on, since the host is the authority.
func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	var shooter := int(shot.get("shooter", -1))
	var zone := int(shot.get("zone", Hitboxes.ZONE_NONE))
	var dummy := int(shot.get("dummy", -1))
	var lethal := Damage.is_lethal(int(shot.get("damage", Damage.OUTCOME_NONE)))

	if dummy >= 0:
		_dummy_hits += 1
		var name := str(Hitboxes.ZONE_NAMES.get(zone, "?"))
		_dummy_zones[name] = int(_dummy_zones.get(name, 0)) + 1
		var stood: PracticeRange.Dummy = _sim.lag.practice.at(dummy) \
			if _sim.lag.practice != null else null
		var reported := float(shot.get("range", 0.0))
		_dummy_ranges.append(snappedf(reported, 0.1))
		if stood != null:
			# The head sphere is what a shot at the head stops on, so the range
			# comes back short of the centre by its radius.
			var origin: Vector3 = shot.get("origin", Vector3.ZERO)
			var expected := origin.distance_to(stood.pose * HEAD_POINT) - Hitboxes.HEAD_RADIUS
			_worst_range_error = maxf(_worst_range_error, absf(reported - expected))

	if _is_bot(shooter):
		_bot_shots[shooter] = int(_bot_shots.get(shooter, 0)) + 1
		if zone != Hitboxes.ZONE_NONE and int(shot.get("target", -1)) >= 0:
			_bot_hits[shooter] = int(_bot_hits.get(shooter, 0)) + 1
			var zone_name := str(Hitboxes.ZONE_NAMES.get(zone, "?"))
			_bot_zones[zone_name] = int(_bot_zones.get(zone_name, 0)) + 1
		if lethal:
			_bot_kills += 1
		# What the rifle was doing when it went: the window, as a number rather
		# than as a claim about the tier table.
		var rider := _sim.rider_for_target(shooter)
		if rider != null and rider.tuning != null \
				and absf(rad_to_deg(rider.aim_yaw)) >= rider.tuning.aim_yaw_limit_deg - 0.05:
			if _bearing_to_enemy_deg(rider, shot.get("origin", Vector3.ZERO)) > rider.tuning.aim_yaw_limit_deg:
				_clamped += 1
			else:
				_clamp_edge += 1
		if rider != null:
			_bot_windows.append(rider.scope_time * 1000.0)
			# How it rides (M19): where it shoots from, and whether the pass had turned.
			_ride_shot_ranges.append(_gap_now())
			if rider.flow != null and rider.flow.phase_at(NetworkTime.tick) in [RoundFlow.PHASE_CROSS,
					RoundFlow.PHASE_TURN]:
				_ride_back_shots += 1
			if rider.flow != null:
				_ride_farthest_pass = maxf(_ride_farthest_pass,
					_sim.layout.separation_for_pass(rider.flow.pass_at(NetworkTime.tick)))
	elif lethal:
		_player_kills += 1


# --- How a bot rides (M19: each style rides like itself) ---

## Ticks added to the harness rider's riding pattern (M19). Zero is every run before M19. The
## pattern is a square wave, and a tier whose shots fall on the same part of it every pass measures
## the pattern rather than the tier: M19's first banneret fired 56 rounds at a full-speed strafe and
## missed every head by a hair. tools/field_check.sh sums three offsets.
var _pattern_offset := 0
## The harness rider keeps to its line and only changes pace (M19, tools/field_check.sh's ladder).
## A bot aims at where a rider is, not where it will be, so a full-speed strafe costs every tier a
## tick or two of tracking - and against a square wave that cost lands on whichever tier's cadence
## happens to meet it. Riding straight leaves the tiers' own limits as the difference.
var _straight := false

var _ride_speed := 0.0
var _ride_samples := 0
var _ride_lateral: PackedFloat32Array = []
var _ride_shot_ranges: PackedFloat32Array = []
## Shots after the horses crossed: at a back, riding out or in the turnaround.
var _ride_back_shots := 0
## The longest pass, by its start separation, any bot shot was fired on.
var _ride_farthest_pass := 0.0


## The bots' horses while the horses are under the throttle: speed and lateral, a tick at a time.
func _sample_ride(tick: int) -> void:
	if _filled_tick < 0:
		return
	for target: int in _sim.bot_seats():
		if Hitboxes.seat_of_target(target) != Hitboxes.SEAT_PRIMARY:
			continue
		var rider := _sim.rider_for_target(target)
		if rider == null or rider.mount == null or rider.flow == null \
				or rider.flow.phase_at(tick) != RoundFlow.PHASE_CHARGE or not rider.is_alive_at(tick):
			continue
		_ride_speed += absf(rider.mount.speed)
		_ride_samples += 1
		_ride_lateral.append(rider.lateral)


## The gap between the horses now: where a shot was taken from, near enough.
## How far off its heading [param rider] would have to aim, in degrees, to put a round in the enemy
## carrier's chest from [param origin] - unclamped, as a bot's own wanted aim is.
func _bearing_to_enemy_deg(rider: Rider, origin: Vector3) -> float:
	var enemy: Mount = _sim.mounts.get(RailsPath.LANE_B if rider.lane == RailsPath.LANE_A else RailsPath.LANE_A)
	if enemy == null:
		return 0.0
	var carrier := enemy.carrier_at(NetworkTime.tick) as Rider
	if carrier == null:
		return 0.0
	var chest: Vector3 = carrier.pose_at(NetworkTime.tick) * Hitboxes.CHEST_POINT
	return absf(rad_to_deg(AimAssist.new().aim_from(rider.heading, origin, chest).x))


func _gap_now() -> float:
	var a: Mount = _sim.mounts.get(RailsPath.LANE_A)
	var b: Mount = _sim.mounts.get(RailsPath.LANE_B)
	if a == null or b == null or _sim.rails == null:
		return 0.0
	return _sim.rails.gap_between(a.distance, b.distance)


func _ride_summary() -> Dictionary:
	var mean := 0.0
	for v in _ride_lateral:
		mean += v
	mean = mean / maxf(1.0, float(_ride_lateral.size()))
	var spread := 0.0
	for v in _ride_lateral:
		spread += (v - mean) * (v - mean)
	var ranges := 0.0
	for r in _ride_shot_ranges:
		ranges += r
	return {
		"speed": snappedf(_ride_speed / maxf(1.0, float(_ride_samples)), 0.01),
		"lateral_sd": snappedf(sqrt(spread / maxf(1.0, float(_ride_lateral.size()))), 0.01),
		"shot_range": snappedf(ranges / maxf(1.0, float(_ride_shot_ranges.size())), 0.1),
		"longest": snappedf(Array(_ride_shot_ranges).max() if not _ride_shot_ranges.is_empty() else 0.0, 0.1),
		"shots": _ride_shot_ranges.size(),
		"back_shots": _ride_back_shots,
		"past_400": Array(_ride_shot_ranges).filter(func(r: float) -> bool: return r > 400.0).size(),
		"farthest_pass": snappedf(_ride_farthest_pass, 1.0),
	}


func _is_bot(target: int) -> bool:
	return target >= 0 and _sim.seats.peer_of(target) == MatchSim.BOT_PEER_ID


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session %s, filled %s, tick %d of %d)"
			% [_timeout_sec, _session_up, _filled_tick >= 0, NetworkTime.tick, _end_tick])
		_report()


func _on_before_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	var rider := _sim.local_rider
	if rider != null:
		_drive(rider, tick)
	if _run_complete or _end_tick <= 0:
		return
	if tick >= _end_tick:
		_run_complete = true
		_capture()
		_finish()


func _on_after_tick_loop() -> void:
	if _sim == null or _run_complete:
		return
	_watch(NetworkTime.tick)
	_sample_ride(NetworkTime.tick)
	_record(NetworkTime.tick)
	if not _fire_pending:
		return
	_fire_pending = false
	var rider := _sim.local_rider
	if rider != null:
		_sim.fire(rider)


## Ride the pattern every other check rides, so prediction is under load - and
## shoot, unless this run is measuring what the bots can do to something that
## behaves identically whatever tier it is.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0 or _filled_tick < 0:
		return
	var elapsed := tick - _filled_tick
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23) + _pattern_offset
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = 0.0 if _straight else ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	# No lean, for the reason round_check gives: a leaning rider puts its own
	# horse's neck in the way and every shot lands on the animal.
	rider.input.lean = 0.0

	if _mode == "range":
		_aim_at_a_dummy(rider, tick)
		return

	var target := _opponent(rider)
	if target != null:
		var aim := _assist.aim_from(rider.heading, _led(rider) * RIFLE.sight_offset,
			_led(target) * HEAD_POINT)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	if _passive:
		# Rides, and never raises the rifle. A bot's hit rate is only comparable
		# between tiers if what it was shooting at did the same thing each time.
		rider.input.scope = false
		return

	var position := elapsed % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= _fire_within_m:
		_fire_pending = true


## Put the reticle on a standing dummy and fire at it on the cycle. The zeroing
## drill, as a measurement: what comes back has to be a body, at the range the
## post advertises, and the same answer the shooter predicted.
func _aim_at_a_dummy(rider: Rider, tick: int) -> void:
	var practice := _sim.lag.practice
	if practice == null or practice.count() == 0:
		return
	var origin: Vector3 = rider.mount.pose() * rider.sight_offset_at(tick)
	var best: PracticeRange.Dummy = null
	var best_angle := INF
	for dummy: PracticeRange.Dummy in practice.dummies:
		# Only the ones in front: a dummy behind the rider is a yaw the aim limit
		# refuses, and the shot would be refused with it.
		var at: Vector3 = dummy.pose * HEAD_POINT
		var aim := _assist.aim_from(rider.heading, origin, at)
		if absf(aim.x) < best_angle and absf(aim.x) < deg_to_rad(80.0):
			best_angle = absf(aim.x)
			best = dummy
	if best == null:
		return
	var aim := _assist.aim_from(rider.heading, origin, best.pose * HEAD_POINT)
	rider.input.aim_yaw = aim.x
	rider.input.aim_pitch = aim.y

	var position := (tick - _filled_tick) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	if position == FIRE_AT:
		_fire_pending = true


func _opponent(rider: Rider) -> Rider:
	return _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))


## A rider's pose as it will be when this aim reaches the simulation. See
## tests/net/shot_check.gd for why the lead is the input delay and not the
## latency.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


# --- Watching the bots ---

## What the bots are doing, sampled every tick: how far they weave, and whether a
## bot second's plate is where it claims to be.
##
## [b]Measured on the host, because the host is the authority[/b] - and because a
## client watching a bot is the separate question the paired mode asks.
func _watch(tick: int) -> void:
	if _filled_tick < 0 or not _is_server:
		return
	for bot: BotRider in _bots:
		var rider := bot.rider
		if rider == null or rider.mount == null:
			continue
		if rider.holds_rifle_at(tick):
			_bot_held_rifle = true
		var lane: int = rider.lane
		if not _lateral.has(lane):
			_lateral[lane] = [INF, -INF]
		var band: Array = _lateral[lane]
		band[0] = minf(band[0], rider.mount.lateral)
		band[1] = maxf(band[1], rider.mount.lateral)

		if not rider.holds_shield_at(tick):
			continue
		var threat := _sim.rider_for_lane(RailsPath.opposing_lane(lane))
		if threat == null or not threat.is_alive_at(tick) or threat.scope_time <= 0.0:
			continue
		# [b]Only while it is actually screening.[/b] A second with the glass up
		# is reading a range and the plate is frozen where it stood
		# ([method Rider._advance_shield]) - that is the trade the role is built
		# on, and counting those ticks against the screen would be marking the
		# bot down for doing the other half of its job. The glass comes down
		# inside [method BotDifficulty.screen_from_m], which is the window this
		# measures.
		if rider.glass_up_at(tick):
			_glass_up += 1
			continue
		# [b]And only while the shot is one a plate on an arm could reach.[/b]
		# The arc is +/-60 degrees about the rider's own heading
		# ([constant Hitboxes.SHIELD_ARC]), so a rifle that has crossed and is
		# now behind the pair cannot be screened from by any position the plate
		# has. Counting those ticks against it would be asking the bot for
		# something the geometry does not offer.
		if _bearing_outside_the_arc(rider, threat, tick):
			_out_of_arc += 1
			continue
		# A rifle is up on the other team. Is the plate between it and what this
		# bot decided to cover?
		_plate_pitch.append(rad_to_deg(rider.shield_pitch))
		var job: Vector3 = bot.cover_point(tick)
		if _plate_is_in_the_way(rider, threat, tick, job):
			_screened += 1
		else:
			_unscreened += 1
		if _plate_is_in_the_way(rider, threat, tick):
			_blocked_the_actual_shot += 1


## Whether the rifle is outside the arc the plate can be swung through, measured
## in the rider's own frame - which is the frame the arc is defined in.
func _bearing_outside_the_arc(second: Rider, threat: Rider, tick: int) -> bool:
	var pose: Transform3D = second.mount.pose() \
		* Transform3D(Basis(), second.seat_offset_at(tick))
	var pivot: Vector3 = pose * Hitboxes.SHIELD_PIVOT
	var origin: Vector3 = threat.mount.pose() * threat.sight_offset_at(tick)
	var bearing: Vector3 = pose.basis.inverse() * (origin - pivot)
	if Vector2(bearing.x, bearing.z).length() < 0.01:
		return false
	return absf(atan2(-bearing.x, -bearing.z)) > Hitboxes.SHIELD_ARC


## Whether this second's plate stands in a shot from [param threat].
##
## With [param at] given, the shot tested is the one from that rifle to that
## point - the job the bot took. Without it, the shot the enemy is actually lined
## up on. Asked of the hitboxes either way rather than of the bot, so a plate
## that is nearly right counts as wrong.
func _plate_is_in_the_way(second: Rider, threat: Rider, tick: int,
		at: Vector3 = Vector3.INF) -> bool:
	var origin: Vector3 = threat.mount.pose() * threat.sight_offset_at(tick)
	var dir := (at - origin).normalized() if at != Vector3.INF \
		else threat.mount.rifle.direction_of(threat.mount.heading,
			threat.aim_yaw, threat.aim_pitch, Vector2.ZERO)
	var hit := Hitboxes.Hit.new()
	hit.distance = RIFLE.max_range_m
	var pose: Transform3D = second.mount.pose() \
		* Transform3D(Basis(), second.seat_offset_at(tick))
	Hitboxes.consider_shield(hit, origin, dir, pose, second.lane,
		Hitboxes.SEAT_SECOND, second.shield_yaw, second.shield_pitch)
	return Hitboxes.settle(hit, origin, dir).zone == Hitboxes.ZONE_SHIELD


func _record(tick: int) -> void:
	if tick % SAMPLE_EVERY != 0 or _filled_tick < 0:
		return
	var entry := _sim.flow.at(tick)
	# A bot's own replicated state, to four decimals: its aim and its plate. That
	# is what crosses the wire for a chair nobody is sitting in, and the claim
	# worth checking is that both peers end up with the same numbers.
	var aim := 0.0
	var plate := 0.0
	var bot_target := _first_bot_seat()
	if bot_target >= 0:
		var rider := _sim.rider_for_target(bot_target)
		if rider != null:
			aim = snappedf(rider.aim_yaw, 0.0001)
			plate = snappedf(rider.shield_pitch, 0.0001)
	_samples[tick] = [entry.phase, entry.pass_index, entry.round_number,
		int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		int(_sim.round_wins.get(RailsPath.LANE_B, 0)), aim, plate]


## The lowest chair a bot holds, as both peers agree it. Both ends read the same
## mapping, so both sample the same rider without being told which.
func _first_bot_seat() -> int:
	var found := _sim.bot_seats()
	return found[0] if not found.is_empty() else -1


# --- Finishing ---

func _capture() -> void:
	_final = {
		"tick": NetworkTime.tick,
		"filled_tick": _filled_tick,
		"rtt_ms": NetworkTime.remote_rtt * 1000.0,
		"bots": _bots.size(),
		"bot_seats": _sim.bot_seats().size(),
		"bot_shots": _total(_bot_shots),
		"bot_hits": _total(_bot_hits),
		"bot_kills": _bot_kills,
		"player_kills": _player_kills,
		"dummy_hits": _dummy_hits,
		"dummies": _sim.lag.practice.count() if _sim.lag.practice != null else 0,
		"diverged": _sim.shot_divergences,
		"rejections": _sim.shot_rejections,
		"screened": _screened,
		"unscreened": _unscreened,
		"blocked_the_shot": _blocked_the_actual_shot,
		"glass_up": _glass_up,
		"out_of_arc": _out_of_arc,
		"clamped": _clamped,
		"clamp_edge": _clamp_edge,
		"wins_a": int(_sim.round_wins.get(RailsPath.LANE_A, 0)),
		"wins_b": int(_sim.round_wins.get(RailsPath.LANE_B, 0)),
	}


func _total(counts: Dictionary) -> int:
	var sum := 0
	for key: Variant in counts:
		sum += int(counts[key])
	return sum


func _finish() -> void:
	if _mode != "pair":
		_check()
		_report()
		return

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
func _rpc_host_samples(samples: Dictionary) -> void:
	_host_samples = samples


## Both accounts of the same match, tick by tick.
func _compare() -> void:
	for tick: Variant in _samples:
		if not _host_samples.has(tick):
			continue
		_compared += 1
		var mine: Array = _samples[tick]
		var theirs: Array = _host_samples[tick]
		for i in 5:
			if int(mine[i]) != int(theirs[i]):
				# [b]The score may trail the host's by one sample (M29).[/b] The phase, the pass
				# and the round come off the shared timeline, scheduled ahead, so they agree on the
				# tick; a round's win is the host's answer to a kill, and a client hears it a link's
				# delay later. A kill a tick or two before a sample showed this peer the old score
				# there - every round, once M29's shots put the kills on those ticks.
				var earlier: Variant = _host_samples.get(int(tick) - SAMPLE_EVERY)
				if i >= 3 and earlier is Array and int(mine[i]) == int((earlier as Array)[i]):
					continue
				_disagreements += 1
				if _disagreements <= 5:
					print("[bot:%s] tick %d: mine %s, host %s" % [_role(), tick, mine, theirs])
				break
		# [b]The bot's own state, which is the point of this mode - compared
		# against the host's account inside the link's own window rather than at
		# the same tick.[/b]
		#
		# A peer does not predict a rider it has no input for (the M1 note under
		# "Authority model"), so a client's picture of a bot is the newest state
		# the host has sent it, which corresponds to a tick a little in the past.
		# Comparing the same tick number therefore fails by however much the bot
		# moved while the packet was in flight - measured at a fifth of a radian
		# on an 80 ms link, which is correct behaviour and not a disagreement.
		#
		# So the question asked here is the one that means something: does the
		# client's picture match the host's at [i]some[/i] tick inside the window
		# the link allows? A chair nobody was driving, or one whose input never
		# crossed the wire, matches at none of them.
		# The band the host's bot passed through over that window, rather than
		# its value at any one sample in it. Samples are 15 ticks apart and a
		# plate crosses two thirds of a radian in that time, so a client whose
		# picture landed legitimately between two of the host's samples would
		# fail a nearest-sample comparison. What has to be true is that the
		# client is showing a value the bot really held, recently.
		var aim_gap := _gap_to_band(float(mine[5]), int(tick), 5)
		var plate_gap := _gap_to_band(float(mine[6]), int(tick), 6)
		if aim_gap > BOT_STATE_TOLERANCE or plate_gap > BOT_STATE_TOLERANCE:
			_bot_disagreements += 1
			if _bot_disagreements <= 5:
				print("[bot:%s] tick %d: bot aim off by %.4f, plate by %.4f" % [
					_role(), tick, aim_gap, plate_gap])
		_plate_seen.append(float(mine[6]))


## How far [param value] is outside the band the host's samples for
## [param field] span over the window ending at [param tick]. Zero when it is
## inside the band.
func _gap_to_band(value: float, tick: int, field: int) -> float:
	var low := INF
	var high := -INF
	for back: int in [0, SAMPLE_EVERY, SAMPLE_EVERY * 2]:
		var earlier: Variant = _host_samples.get(tick - back)
		if earlier == null:
			continue
		var at := float((earlier as Array)[field])
		low = minf(low, at)
		high = maxf(high, at)
	if low > high:
		return 0.0
	return maxf(0.0, maxf(low - value, value - high))


func _check() -> void:
	var bot := _rules.bot()

	# 1. A bot filled every chair nobody was in, through the ordinary mapping.
	if _is_server:
		var wanted := _rules.team_size * 2 - (2 if _mode == "pair" else 1)
		if int(_final.get("bot_seats", 0)) != wanted:
			_fail("%d chairs are a bot's, expected %d"
				% [int(_final.get("bot_seats", 0)), wanted])
		if _bots.size() != wanted:
			_fail("%d bots were attached for %d bot chairs" % [_bots.size(), wanted])

	# 2. The round formed without anybody being asked. A bot chair arrives ready
	#    (see MatchSim._claim_seat), and if that broke, nothing would ever ride.
	if _filled_tick < 0:
		_fail("the chairs never filled, so no round was ever put on the line")
	elif int(_final.get("tick", 0)) <= _filled_tick:
		_fail("the run ended on the tick the chairs filled")

	# 3. What each kind promised not to do.
	if not _is_server:
		pass
	elif not bot.fires():
		if int(_final.get("bot_shots", 0)) > 0:
			_fail("a %s fired %d shots" % [bot.key(), int(_final.get("bot_shots", 0))])
		for lane: Variant in _lateral:
			var band: Array = _lateral[lane]
			var span: float = band[1] - band[0]
			if bot.manoeuvres() and span < WEAVE_M:
				_fail("lane %s weaved %.2f m, less than the %.1f a mobile target should"
					% [RailsPath.lane_name(int(lane)), span, WEAVE_M])
			if not bot.manoeuvres() and span > HOLD_M:
				_fail("lane %s wandered %.2f m, more than a dummy should hold to %.1f"
					% [RailsPath.lane_name(int(lane)), span, HOLD_M])
	elif _mode != "range" and _bot_held_rifle:
		# 4. A firing bot has to have actually used the shot path, and landed
		#    something with it. A bot that fires and never hits is a bot the
		#    whole milestone is a decoration on.
		if int(_final.get("bot_shots", 0)) <= 0:
			_fail("a %s never fired" % bot.key())
		elif int(_final.get("bot_hits", 0)) <= 0:
			_fail("a %s fired %d shots and hit nothing"
				% [bot.key(), int(_final.get("bot_shots", 0))])
		# And none into its own aim clamp (v0.20.2): a bot waits for the arc.
		if int(_final.get("clamped", 0)) > 0:
			_fail("a %s fired %d rounds into its own aim clamp"
				% [bot.key(), int(_final.get("clamped", 0))])
		# And its shots went through the window rather than from the hip: every
		# one is timed off the scope-in, so the whole distribution should sit
		# near the snap window and none of it at zero.
		for at: float in _bot_windows:
			if at <= 0.0:
				_fail("a %s fired with the rifle at the hip" % bot.key())
				break

	# 5. The standing dummies, as bodies with no consequences.
	if _mode == "range":
		if int(_final.get("dummies", 0)) == 0:
			_fail("the range was asked for and no dummies were standing")
		if _dummy_hits == 0:
			_fail("no shot at a dummy came back as a hit on one")
		if _worst_range_error > 1.0:
			_fail("a hit named a dummy %.1f m from where that dummy stands"
				% _worst_range_error)
		# And at a range worth having a post for. A hit at point blank would say
		# nothing about the shot path this feature exists to exercise - and long
		# range is where the arithmetic was wrong until M7 (see RayMath).
		var longest := 0.0
		for at: float in _dummy_ranges:
			longest = maxf(longest, at)
		if longest < 100.0:
			_fail("the longest shot that found a dummy was %.0f m" % longest)
		if _player_kills > 0 or int(_final.get("wins_a", 0)) + int(_final.get("wins_b", 0)) > 0:
			_fail("shooting the range scored %d kills and %d round wins"
				% [_player_kills, int(_final.get("wins_a", 0)) + int(_final.get("wins_b", 0))])

	# 6. The shooter's prediction and the host's resolution agreed, which is M2's
	#    property and has to survive a new kind of target being added to it.
	if int(_final.get("diverged", 0)) > 0:
		_fail("%d shots resolved differently from the shooter's prediction"
			% int(_final.get("diverged", 0)))

	# 7. The bot second screened its primary (M7's decision for that chair).
	#
	#    [b]A proportion and not every tick.[/b] The plate swings at 150 deg/s
	#    across an arc the enemy's aim crosses faster than that, and the enemy is
	#    a quickscoper whose rifle is up for 300 ms at a time - so a second that
	#    was in the line on every single sample would be a second with no swing
	#    limit. What would be wrong is never getting there at all, which is what
	#    the first build of this did measure.
	if _is_server and _rules.is_teams() and bot.fires():
		var chances := _screened + _unscreened
		if chances == 0:
			_fail("no rifle was ever up while a bot second held a plate, so the screen was never tested")
		elif _screened == 0:
			_fail("a bot second never got its plate into the line, %d chances" % chances)
		elif float(_screened) / float(chances) < 0.5:
			_fail("a bot second's plate was where it meant to be on %d of %d chances"
				% [_screened, chances])

	# 8. Two peers, one match - including the chair nobody is sitting in.
	if _mode == "pair" and not _is_server:
		if _compared == 0:
			_fail("the two peers never compared a single tick")
		if _disagreements > 0:
			_fail("%d sample ticks disagreed about the match" % _disagreements)
		if _bot_disagreements > 0:
			_fail("%d of %d sample ticks disagreed about what a bot was doing"
				% [_bot_disagreements, _compared])
		# And it was doing something. Agreement is cheap if both ends are looking
		# at a chair that never moves, so the plate has to have visibly crossed
		# some of its arc from over here.
		var low := INF
		var high := -INF
		for at: float in _plate_seen:
			low = minf(low, at)
			high = maxf(high, at)
		if _plate_seen.is_empty() or high - low < PLATE_SEEN_RAD:
			_fail("from this end the bot's plate moved %.3f rad, so nothing it decided crossed the wire"
				% (0.0 if _plate_seen.is_empty() else high - low))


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

	print("BOT role=%s" % _role())
	print("BOT mode=%s" % _mode)
	print("BOT bot=%s" % _rules.bot().key())
	print("BOT link=%s" % (_transport.describe() if _transport != null else "none"))
	print("BOT rules=%s" % _rules.describe())
	print("BOT ladder=%s" % str(Array(_sim.layout.pass_separations) if _sim != null
		else Array(_separations)))
	print("BOT unlimited_ammo=%s" % _unlimited)
	print("BOT rtt_ms=%.2f" % float(_final.get("rtt_ms", 0.0)))
	for field: String in ["tick", "filled_tick", "bots", "bot_seats", "bot_shots",
			"bot_hits", "bot_kills", "player_kills", "dummy_hits", "dummies",
			"diverged", "rejections", "screened", "unscreened", "blocked_the_shot",
			"glass_up", "out_of_arc", "clamped", "clamp_edge", "wins_a", "wins_b"]:
		print("BOT %s=%d" % [field, int(_final.get(field, 0))])
	print("BOT compared=%d" % _compared)
	print("BOT disagreements=%d" % _disagreements)
	print("BOT bot_disagreements=%d" % _bot_disagreements)
	print("BOT plate_seen=%s" % JSON.stringify(_plate_span()))
	print("BOT zones=%s" % JSON.stringify(_bot_zones))
	print("BOT dummy_zones=%s" % JSON.stringify(_dummy_zones))
	print("BOT dummy_ranges=%s" % JSON.stringify(_dummy_ranges))
	print("BOT window_ms=%s" % JSON.stringify(_window_summary()))
	print("BOT ride=%s" % JSON.stringify(_ride_summary()))
	print("BOT plate_pitch=%s" % JSON.stringify(_plate_summary()))

	for f in _failures:
		print("BOT FAIL %s" % f)
	print("BOT result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	await get_tree().process_frame
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)


## Where in the scope-in the bots actually fired, as the window it claims to be
## timing. Printed rather than asserted on: the tier table is a unit test's
## business, and this is the same number measured through the whole shot path.
func _window_summary() -> Dictionary:
	if _bot_windows.is_empty():
		return {}
	var low := INF
	var high := -INF
	var sum := 0.0
	var inside := 0
	for at: float in _bot_windows:
		low = minf(low, at)
		high = maxf(high, at)
		sum += at
		if at >= RIFLE.snap_start_ms and at <= RIFLE.snap_end_ms:
			inside += 1
	return {"shots": _bot_windows.size(), "low": snappedf(low, 0.1),
		"high": snappedf(high, 0.1), "mean": snappedf(sum / _bot_windows.size(), 0.1),
		"in_window": inside, "window": [RIFLE.snap_start_ms, RIFLE.snap_end_ms]}


## How much of its arc a bot's plate was seen to cross from this end.
func _plate_span() -> Dictionary:
	if _plate_seen.is_empty():
		return {}
	var low := INF
	var high := -INF
	for at: float in _plate_seen:
		low = minf(low, at)
		high = maxf(high, at)
	return {"samples": _plate_seen.size(), "low": snappedf(low, 0.001),
		"high": snappedf(high, 0.001), "span_deg": snappedf(rad_to_deg(high - low), 0.1)}


func _plate_summary() -> Dictionary:
	if _plate_pitch.is_empty():
		return {}
	var low := INF
	var high := -INF
	for at: float in _plate_pitch:
		low = minf(low, at)
		high = maxf(high, at)
	return {"samples": _plate_pitch.size(), "low": snappedf(low, 0.1),
		"high": snappedf(high, 0.1)}
