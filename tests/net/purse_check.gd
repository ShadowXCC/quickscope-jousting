extends Node
## M22's gear, in the sim (docs/UI_FLOW.md §7: "every piece of gear and every item measured in the
## sim"): the real arena and the real MatchSim, a 2v2 against a pair of dummies who carry the bosses'
## perks, and this harness's own chair carrying the shop's gear.
##
## [b]The far lane carries what a boss would[/b]: its primary a Great helm, a Breastplate, Iron will
## and a Buckler, its horse a Warhorse, and its second a Remount. So the scripted rider shoots its way
## through a list of goals, each fired at until the outcome it wants lands (a shot that misses, or
## lands on something else first, is noted and fired again):
## [br]1. the second, dead while the primary rides on - and back on three seconds later;
## [br]2. the primary's chest, stopped by the Buckler (the dummy never scopes, so it is always up);
## [br]3. the primary's head, turned to a wound by the Great helm, which breaks;
## [br]4. the head again, held by Iron will;
## [br]5. the chest again, a graze off the Breastplate;
## [br]6. the remounted second, dead for good;
## [br]7. the primary, dead: the round.
##
## [b]The near lane carries the shop's[/b]: Bigger chamber, Quick bolt, Steady hands and Hair trigger on
## the chair, a Destrier under it, and a carried wound with a Field dressing. Each is read off the live
## rider as the sim rides: the chamber at the first charge, the bolt measured from a shot to the clear,
## the sway and the snap window through the rider's own maths, the horse's top speed, and the wound
## mended at round 2's start.
const ARENA := preload("res://scenes/arena/tournament_grounds.tscn")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")
const FIRE_WITHIN_M := 520.0
const SCOPE_AT := 70
const FIRE_AT := 85
const CYCLE_TICKS := 90

const A1 := 0
const A2 := 1
const B1 := 2
const B2 := 3

## [goal, target chair, aim point, the outcome that settles it].
var _goals := [
	["second down, remount owed", B2, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_KILL],
	["buckler stops the chest", B1, Hitboxes.CHEST_POINT, Damage.OUTCOME_SHIELD],
	["great helm turns a headshot", B1, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_HELM],
	["iron will holds", B1, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_IRON_WILL],
	["breastplate grazes", B1, Hitboxes.CHEST_POINT, Damage.OUTCOME_BREASTPLATE],
	["remounted second down for good", B2, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_KILL],
	["primary down, the round", B1, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_KILL],
]
var _goal := 0
var _met := {}
var _second_kills := 0
var _seen := {}
var _arena: Node3D
var _sim: MatchSim
var _rider: Rider
var _assist: AimAssist
var _started_tick := -1
var _done := false
var _deadline_msec := 0
var _timeout_sec := 420
var _problems := 0
var _top_speed := 0.0
var _chamber_seen := -1
var _bolt_from := -1
var _bolt_ticks := -1
var _remount_gap := -1
var _dressed := false
var _round := 1


func _ready() -> void:
	# [b]Never the player's own files (M29)[/b]: this skips Boot, which is what reads --stats-path and
	# --settings-path, so until M29 every match it rode was counted in the real practice record. Its
	# own files under user://tests/ instead.
	NetClock.requested_stats_path = "user://tests/purse-progression.json"
	NetClock.requested_settings_path = "user://tests/purse-settings.json"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--timeout="):
			_timeout_sec = int(arg.split("=", true, 1)[1])
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000

	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 2, 2, "dummy")
	rules.carry = true
	rules.crowd = MatchRules.CROWD_NONE
	rules.chair_bots[A2] = "dummy"
	rules.chair_bots[B1] = "dummy"
	rules.chair_bots[B2] = "dummy"
	rules.gear[A1] = ["chamber", "hair_trigger", "quick_bolt", "steady"]
	rules.horse_gear[RailsPath.LANE_A] = ["destrier"]
	rules.carried[A1] = 1
	rules.dressings[A1] = 1
	rules.gear[B1] = ["breastplate", "buckler", "great_helm", "iron_will"]
	rules.horse_gear[RailsPath.LANE_B] = ["warhorse"]
	rules.remounts[B2] = 1
	NetClock.request_host(NetTransport.DEFAULT_PORT + 84, 4, null, true, rules)
	NetClock.requested_devices = [{"kind": InputDevice.Kind.KEYBOARD, "pad": 0}]
	NetClock.requested_loadouts = []
	NetClock.requested_volume = 0.0

	_arena = ARENA.instantiate()
	_sim = _arena.get_node("MatchSim") as MatchSim
	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.match_ended.connect(_on_match_ended)
	_sim.shot_resolved.connect(_on_shot)
	_sim.round_started.connect(_on_round_started)
	add_child(_arena)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	if _sim.local_rider != null:
		_on_local_rider_assigned(_sim.local_rider, 0)


