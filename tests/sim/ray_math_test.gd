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
