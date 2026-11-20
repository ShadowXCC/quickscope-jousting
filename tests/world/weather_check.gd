extends Node3D
## M18's done-when, the parts a harness can answer (tools/weather_check.sh runs every mode).
##
##   --mode=plan   headless: every hour in every weather builds; the Weather node lights its
##                 torches when it should, never aims a strike at the lane, burns a struck tree and
##                 lets it smoulder and go out, plays thunder for exactly the strikes that land,
##                 and eases from one world's weather to another's (the endless seam)
##   --mode=read   windowed: a rider at the 500 m opening pass in all 16 combinations, at the
##                 heaviest fall and between flashes - the darkest a storm gets. Rendered with the far
##                 rider and without, and the same world again at a clear noon; its banner (through
##                 the scope) and its whole figure (at the hip) have to keep a stated share of the
##                 contrast they have at a clear noon against what is behind them
##
##   --mode=hours  windowed (M20): the same 500 m read at the hours a tourney's day passes through
##                 between the stops (DayPlan.BETWEEN), in every weather. An hour that fails is
##                 dropped from the day, not relit (decided at planning)
##
##   --mode=device windowed (M19): the same 500 m read with the boldest device a knight could fly -
##                 quarterly, a large roundel in the darkest tone - against the same banner plain, in
##                 the same world: through the scope it has to keep the plain banner's floor share
##
## Every line it prints that matters starts WEATHER; a failure starts WEATHER FAIL.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const RATE := 60

## A pixel this different between the two renders is the rider's.
const DIFF := 0.035

var _problems := 0
var _mode := "plan"
var _only := ""
## Where to keep the read's frames, cropped round the far rider (a probe, not the check).
var _save := ""
var _tick := 0
var _scoped := 0.0
## A probe, not the check: the road mode's worlds without their road (M21), to see what it costs.
var _plain := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.split("=", true, 1)[1]
		elif arg.begins_with("--only="):
			_only = arg.split("=", true, 1)[1]
		elif arg == "--plain":
			_plain = true
		elif arg.begins_with("--save="):
			_save = arg.split("=", true, 1)[1]
			DirAccess.make_dir_recursive_absolute(_save)
	print("WEATHER mode=%s" % _mode)
	match _mode:
		"plan":
			_plan_checks()
		"read", "hours":
			ArtLibrary.allow_headless = true
			await _read()
		"road":
			ArtLibrary.allow_headless = true
			await _road_read()
		"device":
			ArtLibrary.allow_headless = true
			await _device_read()
	print("WEATHER problems=%d" % _problems)
	print("WEATHER done")
	get_tree().quit(1 if _problems > 0 else 0)


func _fail(line: String) -> void:
	print("WEATHER FAIL %s" % line)
	_problems += 1


func _pick(weather: StringName, time: StringName, index: int, intensity := 1.0,
		hour := -1.0) -> WorldPick:
	var pick := WorldPick.new()
	pick.landscape = WorldPick.LANDSCAPES[index % WorldPick.LANDSCAPES.size()]
	pick.terrain = WorldPick.TERRAINS[index % WorldPick.TERRAINS.size()]
	pick.weather = weather
	pick.hour = hour if hour >= 0.0 else WorldPick.HOURS[time]
	pick.intensity = intensity
	pick.seed = 1801 + index * 131
	return pick


# --- plan -----------------------------------------------------------------------

