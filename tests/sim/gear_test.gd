extends GdUnitTestSuite
## The Long Road's gear in the lists (M22, docs/DESIGN.md "The purse" and "Settled at Start M22"):
## every piece measured against a chair with none, as arithmetic, so the purse check's riding only
## has to prove the path from the rules to the rider.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _rails: RailsPath
var _flow: RoundFlow
var _rifle: RifleTuning


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	_rifle = RifleTuning.new()


func _mount(lane: int) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, RiderTuning.new(), _rifle, RoundTuning.new(), _flow)
	add_child(mount)
	for rider: Rider in mount.seats():
		rider.peer_id = 1
	return mount


func _mods(ids: Array) -> Gear.Mods:
	return Gear.rider_mods(ids)


# --- The numbers ---

func test_nothing_is_the_plain_product() -> void:
	var r := auto_free(Rifle.new()) as Rifle
	r.configure(RailsPath.LANE_A, _rifle)
	assert_int(r.bolt_ticks(0, Gear.NONE)).is_equal(r.bolt_ticks(0))
	assert_float(r.total_sway_scale(1.0, 10.0, RiderTuning.new(), 100, 1, -1, Gear.NONE, 500.0)) \
		.is_equal_approx(r.total_sway_scale(1.0, 10.0, RiderTuning.new(), 100, 1, -1), 0.0001)
	assert_bool(r.in_snap_window(0.19, Gear.NONE)).is_equal(r.in_snap_window(0.19))


func test_quick_bolt_and_rusted_bolt_move_the_cycle() -> void:
	var r := auto_free(Rifle.new()) as Rifle
	r.configure(RailsPath.LANE_A, _rifle)
	var plain := r.bolt_ticks(0)
	assert_int(r.bolt_ticks(0, _mods([Gear.QUICK_BOLT]))).is_equal(roundi(plain * 0.75))
	assert_int(r.bolt_ticks(0, _mods([Gear.RUSTED_BOLT]))).is_equal(roundi(plain * 1.25))
	assert_int(r.bolt_ticks(0, _mods([Gear.QUICK_BOLT, Gear.RUSTED_BOLT]))).is_equal(roundi(plain * 0.75 * 1.25))


func test_steady_hands_eases_sway_and_halves_what_a_wound_adds() -> void:
	var r := auto_free(Rifle.new()) as Rifle
	r.configure(RailsPath.LANE_A, _rifle)
	var t := RiderTuning.new()
	var plain0 := r.total_sway_scale(1.0, 10.0, t, 100, 0)
	var plain1 := r.total_sway_scale(1.0, 10.0, t, 100, 1)
	var steady0 := r.total_sway_scale(1.0, 10.0, t, 100, 0, -1, _mods([Gear.STEADY]))
	var steady1 := r.total_sway_scale(1.0, 10.0, t, 100, 1, -1, _mods([Gear.STEADY]))
	assert_float(steady0).is_equal_approx(plain0 * Gear.STEADY_SWAY, 0.0001)
	# A wound adds +60% plain and +30% steady.
	assert_float(plain1 / plain0).is_equal_approx(1.0 + _rifle.wound_sway_bonus, 0.0001)
	assert_float(steady1 / steady0).is_equal_approx(1.0 + _rifle.wound_sway_bonus * 0.5, 0.0001)
	var palsy := r.total_sway_scale(1.0, 10.0, t, 100, 0, -1, _mods([Gear.PALSY]))
	assert_float(palsy).is_equal_approx(plain0 * Gear.PALSY_SWAY, 0.0001)


func test_hair_trigger_widens_the_window_and_long_glass_narrows_it() -> void:
	var r := auto_free(Rifle.new()) as Rifle
	r.configure(RailsPath.LANE_A, _rifle)
	var start := _rifle.snap_start_seconds()
	var end := _rifle.snap_end_seconds()
	var hair := _mods([Gear.HAIR_TRIGGER])
	var glass := _mods([Gear.LONG_GLASS])
	assert_bool(r.in_snap_window(end + 0.03)).is_false()
	assert_bool(r.in_snap_window(end + 0.03, hair)).is_true()
	assert_bool(r.in_snap_window(start - 0.015, hair)).is_true()
	assert_bool(r.in_snap_window(start + 0.01, glass)).is_false()
	assert_bool(r.in_snap_window(end - 0.02, glass)).is_false()
	assert_bool(r.in_snap_window((start + end) * 0.5, glass)).is_true()
	# The cone closes where the window opens, and the sway starts where it ends.
	assert_float(r.cone_deg(start - 0.015, hair)).is_equal(0.0)
	assert_float(r.sway_scale(end + 0.03, hair)).is_equal(0.0)


