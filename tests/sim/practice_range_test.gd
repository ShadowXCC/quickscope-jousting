extends GdUnitTestSuite
## The standing dummies (M7): the zeroing half of practice.
##
## Three claims, and each of them is a way the feature could be quietly useless:
##
## [br]- A dummy named 380 m [b]stands 380 m away[/b] from the mark a rider holds
##   at the start of a round. If it does not, it is teaching the wrong number,
##   and nobody would notice until they tried the same shot in a duel.
## [br]- It is [b]shaped like a rider[/b]: the same head, chest and arms, with
##   the same zones, because the whole point is that "head at 280 m" means on the
##   range what it means in a match.
## [br]- It [b]cannot change a duel[/b]. The dummies are in the shot path
##   whenever the rule is on, so if one stood anywhere a rider rides or anywhere
##   a shot at an enemy passes, switching practice on would change who wins.

const TICK := 1.0 / 60.0

var _layout: ArenaLayout
var _rails: RailsPath
var _range: PracticeRange


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_range = PracticeRange.from_layout(_layout)


## The longest separation on the ladder, which is where a round starts from.
func _longest() -> float:
	var longest := 0.0
	for separation: float in _layout.pass_separations:
		longest = maxf(longest, separation)
	return longest


## Where a rider on [param side] sits at the start of a round.
func _start_mark(side: int) -> Vector3:
	return _rails.position_at(side, _rails.start_distance(_longest()), _layout.start_lateral)


# --- Where they stand ---

func test_there_is_one_dummy_per_pass_on_each_side() -> void:
	assert_int(_range.count()).is_equal(_layout.pass_separations.size() * 2)


func test_every_dummy_stands_at_the_range_it_advertises() -> void:
	# Measured along the arena, which is the number a rider reads: the dummy is
	# off to the side by a few metres, and the straight line to it is a shade
	# longer than its name. That shade is what this bounds.
	for dummy: PracticeRange.Dummy in _range.dummies:
		var from := _start_mark(dummy.side)
		var along := absf(dummy.pose.origin.z - from.z)
		assert_float(along).override_failure_message(
			"the %s dummy stands %.1f m down the arena" % [dummy.describe(), along]) \
			.is_equal_approx(dummy.range_m, 0.01)
		var line := from.distance_to(dummy.pose.origin)
		assert_float(line).override_failure_message(
			"the %s dummy is %.1f m away in a straight line, too far off its name"
			% [dummy.describe(), line]).is_less(dummy.range_m + 1.0)


func test_a_row_on_each_side_so_either_pass_can_be_ranged() -> void:
	# Riders swap sides at every turnaround (RailsPath.side_for), so a single row
	# would be behind the player on half the passes.
	for side: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var found := 0
		for dummy: PracticeRange.Dummy in _range.dummies:
			if dummy.side == side:
				found += 1
		assert_int(found).is_equal(_layout.pass_separations.size())


func test_every_dummy_stands_outside_the_rails() -> void:
	# Which is what makes the range safe to leave switched on: beyond the outer
	# rail is ground nobody rides and no shot at an enemy crosses.
	for dummy: PracticeRange.Dummy in _range.dummies:
		assert_float(absf(dummy.pose.origin.x)).override_failure_message(
			"the %s dummy is inside the lane at x %.2f"
			% [dummy.describe(), dummy.pose.origin.x]).is_greater(_layout.lane_width)
		# On the far side of the tilt from the rider whose row it is, never
		# across the barrier: a dummy on the wrong side would be read through
		# the thing that is supposed to be cover.
		assert_float(dummy.pose.origin.x * RailsPath.side_x_sign(dummy.side)) \
			.is_greater(0.0)


func test_no_dummy_stands_where_a_rider_could_be() -> void:
	# A weave can take a rider out to the full lane width, and a dummy it rode
	# through would be a glitch rather than a target.
	for dummy: PracticeRange.Dummy in _range.dummies:
		var out := _rails.clamp_lateral(_layout.lane_width)
		for side: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
			for distance: float in [0.0, _layout.lane_length * 0.5, _layout.lane_length]:
				var ridden := _rails.position_at(side, distance, out)
				assert_float(Vector2(ridden.x - dummy.pose.origin.x,
					ridden.z - dummy.pose.origin.z).length()).override_failure_message(
					"the %s dummy stands on ground a rider can reach" % dummy.describe()) \
					.is_greater(1.0)


func test_the_row_follows_the_arena_rather_than_a_coordinate() -> void:
	# Lengthen the lane and the dummies stay at the ranges they are named for,
	# because they are placed by the gap a rider reads and not by a position.
	var longer := ArenaLayout.new()
	longer.lane_length = _layout.lane_length + 300.0
	var moved := PracticeRange.from_layout(longer)
	var rails := RailsPath.with_layout(longer)
	assert_int(moved.count()).is_equal(_range.count())
	for dummy: PracticeRange.Dummy in moved.dummies:
		var from := rails.position_at(dummy.side,
			rails.start_distance(_longest()), longer.start_lateral)
		assert_float(absf(dummy.pose.origin.z - from.z)).is_equal_approx(dummy.range_m, 0.01)


# --- What hitting one means ---