func _plan_checks() -> void:
	# Every hour in every weather, at every intensity a match can roll.
	var built := 0
	for time: StringName in WorldPick.TIMES:
		for weather: StringName in WorldPick.WEATHERS:
			for intensity: float in WorldPick.INTENSITIES:
				var atm := Atmosphere.at(WorldPick.HOURS[time], weather, intensity)
				if atm.fog_density > Atmosphere.FOG_CAP + 1e-9:
					_fail("%s at %s fogs past the cap (%.5f)" % [weather, time, atm.fog_density])
				built += 1
			print("WEATHER atm %s" % Atmosphere.at(WorldPick.HOURS[time], weather).describe())
	print("WEATHER atmospheres=%d" % built)

	var pick := _pick(&"storm", &"night", 0, 0.65)
	pick.landscape = &"forest"
	var plan := WorldPlan.of(pick, LAYOUT, false, LandscapeParams.preset(pick.landscape))
	var weather := Weather.new()
	weather.layout = LAYOUT
	add_child(weather)
	weather.tick_source = func() -> int: return _tick
	weather.apply(pick, plan)

	# The torches: both rails, every 50 m, lit at night and in storms and not on a clear noon.
	var want := DressingSpec.torches(LAYOUT.lane_length * 0.5, LAYOUT.lane_width).size()
	print("WEATHER torches=%d lit=%s" % [weather.torch_count(), weather.torches_lit()])
	if weather.torch_count() != want or want != 28:
		_fail("%d torches, wanted %d (both rails, every 50 m)" % [weather.torch_count(), want])
	if not weather.torches_lit():
		_fail("the torches are out on a stormy night")
	var noon := _pick(&"clear", &"noon", 0)
	weather.apply(noon, WorldPlan.of(noon, LAYOUT, false, LandscapeParams.preset(noon.landscape)))
	if weather.torches_lit():
		_fail("the torches burn on a clear noon")
	weather.apply(pick, plan)

	# A strike is never aimed at the lane: every target stands beyond the rails.
	var targets := 0
	for index in 400:
		var s := Lightning.strike(pick.seed, index, RATE)
		if s.kind != Lightning.Kind.NEAR:
			continue
		targets += 1
		var at := weather.strike_point(s)
		if absf(at.x) <= LAYOUT.lane_width:
			_fail("strike %s lands in the lane at %s" % [s.describe(), at])
	print("WEATHER near_strikes=%d of 400, none in the lane" % targets)

	# A struck tree burns, then smoulders, then is out (decided at Start M18).
	var first: Lightning.Strike = null
	for index in 400:
		var s := Lightning.strike(pick.seed, index, RATE)
		if s.kind == Lightning.Kind.NEAR and weather.strike_point(s).y > 2.0 \
				and absf(weather.strike_point(s).z) < LAYOUT.lane_length * 0.5:
			first = s
			break
	if first == null:
		_fail("no strike on a tree in 400")
	else:
		var states := []
		for after: float in [1.0, Weather.BURN_SECONDS + 2.0, Weather.SMOULDER_SECONDS + 2.0]:
			_tick = first.tick + roundi(after * RATE)
			weather._burn()
			states.append(weather.fire_state(first.index))
		print("WEATHER fire %s: burning=%d smouldering=%d out=%d" % [first.describe(), states[0],
			states[1], states[2]])
		if states != [1, 0, -1]:
			_fail("a struck tree should burn, smoulder and go out; it went %s" % [states])

	# Thunder plays once for each strike that lands on the live tick, and never for a replay.
	var heard := [0]
	weather.struck.connect(func(_s: Lightning.Strike, _at: Vector3) -> void: heard[0] += 1)
	_tick = 100000
	weather._lightning()
	_tick = 100000 + 600 * RATE
	weather._lightning()
	var landed := Lightning.between(pick.seed, 100001, _tick, RATE).size()
	var live: int = heard[0]
	weather.live_source = func() -> bool: return false
	_tick += 600 * RATE
	weather._lightning()
	print("WEATHER thunder heard=%d landed=%d replayed=%d" % [live, landed, heard[0] - live])
	if live != landed or heard[0] != live:
		_fail("thunder %d for %d strikes, %d in a replay" % [live, landed, heard[0] - live])
	weather.live_source = Callable()

	# The schedule, twice in one process: the same storm.
	if Lightning.digest(pick.seed, 64, RATE) != Lightning.digest(pick.seed, 64, RATE):
		_fail("the lightning schedule is not a function of its seed")

	# The endless seam: a storm at night easing into a clear noon over two seconds.
	var to := _pick(&"clear", &"noon", 1)
	weather.transition_to(to, 2.0)
	var steps := 0
	while weather.transitioning() and steps < 100:
		weather._process(0.1)
		steps += 1
	var target := Atmosphere.of(to)
	print("WEATHER transition steps=%d energy=%.2f want %.2f lightning=%s" % [steps,
		weather.atmosphere.energy, target.energy, weather.atmosphere.lightning])
	if weather.transitioning() or absf(weather.atmosphere.energy - target.energy) > 0.001 \
			or weather.atmosphere.lightning:
		_fail("the transition did not arrive at a clear noon")
	weather.queue_free()

	# The torches in a drawn arena: a post in the dressing for every flame the weather lights.
	ArtLibrary.allow_headless = true
	var arena := ArenaBuilder.new()
	add_child(arena)
	arena.build(LAYOUT)
	var night := _pick(&"clear", &"night", 2)
	arena.raise_world(night)
	var posts := arena.get_node_or_null("Dressing/Torches") as MultiMeshInstance3D
	var flames := 0
	var root := arena.weather().get_node_or_null("Torches") as Node3D
	if root != null:
		for child in root.get_children():
			if child is MeshInstance3D and (child as MeshInstance3D).is_visible_in_tree():
				flames += 1
	print("WEATHER torch posts=%d flames=%d" % [posts.multimesh.instance_count if posts != null else 0,
		flames])
	if posts == null or posts.multimesh.instance_count != want:
		_fail("the dressing has no torch for every 50 m of rail")
	if flames != want:
		_fail("%d flames burn on a clear night, wanted %d" % [flames, want])
	ArtLibrary.allow_headless = false
	arena.queue_free()


