extends Node
## Reads back the dressed arena (M13).
##
##   tools/godot.sh --headless tools/ground_report.tscn
##
## [b]Three claims no earlier instrument makes.[/b]
## [code]tools/pageant_report.gd[/code] measures the figures against the volumes
## a shot is resolved against, and [code]tools/forge_report.gd[/code] reads back
## what the figures are made of. Neither looks at the ground, and the ground
## fails differently:
##
##   1. a prop that will not load leaves a [MultiMesh] with no mesh in it, which
##      draws nothing and reports nothing
##   2. a prop instanced at anything but 1.0 is M11's art pass creeping back -
##      the whole point of generating the dressing is that the placement numbers
##      and the authored sizes are the same numbers, so a scale factor anywhere
##      here means one of them moved
##   3. a prop placed where the old one was not would quietly re-dress the arena
##      while every other check passed
##
## Prints GROUND lines for [code]tools/ground_check.sh[/code] to read, in the same
## shape as the ART, FORGE and PERF lines the other tools print.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")

## Which chunks are allowed to be instanced at anything but 1.0, and what they
## may be instanced at.
##
## [b]Two, and both scales mean something.[/b] The lists are scaled by the
## layout's own tilt height and thickness, which is what keeps the stone and the
## box that stops a bullet one set of numbers; the wood is scaled by the seeded
## jitter, because a wood of identically sized trees reads as wallpaper.
## Everything else is 1.0, and that is the milestone.
const SCALED := ["Lists", "Scenery"]

var _problems := 0


func _ready() -> void:
	ArtLibrary.allow_headless = true
	print("")
	_report_props()
	await _report_dressing()
	await _report_banner()
	print("GROUND problems=%d" % _problems)
	print("GROUND done")
	get_tree().quit(1 if _problems > 0 else 0)


## Every prop the build names, loaded, with its surfaces and its size.
##
## Named from [DressingSpec] rather than listed here, for the reason
## [code]tools/forge_report.gd[/code] gives: the props the game asks for are the
## props that have to be on disk, so the list has to be the game's own.
func _report_props() -> void:
	for part: StringName in DressingSpec.DRESSING_PARTS:
		var mesh := ArtLibrary.prop(part) as ArrayMesh
		if mesh == null:
			print("GROUND FAIL prop %s would not load" % part)
			_problems += 1
			continue
		var tris := 0
		var split := ""
		var painted := 0
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			@warning_ignore("integer_division")
			tris += verts.size() / 3
			split += "%s%s" % ["/" if s > 0 else "", mesh.surface_get_name(s)]
			if mesh.surface_get_material(s) != null:
				painted += 1
		var box := mesh.get_aabb()
		var want := DressingSpec.EXTENTS[part] as Vector3
		print("GROUND prop=%-11s tris=%4d split=%-13s coloured=%d size=(%.2f,%.2f,%.2f)" % [
			part, tris, split, painted, box.size.x, box.size.y, box.size.z])
		for axis in 3:
			if box.size[axis] > want[axis] + DressingSpec.EXTENT_SLACK:
				print("GROUND FAIL %s is over its box on axis %d" % [part, axis])
				_problems += 1
		# Nothing on the ground is ever painted with a camo, so a prop's colours
		# have to be on the mesh - a MultiMeshInstance3D has no per-surface
		# override to hang one on. See ArtLibrary.prop.
		var lane_painted := part == DressingSpec.PENNANT or part == DressingSpec.BANNER
		if not lane_painted and painted != mesh.get_surface_count():
			print("GROUND FAIL %s has %d of %d surfaces coloured" % [
				part, painted, mesh.get_surface_count()])
			_problems += 1
		if lane_painted and painted != 0:
			print("GROUND FAIL %s carries a colour of its own and is lane-painted" % part)
			_problems += 1


