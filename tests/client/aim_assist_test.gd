extends GdUnitTestSuite
## Reticle magnetism: where it pulls, and where it must not.
##
## [b]The claim that matters is about the point it aims at.[/b] Magnetism exists
## for one reason - docs/DESIGN.md asks that a thumbstick, and a Steam Deck, stay
## competitive against a mouse - so the point it draws a player's aim toward had
## better be a point a bullet can reach. Until M7 it was the torso capsule's
## centre, which measures as a hit on the horse at every separation on the
## ladder: the animal's neck tops out at 2.135 m, a rifle's sight sits at
## 2.12 m, and the middle of the chest is 2.05 m. The assist was pulling a pad
## player onto cover.
##
## So the first test here is the measurement, stated in metres at each range the
## game is played at, the way docs/DESIGN.md states the M5 vertical stack. The
## rest is the behaviour the assist is allowed to have: friction that does
## nothing to a still stick, pull that settles rather than oscillates, and never,
## ever the head.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const TICK := 1.0 / 60.0

var _layout: ArenaLayout
var _rails: RailsPath
var _rifle: RifleTuning
var _round: RoundTuning
var _flow: RoundFlow
var _assist: AimAssist
var _mounts := {}


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_rifle = RifleTuning.new()
	_round = RoundTuning.new()
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	_assist = AimAssist.with_tuning(_rails, _rifle)
	_mounts = {}


func _mount(lane: int, separation: float, seats: int = 1) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, RiderTuning.new(), _rifle, _round, _flow)
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		if seat < seats:
			(mount.seat_at(seat) as Rider).peer_id = 10 + lane * 2 + seat
	mount.distance = _rails.start_distance(separation)
	mount.lateral = _layout.start_lateral
	mount.heading = _rails.heading_yaw(mount.side)
	mount.apply_transform()
	_mounts[lane] = mount
	return mount


# --- Where a bullet can reach, in metres (M7) ---

func test_the_middle_of_the_chest_is_the_horse_at_every_pass_range() -> void:
	# The measurement, kept. If the neck, the sight or the torso ever move so
	# that the capsule's centre becomes reachable, this test says so - and the
	# assist can go back to the simpler point.
	var sight := Vector3(0.0, _rifle.sight_offset.y, 0.0)
	var centre := (Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5
	for separation: float in _layout.pass_separations:
		var pose := Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)),
			Vector3(0.0, 0.0, -separation))
		var at: Vector3 = pose * centre
		var hit := Hitboxes.resolve_rider(sight, (at - sight).normalized(), pose,
			RailsPath.LANE_B, _rifle.max_range_m)
		assert_int(hit.zone).override_failure_message(
			"a level shot at the middle of the chest at %.0f m came back as %s, not the horse"
			% [separation, hit.zone_name()]).is_equal(Hitboxes.ZONE_HORSE)


func test_the_point_the_assist_aims_at_is_a_chest_hit_at_every_pass_range() -> void:
	var sight := Vector3(0.0, _rifle.sight_offset.y, 0.0)
	for separation: float in _layout.pass_separations:
		var pose := Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)),
			Vector3(0.0, 0.0, -separation))
		var at: Vector3 = pose * Hitboxes.CHEST_POINT
		var hit := Hitboxes.resolve_rider(sight, (at - sight).normalized(), pose,
			RailsPath.LANE_B, _rifle.max_range_m)
		assert_int(hit.zone).override_failure_message(
			"a level shot at the assist's point at %.0f m came back as %s"
			% [separation, hit.zone_name()]).is_equal(Hitboxes.ZONE_TORSO)


func test_the_chest_point_sits_above_the_neck_and_below_the_head() -> void:
	# Stated as the two numbers it is between, so a mesh change that moves either
	# has to come past this.
	assert_float(Hitboxes.CHEST_POINT.y).override_failure_message(
		"the chest point is at or below the neck's %.3f m"
		% (Hitboxes.HORSE_NECK_B.y + Hitboxes.HORSE_NECK_RADIUS)) \
		.is_greater(Hitboxes.HORSE_NECK_B.y + Hitboxes.HORSE_NECK_RADIUS)
	assert_float(Hitboxes.CHEST_POINT.y).is_less(
		Hitboxes.HEAD_CENTRE.y - Hitboxes.HEAD_RADIUS)
	# And inside the torso capsule, or it is not a chest point at all.
	assert_float(Hitboxes.CHEST_POINT.y).is_less_equal(
		Hitboxes.TORSO_B.y + Hitboxes.TORSO_RADIUS)