# --- read -----------------------------------------------------------------------

## The floor (M18): through the scope, the far rider's banner keeps at least this share of the
## contrast it has against what is behind it at a clear noon in the same world - the read M1 to M17
## shipped - and at the hip the whole rider does. Measured, not hoped: the fog the 500 m read is
## judged in already takes most of the banner's colour at a clear noon, so the question is how much
## more the weather takes.
const KEEP := 0.70
## And it is still there at all: banner pixels through the scope, rider pixels at the hip.
const SCOPE_PX := 12
const HIP_PX := 2


func _read() -> void:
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
	var worst := {"scope": INF, "hip": INF}
	var index := 0
	# The four stops, or (M20) the hours a tourney's day passes through between them.
	var clock: Array = []
	if _mode == "hours":
		for h: float in DayPlan.BETWEEN:
			clock.append(["%05.2f" % h, h])
	else:
		for t: StringName in WorldPick.TIMES:
			clock.append([String(t), float(WorldPick.HOURS[t])])
	for stop: Array in clock:
		var time := StringName(stop[0])
		for kind: StringName in WorldPick.WEATHERS:
			var pick := _pick(kind, &"noon", index, 1.0, float(stop[1]))
			index += 1
			var name := "%s-%s" % [time, kind]
			if _only != "" and not name.contains(_only):
				continue
			var fair := pick.copy()
			fair.weather = &"clear"
			fair.hour = WorldPick.HOURS[&"noon"]
			var base := await _shot(arena, fair, camera, mounts[1], a_at, b_at)
			var got := await _shot(arena, pick, camera, mounts[1], a_at, b_at)
			for view: String in ["scope", "hip"]:
				var m: Dictionary = got[view]
				var b: Dictionary = base[view]
				var de: float = m.lane_de if view == "scope" else m.rider_de
				var was: float = b.lane_de if view == "scope" else b.rider_de
				var px: int = m.lane_px if view == "scope" else m.rider_px
				var keep := de / maxf(0.001, was)
				worst[view] = minf(worst[view], keep)
				print("WEATHER read %-13s %-5s px=%3d dE=%5.1f clear-noon dE=%5.1f kept=%3.0f%% %s" % [
					name, view, px, de, was, 100.0 * keep, pick.describe()])
				var floor_px := SCOPE_PX if view == "scope" else HIP_PX
				if px < floor_px or keep < KEEP:
					_fail("%s %s: the rider reads %.0f%% as well as at a clear noon (%d px; floors %.0f%%, %d px)"
						% [name, view, 100.0 * keep, px, 100.0 * KEEP, floor_px])
	print("WEATHER read worst scope=%.0f%% hip=%.0f%% of a clear noon (floor %.0f%%)" % [
		100.0 * worst.scope, 100.0 * worst.hip, 100.0 * KEEP])


