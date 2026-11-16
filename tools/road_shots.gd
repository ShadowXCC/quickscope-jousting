extends Node
## Photographs the Long Road (M21, docs/UI_FLOW.md §4.12), in the real game: the Ride Alone page and
## the setup; then a road ridden by a pilot in a real arena - the map, a joust, the Reckoning, the
## ride between stops; then runs placed along the road for the four seasons, a gate and its town,
## the capital and its ceremony, a stop, a loss, a fall and the epitaph. A dev tool: it asserts
## nothing.
##
##   tools/road_shots.sh               # into /tmp/quickscope-road-shots
##   STOP=capital tools/road_shots.sh  # only the shots whose name holds "capital"
##
## [b]Look at the shots.[/b] A season is nothing but a picture.

const BOOT := "res://scenes/boot.tscn"
const CODE_SEED := 20261115


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "RoadShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-road-shots"
	var only := ""
	var _count := 0
	var _cam: Camera3D

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--out="):
				out = arg.split("=", true, 1)[1]
			elif arg.begins_with("--only="):
				only = arg.split("=", true, 1)[1]
		DirAccess.make_dir_recursive_absolute(out)
		_run()

	func _wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	func _shot(name: String) -> void:
		_count += 1
		if only != "" and not name.contains(only):
			return
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path := "%s/%02d-%s.png" % [out, _count, name]
		image.save_png(path)
		print("[shot] %s" % path.get_file())

	func _boot() -> Boot:
		return get_tree().current_scene as Boot

	func _grounds() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func _director() -> RoadDirector:
		var g := _grounds()
		return g.road_director() if g != null else null

	## A road, and a run on it moved to stretch [param s] (and step [param i]) as if ridden there.
	func _run_at(s: int, i := 0, teams := 1, daylight := false) -> RoadRun:
		var c := RoadConfig.new()
		c.teams = teams
		var run := RoadRun.start(Road.roll(c, CODE_SEED))
		run.stretch = s
		run.step = i
		run.towns_reached = mini(s, Road.STRETCHES - 1)
		run.time = Road.START_HOUR + float(s) * 30.0 + float(i) * 4.0
		if daylight:
			# Dawn on the day: the stop is reached about mid-morning.
			run.time = float(s + 1) * 24.0 + 6.5
		run.renown = 120 * s
		run.assigned.clear()
		run.reveal()
		return run

	## Ride [param run] in a fresh arena and wait for its map, with the world up behind it. From an
	## arena, back to the menus first: only Boot launches one.
	func _arena_for(run: RoadRun) -> RoadDirector:
		_cam = null
		if _grounds() != null:
			_grounds()._back_to_menus("")
			while _boot() == null or _boot().stack() == null:
				await get_tree().process_frame
			await _wait(1.0)
		MenuPages.start_road(run, [MenuMemory.menu_device])
		await _wait(0.5)
		while _director() == null or not _director().active:
			await get_tree().process_frame
		var g := _grounds()
		var swap := g.get_node_or_null(^"WorldSwap") as WorldSwap
		var waited := 0.0
		while swap != null and (swap.shown == null or swap.busy()) and waited < 20.0:
			await _wait(0.25)
			waited += 0.25
		await _wait(1.5)
		var overlay := g.get_node_or_null(^"DebugOverlay") as CanvasLayer
		if overlay != null:
			overlay.visible = false
		return _director()

	## A camera lent to the first view: from beside the lists toward the place in view, or along the
	## road.
	func _look(director: RoadDirector, at_hero: bool) -> void:
		var view: PlayerView = director.split.views()[0]
		_cam = Camera3D.new()
		_cam.fov = 55.0
		_cam.far = 12000.0
		view.lend(_cam)
		var vista := director.arena.vista()
		var hero := vista.plan.hero_at if vista != null and vista.plan != null else Vector3(400, 0, 400)
		if at_hero:
			# Out toward the place and up, so the hills between do not hide it.
			var flat := Vector3(hero.x, 0.0, hero.z)
			var from := flat * 0.45 + Vector3.UP * (hero.y + 45.0)
			_cam.global_position = from
			_cam.look_at(hero + Vector3.UP * 15.0, Vector3.UP)
		else:
			_cam.global_position = Vector3(70.0, 9.0, -260.0)
			_cam.look_at(Vector3(40.0, 2.0, 120.0), Vector3.UP)
		director.screen.stack.clear()
		for v: PlayerView in director.split.views():
			if v.hud() != null:
				v.hud().visible = false
		await _wait(1.2)

	func _unlook(director: RoadDirector) -> void:
		var view: PlayerView = director.split.views()[0]
		view.give_back(_cam)
		_cam = null

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(2.0)
		var boot := _boot()
		boot.stack().clear()
		var ride := boot.open_page("ride_alone") as TilePage
		await _wait(0.5)
		if ride != null and ride.tile("long_road") != null:
			ride.tile("long_road").grab_focus()
		await _wait(0.4)
		await _shot("ride-alone")
		boot.stack().clear()
		var setup := boot.open_page("long_road") as RoadSetupPage
		await _wait(0.8)
		await _shot("setup")
		setup.config.teams = 2
		setup.rebuild_rows(setup._setup_rows)
		await _wait(0.6)
		await _shot("setup-2v2")

		# The first stretch, ridden: the map, the joust, the Reckoning, the ride.
		var director := await _arena_for(_run_at(0))
		await _shot("map-first")
		(director._page as RoadMapPage).press_on()
		await _wait(9.0)
		await _shot("joust-on-the-line")
		var waited := 0.0
		while director.phase == RoadDirector.Phase.RIDING and waited < 240.0:
			await _wait(0.5)
			waited += 0.5
		await _wait(2.5)
		await _shot("reckoning")
		if director.screen.results_page != null:
			director.screen.results_page.press_onward()
		await _wait(2.0)
		await _shot("the-ride")
		await _wait(5.0)
		await _shot("map-second")

		# A stop, a loss, a fall and the end, as pages over the same arena.
		var inn := Road.Stop.new()
		inn.kind = Road.INN
		director._open_stop(inn)
		await _wait(0.8)
		await _shot("stop-inn")
		var shut := Road.Stop.new()
		shut.kind = Road.SHOP
		director._open_stop(shut)
		await _wait(0.8)
		await _shot("stop-shut")

		# The four seasons, and the places: a run moved along the road for each.
		for spec: Array in [["summer", 1, 2], ["autumn", 2, 3], ["winter", 4, 2], ["spring", 6, 1]]:
			director = await _arena_for(_run_at(int(spec[1]), int(spec[2])))
			await _shot("%s-map" % spec[0])
			await _look(director, false)
			await _shot("%s-road" % spec[0])
			await _unlook(director)
			await _look(director, true)
			await _shot("%s-hero" % spec[0])
			await _unlook(director)
		# A gate and its town.
		var gate_at := _run_at(1, 0, 1, true)
		gate_at.step = gate_at.current().steps.size() - 1
		gate_at.reveal()
		director = await _arena_for(gate_at)
		await _shot("gate-map")
		await _look(director, true)
		await _shot("gate-town")
		await _unlook(director)
		director.run.arrive_town()
		director._open_town(true)
		await _wait(0.8)
		await _shot("town")
		# The capital, its ceremony and its choice.
		var cap := _run_at(Road.CAPITAL_STRETCH, 0, 1, true)
		cap.step = cap.current().steps.size() - 1
		cap.reveal()
		director = await _arena_for(cap)
		await _shot("capital-map")
		await _look(director, true)
		await _shot("capital-city")
		await _unlook(director)
		director._ceremony_now()
		await _wait(3.5)
		await _shot("capital-ceremony")
		if director._ceremony != null:
			director._ceremony._end()
		await _wait(0.8)
		await _shot("capital-choice")
		# A loss, a fall, and the end.
		director.run.log.append({"key": director.run.here, "kind": "joust", "opponents": ["k073"],
			"won": false, "score": [1, 2]})
		director._open_choice()
		await _wait(0.8)
		await _shot("beaten")
		director._felled_by = "k073"
		director._fallen()
		await _wait(0.8)
		await _shot("fallen")
		director.run.end("fallen", "k073")
		director._end()
		await _wait(0.8)
		await _shot("epitaph")
		director._spoils()
		await _wait(1.0)
		await _shot("spoils")
		print("[shot] done: %d pictures" % _count)
		get_tree().quit()
