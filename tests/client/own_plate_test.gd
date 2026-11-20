extends GdUnitTestSuite
## What a rider's own eye draws of itself (v0.18.3, rewritten for M29's layers).
##
## [b]What this pins.[/b] From M29 every rider's own view is its eye, scoped or
## not. The eye is inside its helm and its viewmodel replaces its arms and rifle,
## so those three are on the chair's own layer and that chair's eye clears it at
## every blend. The torso and the legs are shared, so looking down from the
## saddle you see your chest and your legs in the stirrups. The plate is on its
## horse's layer: drawn at the hip, where its slit and window make it
## see-through, and cleared under any glass, because a plate in front of a 14
## degree view is a wall whatever is cut in it (v0.18.3: a second screening its
## primary's head filled the primary's scope with maroon). The second's own helm
## and arms stay drawn for the primary it protects - M5's screen.
##
## The models are loaded without a window ([member ArtLibrary.allow_headless]),
## so the meshes checked are the drawn ones, not only the greybox under them.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _mount: Mount
var _primary: Rider
var _second: Rider


func before_test() -> void:
	ArtLibrary.allow_headless = true
	_mount = auto_free(MOUNT_SCENE.instantiate()) as Mount
	_mount.configure(RailsPath.LANE_A, RailsPath.with_layout(ArenaLayout.new()), RiderTuning.new())
	add_child(_mount)
	_primary = _mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	_second = _mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	_primary.peer_id = 1
	_second.peer_id = 2
	for rider: Rider in [_primary, _second]:
		(rider.get_node("Visual") as RiderView)._apply_layers()


func after_test() -> void:
	ArtLibrary.allow_headless = false


## Every mesh under [param path] on [param rider], drawn or not.
func _meshes(rider: Rider, path: String) -> Array[MeshInstance3D]:
	return ArtLibrary.meshes_under(rider.get_node(path))


## An eye on [param rider] with the scope [param blend] of the way up.
func _eye_on(rider: Rider, blend: float) -> CameraRig:
	var rig := auto_free(CameraRig.new()) as CameraRig
	add_child(rig)
	rig.setup(rider)
	rig._blend = blend
	rig._apply_cull_mask()
	return rig


func test_the_plate_is_on_the_horses_layer() -> void:
	var plate := _meshes(_second, "Visual/ShieldMount")
	# The greybox and the model both, or the check is of the stand-in alone.
	assert_int(plate.size()).is_greater(1)
	for mesh: MeshInstance3D in plate:
		assert_int(mesh.layers).is_equal(MountView.plate_layer(RailsPath.LANE_A))


func test_the_helm_and_arms_are_the_chairs_and_the_torso_is_shared() -> void:
	var body := MountView.body_layer(_second.target_id())
	var art := _second.get_node("Visual/KnightArt") as RiderArt
	var own := art.own_parts()
	# The helm and four pieces of arm.
	assert_int(own.size()).is_greater_equal(5)
	for mesh: MeshInstance3D in ArtLibrary.meshes_under(art):
		assert_int(mesh.layers).is_equal(body if own.has(mesh) else RiderView.SHARED_LAYER)
	# The world rifle is the chair's too: the viewmodel replaces it.
	var rifle := _meshes(_primary, "Visual/RifleMount/RifleArt")
	assert_int(rifle.size()).is_greater(10)
	for mesh: MeshInstance3D in rifle:
		assert_int(mesh.layers).is_equal(MountView.body_layer(_primary.target_id()))


func test_an_eye_at_the_hip_draws_its_plate_and_chest_but_not_its_head() -> void:
	var mask := _eye_on(_primary, 0.0).camera().cull_mask
	assert_int(mask & MountView.body_layer(_primary.target_id())).is_equal(0)
	assert_int(mask & RiderView.SHARED_LAYER).is_not_equal(0)
	assert_int(mask & MountView.plate_layer(RailsPath.LANE_A)).is_not_equal(0)
	assert_int(mask & MountView.banner_layer(RailsPath.LANE_A)).is_not_equal(0)


func test_a_scoped_primary_leaves_out_its_own_plate_but_not_its_second() -> void:
	var mask := _eye_on(_primary, 1.0).camera().cull_mask
	assert_int(mask & MountView.plate_layer(RailsPath.LANE_A)).is_equal(0)
	assert_int(mask & MountView.body_layer(_primary.target_id())).is_equal(0)
	assert_int(mask & MountView.banner_layer(RailsPath.LANE_A)).is_equal(0)
	# The screen is the M5 rule: the rider in front is never hidden.
	assert_int(mask & MountView.body_layer(_second.target_id())).is_not_equal(0)
	# And the other team's plate is the thing being shot at.
	assert_int(mask & MountView.plate_layer(RailsPath.LANE_B)).is_not_equal(0)


func test_a_seconds_glass_still_leaves_out_its_plate() -> void:
	var rig := _eye_on(_second, 1.0)
	assert_int(rig.camera().cull_mask & MountView.plate_layer(RailsPath.LANE_A)).is_equal(0)


func test_an_eye_draws_its_own_hands_and_not_the_other_views() -> void:
	var rig := _eye_on(_primary, 0.0)
	rig.set_viewmodel_bit(1 << (Viewmodel.FIRST_BIT + 1))
	var mask := rig.camera().cull_mask
	assert_int(mask & (1 << (Viewmodel.FIRST_BIT + 1))).is_not_equal(0)
	assert_int(mask & (1 << Viewmodel.FIRST_BIT)).is_equal(0)


func test_the_chase_camera_draws_the_whole_rider_and_no_hands() -> void:
	var rig := _eye_on(_primary, 0.0)
	rig.chase = true
	rig._apply_cull_mask()
	var mask := rig.camera().cull_mask
	assert_int(mask & MountView.body_layer(_primary.target_id())).is_not_equal(0)
	assert_int(mask & Viewmodel.LAYERS).is_equal(0)


func test_the_layer_bits_are_free() -> void:
	var plates := MountView.plate_layer(RailsPath.LANE_A) | MountView.plate_layer(RailsPath.LANE_B)
	var taken := Weather.VIEW_LAYERS
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		taken |= MountView.banner_layer(lane)
	for target: int in SeatTable.TARGETS:
		taken |= MountView.body_layer(target)
	assert_int(plates & taken).is_equal(0)
	assert_int(plates & 0b11).is_equal(0)
	# The hands are the last two of the sixteen in use.
	assert_int(Viewmodel.LAYERS & (taken | plates | 0b11)).is_equal(0)
	assert_int(Viewmodel.LAYERS).is_equal(0b1100_0000_0000_0000)