func _on_local_rider_assigned(rider: Rider, slot: int) -> void:
	if slot != 0:
		return
	_rider = rider
	var hands := rider.get_node_or_null("LocalPlayer1")
	if hands != null:
		rider.remove_child(hands)
		hands.queue_free()
	_sim.set_local_ready(true, 0)


func _on_round_started(number: int) -> void:
	_round = number
	print("PURSE round %d · A1 wounds %d · dressings used %d" % [number, _rider.wounds() if _rider != null else -1,
		_rider.dressings_used if _rider != null else -1])
	if number == 2 and _rider != null:
		# Rode into round 1 with a wound and won it alive: the Field dressing mends it at the boundary.
		_dressed = _rider.wounds() == 0 and _rider.dressings_used == 1


func _on_before_tick_loop() -> void:
	if _rider == null or _done:
		return
	var tick := NetworkTime.tick
	if _started_tick < 0:
		_started_tick = tick
	var mount := _rider.mount
	# The charge's speed, not the turnaround's haul back to the line.
	var phase := _sim.flow.phase_at(tick)
	if phase == RoundFlow.PHASE_CHARGE or phase == RoundFlow.PHASE_CROSS:
		_top_speed = maxf(_top_speed, mount.speed)
	if _chamber_seen < 0 and _sim.flow.phase_at(tick) == RoundFlow.PHASE_CHARGE:
		_chamber_seen = mount.rifle.ammo
	# The bolt, measured: from the scope coming down after a shot to the bolt being clear.
	if _bolt_from >= 0 and _bolt_ticks < 0 and _rider.bolt_clear_at(tick) and not _rider.spent_and_scoped():
		_bolt_ticks = tick - _bolt_from
	_drive(_rider, tick)


func _target() -> Array:
	if _goal < _goals.size():
		return _goals[_goal]
	# Past the list: whoever across is still up, by the head, until the match is won.
	for chair: int in [B1, B2]:
		var r := _sim.rider_for_target(chair)
		if r != null and r.is_alive():
			return ["finish", chair, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_KILL]
	return ["finish", B1, Hitboxes.HEAD_CENTRE, Damage.OUTCOME_KILL]


func _drive(rider: Rider, tick: int) -> void:
	rider.input.throttle = 1.0
	rider.input.strafe = 0.0
	rider.input.lean = 0.0
	var goal := _target()
	var target := _sim.rider_for_target(int(goal[1]))
	if target != null:
		var aim := _assist.aim_from(rider.mount.heading,
			_led(rider) * rider.sight_offset_at(tick), _led(target) * (goal[2] as Vector3))
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y
	var position := (tick - _started_tick) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	if position == 0 and _bolt_from < 0 and rider.rifle.last_shot_tick > 0:
		_bolt_from = tick
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	var waiting := int(goal[1]) == B2 and target != null and not target.is_alive()
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M and not waiting:
		_sim.fire(rider)


func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	var pose := Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)
	return pose * Transform3D(Basis(), rider.seat_offset_at(NetworkTime.tick))


func _on_shot(shot: Dictionary) -> void:
	if String(shot.get("reject", "")) != "" or int(shot.get("lane", -1)) != RailsPath.LANE_A:
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	var chair := Hitboxes.target_id(int(shot.get("target", -1)), int(shot.get("seat", -1))) \
		if int(shot.get("target", -1)) >= 0 and int(shot.get("seat", -1)) >= 0 else -1
	var goal := _target()
	print("PURSE shot round %d goal '%s' -> %s on chair %d" % [_round, goal[0], Damage.outcome_name(outcome), chair])
	_seen[outcome] = int(_seen.get(outcome, 0)) + 1
	if outcome == Damage.OUTCOME_KILL and chair == B2:
		_second_kills += 1
	if _goal >= _goals.size():
		return
	# A goal further down the list can land early - a round fired at the primary's chest meets the
	# remounted second first - so any goal not yet met is settled by its own outcome, and the list
	# moves past whatever is done. The second's two deaths are told apart by count.
	for i in range(_goal, _goals.size()):
		var g: Array = _goals[i]
		if _met.has(i) or outcome != int(g[3]) or chair != int(g[1]):
			continue
		if chair == B2 and i == 5 and _second_kills < 2:
			continue
		if chair == B2 and i == 0 and _second_kills != 1:
			continue
		_met[i] = true
		print("PURSE ok   %s" % g[0])
		if i == 0:
			var second := _sim.rider_for_target(B2)
			_remount_gap = second.remount_tick - second.death_tick if second.remount_tick >= 0 else -1
		break
	while _goal < _goals.size() and _met.has(_goal):
		_goal += 1


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		print("PURSE FAIL the match did not finish inside %ds (goal %d of %d)" % [_timeout_sec, _goal, _goals.size()])
		_problems += 1
		_report()
		_finish()


