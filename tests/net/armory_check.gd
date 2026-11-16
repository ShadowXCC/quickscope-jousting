extends Node
## M8's done-when, automated: camos applied to the horse and the rifle, and
## stats persisting.
##
## [b]Two claims, and they fail in opposite ways.[/b] Paint fails loudly - a
## magenta horse or a grey one - but only on a screen, which is exactly what an
## automated check cannot see. Stats fail silently: a counter that never moves,
## or a file written and never read back, looks identical to a quiet afternoon.
## So neither is checked by looking. The paint is read back off the meshes as
## materials and uniforms, and the record is read back off the disk as JSON, by a
## process that did not write it.
##
## The four modes:
##
## [br]1. [code]paint[/code] - one process, a 2v2 against bots. Every mesh in the
##    arena is checked against the published table: the hide and the barrel wear
##    the camo, and the banner, the body and the plate must not. That last half
##    is the one worth having - a camo that leaked onto the heraldry would
##    degrade the 500 m read the whole art direction is built on, and it would
##    look fine in a screenshot.
## [br]2. [code]wire[/code] - two processes, each wearing something different.
##    Both must end up painting all four chairs identically, and each must be
##    wearing its own choice. This is the whole of "everyone sees the camos":
##    the definitions are baked into the build and only ids travel, so a peer
##    showing its own paint correctly proves nothing about the other end.
## [br]3. [code]stats[/code] - one process against a bot, played to a decided
##    match, then the save file is parsed. Everything must have landed in the
##    practice bucket and nothing in the other one.
## [br]4. [code]people[/code] - two processes, no bots, played to a decided
##    match. Now it is the people bucket that fills and the practice one that
##    stays empty.
##
## [b]The no-scope counter is deliberately not tested here.[/b] It needs a round
## fired from the hip to land, and the hip cone is 6 degrees - forty metres of
## scatter at the ranges this game is played at. Shooting until one connected
## would be a test measuring a seed. See tests/sim/stats_tracker_test.gd, which
## drives every branch of the classification as a pure function.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## Aim at the head: a round that lands ends the round, which is what a match
## played to its end in one run needs. The horse blocking a chest shot is
## tools/round_check.sh's subject.
const HEAD_POINT := Hitboxes.HEAD_CENTRE
const FIRE_WITHIN_M := 420.0

## The quickscope cycle, in ticks - the same numbers tools/match_check.sh rides
## to, so the shot is taken 216 ms after the scope comes up and lands inside the
## 180-280 ms snap window.
const CYCLE_TICKS := 90
const SCOPE_AT := 70
const FIRE_AT := 85
const LANE_B_OFFSET := 43

## The meshes that take paint, and the ones that must never. See
## [method MountView.paint] and [method RiderView.paint] for why each is on the
## list it is on.
const HORSE_PAINTED := ["Visual/Horse", "Visual/Neck"]
const HORSE_BARE := ["Visual/Banner", "Visual/BannerPole"]
const RIDER_PAINTED := ["Visual/RifleMount/Barrel", "Visual/RifleMount/Scope"]
const RIDER_BARE := ["Visual/Body", "Visual/ShieldMount/Plate"]

const DEFAULT_TICKS := 5400
const DEFAULT_TIMEOUT := 240
## Ticks to keep riding after the match is decided, so the result and the save
## have both landed before anything is read.
const LINGER_TICKS := 90
## Ticks to keep riding after the paint table settles, so the far end has
## applied the same table before either peer reports. Two seconds.
const SETTLE_TICKS := 120

var _mode := "paint"
var _is_server := false
var _port := 47985
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _timeout_sec := DEFAULT_TIMEOUT
var _fps := 60
var _stats_path := ""
var _worn := Loadout.starter()
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 1)

var _sim: MatchSim
var _transport: NetTransport
var _assist: AimAssist
var _dresser: CamoDresser
var _store: LocalProgressionStore
var _stats: StatsTracker
var _bots: Array[BotRider] = []

var _failures: PackedStringArray = []
var _done := false
var _deadline_msec := 0
var _session_up := false
var _lanes_filled_tick := -1
var _end_tick := 0
var _run_complete := false
var _my_id := 0
var _fire_pending := false
var _match_end_tick := -1
## Tick every seated chair was first seen wearing a declared camo, -1 until it
## happens. See [method _every_chair_declared].
var _paint_settled_tick := -1
var _rounds_ended := 0
var _outcomes := {}
## What was found on the meshes, for the report: target id -> "horse/rifle".
var _painted := {}
## Counters read back off the disk, for the report: what the file holds now.
var _saved := {}
## And what this match added to it. See [method _verify_stats].
var _gained := {}
## The record as it stood before this match, so the check is about the delta
## rather than about the total - a second match into the same file has to add to
## it, not replace it.
var _before: StatSheet = StatSheet.new()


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

	if _is_server and _alone():
		_fill()


