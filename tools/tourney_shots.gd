extends Node
## Photographs the tourney (M20, docs/UI_FLOW.md §4.11), in the real game: the Ride Alone page and
## the setup's three tabs; then a 16-entrant tourney ridden by a pilot in a real arena - the draw, a
## Reckoning, each bracket as it animates in and with a knight scouted, the finished bracket, your
## road, the ceremony and the spoils; then the brackets at 4, 8 and 32 (zoomed and whole), drawn
## from codes; and last the Armory's trophy shelf. A dev tool: it asserts nothing.
##
##   tools/tourney_shots.sh               # into /tmp/quickscope-tourney-shots
##
## [b]Look at the shots.[/b] A bracket is nothing but a picture.

const BOOT := "res://scenes/boot.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "TourneyShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-tourney-shots"
	var _count := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--out="):
				out = arg.split("=", true, 1)[1]
		DirAccess.make_dir_recursive_absolute(out)
		_run()

	func _wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	func _shot(name: String) -> void:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		_count += 1
		var path := "%s/%02d-%s.png" % [out, _count, name]
		image.save_png(path)
		print("[shot] %s" % path.get_file())

	func _boot() -> Boot:
		return get_tree().current_scene as Boot

	func _grounds() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(2.0)
		var boot := _boot()
		boot.stack().clear()
		var ride := boot.open_page("ride_alone") as TilePage
		await _wait(0.5)
		if ride != null and ride.tile("tourney") != null:
			ride.tile("tourney").grab_focus()
		await _wait(0.4)
		await _shot("ride-alone")
		var setup := boot.open_page("tourney") as TourneySetupPage
		await _wait(0.6)
		for i in 3:
			setup.show_tab(i)
			await _wait(0.5)
			await _shot("setup-%s" % TourneySetupPage.TABS[i].to_lower().replace(" ", "-"))
		# A County Tourney of 16 in a storm, so the night and the rain are both in the pictures.
		var c := TourneyConfig.new()
		c.size = 16
		c.grade = &"county"
		c.third_place = true
		var t := Tourney.draw(c, 20261115)
		print("[shot] riding %s" % t.describe())
		MenuPages.start_tourney(t, [MenuMemory.menu_device])
		while _grounds() == null or _grounds().director() == null or not _grounds().director().active:
			await get_tree().process_frame
		var director := _grounds().director()
		await _wait(3.5)
		await _shot("draw-16")
		var page := director.screen.stack.top() as TourneyDrawPage
		if page != null:
			page.press_on()
		var match_number := 0
		while director.active:
			await get_tree().process_frame
			if director.phase == TourneyDirector.Phase.RESULTS and director.screen.results_page != null \
					and is_instance_valid(director.screen.results_page):
				match_number += 1
				await _wait(1.0)
				if match_number == 1:
					await _shot("reckoning")
				director.screen.results_page.press_onward()
				await _wait(0.2)
			elif director.phase == TourneyDirector.Phase.BRACKET:
				var bp := director.screen.stack.top() as TourneyBracketPage
				if bp == null:
					continue
				await _wait(0.9)
				await _shot("bracket-animating-%d" % match_number)
				await _wait(4.0)
				await _shot("bracket-%d" % match_number)
				# Scout the first knight box there is.
				for b: Variant in bp.view.boxes():
					var box := b as Button
					var e := int(box.get_meta(&"entrant", -1))
					if e >= 0 and not director.tourney.is_person(e) and int(box.get_meta(&"round", 0)) > 0:
						box.grab_focus()
						break
				await _wait(0.5)
				await _shot("scouting-%d" % match_number)
				bp.press_on()
				await _wait(0.3)
			elif director.phase == TourneyDirector.Phase.END:
				var top := director.screen.stack.top()
				if top is TourneyRoadPage:
					await _wait(1.0)
					await _shot("your-road")
					(top as TourneyRoadPage).press_on()
					await _wait(2.6)
					await _shot("ceremony")
					while director.screen.stack.top() == null or not (director.screen.stack.top() is TourneySpoilsPage):
						await get_tree().process_frame
					await _wait(1.0)
					await _shot("spoils")
					# The other sizes, from codes, over the same arena.
					await _brackets(director)
					(director.screen.stack.top() as TourneyPage).press_on()
					break
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(2.0)
		_seed_cups()
		boot = _boot()
		boot.stack().clear()
		var armory := boot.open_page("armory") as ArmoryPage
		await _wait(0.6)
		armory.show_tab(ArmoryPage.TABS.find("The Shelf"))
		await _wait(1.5)
		await _shot("shelf")
		var focus := armory.row_named("Cup_16_county")
		if focus != null:
			focus.grab_focus()
		await _wait(1.0)
		await _shot("shelf-focused")
		print("[shot] done: %d" % _count)
		get_tree().quit()

	## A bracket page for a size, a person through [param wins] rounds, the rest as they fell.
	func _bracket_for(size: int, wins: int, seed_value: int) -> TourneyBracketPage:
		var c := TourneyConfig.new()
		c.size = size
		c.grade = &"royal"
		var t := Tourney.draw(c, seed_value)
		for i in wins:
			var key := t.next_ride()
			var side := t.sides_of(key).find(t.entrant_of(0))
			var score := [0, 0]
			score[side] = 2
			score[1 - side] = i % 2
			t.record_ride(key, side, score)
		var page := TourneyBracketPage.new()
		page.tourney = t
		page.people = ["Sir Shot"]
		page.reveal_from = t.results.size()
		page.on_next = func() -> void: pass
		return page

	func _brackets(director: TourneyDirector) -> void:
		for spec: Array in [[4, 1, 41], [8, 2, 81], [32, 2, 321]]:
			var page := _bracket_for(int(spec[0]), int(spec[1]), int(spec[2]))
			director.screen.stack.push(page)
			await _wait(1.0)
			await _shot("bracket-of-%d" % int(spec[0]))
			if int(spec[0]) == 32:
				page.view.toggle_zoom()
				await _wait(0.5)
				await _shot("bracket-of-32-whole")
			director.screen.stack.close(page)
			await _wait(0.3)

	## Some cups on the shelf, so it is not all outlines.
	func _seed_cups() -> void:
		var store := MenuPages.store
		if store == null:
			return
		var sheet := store.tourney_sheet(0)
		for key: String in ["4/fair", "8/fair", "16/county", "32/royal", "8/kings"]:
			var size := key.get_slice("/", 0).to_int()
			var grade := StringName(key.get_slice("/", 1))
			TourneyRecord.note_entered(sheet, size, grade)
			TourneyRecord.note_finish(sheet, size, grade, 1)
		store.flush()
