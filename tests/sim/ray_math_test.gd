extends GdUnitTestSuite
## The analytic ray tests, against answers worked out by hand.
##
## These are the floor the whole of hit registration stands on: every shot in
## the game is a handful of these calls, and a sign error in one of them is a
## game where some shots silently do not count. So the cases here are the ones
## with arithmetic that can be checked away from the keyboard - a ray down -Z at
## a sphere ten metres away hits at exactly nine - plus the edges that are easy
## to get wrong and impossible to notice: tangents, end caps, parallel rays, and
## an origin already inside the volume.

const FORWARD := Vector3(0.0, 0.0, -1.0)


# --- Sphere ---

func test_sphere_dead_ahead() -> void:
	# Centre 10 m away, radius 1: the near surface is at 9.
	assert_float(RayMath.ray_sphere(Vector3.ZERO, FORWARD, Vector3(0.0, 0.0, -10.0), 1.0)) \
		.is_equal_approx(9.0, 0.0001)


func test_sphere_missed_to_the_side() -> void:
	assert_float(RayMath.ray_sphere(Vector3.ZERO, FORWARD, Vector3(0.0, 5.0, -10.0), 1.0)) \
		.is_equal(RayMath.MISS)


func test_sphere_exactly_tangent_still_counts() -> void:
	# Offset by exactly the radius: one solution, at the centre's range. The
	# graze that decides a duel has to resolve, not fall through the crack
	# between hit and miss.
	assert_float(RayMath.ray_sphere(Vector3.ZERO, FORWARD, Vector3(0.0, 1.0, -10.0), 1.0)) \
		.is_equal_approx(10.0, 0.0001)


func test_sphere_behind_the_ray_is_a_miss() -> void:
	assert_float(RayMath.ray_sphere(Vector3.ZERO, FORWARD, Vector3(0.0, 0.0, 10.0), 1.0)) \
		.is_equal(RayMath.MISS)


func test_an_origin_inside_a_sphere_is_a_hit_at_zero() -> void:
	# Point blank. The crossing at 140 m separation will put a muzzle inside a
	# horse eventually, and the answer has to be "hit, at no range" rather than
	# the distance to the far wall.
	assert_float(RayMath.ray_sphere(Vector3.ZERO, FORWARD, Vector3(0.0, 0.0, -0.5), 1.0)) \
		.is_equal_approx(0.0, 0.0001)


# --- Capsule ---

func test_capsule_through_the_body() -> void:
	# Upright capsule 10 m away, radius 0.5: the cylinder's near surface is 9.5.
	assert_float(RayMath.ray_capsule(Vector3.ZERO, FORWARD,
		Vector3(0.0, -1.0, -10.0), Vector3(0.0, 1.0, -10.0), 0.5)).is_equal_approx(9.5, 0.0001)


func test_capsule_through_an_end_cap() -> void:
	# Capsule lying along the ray: nothing of the cylinder faces us, so this can
	# only be the rounded cap - and if the cap were not tested it would be a
	# miss straight through a target.
	assert_float(RayMath.ray_capsule(Vector3.ZERO, FORWARD,
		Vector3(0.0, 0.0, -10.0), Vector3(0.0, 0.0, -20.0), 0.5)).is_equal_approx(9.5, 0.0001)


func test_capsule_past_the_end_is_a_miss() -> void:
	# The infinite cylinder would be hit here; the capsule must not be.
	assert_float(RayMath.ray_capsule(Vector3.ZERO, FORWARD,
		Vector3(0.0, 2.0, -10.0), Vector3(0.0, 4.0, -10.0), 0.5)).is_equal(RayMath.MISS)


func test_capsule_parallel_and_clear_is_a_miss() -> void:
	# Parallel makes the cylinder quadratic degenerate, so this is the branch
	# that falls back to the caps.
	assert_float(RayMath.ray_capsule(Vector3.ZERO, FORWARD,
		Vector3(0.0, 1.0, -10.0), Vector3(0.0, 1.0, -20.0), 0.5)).is_equal(RayMath.MISS)


func test_an_origin_inside_a_capsule_is_a_hit_at_zero() -> void:
	assert_float(RayMath.ray_capsule(Vector3.ZERO, FORWARD,
		Vector3(0.0, -1.0, 0.0), Vector3(0.0, 1.0, 0.0), 0.5)).is_equal_approx(0.0, 0.0001)


func test_a_degenerate_capsule_is_a_sphere() -> void:
	var a := Vector3(0.0, 0.0, -10.0)
	assert_float(RayMath.ray_capsule(Vector3.ZERO, FORWARD, a, a, 1.0)) \
		.is_equal_approx(RayMath.ray_sphere(Vector3.ZERO, FORWARD, a, 1.0), 0.0001)


func test_distance_to_a_segment_clamps_to_its_ends() -> void:
	var a := Vector3(0.0, 0.0, 0.0)
	var b := Vector3(10.0, 0.0, 0.0)
	assert_float(RayMath.distance_to_segment(Vector3(5.0, 3.0, 0.0), a, b)).is_equal_approx(3.0, 0.0001)
	# Past the end, so measured from the end rather than from the infinite line.
	assert_float(RayMath.distance_to_segment(Vector3(14.0, 3.0, 0.0), a, b)).is_equal_approx(5.0, 0.0001)