func _on_match_ended(_winner: int, _wins: Dictionary) -> void:
	await get_tree().create_timer(0.4).timeout
	_report()
	_finish()


func _report() -> void:
	_want(_goal >= _goals.size(), "only %d of %d goals landed" % [_goal, _goals.size()])
	var plain := _rider.rifle.bolt_ticks(1)
	var geared := _rider.rifle.bolt_ticks(1, _rider.mods)
	print("PURSE chamber at the first charge %d (a full chamber is %d)" % [_chamber_seen, MatchRules.STANDARD_ROUNDS])
	_want(_chamber_seen == MatchRules.STANDARD_ROUNDS + 1, "Bigger chamber did not add a round")
	print("PURSE bolt %d ticks measured · %d geared · %d plain" % [_bolt_ticks, geared, plain])
	_want(geared == roundi(float(plain) * Gear.QUICK_BOLT_SCALE), "Quick bolt is not three quarters of the bolt")
	_want(_bolt_ticks > 0 and absi(_bolt_ticks - geared) <= 3, "the bolt measured %d ticks, not %d" % [_bolt_ticks, geared])
	var tick := NetworkTime.tick
	var with_gear := _rider.rifle.total_sway_scale(1.0, 15.0, _rider.tuning, tick, 1, -1, _rider.mods, 500.0)
	var without := _rider.rifle.total_sway_scale(1.0, 15.0, _rider.tuning, tick, 1, -1)
	print("PURSE sway with a wound %.3f geared · %.3f plain" % [with_gear, without])
	_want(is_equal_approx(with_gear / without, Gear.STEADY_SWAY * (1.0 + 0.3) / (1.0 + 0.6)),
		"Steady hands is not what it says")
	var late := RIFLE.snap_end_seconds() + 0.03
	print("PURSE snap at %.0f ms: geared %s · plain %s" % [late * 1000.0, _rider.rifle.in_snap_window(late, _rider.mods),
		_rider.rifle.in_snap_window(late)])
	_want(_rider.rifle.in_snap_window(late, _rider.mods) and not _rider.rifle.in_snap_window(late),
		"Hair trigger did not widen the window")
	print("PURSE top speed %.2f m/s against a plain horse's %.2f" % [_top_speed, _rider.tuning.max_speed])
	_want(_top_speed > _rider.tuning.max_speed * 1.02, "the Destrier ran no faster than a plain horse")
	print("PURSE remount after %d ticks (%d wanted)" % [_remount_gap, roundi(Gear.REMOUNT_SECONDS * NetworkTime.tickrate)])
	_want(_remount_gap == roundi(Gear.REMOUNT_SECONDS * NetworkTime.tickrate), "the second did not remount on time")
	_want(_dressed, "the Field dressing did not mend the carried wound at round 2")
	var b_mount := _sim.mount_for_lane(RailsPath.LANE_B)
	_want(b_mount.horse_mods.has(Gear.WARHORSE) and _rider.mount.horse_mods.has(Gear.DESTRIER),
		"the horses did not carry their gear")
	print("PURSE outcomes %s" % JSON.stringify(_seen))


func _want(ok: bool, complaint: String) -> void:
	if ok:
		return
	print("PURSE FAIL %s" % complaint)
	_problems += 1


func _finish() -> void:
	if _done:
		return
	_done = true
	print("PURSE problems=%d" % _problems)
	print("PURSE %s" % ("PASS" if _problems == 0 else "FAIL"))
	NetClock.close()
	get_tree().quit(1 if _problems > 0 else 0)