## The arena, dressed, read back chunk by chunk.
func _report_dressing() -> void:
	var arena := ArenaBuilder.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(LAYOUT)
	await get_tree().process_frame

	var dressing := arena.get_node_or_null("Dressing") as ArenaDressing
	if dressing == null:
		print("GROUND FAIL the arena raised no dressing")
		_problems += 1
		return

	# Every prop the dressing drew, by identity against what the library loads:
	# a chunk holding some other mesh would be a chunk drawing something that is
	# not in this repository.
	var known := {}
	for part: StringName in DressingSpec.DRESSING_PARTS:
		known[ArtLibrary.prop(part)] = part
	var counts := {}
	var tris := 0
	var chunks := 0
	for child in dressing.get_children():
		var multi := child as MultiMeshInstance3D
		if multi == null:
			print("GROUND FAIL %s is not a MultiMesh" % child.name)
			_problems += 1
			continue
		chunks += 1
		var mesh := multi.multimesh.mesh
		if mesh == null or not known.has(mesh):
			print("GROUND FAIL %s draws a mesh no generator wrote" % multi.name)
			_problems += 1
			continue
		var part := known[mesh] as StringName
		counts[part] = (counts.get(part, 0) as int) + multi.multimesh.instance_count
		var per := 0
		for s in (mesh as ArrayMesh).get_surface_count():
			@warning_ignore("integer_division")
			per += (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		tris += per * multi.multimesh.instance_count
		_check_scales(multi, part)
	for part: StringName in counts:
		print("GROUND placed=%-11s instances=%4d" % [part, counts[part]])
	print("GROUND chunks=%d tris=%d" % [chunks, tris])

	_check_placement(counts)
	_check_barrier(dressing)


## No prop is instanced at a scale, except the two that mean something.
##
## [b]This is M13's one-line proof, and it is the same one M12 printed.[/b] M12
## reported [code]scale_horse=1.0000[/code] to show that no fitting was happening
## to the figures any more. The dressing's equivalent is that every transform in
## every chunk has an identity basis: the props are authored in the arena's own
## metres, so there is nothing left to scale them by.
func _check_scales(multi: MultiMeshInstance3D, part: StringName) -> void:
	var exempt := false
	for name: String in SCALED:
		if multi.name.begins_with(name):
			exempt = true
	var worst := 0.0
	for i in multi.multimesh.instance_count:
		var scale := multi.multimesh.get_instance_transform(i).basis.get_scale()
		if exempt:
			continue
		worst = maxf(worst, (scale - Vector3.ONE).length())
	if exempt:
		return
	if worst > 0.001:
		print("GROUND FAIL %s is instanced at a scale (%.4f off 1.0)" % [
			multi.name, worst])
		_problems += 1


## The placement numbers, recomputed from the layout rather than remembered.
##
## [b]Recomputed, because the claim is about the layout and not about 700.[/b]
## docs/DESIGN.md has the arena data-driven: lengthening the lane in
## [code]arena_layout.tres[/code] has to lengthen the fence, and a check with 700
## written in it would pass while the fence stopped at the old end line.
func _check_placement(counts: Dictionary) -> void:
	var half := LAYOUT.lane_length * 0.5
	var want := {
		# A metre of fence per metre of rail, both sides.
		DressingSpec.FENCE: int(roundf(LAYOUT.lane_length / DressingSpec.FENCE_LENGTH)) * 2,
		# Three courses, a parapet and a roof at each of four corners.
		DressingSpec.TOWER_BASE: 12,
		DressingSpec.TOWER_MID: 4,
		DressingSpec.TOWER_ROOF: 4,
		# One tent behind each end of each lane.
		DressingSpec.PAVILION: 4,
		# A pennant every hundred metres, each end included, down both rails.
		DressingSpec.PENNANT: (int(LAYOUT.lane_length / ArenaDressing.PENNANT_SPACING) + 1) * 2,
		# Two panels a metre of barrier, at its longest.
		DressingSpec.LISTS: (int(minf(LAYOUT.barrier_length_for_pass(0),
			LAYOUT.lane_length) * 0.5) + 1) * 2,
	}
	for part: StringName in want:
		var got := counts.get(part, 0) as int
		if got != (want[part] as int):
			print("GROUND FAIL %s is placed %d times, not %d" % [part, got, want[part]])
			_problems += 1
	# The wood is seeded and some of it is rejected for standing in a tent, so
	# what is checked is that there is a wood at all and that the rejection did
	# not eat it.
	for part: StringName in [DressingSpec.TREE_LARGE, DressingSpec.TREE_SMALL,
			DressingSpec.ROCK_LARGE, DressingSpec.ROCK_SMALL]:
		var got := counts.get(part, 0) as int
		var attempts := int(ArenaDressing.CHUNK_M / 8.0) \
			* int(LAYOUT.lane_length / ArenaDressing.CHUNK_M)
		if got < attempts / 2:
			print("GROUND FAIL only %d of %s survived placement" % [part, got])
			_problems += 1
	print("GROUND lane=%.0fm width=%.0fm pavilions=%d clear=%.1fm" % [
		LAYOUT.lane_length, LAYOUT.lane_width,
		DressingSpec.pavilions(half, LAYOUT.lane_width).size(),
		DressingSpec.PAVILION_CLEAR])


## The barrier still animates, and the stone still follows the box.
##
## The lists are the one chunk with no visibility range and the one chunk whose
## instance count changes every frame of a turnaround. A generated panel that
## broke [method ArenaDressing.set_barrier_length] would leave a stone wall
## standing through a turnaround the simulation says is not there.
func _check_barrier(dressing: ArenaDressing) -> void:
	var lists := dressing.get_node_or_null("Lists") as MultiMeshInstance3D
	if lists == null:
		print("GROUND FAIL the lists were never laid")
		_problems += 1
		return
	var full := lists.multimesh.instance_count
	dressing.set_barrier_length(0.0)
	var withdrawn := lists.multimesh.visible_instance_count
	if withdrawn != 0 or lists.visible:
		print("GROUND FAIL the barrier does not withdraw (%d panels, visible=%s)" % [
			withdrawn, lists.visible])
		_problems += 1
	var shortest := LAYOUT.separation_for_pass(99)
	dressing.set_barrier_length(shortest)
	var short_panels := lists.multimesh.visible_instance_count
	dressing.set_barrier_length(LAYOUT.barrier_length_for_pass(0))
	var long_panels := lists.multimesh.visible_instance_count
	print("GROUND barrier panels=%d withdrawn=%d at_%.0fm=%d at_%.0fm=%d" % [
		full, withdrawn, shortest, short_panels,
		LAYOUT.barrier_length_for_pass(0), long_panels])
	if not (short_panels < long_panels and long_panels <= full):
		print("GROUND FAIL the barrier does not grow with the pass")
		_problems += 1


## The rider's banner is the generated cloth, in its lane's colour, and the
## greybox plate it replaces is not drawn.
func _report_banner() -> void:
	var mount := MOUNT_SCENE.instantiate() as Mount
	mount.configure(RailsPath.LANE_B, RailsPath.with_layout(LAYOUT),
		RiderTuning.new(), RifleTuning.new())
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		(mount.seat_at(seat) as Rider).peer_id = 1
	mount.place_for_pass(LAYOUT.separation_for_pass(0))
	await get_tree().process_frame
	await get_tree().process_frame

	var cloth := mount.get_node_or_null("Visual/Cloth") as MeshInstance3D
	if cloth == null:
		print("GROUND FAIL the rider flies no banner")
		_problems += 1
		return
	var generated := cloth.mesh == ArtLibrary.prop(DressingSpec.BANNER)
	var plate := mount.get_node_or_null("Visual/Banner") as MeshInstance3D
	var worn := cloth.material_override as StandardMaterial3D
	var lane := MountView.colour_of(RailsPath.LANE_B)
	print("GROUND banner generated=%s foot=(%.2f,%.2f,%.2f) lod=%.1f greybox_drawn=%s colour=(%.2f,%.2f,%.2f)" % [
		generated, cloth.position.x, cloth.position.y, cloth.position.z,
		cloth.lod_bias, plate != null and plate.visible,
		worn.albedo_color.r if worn != null else -1.0,
		worn.albedo_color.g if worn != null else -1.0,
		worn.albedo_color.b if worn != null else -1.0])
	if not generated:
		print("GROUND FAIL the banner is not the generated cloth")
		_problems += 1
	if plate != null and plate.visible:
		print("GROUND FAIL the greybox banner is drawn inside the cloth")
		_problems += 1
	if worn == null or not worn.albedo_color.is_equal_approx(lane):
		print("GROUND FAIL the banner is not in its lane's colour")
		_problems += 1
	# Never simplified: this is the shape a rider is found by at 500 m.
	if cloth.lod_bias > 0.001:
		print("GROUND FAIL the banner may be decimated (lod_bias=%.2f)" % cloth.lod_bias)
		_problems += 1