# --- Box ---

func test_box_front_face() -> void:
	assert_float(RayMath.ray_aabb(Vector3.ZERO, FORWARD, Vector3(0.0, 0.0, -10.0), Vector3.ONE)) \
		.is_equal_approx(9.0, 0.0001)


func test_box_missed_to_the_side() -> void:
	assert_float(RayMath.ray_aabb(Vector3.ZERO, FORWARD, Vector3(4.0, 0.0, -10.0), Vector3.ONE)) \
		.is_equal(RayMath.MISS)


func test_an_origin_inside_a_box_is_a_hit_at_zero() -> void:
	assert_float(RayMath.ray_aabb(Vector3.ZERO, FORWARD, Vector3.ZERO, Vector3.ONE)) \
		.is_equal_approx(0.0, 0.0001)


func test_a_ray_parallel_to_a_face_and_outside_it_misses() -> void:
	# dir.y is 0, so the Y slab is the degenerate branch: either always inside
	# or never, and here never.
	assert_float(RayMath.ray_aabb(Vector3(0.0, 5.0, 0.0), FORWARD, Vector3(0.0, 0.0, -10.0), Vector3.ONE)) \
		.is_equal(RayMath.MISS)


func test_box_turned_forty_five_degrees_presents_its_edge() -> void:
	# A unit cube yawed 45 degrees meets the ray at its corner, which stands
	# root two closer than the face would.
	var basis := Basis.from_euler(Vector3(0.0, deg_to_rad(45.0), 0.0))
	assert_float(RayMath.ray_obb(Vector3.ZERO, FORWARD, basis, Vector3(0.0, 0.0, -10.0), Vector3.ONE)) \
		.is_equal_approx(10.0 - sqrt(2.0), 0.0001)


func test_an_identity_box_is_the_axis_aligned_one() -> void:
	var centre := Vector3(1.0, 2.0, -10.0)
	var half := Vector3(0.5, 1.5, 2.0)
	assert_float(RayMath.ray_obb(Vector3.ZERO, FORWARD, Basis.IDENTITY, centre, half)) \
		.is_equal(RayMath.ray_aabb(Vector3.ZERO, FORWARD, centre, half))


# --- Ground ---

func test_ground_is_hit_from_above() -> void:
	assert_float(RayMath.ray_ground(Vector3(0.0, 2.0, 0.0), Vector3(0.0, -1.0, 0.0), 0.0)) \
		.is_equal_approx(2.0, 0.0001)


func test_ground_is_not_hit_by_a_rising_shot() -> void:
	# Otherwise a shot fired upward from the saddle would stop in the turf it is
	# flying over.
	assert_float(RayMath.ray_ground(Vector3(0.0, 2.0, 0.0), Vector3(0.0, 1.0, 0.0), 0.0)) \
		.is_equal(RayMath.MISS)


# --- Comparing results ---

func test_nearer_prefers_the_closer_hit_and_tolerates_misses() -> void:
	assert_float(RayMath.nearer(5.0, 3.0)).is_equal(3.0)
	assert_float(RayMath.nearer(RayMath.MISS, 3.0)).is_equal(3.0)
	assert_float(RayMath.nearer(5.0, RayMath.MISS)).is_equal(5.0)
	assert_float(RayMath.nearer(RayMath.MISS, RayMath.MISS)).is_equal(RayMath.MISS)
	# A tie goes to whatever was tested first, which is what makes zone
	# priority deterministic across two processes.
	assert_float(RayMath.nearer(4.0, 4.0)).is_equal(4.0)


func test_a_hit_at_zero_counts_as_a_hit() -> void:
	assert_bool(RayMath.is_hit(0.0)).is_true()
	assert_bool(RayMath.is_hit(RayMath.MISS)).is_false()


# --- Precision at the ranges the game is actually played at (M7) ---
#
# [b]These are the regression M7 found, and they are not edge cases: they are
# the game's signature shot.[/b] docs/DESIGN.md opens a round at 500 m and
# Hitboxes puts a 0.17 m head there, 0.019 degrees of aim wide, and calls that
# the reason the scope matters. The textbook discriminant could not resolve it:
# Vector3 holds 32-bit components, so at 500 m a dot product of positions lands
# where representable values are 0.031 apart, and the entire answer for a head
# is 0.029. Whether a long headshot registered came down to rounding.
#
# Nothing above caught it, because every case above is written at a handful of
# metres with the volume dead ahead - where the two large numbers being
# subtracted are identical and cancel exactly. It takes range and an angle
# together, which is what the practice dummies at 500 m turned out to be.

## A 500 m shot at a volume, offset [param off] metres across the line of sight,
## taken from a position that is not dead ahead of it - so the arithmetic has
## something to lose.
func _long_shot(off: float) -> Vector3:
	return Vector3(12.0, 1.9, 0.0) - Vector3(off, 0.0, 500.0)


