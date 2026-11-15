extends GdUnitTestSuite
## A team's own plate leaves its scoped views (v0.18.3).
##
## [b]What this pins.[/b] A second screening its primary's head holds the plate
## high, 0.9 m in front of the primary's raised sight, and until v0.18.3 it was
## on the second's own body layer - so the primary's scope, live and in every
## killcam, was a wall of maroon for as long as the second covered it. The plate
## is now on its horse's layer, which both riders' scoped cameras leave out. The
## second's body is not: M5's screen is still drawn for the primary it protects.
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


func _rig_on(rider: Rider) -> CameraRig:
	var rig := auto_free(CameraRig.new()) as CameraRig
	add_child(rig)
	rig.setup(rider)
	return rig


func test_the_plate_is_on_the_horses_layer() -> void:
	var plate := _meshes(_second, "Visual/ShieldMount")
	# The greybox and the model both, or the check is of the stand-in alone.
	assert_int(plate.size()).is_greater(1)
	for mesh: MeshInstance3D in plate:
		assert_int(mesh.layers).is_equal(MountView.plate_layer(RailsPath.LANE_A))


func test_the_seconds_body_keeps_its_own_layer() -> void:
	var body := MountView.body_layer(_second.target_id())
	var art := _meshes(_second, "Visual/KnightArt")
	assert_int(art.size()).is_greater(0)
	for mesh: MeshInstance3D in art:
		assert_int(mesh.layers).is_equal(body)
	assert_int((_second.get_node("Visual/Body") as MeshInstance3D).layers).is_equal(body)


func test_a_scoped_primary_leaves_out_its_own_plate_but_not_its_second() -> void:
	var rig := _rig_on(_primary)
	rig._apply_cull_mask(true)
	var mask := rig.camera().cull_mask
	assert_int(mask & MountView.plate_layer(RailsPath.LANE_A)).is_equal(0)
	assert_int(mask & MountView.body_layer(_primary.target_id())).is_equal(0)
	assert_int(mask & MountView.banner_layer(RailsPath.LANE_A)).is_equal(0)
	# The screen is the M5 rule: the rider in front is never hidden.
	assert_int(mask & MountView.body_layer(_second.target_id())).is_not_equal(0)
	# And the other team's plate is the thing being shot at.
	assert_int(mask & MountView.plate_layer(RailsPath.LANE_B)).is_not_equal(0)


func test_a_seconds_glass_still_leaves_out_its_plate() -> void:
	var rig := _rig_on(_second)
	rig._apply_cull_mask(true)
	assert_int(rig.camera().cull_mask & MountView.plate_layer(RailsPath.LANE_A)).is_equal(0)


func test_riding_draws_the_plate() -> void:
	var rig := _rig_on(_primary)
	rig._apply_cull_mask(false)
	assert_int(rig.camera().cull_mask & MountView.plate_layer(RailsPath.LANE_A)).is_not_equal(0)


func test_the_plate_bits_are_free() -> void:
	var plates := MountView.plate_layer(RailsPath.LANE_A) | MountView.plate_layer(RailsPath.LANE_B)
	var taken := Weather.VIEW_LAYERS
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		taken |= MountView.banner_layer(lane)
	for target: int in SeatTable.TARGETS:
		taken |= MountView.body_layer(target)
	assert_int(plates & taken).is_equal(0)
	assert_int(plates & 0b11).is_equal(0)