func test_long_glass_eases_sway_further_out_only() -> void:
	var m := _mods([Gear.LONG_GLASS])
	assert_float(m.sway_at(500.0)).is_equal_approx(Gear.LONG_GLASS_FAR_SWAY, 0.0001)
	assert_float(m.sway_at(140.0)).is_equal_approx(1.0, 0.0001)
	assert_float(m.sway_at(290.0)).is_between(Gear.LONG_GLASS_FAR_SWAY, 1.0)


func test_chamber_gear_raises_a_full_chamber_to_the_cap_and_no_further() -> void:
	var fixed := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS)
	assert_int(fixed.full_chamber(5, 7, _mods([Gear.CHAMBER]).chamber)).is_equal(6)
	assert_int(fixed.full_chamber(5, 7, _mods([Gear.CHAMBER, Gear.GLASS_CANNON]).chamber)).is_equal(7)
	assert_int(fixed.full_chamber(5, 7, _mods([Gear.TWIN_CHAMBER, Gear.CHAMBER]).chamber)).is_equal(7)
	assert_array(fixed.pass_start_supply(0, 1)).is_equal([6, true])
	var carry := MatchRules.of(MatchRules.AmmoMode.DRIP_CARRY)
	assert_array(carry.pass_start_supply(0, 1)).is_equal([1, false])
	assert_array(carry.pass_start_supply(0)).is_equal([0, false])
	assert_int(carry.full_chamber(5, 7, 2)).is_equal(7)


func test_horse_gear_speeds_and_lames() -> void:
	var t := RiderTuning.new()
	var destrier := Gear.horse_mods([Gear.DESTRIER])
	var courser := Gear.horse_mods([Gear.COURSER])
	var warhorse := Gear.horse_mods([Gear.WARHORSE])
	assert_float(destrier.speed).is_greater(1.0)
	assert_float(courser.speed).is_greater(destrier.speed)
	var plain_hit := 1.0 - t.horse_scale(1)
	assert_float(1.0 - t.horse_scale(1, destrier.lame)).is_equal_approx(plain_hit * Gear.DESTRIER_LAME, 0.0001)
	assert_float(1.0 - t.horse_scale(1, courser.lame)).is_equal_approx(plain_hit * 2.0, 0.0001)
	assert_float(t.horse_scale(3, warhorse.lame)).is_equal(1.0)
	# The floor still holds a Courser up.
	assert_float(t.horse_scale(3, courser.lame)).is_equal_approx(1.0 - t.horse_penalty_floor, 0.0001)


# --- What a hit does ---

func test_the_damage_table_with_gear() -> void:
	var g := Damage.Guard.new()
	g.helm = true
	assert_int(Damage.outcome_with(Hitboxes.ZONE_HEAD, 0, true, g)).is_equal(Damage.OUTCOME_HELM)
	g = Damage.Guard.new()
	g.breastplate = true
	g.glass = true
	# The plate takes the hit before the glass cannon can make it lethal.
	assert_int(Damage.outcome_with(Hitboxes.ZONE_TORSO, 0, true, g)).is_equal(Damage.OUTCOME_BREASTPLATE)
	g.breastplate = false
	assert_int(Damage.outcome_with(Hitboxes.ZONE_TORSO, 0, true, g)).is_equal(Damage.OUTCOME_KILL)
	g = Damage.Guard.new()
	g.heavy = true
	assert_int(Damage.outcome_with(Hitboxes.ZONE_TORSO, 1, true, g)).is_equal(Damage.OUTCOME_HEAVY)
	g = Damage.Guard.new()
	g.iron_will = true
	assert_int(Damage.outcome_with(Hitboxes.ZONE_HEAD, 0, true, g)).is_equal(Damage.OUTCOME_IRON_WILL)
	assert_int(Damage.outcome_with(Hitboxes.ZONE_TORSO, 1, true, g)).is_equal(Damage.OUTCOME_IRON_WILL)
	assert_int(Damage.outcome_with(Hitboxes.ZONE_LIMB, 0, true, g)).is_equal(Damage.OUTCOME_GRAZE)
	# No gear: the table it always was.
	assert_int(Damage.outcome_with(Hitboxes.ZONE_TORSO, 0, true, null)).is_equal(Damage.OUTCOME_WOUND)
	assert_int(Damage.outcome_with(Hitboxes.ZONE_HEAD, 0, false, g)).is_equal(Damage.OUTCOME_NONE)


