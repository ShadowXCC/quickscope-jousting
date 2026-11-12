extends Node3D
## A sheet of the dressed arena (M13).
##
##   tools/ground_shots.sh
##   GROUND_OUT=/tmp/ground RES=1600x1000 tools/ground_shots.sh
##
## [b]Because the checks cannot see.[/b]
## [code]tools/ground_check.sh[/code] proves every prop loads, fits the box its
## placement expects, is instanced at 1.0 at the numbers the dressing already
## used, carries no saturated colour and costs what it costs - and every one of
## those passes on an arena that looks wrong. M12 learned this on a horse that
## measured green and read as a cow.
##
## [b]And neither of the two instruments that do take pictures frames this
## one.[/b] [code]tools/screenshot.sh[/code] rides a scripted pass, so it shows
## the lane from behind the player's own shoulder and down a scope - the right
## instrument for the HUD and for a silhouette at range, and no use for deciding
## whether a tower reads as a tower. [code]tools/forge_shots.sh[/code] walks a
## camera around one mount on an empty plane and draws no arena at all. This
## stands in the real arena, built by [ArenaBuilder] from the real layout, and
## looks at the ground from the places a rider sees it from.
##
## Renders a fixed set of views so two runs can be compared: a change to the
## geometry should move the picture and nothing else.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")

## Where to stand and what to look at, as
## [code][name, eye, target, fov][/code], in arena metres.
##
## [b]The first two are the game and the rest are the parts.[/b] A rider spends
## a pass looking down the lane from the saddle, so that is the view any change
## to the ground is judged by first; everything after it is a prop being checked
## for whether it reads at the distance it is actually seen from.
const VIEWS := [
	["lane-from-the-line", Vector3(-2.0, 2.6, -248.0), Vector3(2.0, 2.0, 0.0), 50.0],
	["lane-mid-pass", Vector3(-3.0, 2.6, -70.0), Vector3(2.0, 2.2, 90.0), 50.0],
	["crossing", Vector3(-26.0, 4.0, 0.0), Vector3(0.0, 1.5, 0.0), 45.0],
	["lists", Vector3(-4.5, 1.9, -14.0), Vector3(-0.5, 1.0, 6.0), 45.0],
	["rail-and-fence", Vector3(-8.0, 1.6, -9.0), Vector3(-12.0, 0.8, 6.0), 50.0],
	["tower", Vector3(-10.0, 5.0, -330.0), Vector3(-16.0, 3.5, -350.0), 50.0],
	# Square onto a tent's doorway, which is the face that looks along the lane
	# and the only one of the six with anything on it.
	["pavilion", Vector3(-13.6, 1.9, -341.0), Vector3(-19.5, 1.2, -341.0), 50.0],
	["wood", Vector3(-10.0, 3.0, 40.0), Vector3(-24.0, 2.5, 70.0), 50.0],
	["end-of-the-lane", Vector3(0.0, 8.0, -300.0), Vector3(0.0, 2.0, -360.0), 55.0],
	["banner-head-on", Vector3(0.0, 3.2, -16.0), Vector3(-2.0, 3.0, -2.0), 30.0],
	["banner-side-on", Vector3(-14.0, 3.4, -2.0), Vector3(-2.0, 3.0, -2.0), 30.0],
]

var _out := "/tmp/quickscope-ground"


func _ready() -> void:
	ArtLibrary.allow_headless = true
	var env := OS.get_environment("GROUND_OUT")
	if env != "":
		_out = env
	DirAccess.make_dir_recursive_absolute(_out)

	# The real arena, with its own sun, sky and fog: unlike the figure sheet
	# this tool must not light its subject itself. Half of what is being judged
	# here is whether the ground reads under the arena's own lighting, which is
	# the thing a player will see.
	var arena := ArenaBuilder.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(LAYOUT)

	# A rider in lane A at the far end, so the two banner views have something
	# to frame and the lane views have a rider in them at all.
	var mount := MOUNT_SCENE.instantiate() as Mount
	mount.configure(RailsPath.LANE_A, RailsPath.with_layout(LAYOUT),
		RiderTuning.new(), RifleTuning.new())
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		(mount.seat_at(seat) as Rider).peer_id = 1
	mount.place_for_pass(LAYOUT.separation_for_pass(0))
	mount.global_position = Vector3(-2.0, 0.0, -2.0)
	await get_tree().process_frame
	await get_tree().process_frame

	var camera := Camera3D.new()
	add_child(camera)
	camera.current = true
	# Past the end of the lane, or the far tower is clipped out of the one view
	# taken to see whether the end of the arena reads as an end.
	camera.far = 900.0

	for entry: Array in VIEWS:
		camera.fov = entry[3] as float
		camera.global_position = entry[1] as Vector3
		camera.look_at(entry[2] as Vector3, Vector3.UP)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path := "%s/%s.png" % [_out, entry[0]]
		if image.save_png(path) == OK:
			print("[ground] %s  %dx%d  ok" % [path, image.get_width(), image.get_height()])
		else:
			print("[ground] %s FAILED" % path)
	print("[ground] done")
	get_tree().quit()
