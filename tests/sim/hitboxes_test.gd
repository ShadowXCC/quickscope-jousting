extends GdUnitTestSuite
## Hit zones: where a rider can be hit, and which zone wins when two volumes are
## in line.
##
## The claim worth defending here is not that a capsule maths works - that is
## tests/sim/ray_math_test.gd - but that the volumes are arranged the way
## docs/DESIGN.md's damage table assumes. The horse has to be in front of the
## rider's legs, the head has to be reachable above the torso, and leaning has
## to move the sight without moving the aim.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _rails: RailsPath
var _rifle_tuning: RifleTuning


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_rifle_tuning = RifleTuning.new()


## A lone rider on a horse: the 1v1 case, and the one every zone claim below is
## stated against.
func _rider(lane: int, distance: float, lateral: float) -> Mount:
	return _mount(lane, distance, lateral, false)


## A horse with somebody in [param seats] many chairs. The second, when there is
## one, rides in front - which is what makes the vertical stack a screen.
func _mount(lane: int, distance: float, lateral: float, with_second: bool) -> Mount:
	# The real scene, so that a node added to the mount or a seat cannot silently
	# stop being part of what the tests cover.
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, RiderTuning.new(), _rifle_tuning)
	add_child(mount)
	(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).peer_id = 1
	if with_second:
		(mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).peer_id = 2
	mount.distance = distance
	mount.lateral = lateral
	mount.apply_transform()
	return mount


## A ray from [param from] toward [param to], as the resolver wants it.
func _shoot_at(pose: Transform3D, from: Vector3, local_target: Vector3) -> Hitboxes.Hit:
	var target: Vector3 = pose * local_target
	var span := target - from
	return Hitboxes.resolve_rider(from, span.normalized(), pose, RailsPath.LANE_B, 900.0)


func test_the_pose_is_the_transform_the_rider_is_drawn_at() -> void:
	# The whole rewind rests on this: HitboxHistory stores rails scalars and
	# rebuilds the pose, so if the rebuild disagreed with Rider.apply_transform
	# every rider would be shootable somewhere other than where it is drawn.
	var rider := _rider(RailsPath.LANE_A, 123.0, 4.5)
	rider.lean = deg_to_rad(18.0)
	rider.apply_transform()
	var pose: Transform3D = rider.pose()
	assert_vector(pose.origin).is_equal_approx(rider.position, Vector3.ONE * 0.0001)
	assert_vector(pose.basis * Vector3.UP).is_equal_approx(
		rider.global_transform.basis * Vector3.UP, Vector3.ONE * 0.0001)


func test_the_head_is_reachable_from_in_front() -> void:
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var from: Vector3 = pose * Vector3(0.0, 2.86, -40.0)
	var hit := _shoot_at(pose, from, Hitboxes.HEAD_CENTRE)
	assert_int(hit.zone).override_failure_message("a level shot at the head resolved as %s" % hit.zone_name()) \
		.is_equal(Hitboxes.ZONE_HEAD)
	assert_int(hit.lane).is_equal(RailsPath.LANE_B)
	# Range to the near surface: the centre, less the radius.
	var centre: Vector3 = pose * Hitboxes.HEAD_CENTRE
	assert_float(hit.distance).is_equal_approx(from.distance_to(centre) - Hitboxes.HEAD_RADIUS, 0.001)


func test_the_upper_torso_is_reachable_from_in_front() -> void:
	# Above the horse's neck (see below) and below the head.
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var chest := Vector3(0.0, 2.5, 0.1)
	var from: Vector3 = pose * (chest + Vector3(0.0, 0.0, -40.0))
	var hit := _shoot_at(pose, from, chest)
	assert_int(hit.zone).override_failure_message(
		"a level shot at the upper torso resolved as %s" % hit.zone_name()
	).is_equal(Hitboxes.ZONE_TORSO)


