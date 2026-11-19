extends Node
## M23's done-when, driven (docs/DESIGN.md, "Online play"; docs/UI_FLOW.md §4.3): Open Field over
## Steam, through the real menus, the real arena and the real room, at 80 ms / 5%. See
## tools/steam_check.sh, which starts these:
##
##   --role=host     Hal picks Steam on the Host page and opens a room: a lobby, its code on the room
##                   page and in the LAN beacon, and Ann named by her Steam name. Mal comes in with
##                   Ann's token and is seated as himself; Hal shows him the door, and Mal - back
##                   with a fresh token - is barred by his account. Then Hal closes the room.
##   --role=ann      Ann finds the room on Join's LAN list, which says its code, and joins through
##                   Steam; she rides with the code on her room page until the host flees.
##   --role=mal      Mal types the code on the Join page, presenting Ann's token. Kicked, he comes
##                   back with another token, and is turned away.
##   --role=lan-host / --role=lan-join
##                   No Steam (--no-steam, or no GodotSteam at all): the Host page offers LAN & IP
##                   and says why, the Join page's code is greyed, and Open Field hosts and joins
##                   on ENet exactly as before.
##
## [b]Steam itself is a stand-in here[/b] ([code]--fake-steam[/code]): this machine has one Steam
## account, and Steam cannot connect an account to itself. [SteamTransport]'s stand-in carries the
## session over ENet on loopback with a SteamID for every address, so everything above the seam -
## lobby codes, accounts, the room, migration - runs as it would on Steam. Real Steam, PC against
## the Deck on a second account, is tested by hand; tools/steam_live_check.sh proves what one
## machine can: the library, a real lobby, a real code and a Web API ticket.
##
## The driver hangs off the root so it outlives every change of scene, as room_check's does.

const BOOT := "res://scenes/boot.tscn"
const HAL := 31
const ANN := 32
const MAL := 33


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "SteamCheckDriver"
	get_tree().root.add_child.call_deferred(driver)


