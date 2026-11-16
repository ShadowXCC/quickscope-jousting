extends Node3D
## A figure sheet for the generated combatants (M12).
##
##   tools/forge_shots.sh
##   CAMO=horse_woodland tools/forge_shots.sh
##
## [b]Because the checks cannot see.[/b]
## [code]tools/forge_check.sh[/code] proves the figures regenerate, fit their hit
## volumes, load, paint on the right surface and stay inside the triangle
## budget - and every one of those would pass on a horse that reads as a
## sawhorse. docs/DESIGN.md says so in as many words: a horse is the one model in
## this game where the check passing and the picture being wrong are both likely.
##
## [b]And [code]tools/screenshot.sh[/code] cannot frame one.[/b] It rides a
## scripted pass, so every shot it takes is from behind the player's own
## shoulder or down a scope at something 200 m away. That is the right instrument
## for the HUD and for the silhouette at range, and it is useless for deciding
## whether an animal has the proportions of an animal. This stands the mount
## still and walks a camera around it.
##
## Renders at a fixed set of angles so two runs can be compared: a change to the
## geometry should move the picture and nothing else.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")

## Where the camera stands, as [code][name, degrees about Y, height, distance]
## [/code]. Side first, because side is where a horse is judged.
const VIEWS := [
	["side", 90.0, 1.4, 4.6],
	["three-quarter", 35.0, 1.8, 5.0],
	["front", 0.0, 1.5, 4.4],
	["rear", 180.0, 1.6, 4.4],
	["head", 65.0, 2.6, 1.9],
]

var _out := "/tmp/quickscope-figures"
var _mount: Mount


func _ready() -> void:
	ArtLibrary.allow_headless = true
	var env := OS.get_environment("FIGURE_OUT")
	if env != "":
		_out = env
	DirAccess.make_dir_recursive_absolute(_out)

	# A sky and a key light, so the facets read. Flat-shaded geometry is all
	# normals: with one ambient term every face is the same colour and the
	# silhouette is the only thing left, which is exactly the picture this tool
	# exists to avoid taking.
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(-125.0), 0.0)
	sun.light_energy = 1.1
	add_child(sun)
	var sky := WorldEnvironment.new()
	var env3 := Environment.new()
	env3.background_mode = Environment.BG_COLOR
	env3.background_color = Color(0.62, 0.66, 0.70)
	env3.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env3.ambient_light_color = Color(0.55, 0.58, 0.62)
	env3.ambient_light_energy = 0.9
	sky.environment = env3
	add_child(sky)

	_mount = MOUNT_SCENE.instantiate() as Mount
	_mount.configure(RailsPath.LANE_A, RailsPath.with_layout(LAYOUT),
		RiderTuning.new(), RifleTuning.new())
	add_child(_mount)
	for seat: int in Hitboxes.SEATS:
		(_mount.seat_at(seat) as Rider).peer_id = 1
	# SOLO=1: the primary alone, as a 1v1 rides (M22: where the Buckler is sold).
	if OS.get_environment("SOLO") != "":
		(_mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).peer_id = 0
	_mount.place_for_pass(LAYOUT.separation_for_pass(0))
	await get_tree().process_frame
	await get_tree().process_frame

	# M22: GEAR=great_helm,breastplate,buckler dresses both chairs in the Long Road's gear, and KEY=1
	# stands the key to the capital beside the horse in each grade's metal.
	var gear := OS.get_environment("GEAR")
	if gear != "":
		for seat: int in Hitboxes.SEATS:
			(_mount.seat_at(seat) as Rider).mods = Gear.rider_mods(Array(gear.split(",")))
		print("[figure] gear %s" % gear)
	if OS.get_environment("KEY") != "":
		var grades: Array[StringName] = [&"pilgrim", &"drover", &"knight", &"king"]
		for i in grades.size():
			var key := MeshInstance3D.new()
			KeyArt.dress(key, grades[i], true, false)
			key.scale = Vector3.ONE * 3.0
			key.position = _mount.global_position + Vector3(1.4, 0.0, -1.2 + 0.8 * float(i))
			add_child(key)
	var camo := OS.get_environment("CAMO")
	if camo != "":
		var view := _mount.get_node_or_null("Visual") as MountView
		if view != null:
			view.paint(Loadout.make(StringName(camo), &"rifle_gunmetal"))
	await get_tree().process_frame

	var camera := Camera3D.new()
	camera.fov = 38.0
	add_child(camera)
	camera.current = true

	# The animal's own middle, so every view frames the same point.
	var centre := _mount.global_position + Vector3(0.0, 1.3, 0.0)
	var views: Array = VIEWS.duplicate()
	if gear != "":
		# M22: the rider close up, front and three-quarter, where the gear is.
		views.append(["gear-front", 0.0, 2.4, 2.4, 2.25])
		views.append(["gear-quarter", 40.0, 2.5, 2.6, 2.25])
	for entry: Array in views:
		centre.y = _mount.global_position.y + (float(entry[4]) if entry.size() > 4 else 1.3)
		var angle := deg_to_rad(entry[1] as float)
		var at := centre + Vector3(sin(angle), 0.0, cos(angle)) * (entry[3] as float)
		at.y = _mount.global_position.y + (entry[2] as float)
		camera.global_position = at
		camera.look_at(centre, Vector3.UP)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path := "%s/%s.png" % [_out, entry[0]]
		if image.save_png(path) == OK:
			print("[figure] %s  %dx%d  ok" % [path, image.get_width(), image.get_height()])
		else:
			print("[figure] %s FAILED" % path)
	print("[figure] done")
	get_tree().quit()