func test_a_guard_is_spent_once_a_joust() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	rider.mods = _mods([Gear.GREAT_HELM, Gear.BREASTPLATE, Gear.HEAVY_PLATE])
	var g := MatchSim.guard_of(rider)
	assert_bool(g.helm and g.breastplate and g.heavy).is_true()
	rider.helm_tick = 100
	rider.breastplate_tick = 110
	rider.heavy_tick = 120
	g = MatchSim.guard_of(rider)
	assert_bool(g.helm or g.breastplate or g.heavy).is_false()
	# The next round: heavy plate's graze is back, the joust's are not.
	MatchSim.carry_condition(mount)
	g = MatchSim.guard_of(rider)
	assert_bool(g.heavy).is_true()
	assert_bool(g.helm or g.breastplate).is_false()
	rider.clear_joust()
	assert_bool(MatchSim.guard_of(rider).helm).is_true()


# --- Remount ---

func test_a_remounted_second_is_down_then_back_fresh_with_a_whole_plate() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.take_wound(100)
	second.break_shield(90)
	second.take_wound(200)
	second.die(200)
	second.remount(200, 180)
	assert_bool(second.is_alive_at(199)).is_true()
	assert_bool(second.is_alive_at(200)).is_false()
	assert_bool(second.remounting_at(300)).is_true()
	assert_bool(second.is_alive_at(380)).is_true()
	assert_int(second.wounds_at(380)).is_equal(0)
	assert_int(second.wounds_at(150)).is_equal(1)
	assert_bool(second.shield_intact_at(150)).is_false()
	assert_bool(second.shield_intact_at(380)).is_true()
	# Hit again after the remount: the new plate goes, then the rider for good.
	second.break_shield(400)
	assert_bool(second.shield_intact_at(399)).is_true()
	assert_bool(second.shield_intact_at(400)).is_false()
	second.take_wound(500)
	second.die(500)
	assert_bool(second.is_alive_at(499)).is_true()
	assert_bool(second.is_alive_at(500)).is_false()
	assert_int(second.remounts_used).is_equal(1)


func test_a_remount_lands_once_and_the_boundary_keeps_only_what_came_after() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.take_wound(100)
	second.die(100)
	second.remount(100, 180)
	second.remount(100, 180)
	assert_int(second.remount_tick).is_equal(280)
	assert_int(second.remounts_used).is_equal(1)
	second.take_wound(300)
	MatchSim.carry_condition(mount)
	assert_int(second.death_tick).is_equal(-1)
	assert_int(second.remount_tick).is_equal(-1)
	assert_int(second.wounds()).is_equal(1)


func test_a_field_dressing_mends_a_wound_at_the_boundary() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var rules := MatchRules.new()
	rules.carry = true
	rules.dressings[primary.target_id()] = 1
	primary.take_wound(100)
	MatchSim.carry_condition(mount, rules)
	assert_int(primary.wounds()).is_equal(0)
	assert_int(primary.dressings_used).is_equal(1)
	primary.take_wound(400)
	MatchSim.carry_condition(mount, rules)
	assert_int(primary.wounds()).is_equal(1)


# --- The Buckler ---

