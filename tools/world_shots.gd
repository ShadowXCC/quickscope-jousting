extends Node3D
## M17's picture: the twelve worlds, each from the views a player and the menus actually have
## (tools/world_shots.sh). Every check can pass on a world that looks wrong - M12's horse passed
## everything and read as a cow - so the shots are looked at.
##
## Each view is also laid out as a contact sheet of all twelve worlds, so a landscape that has come
## out wrong stands next to the eleven that did not.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const SHEET_W := 480
const SHEET_H := 300

var _out := "/tmp/quickscope-world"


func _ready() -> void:
	ArtLibrary.allow_headless = true
	var env := OS.get_environment("WORLD_OUT")
	if env != "":
		_out = env
	DirAccess.make_dir_recursive_absolute(_out)
	var only := OS.get_environment("WORLD_ONLY")
	var arena := ArenaBuilder.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(LAYOUT)
	# Two riders on their lines, for scale and so the views read as the game.
	var rails := RailsPath.with_layout(LAYOUT)
	var mounts: Array[Mount] = []
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var mount := MOUNT_SCENE.instantiate() as Mount
		mount.configure(lane, rails, RiderTuning.new(), RifleTuning.new())
		add_child(mount)
		for seat: int in Hitboxes.SEATS:
			(mount.seat_at(seat) as Rider).peer_id = 1
		mount.place_for_pass(LAYOUT.separation_for_pass(0))
		mounts.append(mount)
	var camera := Camera3D.new()
	camera.far = Vista.FAR_PLANE
	add_child(camera)
	camera.current = true
	await get_tree().process_frame
	await get_tree().process_frame

	var start := rails.start_distance(LAYOUT.separation_for_pass(0))
	var a_at := rails.position_at(RailsPath.side_for(RailsPath.LANE_A, 0), start, LAYOUT.start_lateral)
	var b_at := rails.position_at(RailsPath.side_for(RailsPath.LANE_B, 0), start, LAYOUT.start_lateral)
	var axis := (b_at - a_at)
	axis.y = 0.0
	axis = axis.normalized()
	var high := AttractRig.framing(AttractRig.Shot.HIGH, a_at, b_at, axis)
	var track := AttractRig.framing(AttractRig.Shot.TRACKSIDE, a_at, b_at, axis)
	# The rider's eye (M29): the riding view is first person, at the helm's 2.85 m. The old orbit,
	# behind and above, is the chase camera now.
	var eye := a_at + Vector3.UP * RifleTuning.new().sight_offset.y + axis * 0.02
	var chase := a_at + Vector3(1.1, 5.2, 0.0) - axis * 7.0
	var views := [
		["rider", eye, a_at + axis * 60.0 + Vector3.UP * 2.0, 75.0],
		["rider-aside", eye, eye + axis.cross(Vector3.UP) * 100.0 + Vector3.UP * 3.0, 75.0],
		["rider-behind", eye, eye - axis * 100.0 + Vector3.UP * 1.0, 75.0],
		["scope-500m", eye, b_at + Vector3.UP * 2.0, 14.0],
		["menu-high", high[0], high[1], 75.0],
		["menu-trackside", track[0], track[1], 75.0],
		["menu-still", AttractJoust.STILL_AT, AttractJoust.STILL_LOOK, AttractJoust.STILL_FOV],
		["chase", chase, a_at + axis * 60.0 + Vector3.UP * 2.0, 75.0],
		["hero", chase, Vector3.ZERO, 50.0],
	]
	var sheets := {}
	var index := 0
	for l: StringName in WorldPick.LANDSCAPES:
		for t: StringName in WorldPick.TERRAINS:
			var pick := WorldPick.new()
			pick.landscape = l
			pick.terrain = t
			pick.seed = 1701 + index * 97
			index += 1
			var name := "%s-%s" % [l, t]
			if only != "" and not name.contains(only):
				continue
			arena.raise_world(pick)
			var plan := arena.vista().plan
			for view: Array in views:
				var look := view[2] as Vector3
				if view[0] == "hero":
					look = plan.hero_at + Vector3.UP * 15.0
				camera.fov = view[3] as float
				camera.global_position = view[1] as Vector3
				camera.look_at(look, Vector3.UP)
				# Through the glass the rider is not there to see: the scope is its eyes.
				mounts[0].visible = view[0] != "scope-500m"
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				var image := get_viewport().get_texture().get_image()
				image.save_png("%s/%s-%s.png" % [_out, name, view[0]])
				if not sheets.has(view[0]):
					sheets[view[0]] = Image.create(SHEET_W * 3, SHEET_H * 4, false, Image.FORMAT_RGBA8)
				var small := image.duplicate() as Image
				small.resize(SHEET_W, SHEET_H, Image.INTERPOLATE_BILINEAR)
				small.convert(Image.FORMAT_RGBA8)
				var slot := (index - 1)
				(sheets[view[0]] as Image).blit_rect(small, Rect2i(0, 0, SHEET_W, SHEET_H),
					Vector2i((slot % 3) * SHEET_W, (slot / 3) * SHEET_H))
			print("[world] %s: hero %s, far %s" % [name, plan.hero_kind, plan.far_kinds])
	for key: String in sheets:
		(sheets[key] as Image).save_png("%s/sheet-%s.png" % [_out, key])
	# The endless mode's road, which no match draws: one world built with it, from above it.
	if only == "":
		var pick := WorldPick.new()
		pick.landscape = &"countryside"
		pick.terrain = &"hills"
		pick.seed = 4242
		arena.raise_world(pick, true)
		for view: Array in [["road-end", Vector3(30.0, 30.0, 420.0), Vector3(0.0, 0.0, 900.0)],
				["road-beside", Vector3(60.0, 14.0, -200.0), Vector3(38.0, 0.0, 100.0)]]:
			camera.fov = 60.0
			camera.global_position = view[1] as Vector3
			camera.look_at(view[2] as Vector3, Vector3.UP)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/endless-%s.png" % [_out, view[0]])
	print("[world] done")
	get_tree().quit()
