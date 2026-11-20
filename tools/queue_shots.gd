extends Node
## Photographs Casual and Ranked Joust's pages (M26, docs/UI_FLOW.md §4.13) at 1280x800, in the real
## game: the tiles, each queue page in each state, the top 100, a history, the banner over the menus
## and over a match, the accept prompt in its three states and over the pause menu, LEAVE QUEUE, and
## the matchmade Reckonings with REQUEUE / REMATCH and the rating line. A dev tool: it asserts
## nothing.
##
##   tools/queue_shots.sh                  # into /tmp/quickscope-queue-shots
##
## [b]Staged, not served.[/b] [member Online.staged] holds whatever state this sets and talks to
## nobody, so every page can be shot in a state a live queue only passes through. tools/queue_check.sh
## is what proves the states are reached. [b]Look at the shots.[/b]

const BOOT := "res://scenes/boot.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "QueueShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-queue-shots"
	var stop := ""
	var _count := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--out="):
				out = arg.split("=", true, 1)[1]
			elif arg.begins_with("--stop="):
				stop = arg.split("=", true, 1)[1]
		DirAccess.make_dir_recursive_absolute(out)
		_run()

	func _boot() -> Boot:
		return get_tree().current_scene as Boot

	func _wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	func _shot(name: String) -> void:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		_count += 1
		var path := "%s/%02d-%s.png" % [out, _count, name]
		image.save_png(path)
		print("[shot] %s" % path.get_file())
		if name == stop:
			print("[shot] done: %d (stopped at %s)" % [_count, name])
			get_tree().quit()

	func _open(route: Array) -> MenuPage:
		var boot := _boot()
		boot.stack().clear()
		var page: MenuPage = null
		for key: String in route:
			page = boot.open_page(key)
		return page

	## Online as a signed-in player with a ladder behind them.
	func _stage(link: int, extra := {}) -> void:
		Online.staged = true
		Online.url = "staged"
		Online.link = link
		Online.link_error = ""
		Online.can_queue = true
		Online.why_not = ""
		Online.switches = {"casual": {"open": true, "message": ""}, "ranked": {"open": true, "message": ""}}
		Online.persona = "Wrenfield"
		Online.me = {"label": "Knight II", "place": 14, "of": 61, "ranked": {"games": 37, "wins": 21, "losses": 16},
			"casual": {"wins": 9, "losses": 6}, "standing": {"tier": "knight", "division": 2, "label": "Knight II"}}
		Online.standing = {"tier": "knight", "division": 2, "label": "Knight II"}
		Online.queued = PackedStringArray()
		Online.since_msec = 0
		Online.searching = {"casual": 3, "ranked": 2}
		Online.ping_ms = 42
		Online.prompt = {}
		for k: String in extra:
			Online.set(k, extra[k])
		Online.changed.emit()

	func _queued(list: Array, waited_sec: int) -> void:
		Online.queued = PackedStringArray(list)
		Online.since_msec = Time.get_ticks_msec() - waited_sec * 1000
		Online.changed.emit()

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.5)
		Online.set_meta(&"staged_top", _top())
		Online.set_meta(&"staged_history", _history())

		# The Lists: CASUAL and RANKED lit.
		_stage(Online.Link.ONLINE)
		_open(["lists"])
		await _wait(0.6)
		await _shot("lists")

		# Casual: waking, then signed in, then queued.
		_stage(Online.Link.SIGNING_IN)
		_open(["lists", "casual"])
		await _wait(0.5)
		await _shot("casual-waking")
		_stage(Online.Link.ONLINE)
		_open(["lists", "casual"])
		await _wait(0.5)
		await _shot("casual")
		_queued(["casual"], 84)
		await _wait(0.5)
		await _shot("casual-queued")

		# Ranked: in placements, then placed and in both queues with a high ping.
		_stage(Online.Link.ONLINE)
		Online.me = {"label": "Unranked · 3/5", "ranked": {"games": 3, "wins": 2, "losses": 1}, "casual": {"wins": 0, "losses": 0}}
		_open(["lists", "ranked"])
		await _wait(0.5)
		await _shot("ranked-placements")
		_stage(Online.Link.ONLINE, {"ping_ms": 188})
		_queued(["casual", "ranked"], 47)
		_open(["lists", "ranked"])
		await _wait(0.5)
		await _shot("ranked-queued-both")
		var ranked := _boot().stack().top() as QueuePage
		ranked.show_tab(1)
		await _wait(0.6)
		await _shot("ranked-top")
		ranked.show_tab(2)
		await _wait(0.6)
		await _shot("ranked-history")

		# The ways it can refuse.
		_stage(Online.Link.FAILED, {"link_error": "The lists aren't answering."})
		_open(["lists", "ranked"])
		await _wait(0.5)
		await _shot("ranked-unreachable")
		_stage(Online.Link.ONLINE, {"can_queue": false, "why_not": "Update the game."})
		_open(["lists", "ranked"])
		await _wait(0.5)
		await _shot("ranked-update")
		_stage(Online.Link.ONLINE)
		Online.switches["ranked"] = {"open": false, "message": "Ranked rests tonight."}
		_open(["lists", "ranked"])
		await _wait(0.5)
		await _shot("ranked-closed")

		# The banner, on another page; then a line under it.
		_stage(Online.Link.ONLINE)
		_queued(["casual", "ranked"], 84)
		_open(["armory"])
		await _wait(1.2)
		await _shot("banner-armory")
		Online.banner.say("Opponent didn't accept. Back in queue.")
		await _wait(0.3)
		await _shot("banner-said")

		# The prompt: fresh, accepted and waiting, then the servers busy.
		_open(["lists", "ranked"])
		Online.queued = PackedStringArray()
		Online.prompt = {"id": "f-1", "mode": "ranked", "deadline_msec": Time.get_ticks_msec() + 12400, "count": 0, "of": 2,
			"you": false, "busy": false}
		_boot()._on_online_found("ranked")
		await _wait(0.5)
		await _shot("found")
		Online.prompt["you"] = true
		Online.prompt["count"] = 1
		await _wait(0.3)
		await _shot("found-waiting")
		Online.prompt["count"] = 2
		Online.prompt["busy"] = true
		await _wait(0.3)
		await _shot("found-busy")
		Online.prompt = {}
		await _wait(0.3)

		# A Duel with the queue in the background: the banner over the match, LEAVE QUEUE, then the
		# prompt over the pause menu.
		_stage(Online.Link.ONLINE)
		_queued(["casual"], 31)
		_open(["ride_alone", "duel"])
		_boot().launch({"mode": "duel", "practice": true, "closed": true,
			"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, Roster.id_for(2))})
		var arena: TournamentGrounds = null
		var deadline := Time.get_ticks_msec() + 20000
		while arena == null and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			arena = get_tree().current_scene as TournamentGrounds
		if arena == null:
			print("[shot] FAIL the duel never reached the arena")
			get_tree().quit(1)
			return
		await _wait(4.0)
		await _shot("banner-duel")
		arena.open_pause()
		await _wait(0.4)
		await _shot("pause-leave-queue")
		arena.close_pause()
		await _wait(0.3)
		Online.queued = PackedStringArray()
		Online.prompt = {"id": "f-2", "mode": "casual", "deadline_msec": Time.get_ticks_msec() + 14000, "count": 0, "of": 2,
			"you": false, "busy": false}
		arena._on_online_found("casual")
		await _wait(0.5)
		await _shot("found-over-duel")
		Online.prompt = {}
		await _wait(0.3)
		arena.close_pause()

		# The matchmade Reckonings, staged on the Duel's room: casual with REMATCH 1/2, then ranked with
		# its line.
		var room := arena.room()
		room.matchmade = true
		room.mode = "casual"
		room.rematch_open = true
		room.rematch_votes.assign(["someone-else"])
		room.service_match = "m-staged0000"
		_fake_tally(room)
		room._conclude(RailsPath.LANE_A, {RailsPath.LANE_A: 3, RailsPath.LANE_B: 1})
		await _wait(0.8)
		await _shot("results-casual")
		arena.room_screen()._close_results()
		await _wait(0.3)
		room.mode = "ranked"
		room.rematch_open = false
		room.rematch_votes.clear()
		room._conclude(RailsPath.LANE_B, {RailsPath.LANE_A: 4, RailsPath.LANE_B: 5})
		await _wait(0.8)
		arena.room_screen().results_page.show_rating("Promoted: Knight I")
		await _wait(0.2)
		await _shot("results-ranked")
		print("[shot] done: %d" % _count)
		get_tree().quit()

	func _fake_tally(room: Room) -> void:
		var t := room.tally
		t.chairs[0][StatSheet.KILLS] = 3
		t.chairs[0][StatSheet.HEADSHOTS] = 2
		t.chairs[2][StatSheet.NOSCOPES] = 1
		t.chairs[2][StatSheet.KILLS] = 1
		t.chairs[2][StatSheet.HORSE_HITS] = 2

	func _top() -> Dictionary:
		var names := ["Ser N0sc0pe", "Dame Quickdraw", "Wolfram", "Ysolde", "Bertrand of Hale", "Odo", "Maud",
			"Ser Longshot", "Gawain_77", "Tilly", "Ser Dross", "Wat Tyler", "Aldric"]
		var labels := ["Champion · 1st", "Champion · 2nd", "Champion · 3rd", "Banneret I", "Banneret I", "Banneret II",
			"Banneret III", "Knight I", "Knight I", "Knight II", "Knight II", "Knight II", "Knight III"]
		var rows: Array = []
		for i in names.size():
			rows.append({"place": i + 1, "persona": names[i], "label": labels[i], "wins": 60 - i * 3, "losses": 12 + i})
		return {"top": rows, "me": {"place": 14, "persona": "Wrenfield", "label": "Knight II", "wins": 21, "losses": 16}, "of": 61}

	func _history() -> Dictionary:
		return {"matches": [
			{"match": "m-1", "mode": "ranked", "outcome": "win", "score": [5, 3], "opponents": ["Ysolde"],
				"rating": {"after": "Knight II", "up": true}, "at": "2026-11-20T20:14:00Z"},
			{"match": "m-2", "mode": "ranked", "outcome": "loss", "score": [4, 5], "opponents": ["Ser Longshot"],
				"rating": {"after": "Knight III", "up": false}, "at": "2026-11-20T19:51:00Z"},
			{"match": "m-3", "mode": "ranked", "outcome": "left", "score": [1, 5], "opponents": ["Odo"],
				"rating": {"after": "Knight III", "up": false}, "at": "2026-11-19T22:02:00Z"},
			{"match": "m-4", "mode": "ranked", "outcome": "void", "score": [0, 0], "opponents": ["Maud"],
				"at": "2026-11-19T21:40:00Z"}]}