func test_the_buckler_is_up_only_with_the_scope_down_and_stops_a_chest_shot() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	assert_bool(primary.buckler_up_at(10)).is_false()
	primary.mods = _mods([Gear.BUCKLER])
	assert_bool(primary.buckler_up_at(10)).is_true()
	primary.scope_time = 0.2
	assert_bool(primary.buckler_up_at(10)).is_false()
	primary.scope_time = 0.0
	primary.break_shield(20)
	assert_bool(primary.buckler_up_at(19)).is_true()
	assert_bool(primary.buckler_up_at(20)).is_false()
	# A level shot at the chest from ahead meets the plate before the body.
	var pose := Transform3D.IDENTITY
	var best := Hitboxes.Hit.new()
	best.distance = 1000.0
	var origin := Vector3(0.0, Hitboxes.CHEST_POINT.y, -200.0)
	var dir := Vector3(0.0, 0.0, 1.0)
	Hitboxes.consider_buckler(best, origin, dir, pose, RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY, 0.0)
	Hitboxes.consider_seat(best, origin, dir, pose, RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY, Vector3.ZERO)
	assert_int(best.zone).is_equal(Hitboxes.ZONE_SHIELD)
	# The head is left bare.
	best = Hitboxes.Hit.new()
	best.distance = 1000.0
	origin = Vector3(0.0, Hitboxes.HEAD_CENTRE.y, -200.0)
	Hitboxes.consider_buckler(best, origin, dir, pose, RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY, 0.0)
	Hitboxes.consider_seat(best, origin, dir, pose, RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY, Vector3.ZERO)
	assert_int(best.zone).is_equal(Hitboxes.ZONE_HEAD)


# --- The rules ---

func test_the_rules_carry_gear_and_leave_a_plain_match_as_it_was() -> void:
	var plain := MatchRules.new()
	assert_bool(plain.to_dict().has("gear")).is_false()
	var rules := MatchRules.new()
	rules.gear[0] = ["steady", "buckler", "nonsense"]
	rules.horse_gear[RailsPath.LANE_B] = ["warhorse"]
	rules.remounts[1] = 2
	rules.dressings[0] = 1
	var back := MatchRules.from_dict(JSON.parse_string(JSON.stringify(rules.to_dict())))
	assert_array(back.gear[0]).is_equal(["buckler", "steady"])
	assert_array(back.horse_gear[RailsPath.LANE_B]).is_equal(["warhorse"])
	assert_int(back.remounts_for(1)).is_equal(2)
	assert_int(back.dressings_for(0)).is_equal(1)
	assert_bool(back.gear_for(0).has(Gear.STEADY)).is_true()
	assert_bool(back.gear_for(2).is_plain()).is_true()


func test_the_snapshot_carries_a_remount_and_the_spent_guards() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.take_wound(100)
	second.die(100)
	second.remount(100, 180)
	second.helm_tick = 50
	var snap := MatchState.SeatSnapshot.of(second, Hitboxes.SEAT_SECOND)
	var back := MatchState.SeatSnapshot.from_dict(JSON.parse_string(JSON.stringify(snap.to_dict())))
	var other := _mount(RailsPath.LANE_B).seat_at(Hitboxes.SEAT_SECOND) as Rider
	back.apply_to(other)
	assert_int(other.remount_tick).is_equal(280)
	assert_int(other.remounts_used).is_equal(1)
	assert_int(other.helm_tick).is_equal(50)
	# A rider with nothing spent writes nothing new.
	var plain := MatchState.SeatSnapshot.of(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider, 0)
	assert_bool(plain.to_dict().has("gear")).is_false()


func test_the_killcam_replays_a_remount_as_the_match_drew_it() -> void:
	var live := _mount(RailsPath.LANE_B).seat_at(Hitboxes.SEAT_SECOND) as Rider
	live.take_wound(100)
	live.die(100)
	live.remount(100, 180)
	live.mods = _mods([Gear.GREAT_HELM])
	var ghost := _mount(RailsPath.LANE_A).seat_at(Hitboxes.SEAT_SECOND) as Rider
	# Killed for good at 500, after the remount at 280: the ghost falls, rises, and falls again.
	Killcam.mark_seat(ghost, live, true, 500)
	assert_bool(ghost.is_alive_at(99)).is_true()
	assert_bool(ghost.is_alive_at(150)).is_false()
	assert_bool(ghost.is_alive_at(400)).is_true()
	assert_bool(ghost.is_alive_at(500)).is_false()
	assert_bool(ghost.mods.has(Gear.GREAT_HELM)).is_true()
	# A plain victim dies on the shot, as before.
	var plain := _mount(RailsPath.LANE_B).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var ghost2 := _mount(RailsPath.LANE_A).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	Killcam.mark_seat(ghost2, plain, true, 300)
	assert_bool(ghost2.is_alive_at(299)).is_true()
	assert_bool(ghost2.is_alive_at(300)).is_false()