## The Long Road's read (M21, its done-when): a rider at the 500 m opening pass at every joust hour
## in every season and each season's weathers, in a road world - autumn's turned leaves, winter's
## lying snow, spring's blossom, the road itself - against a clear summer noon of the same world.
func _road_read() -> void:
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
	var worst := {"scope": INF, "hip": INF}
	var index := 0
	var count := 0
	for season: StringName in Road.SEASONS:
		var kinds: Array[StringName] = [&"clear", &"rain", &"storm"]
		if season == &"winter":
			kinds = [&"clear", &"snow"]
		for h: float in Road.JOUST_HOURS:
			for kind: StringName in kinds:
				var pick := _pick(kind, &"noon", index, 1.0, h)
				index += 1
				pick.season = season
				pick.road = not _plain
				var name := "%s-%05.2f-%s" % [season, h, kind]
				if _only != "" and not name.contains(_only):
					continue
				count += 1
				var fair := pick.copy()
				fair.weather = &"clear"
				fair.hour = WorldPick.HOURS[&"noon"]
				fair.season = &"summer"
				var base := await _shot(arena, fair, camera, mounts[1], a_at, b_at)
				var got := await _shot(arena, pick, camera, mounts[1], a_at, b_at)
				for view: String in ["scope", "hip"]:
					var m: Dictionary = got[view]
					var b: Dictionary = base[view]
					var de: float = m.lane_de if view == "scope" else m.rider_de
					var was: float = b.lane_de if view == "scope" else b.rider_de
					var px: int = m.lane_px if view == "scope" else m.rider_px
					var keep := de / maxf(0.001, was)
					worst[view] = minf(worst[view], keep)
					print("WEATHER read %-20s %-5s px=%3d dE=%5.1f summer-noon dE=%5.1f kept=%3.0f%%" % [
						name, view, px, de, was, 100.0 * keep])
					var floor_px := SCOPE_PX if view == "scope" else HIP_PX
					if px < floor_px or keep < KEEP:
						_fail("%s %s: the rider reads %.0f%% as well as at a summer noon (%d px; floors %.0f%%, %d px)"
							% [name, view, 100.0 * keep, px, 100.0 * KEEP, floor_px])
	print("WEATHER read road combinations=%d worst scope=%.0f%% hip=%.0f%% of a summer noon (floor %.0f%%)" % [
		count, 100.0 * worst.scope, 100.0 * worst.hip, 100.0 * KEEP])


## The boldest device there is (M19): half the field in the dark tone and a large roundel in the
## darkest - the most of a banner a device can take the lane colour off.
const BOLDEST := 5 | (5 << 3) | (2 << 7) | (1 << 9)


func _device_read() -> void:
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
	var dress := mounts[1].get_node_or_null("Visual") as MountView
	if dress == null:
		_fail("the far horse has no MountView to fly a device on")
		return
	var start := rails.start_distance(LAYOUT.separation_for_pass(0))
	var a_at := rails.position_at(RailsPath.side_for(RailsPath.LANE_A, 0), start, LAYOUT.start_lateral)
	var b_at := rails.position_at(RailsPath.side_for(RailsPath.LANE_B, 0), start, LAYOUT.start_lateral)
	var worst := INF
	var index := 0
	for time: StringName in WorldPick.TIMES:
		for kind: StringName in WorldPick.WEATHERS:
			var pick := _pick(kind, time, index)
			index += 1
			var name := "%s-%s" % [time, kind]
			if _only != "" and not name.contains(_only):
				continue
			dress.blazon(Heraldry.NONE)
			var plain: Dictionary = (await _shot(arena, pick, camera, mounts[1], a_at, b_at)).scope
			dress.blazon(BOLDEST)
			var bold: Dictionary = (await _shot(arena, pick, camera, mounts[1], a_at, b_at)).scope
			dress.blazon(Heraldry.NONE)
			var keep := float(bold.lane_de) / maxf(0.001, float(plain.lane_de))
			worst = minf(worst, keep)
			print("WEATHER device %-13s px=%3d dE=%5.1f plain dE=%5.1f kept=%3.0f%%" % [
				name, int(bold.lane_px), float(bold.lane_de), float(plain.lane_de), 100.0 * keep])
			if int(bold.lane_px) < SCOPE_PX or keep < KEEP:
				_fail("%s: the boldest device reads %.0f%% as well as a plain banner (%d px; floors %.0f%%, %d px)"
					% [name, 100.0 * keep, int(bold.lane_px), 100.0 * KEEP, SCOPE_PX])
	print("WEATHER device worst=%.0f%% of a plain banner (floor %.0f%%)" % [100.0 * worst, 100.0 * KEEP])


## The far rider in [param pick], through the scope and at the hip: rendered with it and without.
func _shot(arena: ArenaBuilder, pick: WorldPick, camera: Camera3D, far: Mount, a_at: Vector3,
		b_at: Vector3) -> Dictionary:
	arena.raise_world(pick)
	# Between flashes: a storm at its darkest.
	_tick = Lightning.strike(pick.seed, 4, RATE).tick + 12 * RATE
	for _f in 4:
		await get_tree().process_frame
	var out := {}
	for view: Array in [["scope", 14.0, 1.0], ["hip", 75.0, 0.0]]:
		_scoped = view[2]
		camera.fov = view[1]
		# The rider's eye (M29), scoped and at the hip.
		camera.global_position = a_at + Vector3(0.0, RifleTuning.new().sight_offset.y, 0.0)
		camera.look_at(b_at + Vector3.UP * 2.0, Vector3.UP)
		await get_tree().process_frame
		arena.weather().hold(true)
		far.visible = true
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var seen := get_viewport().get_texture().get_image()
		far.visible = false
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var bare := get_viewport().get_texture().get_image()
		far.visible = true
		arena.weather().hold(false)
		out[view[0]] = _measure(seen, bare, camera, far)
		if _save != "":
			var at := camera.unproject_position(far.global_position + Vector3.UP * 1.6)
			var crop := Rect2i(clampi(int(at.x) - 100, 0, seen.get_width() - 200),
				clampi(int(at.y) - 100, 0, seen.get_height() - 200), 200, 200)
			var tag := "%s-%s-%s" % [pick.time_key(), pick.weather, view[0]]
			seen.get_region(crop).save_png("%s/%s-seen.png" % [_save, tag])
			bare.get_region(crop).save_png("%s/%s-bare.png" % [_save, tag])
	return out


