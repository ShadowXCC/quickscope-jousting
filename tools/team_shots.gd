extends Node
## Photographs 2v2 online's pages (M28, docs/UI_FLOW.md §4.13) at 1280x800, in the real game. A dev
## tool: it asserts nothing.
##
##   tools/team_shots.sh                  # into /tmp/quickscope-team-shots
##
## [b]Staged, not served[/b], as tools/queue_shots.gd is: [member Online.staged] holds whatever state
## this sets and talks to nobody. tools/team_queue_check.sh is what proves the states are reached.
## [b]Look at the shots.[/b]

const BOOT := "res://scenes/boot.tscn"
const ME := "76561197960265735"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "TeamShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-team-shots"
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

	## Online as a signed-in player with both ladders behind them.
	func _stage(extra := {}) -> void:
		Online.staged = true
		Online.url = "staged"
		Online.link = Online.Link.ONLINE
		Online.greeted = true
		Online.link_error = ""
		Online.can_queue = true
		Online.why_not = ""
		Online.steam_id = ME
		Online.switches = {"casual": {"open": true, "message": ""}, "ranked": {"open": true, "message": ""},
			"grand": {"open": true, "message": ""}}
		Online.persona = "Wrenfield"
		Online.me = {"label": "Knight II", "label_2v2": "Squire I", "place": 14, "of": 61,
			"ranked": {"games": 37, "wins": 21, "losses": 16}, "ranked_2v2": {"games": 12, "wins": 7, "losses": 5},
			"casual": {"wins": 9, "losses": 6}, "casual_2v2": {"wins": 4, "losses": 3},
			"standing": {"tier": "knight", "division": 2, "label": "Knight II"},
			"standing_2v2": {"tier": "squire", "division": 1, "label": "Squire I"}}
		Online.standing = {"tier": "knight", "division": 2, "label": "Knight II"}
		Online.standing_2v2 = {"tier": "squire", "division": 1, "label": "Squire I"}
		Online.queued = PackedStringArray()
		Online.since_msec = 0
		Online.searching = {"casual": 3, "ranked": 2, "casual_2v2": 2, "ranked_2v2": 5}
		Online.ping_ms = 42
		Online.prompt = {}
		Online.party = {}
		Online.couch = {}
		Online.role = "either"
		Online.lobby = {}
		Online.grand_draw = {}
		for k: String in extra:
			Online.set(k, extra[k])
		Online.changed.emit()

	func _queued(list: Array, waited_sec: int) -> void:
		Online.queued = PackedStringArray(list)
		Online.since_msec = Time.get_ticks_msec() - waited_sec * 1000
		Online.changed.emit()

	func _party(code: String, partner := "") -> Dictionary:
		var members: Array = [{"steam_id": ME, "name": "Wrenfield", "seat": "primary", "you": true, "connected": true}]
		if partner != "":
			members.append({"steam_id": "2", "name": partner, "seat": "second", "you": false, "connected": true})
		return {"op": "party", "code": code, "members": members}

	func _page(mode: String, size: int) -> QueuePage:
		QueuePage.sizes[mode] = size
		var page := _open(["lists", mode]) as QueuePage
		return page

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.5)
		Online.set_meta(&"staged_top_2v2", _top())
		Online.set_meta(&"staged_history", _history())

		# Casual at 2v2, a solo: Size, Seat, and the partner's ways in, the couch's among them.
		_stage()
		_page("casual", 2)
		await _wait(0.6)
		await _shot("casual-2v2-solo")
		# Queued alone: the knight's countdown.
		_queued(["casual_2v2"], 41)
		await _wait(0.5)
		await _shot("casual-2v2-knight-soon")

		# A couch pair seated: one machine, two people, casual 2v2.
		_stage()
		DeviceRoster.keep_unplugged = true
		var couch := _page("casual", 2)
		await _wait(0.4)
		couch.seat_couch([MenuMemory.menu_device, {"kind": InputDevice.Kind.PAD, "pad": 7}])
		await _wait(0.6)
		await _shot("casual-couch")
		Online.couch = {"name": "Fen", "devices": []}
		_queued(["casual_2v2"], 12)
		await _wait(0.5)
		await _shot("casual-couch-queued")

		# Ranked: a party waiting for its partner, then paired, then queued.
		_stage({"party": _party("K7QM-2XA9")})
		_page("ranked", 2)
		await _wait(0.6)
		await _shot("ranked-party-waiting")
		_stage({"party": _party("K7QM-2XA9", "Ser Bo")})
		_page("ranked", 2)
		await _wait(0.6)
		await _shot("ranked-party-paired")
		_queued(["ranked_2v2"], 23)
		await _wait(0.5)
		await _shot("ranked-party-queued")

		# Ranked at Either: both ladders, both queues.
		_stage({"ping_ms": 61})
		var either := _page("ranked", 3)
		await _wait(0.6)
		await _shot("ranked-either")
		_queued(["ranked", "ranked_2v2"], 33)
		await _wait(0.5)
		await _shot("ranked-either-queued")
		# The 2v2 ladder, and a history with 2v2 lines in it.
		_stage()
		either = _page("ranked", 2)
		await _wait(0.4)
		either.show_tab(1)
		await _wait(0.7)
		await _shot("ranked-top-2v2")
		either.show_tab(2)
		await _wait(0.7)
		await _shot("ranked-history")

		# The prompt: a duo's second, a couch pair, and a solo with a knight; accepted, waiting on others.
		_stage()
		_open(["lists", "ranked"])
		Online.prompt = {"id": "f-1", "mode": "ranked", "deadline_msec": Time.get_ticks_msec() + 12400, "count": 0, "of": 4,
			"you": false, "busy": false, "team": 2, "seat": "second", "partner": "Ser Bo"}
		_boot()._on_online_found("ranked")
		await _wait(0.5)
		await _shot("found-pair")
		Online.prompt["you"] = true
		Online.prompt["count"] = 2
		await _wait(0.3)
		await _shot("found-pair-waiting")
		Online.prompt = {}
		await _wait(0.4)
		_open(["lists", "casual"])
		Online.prompt = {"id": "f-2", "mode": "casual", "deadline_msec": Time.get_ticks_msec() + 13400, "count": 0, "of": 3,
			"you": false, "busy": false, "team": 2, "seat": "pair", "partner": "Fen"}
		_boot()._on_online_found("casual")
		await _wait(0.5)
		await _shot("found-couch")
		Online.prompt = {}
		await _wait(0.4)
		_open(["lists", "casual"])
		Online.prompt = {"id": "f-3", "mode": "casual", "deadline_msec": Time.get_ticks_msec() + 14400, "count": 0, "of": 3,
			"you": false, "busy": false, "team": 2, "seat": "primary", "partner": "a knight"}
		_boot()._on_online_found("casual")
		await _wait(0.5)
		await _shot("found-knight")
		Online.prompt = {}
		await _wait(0.4)

		# The Grand Tourney at 2v2: its page, a public lobby of teams, a private leader with TEAMS.
		_stage()
		GrandPage.team = 2
		_open(["lists", "grand"])
		await _wait(0.6)
		await _shot("grand-2v2")
		var members: Array = [_member("1", "Hal", true, "Squire I"), _member("2", "Ivy", false, "Unranked · 1/5"),
			_member(ME, "Wrenfield", false, "Squire I", true), _member("4", "Odo of Hull", true, "Knight III")]
		Online.lobby = {"id": "l-0001", "kind": "public", "code": "", "lead": false, "state": "open", "max": 8, "team": 2,
			"now": int(Time.get_unix_time_from_system() * 1000.0), "members": members,
			"teams": [{"primary": "1", "second": "2", "guest": "", "pair": true},
				{"primary": ME, "second": "4", "guest": "", "pair": false}],
			"rules": {"teams": 2, "grade": "fair", "final_bo5": true, "third": false, "season": "random", "weather": "random",
				"time": "day", "landscape": "random", "terrain": "random", "ammo": 0, "rounds": 5}}
		Online._lobby_skew_msec = 0
		Online.changed.emit()
		await _wait(0.9)
		await _shot("lobby-2v2-public")
		var lobby := _boot().stack().top() as GrandLobbyPage
		if lobby != null:
			lobby.closed.emit()
		Online.lobby = {}
		await _wait(0.3)
		Online.lobby = {"id": "l-0002", "kind": "private", "code": "K7QM-2XA9", "lead": true, "state": "open", "max": 8, "team": 2,
			"now": int(Time.get_unix_time_from_system() * 1000.0),
			"members": [_member(ME, "Wrenfield", false, "Squire I", true, true, "Fen"), _member("5", "Maud", true, "Squire III")],
			"teams": [{"primary": ME, "second": "", "guest": "Fen", "pair": true}, {"primary": "5", "second": "", "guest": "", "pair": false}],
			"rules": {"teams": 2, "grade": "county", "final_bo5": true, "third": true, "season": "winter", "weather": "snow",
				"time": "dusk", "landscape": "moor", "terrain": "hills", "ammo": 0, "rounds": 5}}
		Online.changed.emit()
		await _wait(0.9)
		await _shot("lobby-2v2-private-leader")
		# Everyone ready: a 2v2 draw over the lobby, the teams named whole.
		Online.lobby.state = "starting"
		var config := TourneyConfig.grand_public(&"county", _teams().size())
		config.teams = 2
		Online.grand_draw = {"seed": 52201, "config": config.to_dict(), "entrants": _teams()}
		Online.changed.emit()
		Online.drawn.emit()
		await _wait(3.0)
		await _shot("draw-2v2")
		lobby = _boot().stack().top() as GrandLobbyPage
		while _boot().stack().top() != null and not (_boot().stack().top() is GrandPage):
			_boot().stack().top().closed.emit()
			await _wait(0.1)
		Online.lobby = {}
		Online.grand_draw = {}
		await _wait(0.3)

		# A stayer's Reckoning: a ranked 2v2 a partner left, on a Duel's room staged as one.
		_stage()
		_open(["ride_alone", "duel"])
		_boot().launch({"mode": "duel", "practice": true, "closed": true,
			"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 2, Roster.id_for(2))})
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
		# The 2v2 bracket, as the mirror shows it: teams of two people, a couch pair, a person and a knight.
		var g := arena.grand_director()
		g.my_account = ME
		g.match_id = "m-staged0000"
		var tc := TourneyConfig.grand_public(&"county", _teams().size())
		tc.teams = 2
		var t := Tourney.draw_grand(tc, 52201, _teams())
		var me := t.player_of(ME)
		while t.next_ride() != "" and not t.lineup_for(t.next_ride()).has(me):
			var k := t.next_ride()
			var sides := t.sides_of(k)
			t.record_ride(k, 0 if t.is_person(sides[0]) else 1, [2, 1])
		g._apply({"tourney": t.to_dict(), "key": t.next_ride(), "phase": TourneyDirector.Phase.BRACKET, "ready_left_ms": 24000,
			"waiting": []})
		await _wait(2.5)
		await _shot("bracket-2v2")
		var top := arena.room_screen().stack.top() as MenuPage
		while top != null:
			top.closed.emit()
			await _wait(0.1)
			top = arena.room_screen().stack.top() as MenuPage
		g.active = false
		var room := arena.room()
		room.matchmade = true
		room.mode = "ranked"
		room.service_match = "m-staged0000"
		room._conclude(RailsPath.LANE_B, {RailsPath.LANE_A: 3, RailsPath.LANE_B: 5})
		await _wait(0.8)
		arena.room_screen().results_page.show_rating(Online.rating_line({"spared": true}))
		await _wait(0.2)
		await _shot("results-spared")
		print("[shot] done: %d" % _count)
		get_tree().quit()

	## A 2v2 Grand Tourney's people: a duo, this player with a couch partner, and a solo who asked SECOND.
	func _teams() -> Array:
		return [{"account": "1", "name": "Hal", "team": 0, "seat": "primary"},
			{"account": "2", "name": "Ivy", "team": 0, "seat": "second"},
			{"account": ME, "name": "Wrenfield", "team": 1, "seat": "primary", "guest": "Fen"},
			{"account": "4", "name": "Dame Quickdraw", "team": 2, "seat": "second"}]

	func _member(id: String, name: String, ready: bool, standing: String, you := false, leader := false, couch := "") -> Dictionary:
		return {"steam_id": id, "name": name, "ready": ready, "standing": standing, "you": you, "leader": leader,
			"deadline": 0, "role": "either", "couch": couch}

	func _top() -> Dictionary:
		var names := ["Ser N0sc0pe", "Dame Quickdraw", "Wolfram", "Ysolde", "Bertrand of Hale", "Odo", "Maud"]
		var labels := ["Champion · 1st", "Banneret I", "Banneret III", "Knight I", "Knight II", "Squire I", "Squire II"]
		var rows: Array = []
		for i in names.size():
			rows.append({"place": i + 1, "persona": names[i], "label": labels[i], "wins": 30 - i * 3, "losses": 6 + i})
		return {"top": rows, "me": {"place": 6, "persona": "Wrenfield", "label": "Squire I", "wins": 7, "losses": 5}, "of": 19}

	func _history() -> Dictionary:
		return {"matches": [
			{"match": "m-1", "mode": "ranked", "team": 2, "outcome": "win", "score": [5, 3], "opponents": ["Ysolde", "Odo"],
				"partners": ["Ser Bo"], "rating": {"after": "Squire I", "up": true}, "at": "2026-11-20T20:14:00Z"},
			{"match": "m-2", "mode": "ranked", "team": 2, "outcome": "loss", "score": [2, 5], "opponents": ["Maud", "Wolfram"],
				"partners": ["Ser Bo"], "spared": true, "at": "2026-11-20T19:51:00Z"},
			{"match": "m-3", "mode": "ranked", "team": 1, "outcome": "win", "score": [5, 4], "opponents": ["Ser Longshot"],
				"rating": {"after": "Knight II", "up": true}, "at": "2026-11-19T22:02:00Z"}]}
