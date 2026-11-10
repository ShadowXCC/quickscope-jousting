extends Node3D
class_name ArenaDressing
## The tournament ground, dressed (M11): the lists, the rails, the towers at
## either end and the trees beyond them.
##
## [b]Every repeated thing is a [MultiMesh], and the lane length is why.[/b] The
## arena is 700 m long and its outer rails are solid for all of it (see
## [StaticWorld]), so dressing them honestly means a fence that runs the whole
## way: as separate nodes that is seven hundred draw calls a side for scenery
## nobody looks at. One [MultiMesh] is one draw call however many panels are in
## it.
##
## [b]And every [MultiMesh] is cut into chunks with a visibility range.[/b] A
## [MultiMesh] is culled whole, so a single one spanning the lane would draw all
## 700 panels whenever any of them was on screen. Cut into 100 m runs, each with
## its own range, the far end of the arena costs nothing - and the fade lands
## inside the distance fog [ArenaBuilder] already draws, so nothing pops.
##
## [b]Nothing here is solid and nothing here is read by the simulation.[/b] What
## stops a bullet is [StaticWorld]'s box list, which is also what
## [ArenaBuilder] raises its collision from. This is a coat over that, the same
## way [MountArt] is a coat over the horse's capsules - so a fence panel is
## placed to sit on the rail it dresses and is measured by eye rather than by
## tools/pageant_report.gd, because being 2 cm out costs nothing a shot can see.

## How long a chunk of dressing is, in metres, and how far away one is drawn.
const CHUNK_M := 100.0
const SEEN_M := 340.0
const FADE_M := 70.0

## Metres between the pennants down the rail. They mark distance; the posts
## [ArenaBuilder] raises are what they fly from.
const PENNANT_SPACING := 100.0

## The seed every peer dresses its arena from.
##
## Cosmetic and identical everywhere, deliberately. Nothing downstream reads a
## tree - but two players describing the same pass should be describing the same
## ground, and a seed is cheaper than an apology.
const SEED := 0x10B11

var _layout: ArenaLayout
## The lists' stone, ordered from the crossing outwards so that showing the
## first N panels is a barrier the right length. See [method set_barrier_length].
var _lists: MultiMeshInstance3D
var _lists_step := 1.0


static func raise(parent: Node3D, layout: ArenaLayout) -> ArenaDressing:
	if not ArtLibrary.available():
		return null
	var dressing := ArenaDressing.new()
	dressing.name = "Dressing"
	dressing._layout = layout
	parent.add_child(dressing)
	dressing._build()
	return dressing


func _build() -> void:
	_rails()
	_barrier()
	_towers()
	_scenery()
	_pennants()


## The outer rails: a wooden fence on top of the solid box that tells a rider
## where the lane ends.
func _rails() -> void:
	var mesh := ArtLibrary.mesh(ArtLibrary.FENCE_SCENE)
	if mesh == null:
		return
	# The model is 1.45 m tall and the rail it dresses is 0.9 m. Panels are a
	# metre long and laid end to end.
	var scale := 0.9 / 1.45
	var half := _layout.lane_length * 0.5
	for side in [-1.0, 1.0]:
		var at := -half
		while at < half:
			var run := minf(CHUNK_M, half - at)
			var poses: Array[Transform3D] = []
			var z := at
			while z < at + run:
				poses.append(Transform3D(
					Basis.IDENTITY.scaled(Vector3(scale, scale, 1.0)),
					Vector3(side * _layout.lane_width, 0.0, z + 0.5)))
				z += 1.0
			_chunk("Rail", mesh, poses)
			at += run


## The lists: the tilt barrier, in stone.
##
## [b]Laid from the crossing outwards, so its length is one number.[/b] The
## barrier is exactly as long as the pass being ridden and is withdrawn
## altogether through a turnaround ([method ArenaLayout.barrier_length_for_pass]),
## and rebuilding a MultiMesh sixty times a second to animate that would be
## absurd. Ordering the panels centre-out means the first N of them are a
## barrier centred on the crossing, and [member MultiMesh.visible_instance_count]
## is the whole of the animation.
func _barrier() -> void:
	var mesh := ArtLibrary.mesh(ArtLibrary.WALL_SCENE)
	if mesh == null:
		return
	var scale_y := _layout.tilt_height / 1.31
	var scale_x := _layout.tilt_thickness / 0.5
	var longest := minf(_layout.barrier_length_for_pass(0), _layout.lane_length)
	_lists_step = 1.0
	var poses: Array[Transform3D] = []
	var at := _lists_step * 0.5
	while at < longest * 0.5 + _lists_step:
		for side in [-1.0, 1.0]:
			poses.append(Transform3D(
				Basis.IDENTITY.scaled(Vector3(scale_x, scale_y, _lists_step)),
				Vector3(0.0, 0.0, side * at)))
		at += _lists_step
	_lists = _chunk("Lists", mesh, poses, false)


