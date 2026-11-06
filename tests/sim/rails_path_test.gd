extends GdUnitTestSuite
## The lane geometry, which the rest of the sim trusts without re-deriving.
##
## Worth testing on its own because the whole design rests on one claim that is
## easy to get backwards: both riders keep the tilt barrier on their left, which
## is what makes them pass left shoulder to left shoulder (docs/DESIGN.md, "Lane
## geometry"). Get the sign wrong on one lane and the duel still runs, but the
## riders pass on the wrong side and the barrier stops being cover.

const LANE_LENGTH := 700.0
const LANE_WIDTH := 12.0

var _rails: RailsPath


func before_test() -> void:
	var layout := ArenaLayout.new()
	layout.lane_length = LANE_LENGTH
	layout.lane_width = LANE_WIDTH
	layout.rider_clearance = 0.9
	layout.start_lateral = 2.0
	layout.pass_separations = PackedFloat32Array([500.0, 380.0, 280.0, 200.0, 140.0])
	_rails = RailsPath.with_layout(layout)


func test_lanes_sit_on_opposite_sides_of_the_tilt() -> void:
	var a := _rails.position_at(RailsPath.LANE_A, 0.0, 2.0)
	var b := _rails.position_at(RailsPath.LANE_B, 0.0, 2.0)
	assert_float(a.x).is_less(0.0)
	assert_float(b.x).is_greater(0.0)
	# Mirror images: one set of numbers describes both lanes.
	assert_float(a.x).is_equal_approx(-b.x, 0.0001)


func test_each_rider_keeps_the_tilt_on_its_left() -> void:
	# The claim the whole lane geometry rests on. Left is up x forward, and the
	# tilt is the plane x = 0, so a rider is correct when the tilt lies to its
	# left - that is, when moving from the rider toward x = 0 is a move to the
	# left.
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var where := _rails.position_at(lane, 100.0, 2.0)
		var yaw := _rails.heading_yaw(lane)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0))
		var left := basis * Vector3.LEFT
		var toward_tilt := (Vector3(0.0, where.y, where.z) - where).normalized()
		assert_float(left.dot(toward_tilt)).is_greater(0.99)


func test_lanes_ride_toward_each_other() -> void:
	# Lane A rides toward +Z from the -Z end, lane B the other way, so the gap
	# between them closes as both distances grow.
	var a_start := _rails.position_at(RailsPath.LANE_A, 0.0, 2.0)
	var a_later := _rails.position_at(RailsPath.LANE_A, 100.0, 2.0)
	var b_start := _rails.position_at(RailsPath.LANE_B, 0.0, 2.0)
	var b_later := _rails.position_at(RailsPath.LANE_B, 100.0, 2.0)
	assert_float(a_later.z).is_greater(a_start.z)
	assert_float(b_later.z).is_less(b_start.z)
	assert_float(absf(a_later.z - b_later.z)).is_less(absf(a_start.z - b_start.z))


func test_riders_start_the_requested_distance_apart() -> void:
	for separation: float in [500.0, 380.0, 280.0, 200.0, 140.0]:
		var d := _rails.start_distance(separation)
		# Both lanes start at the same distance by symmetry, so the gap is what
		# is left of the lane between them.
		assert_float(_rails.separation_between(d, d)).is_equal_approx(separation, 0.0001)
		# And they are actually that far apart in space.
		var a := _rails.position_at(RailsPath.LANE_A, d, 2.0)
		var b := _rails.position_at(RailsPath.LANE_B, d, 2.0)
		assert_float(absf(a.z - b.z)).is_equal_approx(separation, 0.0001)


func test_separation_goes_negative_after_the_crossing() -> void:
	# What the CROSS and TURN phases key off in M3.
	var meeting := LANE_LENGTH * 0.5
	assert_float(_rails.separation_between(meeting, meeting)).is_equal_approx(0.0, 0.0001)
	assert_float(_rails.separation_between(meeting + 20.0, meeting)).is_less(0.0)


func test_lateral_is_clamped_to_the_lane() -> void:
	# Never inside the rider's own clearance from the tilt, never past the rail.
	assert_float(_rails.clamp_lateral(0.0)).is_equal_approx(0.9, 0.0001)
	assert_float(_rails.clamp_lateral(-5.0)).is_equal_approx(0.9, 0.0001)
	assert_float(_rails.clamp_lateral(999.0)).is_equal_approx(LANE_WIDTH, 0.0001)
	assert_float(_rails.clamp_lateral(6.0)).is_equal_approx(6.0, 0.0001)


func test_distance_is_clamped_to_the_rail() -> void:
	assert_float(_rails.clamp_distance(-1.0)).is_equal_approx(0.0, 0.0001)
	assert_float(_rails.clamp_distance(LANE_LENGTH + 50.0)).is_equal_approx(LANE_LENGTH, 0.0001)


func test_pass_separations_descend_and_then_hold() -> void:
	# docs/DESIGN.md: passes close 500 -> 140, and pass 6 and beyond stay at
	# 140 m, which is what guarantees a round resolves with no draw.
	var layout := _rails.layout
	var previous := INF
	for i in range(5):
		var separation := layout.separation_for_pass(i)
		assert_float(separation).is_less(previous)
		previous = separation
	assert_float(layout.separation_for_pass(5)).is_equal_approx(140.0, 0.0001)
	assert_float(layout.separation_for_pass(99)).is_equal_approx(140.0, 0.0001)


func test_opposing_lane_is_the_other_one() -> void:
	assert_int(RailsPath.opposing_lane(RailsPath.LANE_A)).is_equal(RailsPath.LANE_B)
	assert_int(RailsPath.opposing_lane(RailsPath.LANE_B)).is_equal(RailsPath.LANE_A)
