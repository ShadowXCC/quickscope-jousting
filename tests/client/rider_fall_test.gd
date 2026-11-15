extends GdUnitTestSuite
## A dead rider leaving the horse (v0.18.2).
##
## [b]The bug this exists for:[/b] in a 2v2 the survivor reseats into the main
## saddle half a second after the primary dies, and the primary's body stayed
## slumped there, so the two were drawn inside each other. The fall is a pure
## function of the time since the death, so it can be asked directly whether the
## saddle is empty by the time the survivor arrives.

const RESEAT_S := 0.5
## A galloping horse, metres a second, along its own forward.
const GALLOP := 14.0

var _layout: ArenaLayout


func before_test() -> void:
	_layout = ArenaLayout.new()


## A seat on a horse heading somewhere arbitrary, leaning a little: the fall
## must not assume the lane runs along an axis or that the horse is level.
func _seat() -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(0.0, 1.1, 0.12)), Vector3(-3.0, 0.0, 40.0))


func _velocity(seat: Transform3D) -> Vector3:
	var forward := -seat.basis.z
	forward.y = 0.0
	return forward.normalized() * GALLOP


func _hip(at: Transform3D) -> Vector3:
	return at * FigureSpec.RIDER_HIP


func test_the_body_sits_where_it_was_until_it_topples() -> void:
	var seat := _seat()
	var t0 := RiderFall.topple_at(RESEAT_S)
	assert_float(t0).is_less(RESEAT_S)
	for t: float in [0.0, t0 * 0.5, t0]:
		var at := RiderFall.pose(seat, _velocity(seat), 1.0, t, RESEAT_S)
		assert_vector(at.origin).is_equal_approx(seat.origin, Vector3.ONE * 0.0001)


func test_the_saddle_is_empty_before_the_survivor_reseats() -> void:
	# The survivor reseats on the delay and rides on at the horse's speed, so
	# the saddle at time t is where the horse has carried it by then.
	var seat := _seat()
	var v := _velocity(seat)
	for side: float in [1.0, -1.0]:
		var at := RiderFall.pose(seat, v, side, RESEAT_S, RESEAT_S)
		var saddle := _hip(seat) + v * (RESEAT_S - RiderFall.topple_at(RESEAT_S))
		assert_float(_hip(at).distance_to(saddle)) \
			.override_failure_message("side %+.0f: the body is still in the saddle" % side) \
			.is_greater(0.9)


func test_it_lands_on_the_ground_on_the_rolled_side() -> void:
	var seat := _seat()
	var heading := RiderFall.heading_basis(seat.basis)
	for side: float in [1.0, -1.0]:
		var landed := RiderFall.pose(seat, Vector3.ZERO, side, RESEAT_S * RiderFall.LANDED_AT,
			RESEAT_S)
		assert_float(_hip(landed).y).is_equal_approx(RiderFall.REST_HEIGHT, 0.001)
		var across := (_hip(landed) - _hip(seat)).dot(heading.x)
		assert_float(across * side).is_greater(1.0)
		# Lying face down: its head level, its back to the sky.
		assert_float(absf(landed.basis.y.normalized().y)).is_less(0.01)
		assert_float(landed.basis.z.normalized().y).is_greater(0.99)


func test_it_skids_to_a_stop_and_stays_there() -> void:
	var seat := _seat()
	var v := _velocity(seat)
	var settled := RiderFall.pose(seat, v, 1.0, 5.0, RESEAT_S)
	var later := RiderFall.pose(seat, v, 1.0, 50.0, RESEAT_S)
	assert_vector(later.origin).is_equal_approx(settled.origin, Vector3.ONE * 0.0001)
	# It carried the horse's speed through the air and half of it over the skid.
	var t0 := RiderFall.topple_at(RESEAT_S)
	var t1 := RESEAT_S * RiderFall.LANDED_AT
	var along := (_hip(settled) - _hip(seat)).dot(v.normalized())
	assert_float(along).is_equal_approx(GALLOP * (t1 - t0 + RiderFall.SKID_S * 0.5), 0.01)


func test_the_fall_never_jumps() -> void:
	# Drawn at 240 Hz from the death to well after it has stopped, including
	# across the topple and the landing: no step moves the hip further than the
	# horse's speed allows plus the fall itself, and none turns it suddenly.
	var seat := _seat()
	var v := _velocity(seat)
	var step := 1.0 / 240.0
	var last := RiderFall.pose(seat, v, -1.0, 0.0, RESEAT_S)
	var t := step
	while t < 2.5:
		var at := RiderFall.pose(seat, v, -1.0, t, RESEAT_S)
		var moved := _hip(at).distance_to(_hip(last))
		assert_float(moved).override_failure_message("a %.3f m jump at %.3f s" % [moved, t]) \
			.is_less(0.12)
		var turned := at.basis.get_rotation_quaternion().angle_to(
			last.basis.get_rotation_quaternion())
		assert_float(turned).override_failure_message("a %.3f rad turn at %.3f s" % [turned, t]) \
			.is_less(0.1)
		last = at
		t += step


func test_the_slump_eases_in_then_lets_go_before_the_landing() -> void:
	# Held to the ground, the fold pointed the torso into it (the first render).
	var t0 := RiderFall.topple_at(RESEAT_S)
	var t1 := RESEAT_S * RiderFall.LANDED_AT
	assert_float(RiderFall.slump_at(0.0, RESEAT_S)).is_equal_approx(0.0, 0.0001)
	assert_float(RiderFall.slump_at(t0, RESEAT_S)).is_equal_approx(RiderFall.SLUMP, 0.0001)
	assert_float(RiderFall.slump_at(t1, RESEAT_S)).is_equal_approx(0.0, 0.0001)
	assert_float(RiderFall.slump_at(10.0, RESEAT_S)).is_equal_approx(0.0, 0.0001)
	var last := 0.0
	for i in 21:
		var now := RiderFall.slump_at(t0 * float(i) / 20.0, RESEAT_S)
		assert_float(now).is_greater_equal(last)
		last = now
	for i in 21:
		var now := RiderFall.slump_at(t0 + (t1 - t0) * float(i) / 20.0, RESEAT_S)
		assert_float(now).is_less_equal(last + 0.0001)
		last = now


func test_the_slump_leans_toward_the_fall() -> void:
	# Rolling about the mount's forward axis: a positive z leans the head toward
	# -X, which is the tilt.
	assert_float(RiderFall.fold_rotation(RiderFall.SLUMP, 1.0).z).is_less(0.0)
	assert_float(RiderFall.fold_rotation(RiderFall.SLUMP, -1.0).z).is_greater(0.0)


func test_every_peer_rolls_the_same_side() -> void:
	for tick in [0, 1, 977, 123456]:
		for target in 4:
			assert_float(RiderFall.side_for(tick, target, 6.0, _layout)) \
				.is_equal(RiderFall.side_for(tick, target, 6.0, _layout))


func test_both_sides_come_up() -> void:
	var outward := 0
	for tick in 400:
		if RiderFall.side_for(tick * 37 + 1000, tick % 4, 6.0, _layout) > 0.0:
			outward += 1
	assert_int(outward).is_between(120, 280)


func test_a_rider_beside_the_tilt_falls_away_from_it() -> void:
	for tick in 200:
		assert_float(RiderFall.side_for(tick, 0, _layout.start_lateral, _layout)).is_equal(1.0)


func test_a_rider_beside_the_outer_rail_falls_away_from_it() -> void:
	for tick in 200:
		assert_float(RiderFall.side_for(tick, 1, _layout.lane_width - 0.5, _layout)) \
			.is_equal(-1.0)