## Show the panels that make up a barrier [param length] metres long.
func set_barrier_length(length: float) -> void:
	if _lists == null:
		return
	# Two panels a step, one each side of the crossing, so the count is the
	# reach doubled.
	var reach := maxf(0.0, length * 0.5)
	var want := clampi(int(ceilf(reach / maxf(0.01, _lists_step))) * 2,
		0, _lists.multimesh.instance_count)
	if _lists.multimesh.visible_instance_count != want:
		_lists.multimesh.visible_instance_count = want
	_lists.visible = want > 0


## A tower at each end of each lane, so a rider closing on the far line has
## something to read its distance against.
func _towers() -> void:
	var base := ArtLibrary.mesh(ArtLibrary.TOWER_BASE_SCENE)
	var mid := ArtLibrary.mesh(ArtLibrary.TOWER_MID_SCENE)
	var roof := ArtLibrary.mesh(ArtLibrary.TOWER_ROOF_SCENE)
	if base == null or mid == null or roof == null:
		return
	var half := _layout.lane_length * 0.5
	var out := _layout.lane_width + 4.0
	var stack: Array[Transform3D] = []
	var caps: Array[Transform3D] = []
	var roofs: Array[Transform3D] = []
	for x in [-out, out]:
		for z in [-half, half]:
			var foot := Vector3(x, 0.0, z)
			# Three metres of base and two of wall, which puts the parapet at
			# about the height of a rider's banner.
			for level in 3:
				stack.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.6),
					foot + Vector3(0.0, 1.6 * level, 0.0)))
			caps.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.6),
				foot + Vector3(0.0, 1.6 * 3.0, 0.0)))
			roofs.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.6),
				foot + Vector3(0.0, 1.6 * 4.0, 0.0)))
	_chunk("TowerBase", base, stack)
	_chunk("TowerMid", mid, caps)
	_chunk("TowerRoof", roof, roofs)


## Trees and rocks outside the rails, on the ground and off the lane.
##
## Placed from [constant SEED] and kept between the rails and the edge of the
## drawn ground: a tree beyond that would be standing on the sky.
func _scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var near := _layout.lane_width + 3.0
	var far := _layout.lane_width + _layout.ground_margin - 2.0
	var half := _layout.lane_length * 0.5
	var kinds := [
		[ArtLibrary.TREE_LARGE_SCENE, 2.6, 1.0],
		[ArtLibrary.TREE_SMALL_SCENE, 2.0, 1.2],
		[ArtLibrary.ROCKS_LARGE_SCENE, 1.4, 0.7],
		[ArtLibrary.ROCKS_SMALL_SCENE, 1.2, 1.0],
	]
	for kind: Array in kinds:
		var mesh := ArtLibrary.mesh(kind[0] as String)
		if mesh == null:
			continue
		var size := kind[1] as float
		var density := kind[2] as float
		var at := -half
		while at < half:
			var poses: Array[Transform3D] = []
			for _i in range(int(CHUNK_M * density / 8.0)):
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var where := Vector3(side * rng.randf_range(near, far), 0.0,
					at + rng.randf() * CHUNK_M)
				poses.append(Transform3D(
					Basis(Vector3.UP, rng.randf() * TAU).scaled(
						Vector3.ONE * size * rng.randf_range(0.8, 1.3)),
					where))
			_chunk("Scenery", mesh, poses)
			at += CHUNK_M


## A pennant beside the rail every hundred metres, flown from the range posts.
func _pennants() -> void:
	var mesh := ArtLibrary.mesh(ArtLibrary.PENNANT_SCENE)
	if mesh == null or PENNANT_SPACING <= 0.0:
		return
	var half := _layout.lane_length * 0.5
	var poses: Array[Transform3D] = []
	var z := -half
	while z <= half + 0.01:
		for side in [-1.0, 1.0]:
			poses.append(Transform3D(
				Basis(Vector3.UP, PI * 0.5 * side).scaled(Vector3.ONE * 1.4),
				Vector3(side * _layout.lane_width, 2.2, z)))
		z += PENNANT_SPACING
	_chunk("Pennants", mesh, poses)


## One [MultiMeshInstance3D] holding [param poses].
##
## [param ranged] gives it a visibility range; the lists do not get one, because
## the barrier is the thing a pass is ridden alongside and it has to be there at
## 500 m.
func _chunk(part: String, mesh: Mesh, poses: Array[Transform3D],
		ranged: bool = true) -> MultiMeshInstance3D:
	if poses.is_empty():
		return null
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = poses.size()
	for i in poses.size():
		multi.set_instance_transform(i, poses[i])
	var node := MultiMeshInstance3D.new()
	node.name = part
	node.multimesh = multi
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ranged:
		node.visibility_range_end = SEEN_M
		node.visibility_range_end_margin = FADE_M
		node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(node)
	return node
