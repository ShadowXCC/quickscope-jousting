extends Node3D
class_name ArenaDressing
## The tournament ground, dressed: the lists, the rails, the towers at either
## end, the wood beyond them and the pavilions behind the start lines.
##
## [b]Every prop is generated from numbers in this repository (M13).[/b] M11
## dressed the arena in Kenney's Castle Kit and spent its placement code scaling
## somebody else's export into the arena's metres - 0.9/1.45 for a fence panel,
## 1.6 for a tower course, 2.6 for a tree. [DressingSpec] authors them at 1:1
## instead, so the only scales left below are the two that mean something: the
## layout's own [member ArenaLayout.tilt_height], and the random size jitter that
## keeps a seeded wood from looking stamped. A run whose props are all instanced
## at 1.0 is the same one-line proof [code]scale_horse=1.0000[/code] was for the
## figures at M12.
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
## What the props [i]are[/i] measured against is
## [constant DressingSpec.EXTENTS], by the generator: the placement numbers below
## were written for props of a particular size, and a prop that outgrew them
## would leave a gap between every fence panel down 700 m of rail.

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
	_pavilions()
	_scenery()
	_pennants()


## The outer rails: a wooden fence on top of the solid box that tells a rider
## where the lane ends.
##
## The panel is a metre long and 0.9 m tall because
## [constant DressingSpec.FENCE_LENGTH] and
## [constant DressingSpec.FENCE_HEIGHT] say so, and the rail box under it is
## 0.9 m: panels are laid end to end at 1.0 and instanced at 1.0.
func _rails() -> void:
	var mesh := ArtLibrary.prop(DressingSpec.FENCE)
	if mesh == null:
		return
	var half := _layout.lane_length * 0.5
	for side in [-1.0, 1.0]:
		var at := -half
		while at < half:
			var run := minf(CHUNK_M, half - at)
			var poses: Array[Transform3D] = []
			var z := at
			while z < at + run:
				poses.append(Transform3D(Basis.IDENTITY,
					Vector3(side * _layout.lane_width, 0.0,
						z + DressingSpec.FENCE_LENGTH * 0.5)))
				z += DressingSpec.FENCE_LENGTH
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
##
## [b]The panel is a unit cube and the layout is what sizes it.[/b] This is the
## one prop the dressing still scales, and it scales it by the arena's own
## numbers rather than by arithmetic about a model: the stone is
## [member ArenaLayout.tilt_thickness] wide and
## [member ArenaLayout.tilt_height] tall, which are the same two numbers
## [method StaticWorld.tilt_box] builds the thing that stops a bullet from. Move
## the tilt height in the layout resource and the stone follows it.
func _barrier() -> void:
	var mesh := ArtLibrary.prop(DressingSpec.LISTS)
	if mesh == null:
		return
	var longest := minf(_layout.barrier_length_for_pass(0), _layout.lane_length)
	_lists_step = 1.0
	var poses: Array[Transform3D] = []
	var at := _lists_step * 0.5
	while at < longest * 0.5 + _lists_step:
		for side in [-1.0, 1.0]:
			poses.append(Transform3D(
				Basis.IDENTITY.scaled(Vector3(_layout.tilt_thickness,
					_layout.tilt_height, _lists_step)),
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
##
## Three courses of wall, a parapet and a roof, stacked at
## [constant DressingSpec.TOWER_COURSE] - which is the height each course is
## authored at, so the stack is one number rather than a spacing and a scale that
## have to agree.
func _towers() -> void:
	var base := ArtLibrary.prop(DressingSpec.TOWER_BASE)
	var mid := ArtLibrary.prop(DressingSpec.TOWER_MID)
	var roof := ArtLibrary.prop(DressingSpec.TOWER_ROOF)
	if base == null or mid == null or roof == null:
		return
	var course := DressingSpec.TOWER_COURSE
	var half := _layout.lane_length * 0.5
	var out := _layout.lane_width + 4.0
	var stack: Array[Transform3D] = []
	var caps: Array[Transform3D] = []
	var roofs: Array[Transform3D] = []
	for x in [-out, out]:
		for z in [-half, half]:
			var foot := Vector3(x, 0.0, z)
			# Three courses of wall, which puts the parapet at about the height
			# of a rider's banner.
			for level in 3:
				stack.append(Transform3D(Basis.IDENTITY,
					foot + Vector3(0.0, course * level, 0.0)))
			caps.append(Transform3D(Basis.IDENTITY,
				foot + Vector3(0.0, course * 3.0, 0.0)))
			roofs.append(Transform3D(Basis.IDENTITY,
				foot + Vector3(0.0, course * 4.0, 0.0)))
	_chunk("TowerBase", base, stack)
	_chunk("TowerMid", mid, caps)
	_chunk("TowerRoof", roof, roofs)


## A pavilion behind each start line (M13).
##
## [b]The one thing M13 adds rather than replaces, and it is placed to stay out
## of the way.[/b] A rider's whole world is the corridor between the rails with
## the opponent dead ahead, so a new object on screen belongs beside that
## corridor and behind the line a pass starts on - never in it. See
## [constant DressingSpec.PAVILION_OUT]. What they buy is that the end of a 700 m
## lane reads as somewhere a tournament is being held rather than as where the
## ground stops.
func _pavilions() -> void:
	var mesh := ArtLibrary.prop(DressingSpec.PAVILION)
	if mesh == null:
		return
	var poses: Array[Transform3D] = []
	for where in DressingSpec.pavilions(_layout.lane_length * 0.5, _layout.lane_width):
		# Unturned, and that is not an omission: the hexagon is authored with a
		# flat and a doorway facing +X and -X, which is where the lane is from
		# either side of it. Turning it would present a corner to the only
		# direction anybody looks from.
		poses.append(Transform3D(Basis.IDENTITY, where))
	_chunk("Pavilions", mesh, poses)


## Trees and rocks outside the rails, on the ground and off the lane.
##
## Placed from [constant SEED] and kept between the rails and the edge of the
## drawn ground: a tree beyond that would be standing on the sky.
##
## [b]And kept out of the pavilions, by rejection rather than by a different
## seed.[/b] The wood is scattered anywhere between the rail and the edge of the
## drawn ground, which from M13 is exactly where the tents stand - so without
## this a large tree grows through a tent roof, in the same place on every peer,
## for ever. Rejecting a placement is still a function of the same seed, so every
## peer rejects the same ones and the arena stays identical everywhere.
func _scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var near := _layout.lane_width + 3.0
	var far := _layout.lane_width + _layout.ground_margin - 2.0
	var half := _layout.lane_length * 0.5
	# The props are authored in the arena's own metres, so the only scale here is
	# the jitter: a wood of identically sized trees reads as wallpaper.
	var kinds := [
		[DressingSpec.TREE_LARGE, 1.0],
		[DressingSpec.TREE_SMALL, 1.2],
		[DressingSpec.ROCK_LARGE, 0.7],
		[DressingSpec.ROCK_SMALL, 1.0],
	]
	for kind: Array in kinds:
		var mesh := ArtLibrary.prop(kind[0] as StringName)
		if mesh == null:
			continue
		var density := kind[1] as float
		var at := -half
		while at < half:
			var poses: Array[Transform3D] = []
			for _i in range(int(CHUNK_M * density / 8.0)):
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var where := Vector3(side * rng.randf_range(near, far), 0.0,
					at + rng.randf() * CHUNK_M)
				var turn := rng.randf() * TAU
				var size := rng.randf_range(0.8, 1.3)
				if not DressingSpec.clear_of_pavilions(where, half, _layout.lane_width):
					continue
				poses.append(Transform3D(
					Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), where))
			_chunk("Scenery", mesh, poses)
			at += CHUNK_M


## A pennant beside the rail every hundred metres, flown from the range posts.
##
## [b]One chunk a side, each in that side's lane colour.[/b] The rails are the
## outer edges of the two lanes, so a pennant can say whose side of the lists it
## is on - which is the one piece of information a rider reads off the scenery.
## It does not compete with the thing the art direction protects: the props fade
## out at [constant SEEN_M], well inside the fog, so at the ranges a pass is
## fought at the only saturated colour on screen is still a rider's own banner.
func _pennants() -> void:
	var mesh := ArtLibrary.prop(DressingSpec.PENNANT)
	if mesh == null or PENNANT_SPACING <= 0.0:
		return
	var half := _layout.lane_length * 0.5
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var side := -1.0 if lane == RailsPath.LANE_A else 1.0
		var poses: Array[Transform3D] = []
		var z := -half
		while z <= half + 0.01:
			poses.append(Transform3D(Basis(Vector3.UP, PI * 0.5 * side),
				Vector3(side * _layout.lane_width, 2.2, z)))
			z += PENNANT_SPACING
		var chunk := _chunk("Pennants%s" % RailsPath.lane_name(lane), mesh, poses)
		if chunk != null:
			chunk.material_override = MountView.flat(MountView.colour_of(lane))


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