func test_the_horses_neck_is_cover_for_the_riders_chest() -> void:
	# Not an accident of the greybox: docs/DESIGN.md has the rider lean down
	# behind the horse's neck for cover, so the neck has to be a volume that
	# really stands between a frontal shot and the chest. It reaches to about
	# 2.14 m and the chest sits at 2.05, so a level shot at the chest from dead
	# ahead is a horse hit - and a frontal target is the head plus the band of
	# torso above the neck, which is what makes the scope worth having.
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var chest := (Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5
	var from: Vector3 = pose * (chest + Vector3(0.0, 0.0, -40.0))
	var hit := _shoot_at(pose, from, chest)
	assert_int(hit.zone).override_failure_message(
		"a level shot at the chest resolved as %s, so the neck is not cover" % hit.zone_name()
	).is_equal(Hitboxes.ZONE_HORSE)


func test_the_horse_is_what_a_low_shot_finds() -> void:
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var from: Vector3 = pose * Vector3(0.0, 1.05, -40.0)
	assert_int(_shoot_at(pose, from, Vector3(0.0, 1.05, 0.0)).zone).is_equal(Hitboxes.ZONE_HORSE)


func test_a_riders_legs_are_inside_the_horse_that_carries_them() -> void:
	# The Hitboxes docstring claims this and the damage table depends on it:
	# docs/DESIGN.md has the horse body block shots and protect the rider, and a
	# leg against the flank is that case. There is no leg volume at all, because
	# one would sit inside the horse capsule and never resolve - so a shot where a
	# thigh is has to come back as a horse hit.
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var thigh := Vector3(0.0, 1.3, 0.15)
	var from: Vector3 = pose * (thigh + Vector3(-30.0, 0.0, 0.0))
	var hit := _shoot_at(pose, from, thigh)
	assert_int(hit.zone).override_failure_message(
		"a shot at leg height resolved as %s, not the horse" % hit.zone_name()
	).is_equal(Hitboxes.ZONE_HORSE)


func test_an_arm_is_reachable_from_the_side() -> void:
	# Out by the hand, where a ray from the side meets the arm and nothing else. At the shoulder
	# end the same ray goes on through the torso, and from M29 a round through the body is the
	# body's: an arm only takes one that would miss it (decided at Start M29).
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var arm: Vector3 = (Hitboxes.ARMS[0][0] as Vector3).lerp(Hitboxes.ARMS[0][1] as Vector3, 0.85)
	var from: Vector3 = pose * (arm + Vector3(30.0, 0.0, 0.0))
	assert_int(_shoot_at(pose, from, arm).zone).is_equal(Hitboxes.ZONE_LIMB)
	# And the shoulder end, through the chest, is a torso hit.
	var shoulder: Vector3 = Hitboxes.ARMS[0][0]
	var through: Vector3 = pose * (shoulder + Vector3(30.0, 0.0, 0.0))
	assert_int(_shoot_at(pose, through, shoulder).zone).is_equal(Hitboxes.ZONE_TORSO)


func test_a_shot_at_nothing_is_an_unmistakable_miss() -> void:
	# settle() has to turn the range the ray was tested out to back into
	# infinity, or a miss reads as a hit at exactly maximum range.
	var rider := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var pose: Transform3D = rider.pose()
	var hit := Hitboxes.resolve_rider(pose.origin + Vector3(0.0, 40.0, 0.0), Vector3.UP,
		pose, RailsPath.LANE_B, 900.0)
	assert_int(hit.zone).is_equal(Hitboxes.ZONE_NONE)
	assert_bool(hit.is_hit()).is_false()
	assert_bool(hit.is_rider()).is_false()
	assert_float(hit.distance).is_equal(INF)


func test_leaning_swings_the_sight_toward_the_tilt_and_down() -> void:
	# The documented asymmetry: lean moves where you shoot from, not where you
	# shoot. Local -X is toward the tilt on both lanes.
	var upright := _rider(RailsPath.LANE_B, 100.0, 2.0)
	var sight_upright: Vector3 = upright.pose() * _rifle_tuning.sight_offset

	var leaning := _rider(RailsPath.LANE_B, 100.0, 2.0)
	leaning.lean = leaning.tuning.lean_max()
	leaning.apply_transform()
	var sight_leaning: Vector3 = leaning.pose() * _rifle_tuning.sight_offset

	# Lane B sits at x > 0 and the tilt is at x = 0, so toward the tilt is
	# toward smaller x.
	assert_float(sight_leaning.x).override_failure_message(
		"leaning did not bring the sight toward the tilt"
	).is_less(sight_upright.x)
	assert_float(sight_leaning.y).is_less(sight_upright.y)
	# And still clear of the barrier top, or leaning would shoot into it.
	assert_float(sight_leaning.y).is_greater(_layout.tilt_height)


# --- What a charging rider actually presents ---

func test_the_horses_neck_shields_the_centre_of_the_chest() -> void:
	# Not a quirk of the greybox, and sharper than "the horse blocks body
	# shots": a rider charging head-on has its own horse's neck between it and
	# the opponent, and the neck's top (1.875 + 0.26 = 2.135 m) sits above the
	# centre of the chest (2.05 m) and below its upper edge. So there is a
	# vertical ordering, and all three parts of it decide how a round is won:
	#
	#   level at the chest's centre -> the horse takes it
	#   the upper chest (2.5 m)     -> torso, and so a wound
	#   the head                    -> a kill
	#
	# which is docs/DESIGN.md's "horse body blocks shots and protects the rider"
	# falling out of the geometry rather than being special-cased. It is why
	# tools/round_check.sh aims at the chest's centre on the first pass and at
	# the head afterwards, and why tools/shot_check.sh - which wants a rider hit
	# rather than a kill - aims at 2.5.
	var layout := ArenaLayout.new()
	var rails := RailsPath.with_layout(layout)
	var rifle_tuning := RifleTuning.new()

	for gap: float in [490.0, 300.0, 200.0, 140.0]:
		var distance := rails.start_distance(gap)
		var shooter := Hitboxes.pose_of(rails, RailsPath.LANE_A, distance, 2.0, 0.0,
			rails.heading_yaw(RailsPath.LANE_A))
		var target := Hitboxes.pose_of(rails, RailsPath.LANE_B, distance, 2.0, 0.0,
			rails.heading_yaw(RailsPath.LANE_B))
		var origin: Vector3 = shooter * rifle_tuning.sight_offset

		var chest: Vector3 = target * ((Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5)
		var at_chest := Hitboxes.resolve_rider(origin, (chest - origin).normalized(),
			target, RailsPath.LANE_B, rifle_tuning.max_range_m)
		assert_int(at_chest.zone).override_failure_message(
			"at %.0f m a level chest shot resolved as %s, not the horse"
				% [gap, at_chest.zone_name()]).is_equal(Hitboxes.ZONE_HORSE)

		# The upper chest clears the neck, which is where a wound comes from.
		var upper: Vector3 = target * Vector3(0.0, 2.5, 0.1)
		var at_upper := Hitboxes.resolve_rider(origin, (upper - origin).normalized(),
			target, RailsPath.LANE_B, rifle_tuning.max_range_m)
		assert_int(at_upper.zone).override_failure_message(
			"at %.0f m an upper-chest shot resolved as %s, not the torso"
				% [gap, at_upper.zone_name()]).is_equal(Hitboxes.ZONE_TORSO)

		# And the head clears it too, which is what makes the headshot the way
		# through to a kill.
		var head: Vector3 = target * Hitboxes.HEAD_CENTRE
		var at_head := Hitboxes.resolve_rider(origin, (head - origin).normalized(),
			target, RailsPath.LANE_B, rifle_tuning.max_range_m)
		assert_int(at_head.zone).override_failure_message(
			"at %.0f m a head shot resolved as %s" % [gap, at_head.zone_name()]) \
			.is_equal(Hitboxes.ZONE_HEAD)


## [b]The arena's solids now say which one they are (v0.13.3).[/b] Every box
## here still answers [constant Hitboxes.ZONE_WORLD] - the sim only needs to
## know the round stopped - but [StaticWorld] built an id for each one and then
## threw it away in [method StaticWorld.consider], so the ear had nothing to
## tell the lists from the turf and everything thudded like turf. These pin the
## id surviving the ray, which is the half that is easy to lose in a refactor.
func test_the_world_says_which_solid_stopped_the_round() -> void:
	var layout := ArenaLayout.new()
	var world := StaticWorld.from_layout(layout)
	var length := layout.lane_length

	# Straight down, well off the centre line so the barrier is not in the way.
	var into_turf := Hitboxes.Hit.new()
	world.consider(into_turf, Vector3(5.0, 5.0, 0.0), Vector3.DOWN, length)
	assert_int(into_turf.zone).is_equal(Hitboxes.ZONE_WORLD)
	assert_str(String(into_turf.surface)).is_equal(String(StaticWorld.ID_GROUND))

	# Across the lane at barrier height: the tilt is nearer than the far rail.
	var into_tilt := Hitboxes.Hit.new()
	world.consider(into_tilt, Vector3(5.0, layout.tilt_height * 0.5, 0.0),
		Vector3.LEFT, length)
	assert_int(into_tilt.zone).is_equal(Hitboxes.ZONE_WORLD)
	assert_str(String(into_tilt.surface)).is_equal(String(StaticWorld.ID_TILT))

	# The same shot through a turnaround, when the lists are withdrawn: it
	# carries on to the rail, which is wood and sounds like it.
	var into_rail := Hitboxes.Hit.new()
	world.consider(into_rail, Vector3(0.5, layout.tilt_height * 0.5, 0.0),
		Vector3.LEFT, 0.0)
	assert_int(into_rail.zone).is_equal(Hitboxes.ZONE_WORLD)
	assert_str(String(into_rail.surface)).is_equal(String(StaticWorld.ID_RAIL_LEFT))


## A miss carries no surface, for the reason it carries no lane: a stale id
## surviving into an answer about nothing is exactly what [method
## Hitboxes.settle] exists to stop.
func test_a_miss_carries_no_surface() -> void:
	var miss := Hitboxes.Hit.new()
	miss.surface = StaticWorld.ID_TILT
	Hitboxes.settle(miss, Vector3.ZERO, Vector3.FORWARD)
	assert_str(String(miss.surface)).is_equal("")
