extends Node
## Reads back what the generated figures are made of (M12).
##
##   tools/godot.sh --headless tools/forge_report.tscn
##
## [b]Two claims that the fit report cannot make.[/b]
## [code]tools/pageant_report.gd[/code] measures where the geometry [i]is[/i],
## which is the hard half; it says nothing about whether every part the build
## names actually exists, or about which surface the paint lands on. Both of
## those fail silently in the worst way: a part that will not load leaves a limb
## simply missing, and a camo that reaches surface 1 paints the mane, the hooves
## and the visor - the dark edges the 500 m silhouette is read by.
##
## Prints FORGE lines for [code]tools/forge_check.sh[/code] to read, in the same
## shape as the ART and PERF lines the other tools print.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")

## A camo with a pattern and a palette, so a readback can tell paint from a flat
## colour. Any real id would do; this is the one every player owns.
const WORN := &"horse_hide"

var _problems := 0


func _ready() -> void:
	ArtLibrary.allow_headless = true
	print("")
	_report_parts()
	await _report_paint()
	print("FORGE problems=%d" % _problems)
	print("FORGE done")
	get_tree().quit(1 if _problems > 0 else 0)


## Every part the build names, loaded, with its surface split.
##
## [b]Named from [FigureSpec] rather than listed here.[/b] The point is that the
## parts the [i]game[/i] asks for are the parts on disk, so the list has to be
## the game's own. A check with its own copy of the list would pass while the
## build asked for something that was never generated.
func _report_parts() -> void:
	var names: Array[StringName] = []
	names.append_array(FigureSpec.HORSE_PARTS)
	names.append_array(FigureSpec.RIDER_PARTS)
	for part: StringName in names:
		var mesh := ArtLibrary.part(part)
		if mesh == null:
			print("FORGE FAIL part %s would not load" % part)
			_problems += 1
			continue
		var surfaces := mesh.get_surface_count()
		var split := ""
		for s in surfaces:
			split += "%s%s" % ["/" if s > 0 else "", mesh.surface_get_name(s)]
		var tris := 0
		for s in surfaces:
			var arrays := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			@warning_ignore("integer_division")
			tris += verts.size() / 3
		print("FORGE part=%-15s loaded=1 surfaces=%d split=%-11s tris=%4d" % [
			part, surfaces, split, tris])
		# Surface 0 is the paintable one on every part, with or without a
		# surface above it. See FigureSpec.PAINTED_SURFACE.
		if mesh.surface_get_name(FigureSpec.PAINTED_SURFACE) != "paint":
			print("FORGE FAIL %s surface 0 is not the paintable one" % part)
			_problems += 1


## Where a camo actually lands once a horse has been painted.
##
## [b]Read off a real mount through the real path.[/b] The paint is applied by
## [method MountView.paint], which is what the published loadout table drives in
## a match, rather than by reaching into [MountArt] - a check that painted the
## meshes itself would be checking its own call.
func _report_paint() -> void:
	var mount := MOUNT_SCENE.instantiate() as Mount
	mount.configure(RailsPath.LANE_A, RailsPath.with_layout(LAYOUT),
		RiderTuning.new(), RifleTuning.new())
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		(mount.seat_at(seat) as Rider).peer_id = 1
	mount.place_for_pass(LAYOUT.separation_for_pass(0))
	await get_tree().process_frame
	await get_tree().process_frame

	var view := mount.get_node_or_null("Visual") as MountView
	if view == null:
		print("FORGE FAIL the mount had no view to paint")
		_problems += 1
		return
	view.paint(Loadout.make(WORN, &"rifle_gunmetal"))
	await get_tree().process_frame

	var art := mount.get_node_or_null("Visual/HorseArt") as MountArt
	if art == null:
		print("FORGE FAIL no horse was drawn")
		_problems += 1
		return
	var painted := 0
	var fixed := 0
	for mesh: MeshInstance3D in art.meshes():
		for s in mesh.mesh.get_surface_count():
			var worn := mesh.get_surface_override_material(s)
			var is_camo := worn is ShaderMaterial
			var wants := s == FigureSpec.PAINTED_SURFACE
			if is_camo:
				painted += 1
			else:
				fixed += 1
			if is_camo and not wants:
				print("FORGE FAIL %s surface %d took the camo and must not" % [
					mesh.name, s])
				_problems += 1
			if wants and not is_camo:
				print("FORGE FAIL %s surface %d went unpainted" % [mesh.name, s])
				_problems += 1
	print("FORGE paint camo=%s surfaces_painted=%d surfaces_fixed=%d" % [
		WORN, painted, fixed])
	# A horse whose every surface came back fixed would pass the two loops above
	# by never entering them, which is the shape of a readback that proves
	# nothing.
	if painted == 0:
		print("FORGE FAIL nothing on the horse took any paint at all")
		_problems += 1