func test_a_head_at_500_m_resolves_by_aim_and_not_by_rounding() -> void:
	var centre := Vector3(0.0, 2.86, -500.0)
	var from := Vector3(12.0, 1.9, 0.0)
	# Walked across the head in centimetres: every point inside the radius has
	# to hit and every point outside has to miss, with the change happening at
	# the radius rather than somewhere rounding put it.
	for step in 25:
		var off := float(step) * 0.01
		var at := centre + Vector3(off, 0.0, 0.0)
		var dir := (at - from).normalized()
		var hit := RayMath.ray_sphere(from, dir, centre, Hitboxes.HEAD_RADIUS)
		# The ray is aimed at a point `off` across the head, so its miss distance
		# from the centre is `off` very nearly exactly at this range.
		var expected := off < Hitboxes.HEAD_RADIUS - 0.005
		var refused := off > Hitboxes.HEAD_RADIUS + 0.005
		if expected:
			assert_bool(RayMath.is_hit(hit)).override_failure_message(
				"a head at 500 m, %.2f m off its centre and inside a %.2f m radius, missed"
				% [off, Hitboxes.HEAD_RADIUS]).is_true()
		elif refused:
			assert_bool(RayMath.is_hit(hit)).override_failure_message(
				"a head at 500 m was hit %.2f m off centre, outside its %.2f m radius"
				% [off, Hitboxes.HEAD_RADIUS]).is_false()


func test_a_long_hit_comes_back_at_the_right_range() -> void:
	# Not just hit or miss: the distance is what the HUD prints, what the killcam
	# stages and what M8's stats record, so it has to survive the range too.
	var centre := Vector3(0.0, 2.86, -500.0)
	var from := Vector3(12.0, 1.9, 0.0)
	var dir := (centre - from).normalized()
	var hit := RayMath.ray_sphere(from, dir, centre, Hitboxes.HEAD_RADIUS)
	assert_float(hit).is_equal_approx(from.distance_to(centre) - Hitboxes.HEAD_RADIUS, 0.01)


func test_an_arm_at_500_m_is_hit_dead_centre() -> void:
	# 0.12 m is the thinnest volume in the game, and the one the old form lost
	# outright: a ray through the middle of the capsule's axis came back a miss.
	var a := Vector3(0.36, 2.26, -500.0)
	var b := Vector3(0.40, 1.98, -500.5)
	var mid := (a + b) * 0.5
	var from := Vector3(12.0, 1.9, 0.0)
	var dir := (mid - from).normalized()
	assert_bool(RayMath.is_hit(RayMath.ray_capsule(from, dir, a, b, Hitboxes.ARM_RADIUS))) \
		.override_failure_message("an arm at 500 m missed through its own axis").is_true()


func test_a_torso_at_every_pass_range_resolves_the_same_way() -> void:
	# Across the whole ladder, because a fault that only appears at the far end
	# would read as "long shots feel wrong" rather than as a bug.
	for range_m: float in [140.0, 200.0, 280.0, 380.0, 500.0]:
		var a := Vector3(0.0, 1.72, -range_m)
		var b := Vector3(0.0, 2.38, -range_m)
		var from := Vector3(12.0, 1.9, 0.0)
		for off: float in [0.0, 0.2, 0.31]:
			var dir := ((a + b) * 0.5 + Vector3(off, 0.0, 0.0) - from).normalized()
			assert_bool(RayMath.is_hit(
				RayMath.ray_capsule(from, dir, a, b, Hitboxes.TORSO_RADIUS))) \
				.override_failure_message("a torso at %.0f m missed %.2f m off centre"
					% [range_m, off]).is_true()
		# And a clear miss stays a miss at every range.
		var wide := ((a + b) * 0.5 + Vector3(1.0, 0.0, 0.0) - from).normalized()
		assert_bool(RayMath.is_hit(
			RayMath.ray_capsule(from, wide, a, b, Hitboxes.TORSO_RADIUS))) \
			.override_failure_message("a torso at %.0f m was hit a metre wide" % range_m) \
			.is_false()


func test_the_discriminant_has_resolution_left_inside_a_head() -> void:
	# The measurement itself, kept as a test: stepping across the head in
	# millimetres has to change the answer. The old form returned the same three
	# values for the whole width of it, which is what "no resolution" means.
	var centre := Vector3(0.0, 2.86, -500.0)
	var from := Vector3(12.0, 1.9, 0.0)
	var distinct := {}
	for step in 20:
		var at := centre + Vector3(float(step) * 0.008, 0.0, 0.0)
		var hit := RayMath.ray_sphere(from, (at - from).normalized(), centre, Hitboxes.HEAD_RADIUS)
		if RayMath.is_hit(hit):
			distinct[snappedf(hit, 0.0001)] = true
	assert_int(distinct.size()).override_failure_message(
		"stepping across a head at 500 m gave only %d distinct ranges" % distinct.size()) \
		.is_greater(10)
