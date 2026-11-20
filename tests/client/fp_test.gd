extends GdUnitTestSuite
## First person (M29): the single-process sections of tools/fp_check.sh.
##
## [b]The crosshair is the shot line, measured.[/b] The view is the rider's eye
## at every scope blend, so the camera's centre ray has to be [method Rifle.line_for]
## without the cone - the cone is the per-shot scatter, and the crosshair's gap
## shows it rather than the point. Checked at every blend from the hip to the eye,
## in 1v1 and in both 2v2 seats, leaning, and through the eased wheel. The rest
## is the machinery that claim leans on: the view leading the tick, magnetism by
## device, the drawn arms on their volumes, and the wheel's timing.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const RIFLE := preload("res://resources/tuning/rifle.tres")
const RIDER := preload("res://resources/tuning/rider.tres")
const TICK := 1.0 / 60.0

var _layout: ArenaLayout
var _rails: RailsPath
var _round: RoundTuning
var _flow: RoundFlow


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_round = RoundTuning.new()
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)


func _mount(lane: int, seats: int = 1) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, RIDER, RIFLE, _round, _flow)
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		if seat < seats:
			(mount.seat_at(seat) as Rider).peer_id = 10 + lane * 2 + seat
	mount.distance = _rails.start_distance(300.0)
	mount.lateral = _layout.start_lateral
	mount.heading = _rails.heading_yaw(mount.side)
	mount.apply_transform()
	return mount


func _eye(rider: Rider, tick: int) -> CameraRig:
	var rig := auto_free(CameraRig.new()) as CameraRig
	add_child(rig)
	rig.setup(rider)
	rig.clock_tick = tick
	rig.clock_fraction = 0.0
	return rig


## Where the camera stands and looks, against where the round leaves and goes.
func _assert_on_the_line(rider: Rider, tick: int, what: String) -> void:
	var rig := _eye(rider, tick)
	rig._process(TICK)
	var mount := rider.mount
	var line := rider.rifle.line_for(mount.heading, mount.pose(), tick, rider.aim_yaw,
		rider.aim_pitch, rider.scope_time, mount.speed, rider.tuning, rider.wounds_at(tick),
		rider.graze_tick, rider.sight_offset_at(tick), rider.mods, rider.separation_at(tick))
	var cone := rider.rifle.cone_deviation(tick, rider.rifle.cone_deg(rider.scope_time, rider.mods))
	var sway := rider.rifle.sway_at(float(tick) / NetworkTime.tickrate,
		rider.rifle.total_sway_scale(rider.scope_time, mount.speed, rider.tuning, tick,
			rider.wounds_at(tick), rider.graze_tick, rider.mods, rider.separation_at(tick)))
	var no_cone := rider.rifle.direction_of(mount.heading, rider.aim_yaw, rider.aim_pitch, sway)
	var camera := rig.camera()
	assert_float(camera.global_position.distance_to(line[0] as Vector3)) \
		.override_failure_message("%s: the eye is %.4f m off the shot's origin"
			% [what, camera.global_position.distance_to(line[0] as Vector3)]).is_less(0.0005)
	var forward := -camera.global_basis.z
	var off := rad_to_deg(forward.angle_to(no_cone))
	assert_float(off).override_failure_message("%s: the centre is %.4f degrees off the shot line"
		% [what, off]).is_less(0.001)
	# And the round went inside the gap the crosshair showed: the cone is the only difference.
	var spread := rad_to_deg(forward.angle_to(line[1] as Vector3))
	assert_float(spread).is_less_equal(rider.rifle.cone_deg(rider.scope_time, rider.mods) + 0.001)
	assert_float(cone.length()).is_greater_equal(0.0)


# --- 1. The crosshair is the shot line ---