## Whether this run has the arena to itself: the one-process modes fill the other
## chairs with bots, and the two-process ones must not, or a bot would take the
## client's chair before it had asked for one.
func _alone() -> bool:
	return _mode == "paint" or _mode == "stats"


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
		elif arg.begins_with("--team="):
			_rules.team_size = clampi(int(value), 1, Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--bot="):
			_rules.bot_key = value
		elif arg.begins_with("--stats-path="):
			_stats_path = value
		elif arg.begins_with("--camo="):
			_worn = _loadout_from(value)


## [code]--camo=horse_woodland,rifle_walnut[/code], refused rather than
## defaulted: a run that silently wore the starter would pass its own paint
## check while proving nothing.
func _loadout_from(list: String) -> Loadout:
	var worn := Loadout.starter()
	for part in list.split(",", false):
		var id := StringName(part.strip_edges())
		if id == Loadout.BARE:
			return Loadout.make(Loadout.BARE, Loadout.BARE)
		var camo := CamoLibrary.by_id(id)
		if camo == null:
			_fail("unknown camo %s" % id)
			continue
		worn = worn.with(camo.slot, id)
	return worn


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
	# Declared before begin(), exactly as the arena does it: the paint goes to
	# the host as part of asking for a chair.
	_sim.local_loadouts = [_worn]
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_sim.phase_scheduled.connect(_on_phase_scheduled)
	_sim.round_ended.connect(func(_lane: int, _wins: Dictionary) -> void: _rounds_ended += 1)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)

	# The same node the arena uses, for the reason its own comment gives: a rule
	# the check reimplemented would be a rule the check cannot test.
	_dresser = CamoDresser.new()
	_dresser.name = "CamoDresser"
	add_child(_dresser)
	_dresser.attach(_sim)

	if _stats_path != "":
		_store = LocalProgressionStore.new(_stats_path)
		var err := _store.open()
		if err != OK:
			_fail("save %s would not open: error %d" % [_stats_path, err])
		# Copied through the dictionary rather than held by reference: committing
		# a ledger mutates the sheet in place, so keeping the object would leave
		# "before" and "after" the same thing.
		_before = StatSheet.from_dict(_store.stats(0).to_dict())
		_stats = StatsTracker.new()
		_stats.name = "StatsTracker"
		add_child(_stats)
		_stats.configure(_sim, _store)


func _fill() -> void:
	var filled := _sim.fill_bot_seats()
	print("[armory:%s] %d bot chair(s): %s" % [_role(), filled, _rules.bot().key()])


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
	_bots.append(bot)


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	print("[armory:%s] lanes filled at tick %d" % [_role(), _lanes_filled_tick])
	if _is_server:
		_end_tick = _lanes_filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick


func _on_session_failed(reason: String) -> void:
	if _run_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


func _on_phase_scheduled(entry: RoundFlow.Entry) -> void:
	if entry.phase == RoundFlow.PHASE_MATCH_END and _match_end_tick < 0:
		_match_end_tick = entry.tick


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	if outcome != Damage.OUTCOME_NONE:
		var key := Damage.outcome_name(outcome)
		_outcomes[key] = int(_outcomes.get(key, 0)) + 1


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session %s, lanes filled %s, tick %d of %d, rounds %d, match ended %s)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, NetworkTime.tick,
				_end_tick, _rounds_ended, _match_end_tick >= 0])
		_report()


