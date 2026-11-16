extends Node
## The Long Road's purse as pictures (M22, docs/UI_FLOW.md §7: "purse_shots shoots a shop, the cards,
## every game and the spoils"): a real arena in a window, the purse's pages over it.
##
##   tools/purse_shots.sh
##   STOP=game tools/purse_shots.sh       # only the pictures whose names contain "game"
##
## The checks cannot see a page laid out, and this milestone is mostly pages: the shots are what find a
## cut name, a row under the table, a wheel that never stops (M20 and M21 both found theirs here).

const BOOT := "res://scenes/boot.tscn"
const CODE_SEED := 20261115


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "PurseShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-purse-shots"
	var only := ""
	var _count := 0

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

	## A run partway down the road, with a purse worth showing: crowns, gear on both seats of a pair,
	## items, trinkets and a curse.
	func _rich_run(s: int, i: int, teams := 1) -> RoadRun:
		var c := RoadConfig.new()
		c.teams = teams
		var all: Array = RoadUnlocks.TABLE.map(func(e: Dictionary) -> String: return String(e.id))
		var run := RoadRun.start(Road.roll(c, CODE_SEED), RoadUnlocks.MARKSMAN, all)
		run.stretch = s
		run.step = i
		run.towns_reached = s
		run.time = float(s + 1) * 24.0 + 9.0
		run.renown = 180 * s
		run.lives = 4
		run.wounds[RoadRun.PRIMARY] = 1
		run.pack.purses[0] = 640
		for id: StringName in [Gear.BREASTPLATE, Gear.QUICK_BOLT]:
			run.pack.give(id, RoadPack.PRIMARY)
		run.pack.give(Gear.DESTRIER)
		run.pack.give(RoadGoods.SCOUT)
		for id: StringName in [RoadGoods.MEND, RoadGoods.FIELD_DRESSING, RoadGoods.BRIBE, RoadGoods.LUCKY_CHARM,
				RoadGoods.SECOND_WIND, RoadGoods.MEND]:
			run.pack.give(id)
		run.pack.toggle_hold(RoadGoods.SECOND_WIND)
		run.pack.give(RoadGoods.PILGRIMS_BADGE)
		run.pack.give(Gear.SAINTS_FINGER)
		run.pack.give(Gear.PALSY)
		run.assigned.clear()
		run.reveal()
		return run

	func _arena_for(run: RoadRun) -> RoadDirector:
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

	## A stop of [param kind] at the run's step, as the road would have it.
	func _stop(run: RoadRun, kind: StringName, tag: String) -> Road.Stop:
		var stop := Road.Stop.new()
		stop.kind = kind
		stop.stretch = run.stretch
		stop.step = run.step
		stop.key = "%d.%d.%s" % [run.stretch, run.step, tag]
		return stop

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(2.0)
		var boot := _boot()
		boot.stack().clear()
		# The setup's kit row, with every kit unlocked on this profile's record.
		var setup := boot.open_page("long_road") as RoadSetupPage
		await _wait(0.8)
		await _shot("setup-kit")
		boot.stack().clear()

		var director := await _arena_for(_rich_run(2, 1))
		var run := director.run
		await _shot("map-purse")
		director._open_pack()
		await _wait(0.8)
		await _shot("pack")
		director.screen.stack.clear()

		# The shops: a town's smith and stable, and a merchant's cart on the road.
		director._open_shop("town.2.smith", RoadGoods.SMITH, false, func() -> void: pass)
		await _wait(0.8)
		await _shot("shop-smith")
		director._open_shop("town.2.stable", RoadGoods.STABLE, false, func() -> void: pass)
		await _wait(0.8)
		await _shot("shop-stable")
		director._open_shop("2.1.cart", RoadGoods.NOWHERE, true, func() -> void: pass)
		await _wait(0.8)
		await _shot("shop-merchant")
		director._open_inn(func() -> void: pass, true)
		await _wait(0.8)
		await _shot("inn")

		# Every event's card, and what one choice says.
		for e: StringName in RoadEvents.ALL:
			var stop := _stop(run, Road.EVENT, String(e))
			if e == RoadEvents.RIVAL:
				run.rival = {"id": "k073", "rank": 3, "stretch": 3, "step": 2}
			run.pack.place(stop.key)["event"] = String(e)
			director._open_event(stop)
			await _wait(0.8)
			await _shot("card-%s" % e)
		var shrine := _stop(run, Road.EVENT, "shrine-said")
		run.pack.place(shrine.key)["event"] = "shrine"
		var said := RoadEvents.choose(run, shrine, "pray")
		director._open_event(shrine, PackedStringArray(said.lines))
		await _wait(0.8)
		await _shot("card-said")

		# Every game: the table set, then mid-play, then landed.
		for game: StringName in RoadGames.ALL:
			var key := "2.4.%s" % game
			run.pack.place(key)["game"] = String(game)
			# A full purse and lives to spare at every table, whatever the last one took.
			run.pack.purses[0] = 640
			run.lives = 4
			director._open_game(key, func() -> void: pass)
			await _wait(0.8)
			await _shot("game-%s-set" % game)
			var page := director._page as RoadGamePage
			page._play()
			await _wait(0.45 if game != RoadGames.ROTA else 1.2)
			await _shot("game-%s-playing" % game)
			while page.view.is_playing():
				await _wait(0.2)
			await _wait(0.5)
			if game == RoadGames.THIMBLERIG:
				await _shot("game-thimblerig-pick")
				page._pick(1)
				while page.view.is_playing():
					await _wait(0.2)
				await _wait(0.5)
			await _shot("game-%s-landed" % game)
		# The dealer's refusal.
		run.lives = 1
		var refuse := "2.4.heads-refused"
		run.pack.place(refuse)["game"] = "heads"
		director._open_game(refuse, func() -> void: pass)
		await _wait(0.8)
		await _shot("game-heads-refused")
		run.lives = 4

		# A boss's spoils, and the gear drawn in the lists.
		director._open_prize("2.7.0#spoils")
		await _wait(0.8)
		await _shot("spoils-pick")
		director.screen.stack.clear()
		# The end: the unlocks a run earns, in the spoils.
		run.end("fallen", "k073")
		director._end()
		await _wait(0.8)
		await _shot("end")
		director._spoils()
		await _wait(1.0)
		await _shot("end-spoils")
		print("[shot] done: %d pictures" % _count)
		get_tree().quit()
