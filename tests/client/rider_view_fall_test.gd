extends GdUnitTestSuite
## The drawn fall, through the real views and the real figure (v0.18.2).
##
## [RiderFall] is tested on its own numbers; this is the wiring and the figure.
## The models are loaded without a window ([member ArtLibrary.allow_headless]),
## so what is measured is the geometry a player would see, not a stand-in for it.
##
## [b]Why the vertices are counted.[/b] The first build passed every test of the
## fall's own numbers and still drew a pair of boots: the body had landed with
## its torso pointing into the ground. Nothing short of the mesh could say so.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const DEATH := 1030

var _mount: Mount
var _primary: Rider
var _second: Rider


func before_test() -> void:
	ArtLibrary.allow_headless = true
	_mount = auto_free(MOUNT_SCENE.instantiate()) as Mount
	_mount.configure(RailsPath.LANE_B, RailsPath.with_layout(ArenaLayout.new()), RiderTuning.new())
	add_child(_mount)
	_primary = _mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	_second = _mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	_primary.peer_id = 1
	_second.peer_id = 2
	# Room on both sides, so the rolled side is the one drawn.
	_mount.lateral = 5.0


func after_test() -> void:
	ArtLibrary.allow_headless = false


func _view(rider: Rider) -> RiderView:
	return rider.get_node("Visual") as RiderView


func _art(rider: Rider) -> RiderArt:
	return rider.get_node_or_null("Visual/KnightArt") as RiderArt


## Gallop from [param from] to [param to], drawing every tick on the views' own
## clocks, as the killcam drives its ghosts.
func _ride(from: int, to: int) -> void:
	for tick in range(from, to + 1):
		_mount.distance = 100.0 + float(tick - 1000) * 14.0 / 60.0
		_mount.apply_transform(tick)
		for rider: Rider in [_primary, _second]:
			var view := _view(rider)
			view.clock = float(tick)
			view._process(1.0 / 60.0)


## Every drawn vertex of [param art], in world metres.
func _drawn(art: RiderArt) -> PackedVector3Array:
	var out: PackedVector3Array = []
	for mesh: MeshInstance3D in art.meshes():
		if not mesh.is_visible_in_tree():
			continue
		for s in mesh.mesh.get_surface_count():
			var verts: PackedVector3Array = mesh.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in verts:
				out.append(mesh.global_transform * v)
	return out


func test_the_figure_is_loaded() -> void:
	await get_tree().process_frame
	assert_object(_art(_primary)).is_not_null()
	assert_object(_art(_second)).is_not_null()


func test_the_saddle_is_empty_when_the_survivor_reseats() -> void:
	await get_tree().process_frame
	_ride(1000, DEATH - 1)
	_primary.death_tick = DEATH
	var reseat := DEATH + _mount.round_tuning.reseat_ticks()
	_ride(DEATH, reseat)
	var survivor := _second.global_transform * FigureSpec.RIDER_HIP
	var corpse := _art(_primary).global_transform * FigureSpec.RIDER_HIP
	assert_vector(_second.position).is_equal(Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_PRIMARY])
	assert_float(corpse.distance_to(survivor)).is_greater(1.2)
	# And no part of the body is left where the survivor now sits: nothing
	# drawn within a torso's width of the saddle above the horse's back.
	var crowding := 0
	for v in _drawn(_art(_primary)):
		var local := _second.global_transform.affine_inverse() * v
		if local.y > 1.5 and Vector2(local.x, local.z).length() < Hitboxes.TORSO_RADIUS:
			crowding += 1
	assert_int(crowding).is_equal(0)


func test_the_survivor_sits_up_in_the_saddle() -> void:
	await get_tree().process_frame
	_ride(1000, DEATH - 1)
	var upright := _second.get_node("Visual/KnightArt/Fold/Twist/BodyUpright") as MeshInstance3D
	var hunched := _second.get_node("Visual/KnightArt/Fold/Twist/Body") as MeshInstance3D
	assert_bool(upright.visible).is_false()
	assert_bool(hunched.visible).is_true()
	_primary.death_tick = DEATH
	_ride(DEATH, DEATH + _mount.round_tuning.reseat_ticks())
	assert_bool(upright.visible).is_true()
	assert_bool(hunched.visible).is_false()


func test_the_fallen_body_lies_on_the_ground_not_in_it() -> void:
	await get_tree().process_frame
	_ride(1000, DEATH - 1)
	_primary.death_tick = DEATH
	_ride(DEATH, DEATH + 180)
	var points := _drawn(_art(_primary))
	var buried := 0
	var low := INF
	var high := -INF
	for v in points:
		low = minf(low, v.y)
		high = maxf(high, v.y)
		if v.y < -0.2:
			buried += 1
	var share := float(buried) / float(maxi(1, points.size()))
	print("[fall] verts=%d buried=%.1f%% low=%.2f high=%.2f" % [points.size(), share * 100.0, low, high])
	assert_bool(_art(_primary).is_visible_in_tree()).is_true()
	# Face down, the arms - authored reaching forward for the rifle - go under
	# the chest, and the kneecaps sink a hand's width. Nothing else may: the
	# first build had 20% of the figure, torso and head, deep in the lists.
	assert_float(share).is_less(0.15)
	assert_float(low).is_greater(-0.5)
	# Lying down: nothing stands taller than a knee.
	assert_float(high).is_less(0.9)


func test_a_new_round_puts_the_body_back() -> void:
	await get_tree().process_frame
	_ride(1000, DEATH - 1)
	_primary.death_tick = DEATH
	_ride(DEATH, DEATH + 120)
	assert_bool(_art(_primary).top_level).is_true()
	_primary.death_tick = -1
	_ride(DEATH + 121, DEATH + 122)
	assert_bool(_art(_primary).top_level).is_false()
	assert_vector(_art(_primary).position).is_equal(Vector3.ZERO)
	assert_bool((_second.get_node("Visual/KnightArt/Fold/Twist/Body") as MeshInstance3D).visible).is_true()


func test_a_body_first_seen_already_fallen_is_not_drawn() -> void:
	# A killcam opening after a death, or a peer arriving mid-round: where the
	# body fell is not known, so it is not drawn rather than drawn wrong.
	await get_tree().process_frame
	_primary.death_tick = DEATH
	_view(_primary).restart()
	_ride(DEATH + 60, DEATH + 62)
	assert_bool(_art(_primary).visible).is_false()
	# But one seen slumping in the saddle is followed off it.
	_view(_primary).restart()
	_ride(DEATH + 5, DEATH + 60)
	assert_bool(_art(_primary).visible).is_true()
	assert_bool(_art(_primary).top_level).is_true()