func test_the_crosshair_is_the_shot_line_at_every_blend() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var tick := 40
	for pitch_deg: float in [-85.0, -20.0, 0.0, 12.0, 85.0]:
		for yaw_deg: float in [-170.0, -30.0, 0.0, 45.0]:
			for step in 11:
				rider.aim_yaw = deg_to_rad(yaw_deg)
				rider.aim_pitch = deg_to_rad(pitch_deg)
				rider.scope_time = RIFLE.scope_in_seconds() * float(step) / 10.0
				_assert_on_the_line(rider, tick + step,
					"1v1 yaw %.0f pitch %.0f blend %.1f" % [yaw_deg, pitch_deg, step / 10.0])


func test_leaning_rolls_the_view_about_the_shot_line() -> void:
	var mount := _mount(RailsPath.LANE_B)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	mount.lean = RIDER.lean_max()
	mount.apply_transform()
	rider.aim_yaw = 0.3
	rider.aim_pitch = 0.1
	for step in 6:
		rider.scope_time = RIFLE.scope_in_seconds() * float(step) / 5.0
		_assert_on_the_line(rider, 60 + step, "leaning, blend %.1f" % (step / 5.0))
	# The roll is the view's: about 8 degrees at full lean, and none under Reduced.
	var rig := _eye(rider, 70)
	rig._process(TICK)
	var level := Basis.from_euler(Vector3(rider.aim_pitch, mount.heading + rider.aim_yaw, 0.0))
	var roll := rad_to_deg(rig.camera().global_basis.x.angle_to(level.x))
	assert_float(roll).is_equal_approx(8.0, 0.2)
	rig.reduced_motion = true
	rig._process(TICK)
	assert_float(rad_to_deg(rig.camera().global_basis.x.angle_to(level.x))).is_less(0.01)