func _on_before_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	for rider: Rider in _sim.local_riders:
		if rider != null:
			_drive(rider, tick)

	if _run_complete or _end_tick <= 0:
		return
	# A paint run has nothing to play for: once both lanes are filled and the
	# table has had time to go round, everything it measures is already true.
	var seen_enough := false
	if _mode == "paint":
		# One process: its own paint is right from the first publication, and
		# the bots wear the starter by definition.
		seen_enough = _lanes_filled_tick >= 0 and tick - _lanes_filled_tick >= 180
	elif _mode == "wire":
		# [b]Waited for, not timed.[/b] A peer declares what it is wearing in
		# MatchSim.begin, which runs only once netfox's clock sync is in - a
		# second or more after the host seated it and first published. So "a
		# few seconds after the lanes filled" is not long enough and is not
		# reliably long enough either, which is the worst combination: it
		# passes on a fast machine and fails on a loaded one. The run therefore
		# ends when the table has actually settled, and the tick budget is the
		# timeout rather than the measure.
		if _paint_settled_tick < 0 and _every_chair_declared():
			_paint_settled_tick = tick
		seen_enough = _paint_settled_tick >= 0 and tick - _paint_settled_tick >= SETTLE_TICKS
	else:
		seen_enough = _match_end_tick >= 0 and tick - _match_end_tick >= LINGER_TICKS
	if tick >= _end_tick or seen_enough:
		_run_complete = true
		# [b]Read now, with every peer still connected.[/b] A chair whose
		# occupant has left is empty and correctly reverts to the starter paint
		# (see [method MatchSim._on_peer_left]), so a host that waited for its
		# client to exit before looking would find the client's camo gone and
		# report a disagreement that never happened. The first run of this check
		# failed exactly that way.
		_check()
		_finish()


func _on_after_tick_loop() -> void:
	if _sim == null or _run_complete or not _fire_pending:
		return
	_fire_pending = false
	var rider := _sim.local_rider
	if rider != null:
		_sim.fire(rider)


## Ride, aim and quickscope. The riding pattern is tools/ride_check.sh's, so
## prediction is under load throughout.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0 or _lanes_filled_tick < 0:
		return
	var elapsed := tick - _lanes_filled_tick
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	# No lean: a rider that leans puts its own horse's neck in the way, and a
	# round that only ever hits a horse never reaches a kill.
	rider.input.lean = 0.0

	if _mode == "paint" or _mode == "wire":
		# Nothing to shoot at, and nothing to prove by shooting.
		return

	var target := _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))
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


func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


## Whether every chair with a person in it is wearing something that person
## chose, rather than the paint a chair wears before its owner has spoken.
##
## [b]The starter is the tell, which is why the camos this check wears are never
## the starter.[/b] An undeclared chair and a chair whose owner deliberately
## chose the default look identical from here - so tools/armory_check.sh picks
## two camos that are neither default, and this can then say "everybody has
## spoken" without the host having to broadcast who has.
func _every_chair_declared() -> bool:
	var starter := Loadout.starter()
	var seated := 0
	for target: int in SeatTable.TARGETS:
		if _sim.seats.peer_of(target) <= 0:
			continue
		seated += 1
		if _sim.loadout_of(target).equals(starter):
			return false
	# Both chairs, not just this peer's: the claim is that a camo crosses the
	# wire, and one chair proves nothing about that.
	return seated >= 2


# --- Reading the paint back off the meshes ---

## Every mesh in the arena, against the published table.
##
## [b]The negative half is the half worth having.[/b] That the hide wears a camo
## is visible in any screenshot. That the banner does not is the claim nobody
## would check by looking, and it is the one that protects the thing
## docs/DESIGN.md's art direction is built on: a rider at 500 m is about 20 px
## tall, the banner is what makes a team readable at that range, and a camo is a
## silhouette-breaking device by definition.
func _verify_paint() -> void:
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var mount: Mount = _sim.mounts.get(lane)
		if mount == null:
			_fail("lane %s has no horse" % RailsPath.lane_name(lane))
			continue
		var worn := _sim.loadout_of(Hitboxes.target_id(lane, 0))
		for path: String in HORSE_PAINTED:
			_expect_camo(mount, path, worn.horse, CamoDefinition.Slot.HORSE)
		for path: String in HORSE_BARE:
			_expect_no_camo(mount, path)

	for target: int in SeatTable.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null:
			_fail("chair %d does not exist" % target)
			continue
		var worn := _sim.loadout_of(target)
		_painted[target] = worn.describe()
		for path: String in RIDER_PAINTED:
			_expect_camo(rider, path, worn.rifle, CamoDefinition.Slot.RIFLE)
		for path: String in RIDER_BARE:
			_expect_no_camo(rider, path)

	# And this peer is wearing what it was told to wear, which is what makes the
	# agreement between two peers mean something.
	for rider: Rider in _sim.local_riders:
		if rider == null:
			continue
		var mine := _sim.loadout_of(rider.target_id())
		if not mine.equals(_worn.resolved()):
			_fail("own chair %d wears %s, asked for %s"
				% [rider.target_id(), mine.describe(), _worn.resolved().describe()])