class Driver extends Node:
	var role := "host"
	var lan_port := 48460
	var timeout_sec := 240
	var checks := 0
	var failures := 0
	var _deadline := 0
	var _step := "starting"

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		if DisplayServer.get_name() == "headless":
			get_tree().root.size = Vector2i(1280, 800)
		for arg in OS.get_cmdline_user_args():
			var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
			if arg.begins_with("--role="):
				role = value
			elif arg.begins_with("--lan-port="):
				lan_port = int(value)
			elif arg.begins_with("--timeout="):
				timeout_sec = int(value)
		Engine.max_fps = 60
		_deadline = Time.get_ticks_msec() + timeout_sec * 1000
		print("STEAM %s: %s" % [role, SteamLink.describe()])
		match role:
			"host":
				NetClock.player_token = "hal"
				_host()
			"ann":
				NetClock.player_token = "ann"
				_ann()
			"mal":
				# Ann's token, from another account: the forgery.
				NetClock.player_token = "ann"
				_mal()
			"lan-host":
				NetClock.player_token = "lanhost"
				_lan_host()
			"lone-host":
				NetClock.player_token = "rex"
				_lone_host()
			"lone":
				NetClock.player_token = "lone"
				_lone()
			_:
				NetClock.player_token = "lanjoin"
				_lan_join()

	# --- Reporting ---

	func check(ok: bool, what: String) -> bool:
		checks += 1
		print("STEAM %s %s: %s" % ["ok  " if ok else "FAIL", role, what])
		if not ok:
			failures += 1
		return ok

	func finish() -> void:
		print("STEAM %s checks=%d failures=%d" % [role, checks, failures])
		print("STEAM %s %s" % [role.to_upper(), "PASS" if failures == 0 and checks > 0 else "FAIL"])
		NetClock.close()
		get_tree().quit(0 if failures == 0 else 1)

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() > _deadline:
			check(false, "timed out: %s" % _step)
			finish()

	func until(cond: Callable, what: String, sec := 60.0) -> bool:
		_step = what
		var deadline := Time.get_ticks_msec() + int(sec * 1000)
		while not cond.call():
			if Time.get_ticks_msec() > deadline:
				return check(false, "waited %.0fs for %s" % [sec, what])
			await get_tree().process_frame
		return true

	func wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	# --- Where things are ---

	func boot() -> Boot:
		return get_tree().current_scene as Boot

	func top() -> MenuPage:
		var b := boot()
		return b.stack().top() as MenuPage if b != null and b.stack() != null else null

	func arena() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func room() -> Room:
		var a := arena()
		return a.room() if a != null and a.is_inside_tree() else null

	func sim() -> MatchSim:
		var a := arena()
		return a.get_node_or_null("MatchSim") as MatchSim if a != null else null

	func in_room() -> bool:
		return room() != null and room().active and arena().room_screen() != null

	func room_page() -> RoomPage:
		var s := arena().room_screen() if arena() != null else null
		return s.stack.top() as RoomPage if s != null and s.stack != null else null

	func member_named(persona: String) -> Dictionary:
		for m: Dictionary in room().members:
			if String((m.names as Array)[0]).ends_with(persona):
				return m
		return {}

	## The menus, opened on [param route] as a player coming back from a match would find them.
	func menus(route: Array) -> bool:
		MenuMemory.route = PackedStringArray(route)
		get_tree().change_scene_to_file(BOOT)
		return await until(func() -> bool:
			return top() != null and top().is_visible_in_tree(), "the menus at %s" % route[-1], 30.0)

	func code_field(page: MenuPage) -> LineEdit:
		var row := page.find_child("Code", true, false)
		return row.get_node_or_null(^"Field") as LineEdit if row != null else null

	func join_page_note() -> String:
		var page := top() as JoinPage
		return page.note_label.text if page != null else "?"

	## The code of the room Hal's stand-in account opens.
	static func hal_code() -> String:
		return LobbyCode.encode(LobbyCode.stand_in_lobby(LobbyCode.steam_id_of(HAL)))

	# --- Hal: the host ---

	func _host() -> void:
		if not await menus(["lists", "open_field", "host"]):
			return finish()
		var page := top() as RulesPage
		var carrier := page.row_named("Carrier")
		check(carrier != null and UiKit.spinner_value(carrier as Button) == "steam",
			"the Host page rides over Steam by default")
		var port_row := page.find_child("Port", true, false) as Control
		check(port_row != null and not port_row.is_visible_in_tree(), "and hides the port, which is LAN & IP's")
		(page.row_named("Go") as Button).pressed.emit()
		if not await until(in_room, "the room", 30.0):
			return finish()
		check(NetClock.is_steam(), "the session is Steam's (%s)" % NetClock.describe())
		await until(func() -> bool: return SteamLink.lobby_code() != "", "the lobby", 10.0)
		check(SteamLink.lobby_code() == hal_code(), "the lobby's code is %s" % SteamLink.lobby_code())
		# The menus' attract joust rode before this (a closed session, as a player's always is), and
		# the room still goes by the Steam name - which it did not, until a picture showed it.
		var me := room().me()
		check(not me.is_empty() and String((me.names as Array)[0]).ends_with("Hal"),
			"named by his Steam name after the attract joust (%s)" % ((me.names as Array)[0] if not me.is_empty() else "?"))
		check(room().beacon_info().get("code", "") == hal_code(), "and the LAN beacon says it")
		await until(func() -> bool:
			var label := room_page().find_child("LobbyCode", true, false) as Label if room_page() != null else null
			return label != null and label.text.contains(hal_code()), "the code on the room page", 10.0)
		check(room_page().find_child("Invite", true, false) != null, "INVITE A FRIEND on the room page")
		var status := room_page().find_child("Status", true, false) as Label
		await until(func() -> bool: return status != null and status.text.contains(hal_code()),
			"the code in the status line", 5.0)
		check(status != null and status.text.contains(hal_code()),
			"and the code in its status line, always in sight (%s)" % (status.text if status else "?"))

		# Ann, by her Steam name, from her account.
		if not await until(func() -> bool: return not member_named("Ann").is_empty(), "Ann", 90.0):
			return finish()
		var ann := member_named("Ann")
		check(String(ann.token) == "ann", "Ann is in the room as herself")
		check(NetClock.transport.address_of(int(ann.peer)) == str(LobbyCode.steam_id_of(ANN)),
			"and her address is her SteamID")

		# Mal, saying he is Ann.
		if not await until(func() -> bool: return not member_named("Mal").is_empty(), "Mal", 90.0):
			return finish()
		var mal := member_named("Mal")
		var mal_account := str(LobbyCode.steam_id_of(MAL))
		check(sim().migration.forged >= 1, "Ann's token from Mal's account is caught (%d)" % sim().migration.forged)
		check(String(mal.token) == "ann@%s" % mal_account, "Mal comes in as himself (%s)" % mal.token)
		ann = member_named("Ann")
		check(not ann.is_empty() and String(ann.token) == "ann" and int(ann.peer) != int(mal.peer),
			"and Ann is still Ann")
		var ann_chairs := sim().seats.seats_of_token("ann")
		check(not ann_chairs.is_empty() and ann_chairs.all(func(t: int) -> bool:
			return sim().seats.peer_of(t) == int(ann.peer)), "Ann's chair is Ann's")
		await wait(1.0)
		check(room().kick(String(mal.token)), "Hal shows Mal the door")
		check(room().banned_accounts.has(mal_account), "barred by his account")
		if not await until(func() -> bool: return room().barred_knocks >= 1, "Mal knocking with a fresh token", 90.0):
			return finish()
		check(member_named("Mal").is_empty(), "and the door stays shut")
		await wait(2.0)
		# Close the room: the host leaves.
		arena().room_screen().leave.emit("", PackedStringArray())
		await until(func() -> bool: return top() != null, "back to the menus", 20.0)
		check(SteamLink.lobby_id == 0, "the lobby went with the room")
		finish()

	# --- Ann: joins by the LAN list, through Steam ---

	func _ann() -> void:
		if not await menus(["lists", "open_field", "join"]):
			return finish()
		var page := top() as JoinPage
		var found := await until(func() -> bool:
			var p := top() as JoinPage
			if p == null:
				return false
			for room_button in p.find_children("LanRoom*", "Button", true, false):
				if String((room_button.get_meta(&"lan_room") as Dictionary).get("code", "")) == hal_code():
					return true
			return false, "Hal's room on the LAN list, with its code", 60.0)
		if not found:
			return finish()
		page = top() as JoinPage
		for room_button: Button in page.find_children("LanRoom*", "Button", true, false):
			if String((room_button.get_meta(&"lan_room") as Dictionary).get("code", "")) == hal_code():
				room_button.pressed.emit()
				break
		if not await until(in_room, "Hal's room", 30.0):
			return finish()
		check(NetClock.is_steam(), "joined through Steam (%s)" % NetClock.describe())
		check(NetClock.requested_join_address == "lobby:%d" % LobbyCode.decode(hal_code()), "by the code")
		check(SteamLink.lobby_code() == hal_code(), "in Hal's lobby")
		var me := room().me()
		check(not me.is_empty() and String((me.names as Array)[0]).ends_with("Ann"),
			"named by her Steam name (%s)" % ((me.names as Array)[0] if not me.is_empty() else "?"))
		await until(func() -> bool:
			var label := room_page().find_child("LobbyCode", true, false) as Label if room_page() != null else null
			return label != null and label.text.contains(hal_code()), "the code on her room page", 10.0)
		await until(func() -> bool: return top() != null, "the host fleeing", 180.0)
		await wait(0.5)
		check(join_page_note() == Lines.line("misc", "host_fled"), "sent home with \"%s\"" % join_page_note())
		finish()

	# --- Mal: Ann's token, his own account ---

	func _mal() -> void:
		await wait(6.0)
		if not await menus(["lists", "open_field", "join"]):
			return finish()
		var page := top() as JoinPage
		var field := code_field(page)
		check(field != null and field.editable and field.focus_mode != Control.FOCUS_NONE,
			"the code field takes typing")
		page.join_code("%s" % hal_code().to_lower().replace("-", " "))
		if not await until(in_room, "Hal's room by code", 30.0):
			return finish()
		check(NetClock.is_steam(), "joined through Steam")
		await until(func() -> bool: return top() != null, "being shown the door", 120.0)
		await wait(0.5)
		check(join_page_note() == Lines.line("misc", "kicked"), "kicked, and told so: \"%s\"" % join_page_note())
		# Back with a fresh token, as a restart would give him. His account is the same.
		NetClock.player_token = "mal-again"
		(top() as JoinPage).join_code(hal_code())
		await until(func() -> bool: return arena() != null, "dialling back in", 20.0)
		await until(func() -> bool: return top() != null, "turned away", 60.0)
		await wait(0.5)
		check(join_page_note() == Lines.line("misc", "barred"), "barred by account: \"%s\"" % join_page_note())
		finish()

	# --- The host dies in a 1v1, and the survivor is alone (v0.23.1) ---

	## Rex hosts a 1v1 room over Steam, rides it with Lone, and is SIGKILLed by the shell mid-match.
	func _lone_host() -> void:
		if not await menus(["lists", "open_field", "host"]):
			return finish()
		(top() as RulesPage).row_named("Go").pressed.emit()
		if not await until(in_room, "the room", 30.0):
			return finish()
		if not await until(func() -> bool: return room().members.size() >= 2, "Lone", 90.0):
			return finish()
		await until(func() -> bool:
			_ready_all()
			return room().can_start(), "everyone ready", 30.0)
		check(room().start(), "START")
		await until(func() -> bool: return room().phase == Room.Phase.RIDING, "riding", 20.0)
		print("STEAM lone-host riding; kill me")
		# The shell kills this process. Riding on until it does.
		await wait(120.0)
		check(false, "was never killed")
		finish()

	func _ready_all() -> void:
		if sim() == null:
			return
		for slot in sim().local_riders.size():
			if not sim().is_ready(sim().local_riders[slot].target_id()):
				sim().set_local_ready(true, slot)

	## Lone joins Rex's room by code, rides, takes the match over when Rex is killed, and is left
	## alone in the lists: the match is his, the room opens, and it stays open - no match after
	## match with nobody to ride against - until he leaves it.
	func _lone() -> void:
		await wait(3.0)
		if not await menus(["lists", "open_field", "join"]):
			return finish()
		(top() as JoinPage).join_code(LobbyCode.encode(LobbyCode.stand_in_lobby(LobbyCode.steam_id_of(41))))
		if not await until(in_room, "Rex's room", 30.0):
			return finish()
		await until(func() -> bool:
			_ready_all()
			return room().phase == Room.Phase.RIDING, "riding", 60.0)
		var results := [0]
		var resets := [0]
		room().results_ready.connect(func(_d: Dictionary) -> void: results[0] += 1)
		sim().match_reset.connect(func() -> void: resets[0] += 1)
		if not await until(func() -> bool: return NetClock.is_server and NetClock.is_up, "taking the match over", 60.0):
			return finish()
		check(true, "took the match over")
		await until(func() -> bool: return results[0] >= 1, "the match awarded", 30.0)
		check(results[0] >= 1, "the match is awarded to the one left (%d result(s))" % results[0])
		# Watch: nobody presses anything, and nothing more may happen.
		await wait(30.0)
		print("STEAM lone: in 30s alone, %d result(s), %d reset(s), phase %s, flow %s" % [results[0], resets[0],
			Room.Phase.keys()[room().phase], RoundFlow.PHASE_NAMES.get(sim().flow.phase_at(NetworkTime.tick), "?")])
		check(results[0] == 1, "one result, not a loop of them (%d)" % results[0])
		check(room().phase == Room.Phase.OPEN, "the room is open (%s)" % Room.Phase.keys()[room().phase])
		# And there is a way out: the room's Leave.
		arena().room_screen().leave.emit("", PackedStringArray())
		check(await until(func() -> bool: return top() != null, "back to the menus", 20.0), "Leave goes back to the menus")
		finish()

	# --- No Steam: LAN & IP, as before ---

	func _lan_host() -> void:
		if not await menus(["lists", "open_field", "host"]):
			return finish()
		var page := top() as RulesPage
		var carrier := page.row_named("Carrier")
		check(carrier != null and UiKit.spinner_value(carrier as Button) == "enet",
			"the Host page offers LAN & IP")
		var off := page.find_child("SteamOff", true, false) as Label
		check(off != null and off.text == Lines.line("steam", "off"), "and says why: \"%s\"" % (off.text if off else "?"))
		page.port = lan_port
		(page.row_named("Go") as Button).pressed.emit()
		if not await until(in_room, "the room", 30.0):
			return finish()
		check(not NetClock.is_steam() and NetClock.describe().begins_with("ENet"), "on ENet (%s)" % NetClock.describe())
		check(room().beacon_info().get("code", "x") == "", "the beacon has no code")
		if not await until(func() -> bool: return room().members.size() >= 2, "the joiner", 90.0):
			return finish()
		await wait(2.0)
		arena().room_screen().leave.emit("", PackedStringArray())
		await until(func() -> bool: return top() != null, "back to the menus", 20.0)
		finish()

	func _lan_join() -> void:
		await wait(4.0)
		if not await menus(["lists", "open_field", "join"]):
			return finish()
		var page := top() as JoinPage
		var field := code_field(page)
		check(field != null and not field.editable, "the code field is greyed")
		var go := page.find_child("CodeGo", true, false) as Button
		check(go != null and go.disabled, "and JOIN BY CODE too")
		page.join_code("0000-00BA")
		check(page.note_label.text == Lines.line("steam", "off"), "a code says why: \"%s\"" % page.note_label.text)
		page.address = "127.0.0.1"
		page.port = lan_port
		(page.row_named("Go") as Button).pressed.emit()
		if not await until(in_room, "the room by address", 30.0):
			return finish()
		check(not NetClock.is_steam(), "on ENet (%s)" % NetClock.describe())
		await until(func() -> bool: return top() != null, "the host closing the room", 120.0)
		finish()