func test_the_crosshair_is_the_shot_line_in_both_2v2_seats() -> void:
	var mount := _mount(RailsPath.LANE_A, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	primary.aim_yaw = -0.2
	primary.scope_time = 0.2
	_assert_on_the_line(primary, 30, "2v2 primary")
	# A second's eye is its own, through its seat, looking along its aim and glass.
	second.aim_yaw = 0.4
	second.aim_pitch = 0.3
	second.scope_time = 0.1
	var rig := _eye(second, 30)
	rig._process(TICK)
	assert_vector(rig.camera().global_position).is_equal_approx(
		mount.pose() * second.sight_offset_at(30), Vector3.ONE * 0.0005)
	assert_float((second.sight_offset_at(30)).y).is_equal_approx(2.35, 0.005)
	# Once it has inherited the rifle and reseated, it is the 1v1 shooter.
	primary.die(40)
	var after := 40 + _round.reseat_ticks() + 1
	second.scope_time = 0.24
	_assert_on_the_line(second, after, "reseated second")


func test_the_crosshair_is_the_shot_line_through_the_wheel() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	rider.aim_yaw = 0.5
	var start := mount.heading
	for step in 12:
		mount.heading = wrapf(start + PI * float(step) / 11.0, -PI, PI)
		mount.apply_transform()
		_assert_on_the_line(rider, 100 + step, "wheel %d/11" % step)


# --- 2. The view leads the tick ---

func test_the_view_turns_the_frame_the_mouse_moves() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var player := auto_free(LocalPlayer.new()) as LocalPlayer
	var device := InputDevice.keyboard()
	player.setup(rider, null, device)
	add_child(player)
	player.mouse_sensitivity = 1.0
	# Motion that has arrived since the last tick: drawn now, not taken.
	device._mouse_motion = Vector2(-100.0, 0.0)
	var drawn := player.view_aim()
	assert_float(rad_to_deg(drawn.x)).is_equal_approx(100.0 * 0.022, 1e-4)
	assert_vector(device.peek_mouse_motion()).is_equal(Vector2(-100.0, 0.0))
	# And the rig turns by it, for the rider this view drives.
	var rig := _eye(rider, -1)
	rig.clock_tick = -1
	rig.driver = player
	rig._process(TICK)
	var forward := -rig.camera().global_basis.z
	var want := rider.rifle.direction_of(mount.heading, drawn.x, drawn.y, rig.sway())
	assert_float(rad_to_deg(forward.angle_to(want))).is_less(0.001)
	# The tick takes the motion; the aim it leaves is the one that was drawn.
	player._advance_aim()
	assert_float(player._aim_yaw).is_equal_approx(drawn.x, 1e-6)
	assert_vector(device.peek_mouse_motion()).is_equal(Vector2.ZERO)


func test_a_placed_rider_looks_forward_again() -> void:
	var mount := _mount(RailsPath.LANE_A)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var player := auto_free(LocalPlayer.new()) as LocalPlayer
	var device := InputDevice.keyboard()
	player.setup(rider, null, device)
	add_child(player)
	player._aim_yaw = 1.0
	player._aim_pitch = -0.4
	rider.place()
	assert_vector(player.view_aim()).is_equal(Vector2.ZERO)
	player._advance_aim()
	assert_float(player._aim_yaw).is_equal(0.0)


# --- 3. Magnetism is a pad's ---

func test_magnetism_pulls_a_pad_and_not_a_mouse() -> void:
	var mine := _mount(RailsPath.LANE_A)
	var theirs := _mount(RailsPath.LANE_B)
	var rider := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var target := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var sim := auto_free(MatchSim.new()) as MatchSim
	sim.mounts = {RailsPath.LANE_A: mine, RailsPath.LANE_B: theirs}
	var assist := AimAssist.with_tuning(_rails, RIFLE)
	var on := assist.aim_at(rider, target.pose_at(0) * Hitboxes.CHEST_POINT)
	var near := on + Vector2(deg_to_rad(1.5), 0.0)
	var moved := {}
	for kind: String in ["keyboard", "pad"]:
		var device := InputDevice.keyboard() if kind == "keyboard" else InputDevice.for_pad(0)
		var player := auto_free(LocalPlayer.new()) as LocalPlayer
		player.setup(rider, sim, device)
		add_child(player)
		player._aim_yaw = near.x
		player._aim_pitch = near.y
		rider.scope_time = RIFLE.snap_start_seconds()
		for i in 20:
			player._advance_aim()
		moved[kind] = absf(player._aim_yaw - near.x)
	assert_float(float(moved["keyboard"])).override_failure_message(
		"a mouse player's aim moved %.4f rad by itself" % float(moved["keyboard"])).is_equal(0.0)
	assert_float(float(moved["pad"])).override_failure_message(
		"a pad player was not pulled").is_greater(0.0005)


# --- 4. The arms ---

func test_the_drawn_arms_sit_on_their_capsules() -> void:
	ArtLibrary.allow_headless = true
	var mount := _mount(RailsPath.LANE_A)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var holder := auto_free(Node3D.new()) as Node3D
	add_child(holder)
	var art := RiderArt.dress(holder, Hitboxes.SEAT_PRIMARY)
	ArtLibrary.allow_headless = false
	assert_object(art).is_not_null()
	for blend: float in [0.0, 0.4, 1.0]:
		for yaw: float in [0.0, 0.8, -1.4]:
			var segments := Hitboxes.arms_for(yaw, -0.2, blend, RIFLE.sight_offset, true)
			art.pose(segments, Hitboxes.twist_for(yaw))
			for i in art._arms.size():
				var node := art._arms[i]
				var length := Hitboxes.UPPER_ARM if i % 2 == 0 else Hitboxes.FOREARM
				var from := art.to_local(node.global_transform * Vector3.ZERO)
				var to := art.to_local(node.global_transform * Vector3(0.0, 0.0, -length))
				var seg: Array = segments[i]
				assert_vector(from).is_equal_approx(seg[0] as Vector3, Vector3.ONE * 0.001)
				assert_vector(to).is_equal_approx(seg[1] as Vector3, Vector3.ONE * 0.001)
	assert_object(rider).is_not_null()


func test_the_hands_are_on_the_grips_and_shouldered_at_the_eye() -> void:
	for blend: float in [0.0, 0.3, 0.625, 1.0]:
		var rifle := Hitboxes.carry(0.3, 0.1, blend, RIFLE.sight_offset)
		var arms := Hitboxes.arms_for(0.3, 0.1, blend, RIFLE.sight_offset, true)
		assert_vector((arms[1] as Array)[1] as Vector3).is_equal_approx(
			rifle * Hitboxes.GRIP_RIGHT, Vector3.ONE * 1e-5)
		assert_vector((arms[3] as Array)[1] as Vector3).is_equal_approx(
			rifle * Hitboxes.GRIP_LEFT, Vector3.ONE * 1e-5)
	assert_vector(Hitboxes.carry(0.3, 0.1, Hitboxes.SHOULDERED_AT, RIFLE.sight_offset).origin) \
		.is_equal_approx(RIFLE.sight_offset, Vector3.ONE * 1e-6)
	# Co-axial before the snap window opens.
	assert_float(Hitboxes.SHOULDERED_AT * RIFLE.scope_in_seconds()).is_less(RIFLE.snap_start_seconds())


func test_a_rewound_shot_at_a_raised_arm_grazes() -> void:
	var lag := LagCompensation.create(_rails, StaticWorld.from_layout(_layout), RIFLE)
	var mount := _mount(RailsPath.LANE_B)
	var rider := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	rider.aim_yaw = 0.0
	rider.aim_pitch = 0.0
	rider.scope_time = RIFLE.scope_in_seconds()
	var sample := HitboxHistory.Sample.new()
	sample.copy_from(mount, 10)
	assert_bool(sample.seat(Hitboxes.SEAT_PRIMARY).has_rifle).is_true()
	# Through the middle of the shouldered left forearm, from the side, level.
	var arms := Hitboxes.arms_for(0.0, 0.0, 1.0, RIFLE.sight_offset, true)
	var fore: Array = arms[3]
	var point: Vector3 = mount.pose() * ((fore[0] as Vector3).lerp(fore[1] as Vector3, 0.5))
	var across := mount.pose().basis * Vector3.RIGHT
	var origin := point - across * 30.0
	var hit := lag._resolve_samples(origin, across, {RailsPath.LANE_B: sample}, 0.0)
	assert_int(hit.zone).override_failure_message("got %s" % hit.describe()) \
		.is_equal(Hitboxes.ZONE_LIMB)
	# The same ray with the rifle at the hip finds no arm there.
	rider.scope_time = 0.0
	sample.copy_from(mount, 11)
	var low := lag._resolve_samples(origin, across, {RailsPath.LANE_B: sample}, 0.0)
	assert_int(low.zone).is_not_equal(Hitboxes.ZONE_LIMB)


# --- 6. The eased wheel ---

func test_the_eased_wheel_takes_the_same_ticks_and_crosses_at_the_half() -> void:
	var mount := _mount(RailsPath.LANE_A)
	mount.lateral = 0.0
	var spin := _round.spin_ticks()
	var target := _rails.heading_yaw(mount.side_for_pass(1))
	var crossed := -1
	var first_step := -1.0
	var side := mount.side
	var ticks := 0
	while ticks < spin * 2:
		var before := mount.heading
		mount._advance_wheel(TICK, 0)
		ticks += 1
		if first_step < 0.0:
			first_step = absf(angle_difference(before, mount.heading))
		if crossed < 0 and mount.side != side:
			crossed = ticks
		if is_equal_approx(mount.heading, target):
			break
	assert_int(ticks).is_equal(spin)
	assert_int(crossed).is_between(spin / 2, spin / 2 + 1)
	# Eased: the first tick turns far less than a constant pi over the spin would.
	assert_float(first_step).is_less(PI / float(spin) * 0.25)
	assert_float(Mount.wheel_time(Mount.wheel_turned(0.37))).is_equal_approx(0.37, 1e-6)