## What differs between [param seen] (the far rider drawn) and [param bare] (not): how many pixels,
## how many of them are its banner - found by where the banner is, not by its colour, which the fog
## at 500 m has mostly taken - and how far each set stands from what was behind it.
func _measure(seen: Image, bare: Image, camera: Camera3D, far: Mount) -> Dictionary:
	var flag := _banner_rect(camera, far)
	# Only inside the rider's own box on screen: at the hip it is a handful of pixels, and anything
	# behind it that moved between the two renders would otherwise be counted as rider.
	var box := _project(camera, far.global_transform, AABB(Vector3(-1.2, 0.0, -2.4), Vector3(2.4, 4.7, 4.8)))
	var rider := []
	var banner := []
	var x0 := clampi(floori(box.position.x), 0, seen.get_width() - 1)
	var x1 := clampi(ceili(box.end.x), 0, seen.get_width() - 1)
	var y0 := clampi(floori(box.position.y), 0, seen.get_height() - 1)
	var y1 := clampi(ceili(box.end.y), 0, seen.get_height() - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var a := seen.get_pixel(x, y)
			var b := bare.get_pixel(x, y)
			if maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) < DIFF:
				continue
			rider.append(Vector2i(x, y))
			if flag.has_point(Vector2(x, y)):
				banner.append(Vector2i(x, y))
	return {"rider_px": rider.size(), "lane_px": banner.size(),
		"rider_de": _delta_e(seen, bare, rider), "lane_de": _delta_e(seen, bare, banner)}


## Where the far rider's banner is on screen: its cloth's box, projected.
static func _banner_rect(camera: Camera3D, far: Mount) -> Rect2:
	var cloth := far.get_node_or_null("Visual/Cloth") as MeshInstance3D
	if cloth == null:
		return Rect2()
	return _project(camera, cloth.global_transform, cloth.get_aabb())


## A box in the world, as the rectangle it covers on screen, a pixel larger all round.
static func _project(camera: Camera3D, where: Transform3D, box: AABB) -> Rect2:
	var rect := Rect2()
	for i in 8:
		var p := camera.unproject_position(where * box.get_endpoint(i))
		rect = Rect2(p, Vector2.ZERO) if i == 0 else rect.expand(p)
	return rect.grow(1.0)


## CIE76: the distance between the mean colour of [param pixels] in each image, in Lab.
static func _delta_e(seen: Image, bare: Image, pixels: Array) -> float:
	if pixels.is_empty():
		return 0.0
	var sa := Vector3.ZERO
	var sb := Vector3.ZERO
	for p: Vector2i in pixels:
		var a := seen.get_pixel(p.x, p.y)
		var b := bare.get_pixel(p.x, p.y)
		sa += Vector3(a.r, a.g, a.b)
		sb += Vector3(b.r, b.g, b.b)
	sa /= float(pixels.size())
	sb /= float(pixels.size())
	return _lab(sa).distance_to(_lab(sb))


static func _lab(srgb: Vector3) -> Vector3:
	var lin := Vector3(_linear(srgb.x), _linear(srgb.y), _linear(srgb.z))
	var x := (0.4124 * lin.x + 0.3576 * lin.y + 0.1805 * lin.z) / 0.95047
	var y := 0.2126 * lin.x + 0.7152 * lin.y + 0.0722 * lin.z
	var z := (0.0193 * lin.x + 0.1192 * lin.y + 0.9505 * lin.z) / 1.08883
	var fx := _f(x)
	var fy := _f(y)
	var fz := _f(z)
	return Vector3(116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))


static func _linear(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)


static func _f(t: float) -> float:
	return pow(t, 1.0 / 3.0) if t > 0.008856 else 7.787 * t + 16.0 / 116.0
