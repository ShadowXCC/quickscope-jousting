extends Node
## Photographs the GRAND TOURNEY (M27, docs/UI_FLOW.md §4.13) at 1280x800, in the real game: the
## tile, its page's three tabs, a public lobby (unready, then ready), a private lobby as its leader
## and as a guest, the draw over the menus while the server starts, and in the arena the mirrored
## bracket for a rider, a spectator and a person knocked out, the Reckoning's way to the bracket, the
## final bracket, YOUR ROAD, the ceremony with the Grand Crown, the spoils, and the Shelf's crown and
## the Laurel pair in the Armory. A dev tool: it asserts nothing.
##
##   tools/grand_shots.sh                  # into /tmp/quickscope-grand-shots
##
## [b]Staged, not served[/b], as tools/queue_shots.gd is: [member Online.staged] holds the lobby this
## sets, and the arena's [GrandDirector] is handed a server's word built here. tools/grand_check.sh is
## what proves the states are reached. [b]Look at the shots.[/b]

const BOOT := "res://scenes/boot.tscn"
const ME := "76561197960265735"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "GrandShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-grand-shots"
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

	func _stage() -> void:
		Online.staged = true
		Online.url = "staged"
		Online.link = Online.Link.ONLINE
		Online.link_error = ""
		Online.can_queue = true
		Online.why_not = ""
		Online.steam_id = ME
		Online.switches = {"casual": {"open": true, "message": ""}, "ranked": {"open": true, "message": ""},
			"grand": {"open": true, "message": ""}}
		Online.persona = "Wrenfield"
		Online.me = {"label": "Knight II", "standing": {"tier": "knight", "division": 2, "label": "Knight II"},
			"grand": {"entered": 6, "won": 1, "second": 2, "best": 1}}
		Online.queued = PackedStringArray()
		Online.lobby = {}
		Online.grand_draw = {}
		Online.changed.emit()

	func _member(id: String, name: String, ready: bool, standing: String, you := false, leader := false,
			deadline_sec := 0) -> Dictionary:
		return {"steam_id": id, "name": name, "ready": ready, "standing": standing, "you": you, "leader": leader,
			"deadline": int(Time.get_unix_time_from_system() * 1000.0) + deadline_sec * 1000 if deadline_sec > 0 else 0}

	func _lobby(kind: String, members: Array, rules: Dictionary, lead := false) -> void:
		Online.lobby = {"id": "l-0001", "kind": kind, "code": "K7QM-2XA9" if kind == "private" else "", "lead": lead,
			"state": "open", "max": 8, "now": int(Time.get_unix_time_from_system() * 1000.0), "members": members,
			"rules": rules}
		Online._lobby_skew_msec = 0
		Online.changed.emit()

	func _public_rules() -> Dictionary:
		return {"grade": "county", "final_bo5": true, "third": false, "season": "random", "weather": "random",
			"time": "day", "landscape": "random", "terrain": "random", "ammo": 0, "rounds": 5}

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.5)
		_stage()
		Online.set_meta(&"staged_history", {"matches": [
			{"match": "m-1", "mode": "grand", "outcome": "placed", "placing": 1, "at": "2026-11-20T20:14:00Z"},
			{"match": "m-2", "mode": "grand", "outcome": "placed", "placing": 2, "at": "2026-11-20T19:01:00Z"},
			{"match": "m-3", "mode": "grand", "outcome": "left", "placing": 8, "at": "2026-11-19T22:40:00Z"},
			{"match": "m-4", "mode": "grand", "outcome": "void", "at": "2026-11-19T21:10:00Z"}]})

		# The Lists, GRAND TOURNEY third; its page's three tabs.
		_open(["lists"])
		await _wait(0.6)
		await _shot("lists")
		var grand := _open(["lists", "grand"]) as GrandPage
		await _wait(0.6)
		await _shot("grand")
		grand.show_tab(1)
		await _wait(0.5)
		await _shot("grand-record")
		grand.show_tab(2)
		await _wait(0.8)
		await _shot("grand-history")
		grand.show_tab(0)
		await _wait(0.3)

		# A public lobby: three in, two ready, this player unready with the clock on them.
		_lobby("public", [_member("1", "Ser N0sc0pe", true, "Banneret I"), _member("2", "Ysolde", true, "Knight III"),
			_member(ME, "Wrenfield", false, "Knight II", true, false, 42)], _public_rules())
		await _wait(0.8)
		await _shot("lobby-public")
		var page := _boot().stack().top() as GrandLobbyPage
		Online.lobby.members[2].ready = true
		Online.lobby.members[2].deadline = 0
		Online.lobby.members.append(_member("4", "Odo of Hull", false, "Unranked · 2/5", false, false, 55))
		Online.changed.emit()
		await _wait(0.5)
		await _shot("lobby-public-ready")

		# A private lobby, as its leader (the setup's rows), then as a guest.
		if page != null:
			page.closed.emit()
		Online.lobby = {}
		await _wait(0.3)
		_lobby("private", [_member(ME, "Wrenfield", false, "Knight II", true, true),
			_member("5", "Maud", true, "Squire I")], {"grade": "fair", "final_bo5": true, "third": true,
			"season": "winter", "weather": "snow", "time": "dusk", "landscape": "moor", "terrain": "hills", "ammo": 0,
			"rounds": 5}, true)
		await _wait(0.8)
		await _shot("lobby-private-leader")
		page = _boot().stack().top() as GrandLobbyPage
		if page != null:
			page.closed.emit()
		Online.lobby = {}
		await _wait(0.3)
		_lobby("private", [_member("5", "Maud", true, "Squire I", false, true),
			_member(ME, "Wrenfield", false, "Knight II", true)], {"grade": "fair", "final_bo5": true, "third": true,
			"season": "winter", "weather": "snow", "time": "dusk", "landscape": "moor", "terrain": "hills", "ammo": 0,
			"rounds": 5})
		await _wait(0.8)
		await _shot("lobby-private-guest")

		# Everyone ready: the draw, over the lobby, while the server starts.
		var entrants := [{"account": "5", "name": "Maud"}, {"account": ME, "name": "Wrenfield"}, {"account": "6", "name": "Bertrand"}]
		var config := TourneyConfig.grand_public(&"county", entrants.size()).to_dict()
		Online.grand_draw = {"seed": 90210, "config": config, "entrants": entrants}
		Online.lobby.state = "starting"
		Online.changed.emit()
		Online.drawn.emit()
		await _wait(3.0)
		await _shot("draw")

		# The arena: a Duel to stand in for the server's, and the mirror handed a server's word.
		Online.lobby = {}
		Online.grand_draw = {}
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
		var g := arena.grand_director()
		g.my_account = ME
		g.match_id = "m-staged0000"
		var t := Tourney.draw_grand(TourneyConfig.grand_public(&"county", 3), 90210, entrants)
		var me := t.player_of(ME)
		var first := ""
		# Ride on until this player's own match is next.
		while t.next_ride() != "" and not t.lineup_for(t.next_ride()).has(me):
			var k := t.next_ride()
			var s := t.sides_of(k)
			t.record_ride(k, 0 if t.is_person(s[0]) else 1, [2, 1])
		first = t.next_ride()
		g._apply({"tourney": t.to_dict(), "key": first, "phase": TourneyDirector.Phase.BRACKET, "ready_left_ms": 24000,
			"waiting": []})
		await _wait(2.5)
		await _shot("bracket-ready")

		# Won: the Reckoning's way on is the bracket, and the next match is somebody else's to ride.
		var won_sides := t.sides_of(first)
		var mine_side := 0 if t.entrant_of(me) == won_sides[0] else 1
		t.record_ride(first, mine_side, [2, 0] if mine_side == 0 else [0, 2], {me: {"world": "Rain, dusk", "kills": 2, "headshots": 1, "noscopes": 1}})
		var room := arena.room()
		room.matchmade = true
		room.mode = "grand"
		_fake_tally(room)
		g._apply({"tourney": t.to_dict(), "key": t.next_ride(), "phase": TourneyDirector.Phase.RESULTS, "ready_left_ms": 0, "waiting": []})
		room._conclude(RailsPath.LANE_A, {RailsPath.LANE_A: 2, RailsPath.LANE_B: 0})
		await _wait(1.0)
		await _shot("results-grand")
		arena.room_screen()._close_results()
		var next := t.next_ride()
		var someone_else := next != "" and not t.lineup_for(next).has(me)
		g._apply({"tourney": t.to_dict(), "key": next, "phase": TourneyDirector.Phase.BRACKET, "ready_left_ms": 21000, "waiting": []})
		await _wait(2.5)
		await _shot("bracket-watch" if someone_else else "bracket-next")

		# Knocked out in the next one this player rides: SPECTATE or LEAVE, the placing kept.
		while t.next_ride() != "" and not t.is_out(me):
			var k := t.next_ride()
			var s := t.sides_of(k)
			var mine := s.find(t.entrant_of(me))
			if mine >= 0:
				t.record_ride(k, 1 - mine, [1, 2] if mine == 0 else [2, 1], {me: {"world": "Storm, night", "kills": 1}})
			else:
				t.record_ride(k, 0 if t.is_person(s[0]) else 1, [2, 1])
		g._apply({"tourney": t.to_dict(), "key": t.next_ride(), "phase": TourneyDirector.Phase.BRACKET,
			"ready_left_ms": 18000, "waiting": []})
		await _wait(2.5)
		await _shot("bracket-out")

		# The end, from a tourney this player wins (its own record, as a client keeps it): the final
		# bracket, YOUR ROAD, the ceremony with the Grand Crown, and the spoils.
		var won := Tourney.draw_grand(TourneyConfig.grand_public(&"royal", 3), 4711, entrants)
		var mine_now := won.player_of(ME)
		while won.next_ride() != "":
			var k := won.next_ride()
			var s := won.sides_of(k)
			var at := s.find(won.entrant_of(mine_now))
			if at >= 0:
				won.record_ride(k, at, [2, 1] if at == 0 else [1, 2], {mine_now: {"world": "Clear, noon", "kills": 3, "headshots": 2, "noscopes": 1}})
			else:
				won.record_ride(k, 0 if won.is_person(s[0]) else 1, [2, 0])
		won.roll_open(-1)
		g.match_id = "m-staged0001"
		g.noted_entered = false
		g.noted_finish = false
		g._apply({"tourney": won.to_dict(), "key": "", "phase": TourneyDirector.Phase.END, "ready_left_ms": 0, "waiting": []})
		await _wait(2.5)
		await _shot("bracket-final")
		(g._page as TourneyPage).press_on()
		await _wait(0.8)
		await _shot("road")
		(g._page as TourneyPage).press_on()
		await _wait(2.8)
		await _shot("ceremony")
		if g._ceremony != null:
			g._ceremony._end()
		await _wait(0.8)
		await _shot("spoils")

		# The Armory: the Grand Crown on the Shelf, and the Laurel pair tried on.
		get_tree().change_scene_to_file(BOOT)
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.0)
		var store := MenuPages.store
		if store != null:
			var sheet := store.sheet_for(store.seated(0).id)
			GrandRecord.note_entered(sheet, "m-crowned00")
			GrandRecord.note_finish(sheet, "m-crowned00", 1)
			store.flush()
		var armory := _open(["armory"]) as ArmoryPage
		await _wait(1.2)
		armory.show_tab(ArmoryPage.TABS.find("The Shelf"))
		await _wait(0.6)
		var crown := armory.body.get_node_or_null("GrandCrown") as Control
		if crown != null:
			crown.grab_focus()
		await _wait(0.8)
		await _shot("shelf-crown")
		armory.show_tab(ArmoryPage.TABS.find("Paint"))
		await _wait(0.6)
		for row: String in ["Horse", "Rifle"]:
			var b := armory.row_named(row) as Button
			if b == null:
				continue
			b.grab_focus()
			var want := "horse_laurel" if row == "Horse" else "rifle_laurelled"
			for i in 40:
				if String(UiKit.spinner_value(b)) == want:
					break
				(b.get_meta(&"step") as Callable).call(1)
			armory.showcase.settle()
			await _wait(0.5)
			await _shot("laurel-%s" % row.to_lower())
		print("[shot] done: %d" % _count)
		get_tree().quit()

	func _fake_tally(room: Room) -> void:
		var t := room.tally
		t.chairs[0][StatSheet.KILLS] = 2
		t.chairs[0][StatSheet.HEADSHOTS] = 1
		t.chairs[0][StatSheet.NOSCOPES] = 1
		t.chairs[2][StatSheet.KILLS] = 0