## A shot from the start mark on [param side] at a point on the given dummy.
func _shoot_at(dummy: PracticeRange.Dummy, local: Vector3) -> Hitboxes.Hit:
	var from := _start_mark(dummy.side) + Vector3(0.0, 2.12, 0.0)
	var at: Vector3 = dummy.pose * local
	var hit := Hitboxes.Hit.new()
	hit.distance = 2000.0
	_range.consider(hit, from, (at - from).normalized())
	return Hitboxes.settle(hit, from, (at - from).normalized())


func test_a_dummy_has_a_riders_zones() -> void:
	for dummy: PracticeRange.Dummy in _range.dummies:
		assert_int(_shoot_at(dummy, Hitboxes.HEAD_CENTRE).zone).override_failure_message(
			"the %s dummy's head should be a headshot" % dummy.describe()) \
			.is_equal(Hitboxes.ZONE_HEAD)
		assert_int(_shoot_at(dummy, (Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5).zone) \
			.is_equal(Hitboxes.ZONE_TORSO)
		assert_int(_shoot_at(dummy, ((Hitboxes.ARMS[0][0] as Vector3)
			+ (Hitboxes.ARMS[0][1] as Vector3)) * 0.5).zone).is_equal(Hitboxes.ZONE_LIMB)


func test_a_hit_reports_which_dummy_and_how_far() -> void:
	for i in _range.count():
		var dummy := _range.at(i)
		var hit := _shoot_at(dummy, Hitboxes.HEAD_CENTRE)
		assert_int(hit.dummy).override_failure_message(
			"a hit on dummy %d came back as %d" % [i, hit.dummy]).is_equal(i)
		assert_bool(hit.is_dummy()).is_true()
		# And the range the shot came back with is the range it was taken at, so
		# the number on the post can be checked against the number in the shot.
		assert_float(hit.distance).is_equal_approx(dummy.range_m, 2.0)


func test_a_dummy_is_nobodys_rider_so_it_takes_no_damage() -> void:
	# The whole reason a dummy is not a lane: MatchSim._outcome_for has nothing
	# to apply a hit to, so a zeroing target cannot be killed, wounded or scored.
	var hit := _shoot_at(_range.at(0), Hitboxes.HEAD_CENTRE)
	assert_bool(hit.is_rider()).is_false()
	assert_int(hit.lane).is_equal(-1)
	assert_int(hit.seat).is_equal(-1)


func test_a_miss_carries_no_dummy() -> void:
	var dummy := _range.at(0)
	var from := _start_mark(dummy.side) + Vector3(0.0, 2.12, 0.0)
	var hit := Hitboxes.Hit.new()
	hit.distance = 2000.0
	# Straight up: there is nothing above a dummy's head.
	_range.consider(hit, from, Vector3.UP)
	hit = Hitboxes.settle(hit, from, Vector3.UP)
	assert_bool(hit.is_hit()).is_false()
	assert_int(hit.dummy).is_equal(-1)


func test_a_nearer_rider_wins_over_a_dummy_behind_it() -> void:
	# The dummy index has to be cleared when something nearer takes the hit, or a
	# shot on a rider would come back claiming to be a shot on the range.
	var dummy := _range.at(0)
	var from := _start_mark(dummy.side) + Vector3(0.0, 2.12, 0.0)
	var at: Vector3 = dummy.pose * Hitboxes.HEAD_CENTRE
	var dir := (at - from).normalized()

	var hit := Hitboxes.Hit.new()
	hit.distance = 2000.0
	_range.consider(hit, from, dir)
	assert_int(hit.dummy).is_greater_equal(0)
	# A rider standing between the two, on the same line, half the way there.
	var between := Transform3D(Basis(), from + dir * (from.distance_to(at) * 0.5)
		- Hitboxes.TORSO_A)
	Hitboxes.consider_seat(hit, from, dir, between, RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY)
	hit = Hitboxes.settle(hit, from, dir)
	assert_bool(hit.is_rider()).override_failure_message(
		"the rider in front should take it, got %s" % hit.describe()).is_true()
	assert_int(hit.dummy).override_failure_message(
		"a rider's hit still carried dummy %d" % hit.dummy).is_equal(-1)


func test_an_empty_layout_raises_nothing_rather_than_failing() -> void:
	var bare := ArenaLayout.new()
	bare.pass_separations = PackedFloat32Array()
	assert_int(PracticeRange.from_layout(bare).count()).is_equal(0)
	assert_object(PracticeRange.from_layout(null)).is_not_null()
	assert_int(PracticeRange.from_layout(null).count()).is_equal(0)


func test_the_dummies_sit_above_the_rail_that_stands_in_front_of_them() -> void:
	# They stand behind the outer rail, so the rail must not screen the part of
	# them worth shooting at. The rail is 0.9 m tall; a body starts at 1.72 m.
	var rail_top := 0.0
	for box in StaticWorld.build_boxes(_layout):
		if box.id == StaticWorld.ID_RAIL_LEFT or box.id == StaticWorld.ID_RAIL_RIGHT:
			rail_top = maxf(rail_top, box.centre.y + box.half.y)
	assert_float(rail_top).is_greater(0.0)
	assert_float(Hitboxes.TORSO_A.y).override_failure_message(
		"the rail at %.2f m screens a dummy's chest at %.2f m" % [rail_top, Hitboxes.TORSO_A.y]) \
		.is_greater(rail_top)