func _expect_camo(root: Node, path: String, id: StringName, slot: CamoDefinition.Slot) -> void:
	var mesh := root.get_node_or_null(path) as MeshInstance3D
	if mesh == null:
		_fail("%s has no mesh at %s" % [root.name, path])
		return
	var material := mesh.material_override
	if id == Loadout.BARE:
		if material is ShaderMaterial:
			_fail("%s/%s wears a camo although no paint was asked for" % [root.name, path])
		elif material == null:
			_fail("%s/%s has no material at all" % [root.name, path])
		return
	if not (material is ShaderMaterial):
		_fail("%s/%s carries no camo material (wanted %s)" % [root.name, path, id])
		return
	# Not just "a shader material": the uniforms have to be this camo's. A
	# material built from the wrong definition is the fault a screenshot of a
	# patterned horse would pass.
	var camo := CamoLibrary.by_id(id)
	if camo == null:
		_fail("%s/%s was told to wear %s, which is not a camo" % [root.name, path, id])
		return
	var shaded := material as ShaderMaterial
	if shaded.get_shader_parameter(&"pattern") != camo.pattern:
		_fail("%s/%s wears the wrong pattern for %s" % [root.name, path, id])
	if int(shaded.get_shader_parameter(&"bands")) != camo.band_count():
		_fail("%s/%s bands %s rather than %d" % [root.name, path,
			shaded.get_shader_parameter(&"bands"), camo.band_count()])
	if not is_equal_approx(float(shaded.get_shader_parameter(&"pattern_scale")),
			camo.pattern_scale):
		_fail("%s/%s scales the pattern %s rather than %.2f" % [root.name, path,
			shaded.get_shader_parameter(&"pattern_scale"), camo.pattern_scale])
	var palette: Variant = shaded.get_shader_parameter(&"palette")
	var wanted := camo.padded_palette()
	if not (palette is Array) or (palette as Array).size() != wanted.size():
		_fail("%s/%s has no palette for %s" % [root.name, path, id])
		return
	for index in range(wanted.size()):
		if not ((palette as Array)[index] as Color).is_equal_approx(wanted[index]):
			_fail("%s/%s palette entry %d is %s, wanted %s" % [root.name, path, index,
				(palette as Array)[index], wanted[index]])
			return


func _expect_no_camo(root: Node, path: String) -> void:
	var mesh := root.get_node_or_null(path) as MeshInstance3D
	if mesh == null:
		_fail("%s has no mesh at %s" % [root.name, path])
		return
	if mesh.material_override is ShaderMaterial:
		_fail("%s/%s took paint, and nothing on that mesh ever should" % [root.name, path])


# --- Reading the record back off the disk ---

## The save file, parsed by code that did not write it.
##
## [b]Off the disk rather than out of the store, which is the whole claim.[/b]
## "Stats persisting" is not "a number went up in memory". The store that wrote
## this is still in this process and asking it would prove nothing about the
## file; so the file is read as text, parsed as JSON, and the counters are dug
## out of it by hand.
func _verify_stats() -> void:
	if _store == null:
		return
	if not FileAccess.file_exists(_stats_path):
		_fail("nothing was saved to %s" % _stats_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_stats_path))
	if not (parsed is Dictionary):
		_fail("the save would not parse back")
		return
	var profiles: Variant = (parsed as Dictionary).get("profiles", null)
	if not (profiles is Array) or (profiles as Array).is_empty():
		_fail("the save holds no profiles")
		return
	var stats: Variant = ((profiles as Array)[0] as Dictionary).get("stats", null)
	if not (stats is Dictionary):
		_fail("the save holds no counters")
		return

	var mine := _mode == "stats"
	var bucket := String(StatSheet.PRACTICE) if mine else String(StatSheet.PEOPLE)
	var other := String(StatSheet.PEOPLE) if mine else String(StatSheet.PRACTICE)
	var split := String(StatSheet.split_for(_rules.team_size))
	var wrong_split := String(StatSheet.TEAM) if split == String(StatSheet.DUEL) \
		else String(StatSheet.DUEL)
	var counters: Dictionary = ((stats as Dictionary).get(bucket, {}) as Dictionary) \
		.get(split, {})
	_saved = counters

	# [b]The delta, not the total.[/b] A run into a file that already holds a
	# career has to be measured by what it added - and that is also the only way
	# to state the claim that matters most and is invisible in a single run: the
	# record accumulates rather than being replaced.
	_gained = {}
	for key: StringName in StatSheet.KEYS:
		_gained[String(key)] = int(counters.get(String(key), 0)) \
			- _before.value(StringName(bucket), StringName(split), key)

	# 1. This match is on the record, exactly once.
	if int(_gained.get("matches_played", 0)) != 1:
		_fail("%s/%s gained %s matches played, wanted 1"
			% [bucket, split, _gained.get("matches_played", 0)])
	if int(_gained.get("rounds_won", 0)) > _rules.rounds_to_win:
		_fail("%s/%s gained more rounds won than the match was worth" % [bucket, split])
	for key: StringName in StatSheet.KEYS:
		if int(_gained.get(String(key), 0)) < 0:
			_fail("%s/%s lost %s: a counter ran backwards" % [bucket, split, key])

	# 2. A bot in a chair puts the whole match in the practice column, and a
	#    match of people puts it in the other one. Getting this backwards is the
	#    failure that makes a lifetime record meaningless, and it cannot be seen
	#    from inside one match.
	for one: StringName in StatSheet.SPLITS:
		var wrong: Dictionary = ((stats as Dictionary).get(other, {}) as Dictionary) \
			.get(String(one), {})
		for key: StringName in StatSheet.KEYS:
			var moved := int(wrong.get(String(key), 0)) \
				- _before.value(StringName(other), one, key)
			if moved != 0:
				_fail("%s/%s/%s moved by %d, and this match is not that"
					% [other, one, key, moved])

	# 3. And in the right split: a 1v1's numbers must not appear under 2v2.
	var misfiled: Dictionary = ((stats as Dictionary).get(bucket, {}) as Dictionary) \
		.get(wrong_split, {})
	for key: StringName in StatSheet.KEYS:
		var moved := int(misfiled.get(String(key), 0)) \
			- _before.value(StringName(bucket), StringName(wrong_split), key)
		if moved != 0:
			_fail("%s/%s/%s moved by %d rather than landing under %s"
				% [bucket, wrong_split, key, moved, split])


