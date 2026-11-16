extends GdUnitTestSuite
## Carried condition (M21, docs/DESIGN.md "Carried condition is a rule"): on the Long Road a rider
## who lives keeps their wounds into the next round, and a death freshens the fallen rider and the
## horse they fell from (decided at Start M21). Everywhere else every round starts clean, as it
## always has.
##
## [b]The boundary is derived on every peer[/b], so the rule is a pure function of a mount's
## ticks: [method MatchSim.carry_condition] is static, and is what every peer applies.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _rails: RailsPath
var _flow: RoundFlow


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)


func _mount(lane: int) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, RiderTuning.new(), RifleTuning.new(), RoundTuning.new(), _flow)
	add_child(mount)
	return mount


func test_a_living_rider_keeps_their_wound_and_the_horse_its_hits() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	primary.take_wound(100)
	primary.take_graze(110)
	second.break_shield(120)
	mount.take_horse_hit(130)
	MatchSim.carry_condition(mount)
	assert_int(primary.wounds()).is_equal(1)
	assert_int(mount.horse_hits()).is_equal(1)
	# The graze's spike and the plate are the round's.
	assert_int(primary.graze_tick).is_equal(-1)
	assert_int(second.shield_broken_tick).is_equal(-1)


func test_a_death_freshens_the_fallen_and_their_horse_but_not_the_survivor() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	primary.take_wound(100)
	second.take_wound(105)
	second.die(140)
	mount.take_horse_hit(130)
	MatchSim.carry_condition(mount)
	assert_int(primary.wounds()).is_equal(1)
	assert_bool(second.is_alive()).is_true()
	assert_int(second.wounds()).is_equal(0)
	assert_int(mount.horse_hits()).is_equal(0)


func test_round_one_brings_what_the_rules_say_and_nothing_without_them() -> void:
	var sim := auto_free(MatchSim.new()) as MatchSim
	var mount := _mount(RailsPath.LANE_A)
	sim.rules = MatchRules.new()
	sim.rules.carry = true
	sim.rules.carried[Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)] = 1
	sim.rules.carried_horse[RailsPath.LANE_A] = 2
	sim.bring_condition(mount, 600)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	assert_int(primary.wounds_at(600)).is_equal(1)
	assert_int(primary.wounds_at(599)).is_equal(0)
	assert_int(mount.horse_hits_at(600)).is_equal(2)
	assert_int((mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).wounds()).is_equal(0)
	var other := _mount(RailsPath.LANE_B)
	sim.bring_condition(other, 600)
	assert_int(other.horse_hits()).is_equal(0)
	assert_int((other.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).wounds()).is_equal(0)


func test_a_carried_wound_makes_the_next_torso_hit_a_kill() -> void:
	# A second wound kills (M3), so a rider who rides in wounded is one chest hit from falling.
	assert_int(Damage.outcome(Hitboxes.ZONE_TORSO, 1, true)).is_equal(Damage.OUTCOME_KILL)
	assert_int(Damage.outcome(Hitboxes.ZONE_TORSO, 0, true)).is_equal(Damage.OUTCOME_WOUND)


func test_rules_before_the_road_carry_nothing() -> void:
	var d := MatchRules.new().to_dict()
	for key: String in ["carry", "carried", "carried_horse", "crowd_scale", "place"]:
		assert_bool(d.has(key)).is_false()
	assert_bool(MatchRules.from_dict(d).carry).is_false()
