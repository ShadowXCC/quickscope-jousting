extends Node3D
## M18's picture: every hour in every weather, from the views a player and the menus actually have
## (tools/weather_shots.sh). Every check can pass on weather that looks wrong - M17's land passed
## everything drawn half again too bright - so the shots are looked at.
##
## Each view is laid out as a contact sheet: the four times down, the four weathers across, so a
## combination that has come out wrong stands beside the fifteen that did not. The landscape turns
## with each combination, so all four are seen in some weather.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const SHEET_W := 400
const SHEET_H := 250
const RATE := 60

var _out := "/tmp/quickscope-weather"
var _tick := 0
var _scoped := 0.0


func _ready() -> void:
	ArtLibrary.allow_headless = true
	var env := OS.get_environment("WEATHER_OUT")
	if env != "":
		_out = env
	DirAccess.make_dir_recursive_absolute(_out)
	var only := OS.get_environment("WEATHER_ONLY")
	var arena := ArenaBuilder.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(LAYOUT)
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
	var weather := arena.weather()
	weather.watch(0, func() -> Camera3D: return camera, func() -> float: return _scoped)
	weather.tick_source = func() -> int: return _tick
	await get_tree().process_frame

	var start := rails.start_distance(LAYOUT.separation_for_pass(0))
	var a_at := rails.position_at(RailsPath.side_for(RailsPath.LANE_A, 0), start, LAYOUT.start_lateral)
	var b_at := rails.position_at(RailsPath.side_for(RailsPath.LANE_B, 0), start, LAYOUT.start_lateral)
	var axis := (b_at - a_at)
	axis.y = 0.0
	axis = axis.normalized()
	var high := AttractRig.framing(AttractRig.Shot.HIGH, a_at, b_at, axis)
	# The rider's eye (M29): the riding view is first person, at the helm's 2.85 m. The old orbit,
	# behind and above, is the chase camera now.
	var eye := a_at + Vector3.UP * RifleTuning.new().sight_offset.y + axis * 0.02
	var chase := a_at + Vector3(1.1, 5.2, 0.0) - axis * 7.0
	# The first torch down one rail, from close by and from along the rail (M18).
	var torch: Vector3 = DressingSpec.torches(LAYOUT.lane_length * 0.5, LAYOUT.lane_width)[1]
	var inward := -signf(torch.x)
	var views := [
		["rider", eye, a_at + axis * 60.0 + Vector3.UP * 2.0, 75.0, 0.0],
		["rider-aside", eye, eye + axis.cross(Vector3.UP) * 100.0 + Vector3.UP * 3.0, 75.0, 0.0],
		["chase", chase, a_at + axis * 60.0 + Vector3.UP * 2.0, 75.0, 0.0],
		["scope-500m", eye, b_at + Vector3.UP * 2.0, 14.0, 1.0],
		["close", a_at + Vector3(-3.0, 2.4, 0.0) - axis * 5.0, a_at + Vector3(0.0, 1.6, 0.0), 60.0, 0.0],
		["torch", torch + Vector3(inward * 6.0, 2.0, -7.0), torch + Vector3(0.0, 1.8, 0.0), 60.0, 0.0],
		["torches", torch + Vector3(inward * 4.0, 3.2, -40.0), torch + Vector3(0.0, 1.0, 260.0), 60.0, 0.0],
		["menu-high", high[0], high[1], 75.0, 0.0],
	]
	var sheets := {}
	var index := 0
	for time: StringName in WorldPick.TIMES:
		for kind: StringName in WorldPick.WEATHERS:
			var pick := WorldPick.new()
			pick.landscape = WorldPick.LANDSCAPES[index % WorldPick.LANDSCAPES.size()]
			pick.terrain = &"hills"
			pick.weather = kind
			pick.hour = WorldPick.HOURS[time]
			pick.intensity = 0.65
			pick.seed = 2201 + index * 53
			var slot := index
			index += 1
			var name := "%s-%s" % [time, kind]
			if only != "" and not name.contains(only):
				continue
			arena.raise_world(pick)
			_tick = Lightning.strike(pick.seed, 4, RATE).tick + 12 * RATE
			for _f in 6:
				await get_tree().process_frame
			var shots := views.duplicate()
			if kind == &"storm":
				shots.append(["storm-flash", eye, a_at + axis * 60.0 + Vector3.UP * 2.0, 75.0, 0.0])
			for view: Array in shots:
				_scoped = view[4]
				camera.fov = view[3] as float
				camera.global_position = view[1] as Vector3
				camera.look_at(view[2] as Vector3, Vector3.UP)
				# Through the glass the rider is not there to see: the scope is its eyes.
				mounts[0].visible = view[0] != "scope-500m"
				if view[0] == "storm-flash":
					_tick = Lightning.strike(pick.seed, 5, RATE).tick + 1
				for _f in 3:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var image := get_viewport().get_texture().get_image()
				image.save_png("%s/%s-%s.png" % [_out, name, view[0]])
				var key := String(view[0]) if view[0] != "storm-flash" else "rider"
				if view[0] == "storm-flash":
					key = "storm-flash"
				if not sheets.has(key):
					sheets[key] = Image.create(SHEET_W * 4, SHEET_H * 4, false, Image.FORMAT_RGBA8)
				var small := image.duplicate() as Image
				small.resize(SHEET_W, SHEET_H, Image.INTERPOLATE_BILINEAR)
				small.convert(Image.FORMAT_RGBA8)
				var row := slot / 4
				var column := slot % 4 if view[0] != "storm-flash" else 3
				(sheets[key] as Image).blit_rect(small, Rect2i(0, 0, SHEET_W, SHEET_H),
					Vector2i(column * SHEET_W, row * SHEET_H))
			print("[weather] %s: %s" % [name, weather.atmosphere.describe()])
	for key: String in sheets:
		(sheets[key] as Image).save_png("%s/sheet-%s.png" % [_out, key])
	print("[weather] done")
	get_tree().quit()