func _check() -> void:
	if _lanes_filled_tick < 0:
		_fail("the lanes never filled")
		return
	if _mode == "wire" and _paint_settled_tick < 0:
		_fail("the paint table never settled: some chair is still wearing the starter")
	_verify_paint()
	if _mode == "stats" or _mode == "people":
		if _match_end_tick < 0:
			_fail("the match never ended, so there was nothing to save")
		_verify_stats()
	# Paint is cosmetic and must never cost correctness. If the shot path started
	# disagreeing with itself in a run that added a material, that is the news.
	if _sim.shot_divergences > 0:
		_fail("%d shots were resolved differently from what the shooter predicted"
			% _sim.shot_divergences)


## A moment of grace after the verdict, so neither process tears the link down
## under the other while it is still writing its own report.
func _finish() -> void:
	var grace := get_tree().create_timer(2.0)
	while grace.time_left > 0.0:
		await get_tree().process_frame
	_report()


func _fail(reason: String) -> void:
	_failures.append(reason)


func _role() -> String:
	return "server" if _is_server else "client"


func _report() -> void:
	if _done:
		return
	_done = true

	var own := "none"
	if _sim != null and _sim.local_rider != null:
		own = _sim.loadout_of(_sim.local_rider.target_id()).describe()

	print("ARMORY role=%s" % _role())
	print("ARMORY mode=%s" % _mode)
	print("ARMORY unique_id=%d" % _my_id)
	print("ARMORY link=%s" % (_transport.describe() if _transport != null else "none"))
	print("ARMORY rules=%s" % _rules.describe())
	print("ARMORY asked=%s" % _worn.resolved().describe())
	print("ARMORY own=%s" % own)
	print("ARMORY painted=%s" % JSON.stringify(_painted))
	print("ARMORY materials=%d" % CamoPaint.cached())
	print("ARMORY bucket=%s" % (_stats.bucket() if _stats != null else "-"))
	print("ARMORY split=%s" % (_stats.split() if _stats != null else "-"))
	print("ARMORY saved=%s" % JSON.stringify(_saved))
	print("ARMORY gained=%s" % JSON.stringify(_gained))
	print("ARMORY save_path=%s" % _stats_path)
	print("ARMORY rounds_ended=%d" % _rounds_ended)
	print("ARMORY match_end_tick=%d" % _match_end_tick)
	print("ARMORY paint_settled_tick=%d" % _paint_settled_tick)
	print("ARMORY tick=%d" % NetworkTime.tick)
	print("ARMORY diverged=%d" % (_sim.shot_divergences if _sim != null else 0))
	print("ARMORY outcomes=%s" % JSON.stringify(_outcomes))

	for f in _failures:
		print("ARMORY FAIL %s" % f)
	print("ARMORY result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	await get_tree().process_frame
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)