# --- What it pulls toward ---

func test_the_offset_points_at_the_chest_and_not_at_the_head() -> void:
	_mount(RailsPath.LANE_A, 280.0)
	var theirs := _mount(RailsPath.LANE_B, 280.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var target := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider

	# Aim already on the chest: the offset should be about nothing.
	var chest := _assist.aim_at(rider, target.pose_at(0) * Hitboxes.CHEST_POINT)
	var settled := _assist.offset_to(rider, target, chest)
	assert_float(settled.length()).override_failure_message(
		"the assist wants to move an aim that is already on its own point").is_less(0.0005)

	# Aim on the head: the offset should pull it back down to the chest, not
	# hold it there.
	var head := _assist.aim_at(rider, target.pose_at(0) * Hitboxes.HEAD_CENTRE)
	var from_head := _assist.offset_to(rider, target, head)
	assert_float(from_head.y).override_failure_message(
		"from the head the assist should pull down toward the chest").is_less(0.0)


func test_the_pull_closes_on_the_target_and_settles() -> void:
	_mount(RailsPath.LANE_A, 280.0)
	var theirs := _mount(RailsPath.LANE_B, 280.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var target := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider

	# Start just inside the magnetism radius and ask for nothing: only the pull
	# acts, so the aim should walk in and stop rather than cross and come back.
	var chest := _assist.aim_at(rider, target.pose_at(0) * Hitboxes.CHEST_POINT)
	var aim := chest + Vector2(deg_to_rad(_rifle.magnetism_radius_deg * 0.5), 0.0)
	var previous := INF
	for i in 120:
		aim = _assist.adjust(rider, _mounts, aim, Vector2.ZERO, TICK)
		var away := _assist.offset_to(rider, target, aim).length()
		assert_float(away).override_failure_message(
			"the pull overshot: %.5f rad after %.5f" % [away, previous]) \
			.is_less_equal(previous + 0.0001)
		previous = away
	assert_float(previous).is_less(deg_to_rad(0.2))


func test_a_still_stick_outside_the_radius_is_left_alone() -> void:
	# Friction scales what the player asked for, so it can do nothing on its own.
	# Pull is bounded by the radius, so a target nowhere near the reticle must not
	# move it at all.
	_mount(RailsPath.LANE_A, 280.0)
	_mount(RailsPath.LANE_B, 280.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var aim := Vector2(deg_to_rad(60.0), 0.0)
	assert_vector(_assist.adjust(rider, _mounts, aim, Vector2.ZERO, TICK)).is_equal(aim)


func test_friction_slows_but_never_reverses_the_players_input() -> void:
	_mount(RailsPath.LANE_A, 280.0)
	var theirs := _mount(RailsPath.LANE_B, 280.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var target := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider

	var chest := _assist.aim_at(rider, target.pose_at(0) * Hitboxes.CHEST_POINT)
	var asked := Vector2(deg_to_rad(2.0), 0.0)
	var moved := _assist.adjust(rider, _mounts, chest, asked, TICK) - chest
	assert_float(moved.x).override_failure_message(
		"friction reversed the player's own input").is_greater(0.0)
	assert_float(moved.x).override_failure_message(
		"friction did not slow anything").is_less(asked.x)


func test_a_dead_rider_is_not_a_target() -> void:
	_mount(RailsPath.LANE_A, 280.0)
	var theirs := _mount(RailsPath.LANE_B, 280.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var target := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var chest := _assist.aim_at(rider, target.pose_at(0) * Hitboxes.CHEST_POINT)
	var aim := chest + Vector2(deg_to_rad(1.0), 0.0)
	target.die(0)
	assert_vector(_assist.adjust(rider, _mounts, aim, Vector2.ZERO, TICK)).is_equal(aim)
