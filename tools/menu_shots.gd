extends Node
## Photographs every menu page at 1280x800 (M14, docs/UI_FLOW.md §7), in the real game: Boot
## with its attract joust, every page opened the way a press opens it, a Duel ridden into so
## the pause menu can be shot over a real match, and a join to nobody so the Connecting page and
## the failed join's return can be. A dev tool: it asserts nothing.
##
##   tools/menu_shots.sh                 # into /tmp/quickscope-menu-shots
##
## [b]Look at the shots.[/b] Every check in this project can pass on art that looks wrong - M12's
## horse read as a cow with every number in budget - and a menu is nothing but a picture.
##
## The driver hangs off the root rather than the scene, so it outlives every change_scene the
## menus make; Boot is a real current scene, reading the real command line.

const BOOT := "res://scenes/boot.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "MenuShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-menu-shots"
	## Stop after the shot of this name (--stop=main-menu), for looking at one page while it is
	## being worked on.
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

	## A real move of the mouse to the middle of `c`, as the window would deliver it. The cursor
	## itself is not warped: the shot is of the menu, and the desk's own mouse is left alone.
	func _hover(c: Control) -> void:
		var m := InputEventMouseMotion.new()
		m.position = c.get_global_rect().get_center()
		m.global_position = m.position
		m.relative = Vector2(6, 0)
		get_viewport().push_input(m)
		await _wait(0.3)

	func _open(route: Array) -> MenuPage:
		var boot := _boot()
		boot.stack().clear()
		var page: MenuPage = null
		for key: String in route:
			page = boot.open_page(key)
		return page

	func _run() -> void:
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		var boot := _boot()
		var intro := boot.get_node_or_null("UI/Menus/Intro")
		if intro != null:
			await _wait(0.33)
			await _shot("intro-slam")
			await _wait(0.85)
			await _shot("intro-wordmark")
			# On the way out (v0.16.1): the backdrop part lifted and the emblem already gone, so
			# nothing of the logo hangs over the main menu.
			await _wait(IntroSting.LENGTH - IntroSting.FADE + 0.1 - 1.18)
			await _shot("intro-exit")
			if is_instance_valid(intro):
				(intro as IntroSting).finish()
		await _wait(2.0)
		await _shot("main-menu")
		# The mouse moves the focus (v0.16.1): a cursor over THE LISTS lights it, as the d-pad would.
		await _hover(boot.main_menu().buttons["lists"])
		await _shot("main-menu-hover")
		# A knight worth photographing (M16): an honorific, a title, a camo earned and one half way.
		_knight()
		# Back from the Armory, the way the badge learns about a change.
		_open(["armory"])
		await _wait(0.3)
		boot.stack().clear()
		await _wait(0.5)
		await _shot("main-menu-knighted")
		for route: Array in [["ride_alone"], ["ride_alone", "duel"], ["lists"], ["lists", "couch"],
				["lists", "open_field"],
				["lists", "open_field", "host"], ["lists", "open_field", "join"], ["yard"],
				["yard", "spar"], ["yard", "custom"]]:
			_open(route)
			await _wait(0.5)
			await _shot(String(route[-1]))
		# Host and Join without Steam (M23): one carrier, the code greyed, and why. The run's Steam is
		# the stand-in (--fake-steam), put down for these two and back up after.
		SteamLink.up = false
		SteamLink.off_reason = Lines.line("steam", "off")
		for route: Array in [["lists", "open_field", "host"], ["lists", "open_field", "join"]]:
			_open(route)
			await _wait(0.5)
			await _shot("%s-no-steam" % route[-1])
		SteamLink.up = true
		SteamLink.off_reason = ""
		# A tile page under the mouse: Same Couch lit by the cursor, the page having opened on
		# Open Field (v0.16.1).
		var lists := _open(["lists"]) as TilePage
		await _wait(0.5)
		await _hover(lists.tile("couch"))
		await _shot("lists-hover")
		# A locked tile, pressed: the buzz, the shake and a joke.
		var ride := _open(["ride_alone"]) as TilePage
		await _wait(0.4)
		ride.tile("story").grab_focus()
		ride.tile("story").pressed.emit()
		await _wait(0.12)
		await _shot("locked-tile")
		# The Armory (M16): the showcase whole and in close-up, a locked camo tried on, the knight,
		# the record, and the confirm before a profile is struck out.
		var armory := _open(["armory"]) as ArmoryPage
		await _wait(1.2)
		await _shot("armory-paint")
		armory.row_named("Rifle").grab_focus()
		armory.showcase.settle()
		await _wait(0.3)
		await _shot("armory-rifle")
		armory.row_named("Horse").grab_focus()
		(armory.row_named("Horse").get_meta(&"step") as Callable).call(1)
		armory.showcase.settle()
		await _wait(0.3)
		await _shot("armory-locked")
		armory.show_tab(ArmoryPage.TABS.find("Knight"))
		await _wait(0.4)
		await _shot("armory-knight")
		armory.show_tab(ArmoryPage.TABS.find("Record"))
		await _wait(0.4)
		await _shot("armory-record")
		# THE ROLL (M19): a met knight under its banner, and an unmet one as a shadow.
		armory.show_tab(ArmoryPage.TABS.find("The Roll"))
		await _wait(0.4)
		var met := armory.body.get_node_or_null("Knight_%s" % Roster.id_for(2)) as Control
		if met != null:
			met.grab_focus()
			armory.showcase.settle()
			await _wait(0.8)
			await _shot("armory-roll-met")
		var unmet := armory.body.get_node_or_null("Knight_%s" % Roster.id_for(0)) as Control
		if unmet != null:
			unmet.grab_focus()
			await _wait(0.6)
			await _shot("armory-roll-unmet")
		armory.show_tab(ArmoryPage.TABS.find("Knight"))
		armory.row_named("Delete").pressed.emit()
		await _wait(0.4)
		await _shot("armory-strike-out")
		# The bot pick's reveal card and CHOOSE KNIGHT (M19).
		var pick := _open(["ride_alone", "duel"]) as BotPickPage
		await _wait(0.4)
		pick.tile("banneret").pressed.emit()
		await _wait(1.2)
		await _shot("duel-reveal")
		pick = _open(["ride_alone", "duel"]) as BotPickPage
		await _wait(0.3)
		pick.tile("choose_knight").pressed.emit()
		await _wait(0.6)
		var browser := boot.stack().top() as KnightBrowserPage
		if browser != null:
			var first := browser.body.get_node_or_null("Knight_%s" % Roster.id_for(9)) as Control
			if first != null:
				first.grab_focus()
			await _wait(0.8)
		await _shot("duel-choose-knight")
		# Squire Up with two seats, each riding as its own profile (M16).
		var couch := _open(["lists", "couch"]) as SquireUpPage
		couch.roster.seat([{"kind": InputDevice.Kind.KEYBOARD}, {"kind": InputDevice.Kind.PAD, "pad": 0}])
		await _wait(0.5)
		await _shot("couch-two-seats")
		# The Tinkerer, every tab.
		var tinkerer := _open(["tinkerer"]) as TinkererPage
		for i in tinkerer.tabs.size():
			tinkerer.show_tab(i)
			await _wait(0.35)
			await _shot("tinkerer-%s" % tinkerer.tabs[i].to_lower().replace(" & ", "-"))
		# The Reins (M16): every control, a capture waiting, and a swap said out loud.
		var reins := _open(["tinkerer", "bindings"]) as BindingsPage
		await _wait(0.4)
		await _shot("bindings")
		reins._begin(&"fire", Bindings.Column.KEYS)
		await _wait(0.3)
		await _shot("bindings-capture")
		var s_key := InputEventKey.new()
		s_key.physical_keycode = KEY_S
		s_key.pressed = true
		reins._take(s_key)
		await _wait(0.3)
		await _shot("bindings-swapped")
		reins._bindings().reset_all()
		reins._store_and_apply()
		# The keyboard, as a pad opens it from Join's address field.
		var join := _open(["lists", "open_field", "join"]) as JoinPage
		await _wait(0.3)
		var keyboard := KeyboardPage.new()
		keyboard.title = "Address"
		keyboard.text = "192.168.1."
		keyboard.keys = "address"
		join.open_over(keyboard)
		await _wait(0.4)
		await _shot("keyboard")
		_boot().stack().clear()
		_boot().open_page("rage_quit")
		await _wait(0.4)
		await _shot("rage-quit")

		# A Duel, for the pause menu over a real match.
		_open(["ride_alone", "duel"])
		await _wait(0.3)
		# Against a knight (M19), as every Duel from the menus is: its banner, the herald's call and
		# its name on the Reckoning.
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
		await _shot("duel-arena")
		arena.open_pause()
		await _wait(0.4)
		await _shot("pause")
		arena.pause_menu().button("Settings").pressed.emit()
		await _wait(0.4)
		await _shot("pause-tinkerer")
		arena.close_pause()
		# The Duel's results (M15): as if lane A had taken it 3-1, with the spoils (M16).
		_fake_tally(arena.room())
		arena.room_screen().spoils = func() -> Array:
			return ["Sir xX_Aldric_Xx earned Woodland", "Sir xX_Aldric_Xx earned the title Helm Splitter"]
		arena.room()._conclude(RailsPath.LANE_A, {RailsPath.LANE_A: 3, RailsPath.LANE_B: 1})
		await _wait(0.8)
		await _shot("results-duel")
		arena.room_screen().results_page.change_setup.emit()
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.5)
		await _shot("back-from-duel")

		# A join to nobody: the Connecting page, then the failure landing back on Join.
		_open(["lists", "open_field", "join"])
		_boot().launch({"mode": "join", "address": "127.0.0.1", "port": 47993})
		deadline = Time.get_ticks_msec() + 10000
		while not (get_tree().current_scene is TournamentGrounds) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _wait(1.5)
		await _shot("connecting")
		deadline = Time.get_ticks_msec() + 20000
		while not (get_tree().current_scene is Boot) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.0)
		await _shot("join-failed")

		# The lobby room (M15, docs/UI_FLOW.md §4.8-§4.9), hosted from the menus: a 2v2 with a bot
		# of the host's picking in each of lane B's chairs, some chat, the chat page, START's
		# countdown, the feed over a riding match, and the results.
		_open(["lists", "open_field", "host"])
		await _wait(0.3)
		_boot().launch({"mode": "host", "room": true, "lan": false, "port": 47994,
			"rules": MenuPrefs.with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 2, "knight"))})
		arena = null
		deadline = Time.get_ticks_msec() + 20000
		while (arena == null or arena.room() == null or not arena.room().active) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			arena = get_tree().current_scene as TournamentGrounds
		if arena == null:
			print("[shot] FAIL the room never opened")
			get_tree().quit(1)
			return
		var room := arena.room()
		await _wait(2.0)
		room.seat_bot(2, "champion")
		room.seat_bot(3, "squire")
		room.say("Huzzah! Who rides?")
		await _wait(0.4)
		room.quick(3)
		await _wait(0.8)
		await _shot("room")
		arena.room_screen().page._open_chat()
		await _wait(0.4)
		await _shot("room-chat")
		arena.room_screen().stack.pop()
		(arena.get_node("MatchSim") as MatchSim).set_local_ready(true, 0)
		await _wait(0.3)
		room.start()
		await _wait(0.8)
		await _shot("room-countdown")
		await _wait(3.5)
		room.say("Hold the line, lads")
		await _wait(1.0)
		await _shot("room-riding-feed")
		_fake_tally(room)
		room._conclude(RailsPath.LANE_A, {RailsPath.LANE_A: 1, RailsPath.LANE_B: 0})
		await _wait(1.0)
		await _shot("results-room")
		arena.room_screen().results_page.to_room.emit()
		await _wait(0.6)
		await _shot("room-after-results")
		arena.room_screen().leave.emit("", PackedStringArray())
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _steam_shots()
		print("[shot] done: %d" % _count)
		get_tree().quit()

	## Open Field over Steam (M23, docs/UI_FLOW.md §4.3), on the stand-in: a Steam room with its code,
	## the friend list, an invite arriving in the menus, and one arriving mid-match - the toast, the
	## pause menu's JOIN and the question.
	func _steam_shots() -> void:
		_open(["lists", "open_field", "host"])
		await _wait(0.3)
		_boot().launch({"mode": "host", "room": true, "lan": false, "carrier": "steam",
			"rules": MenuPrefs.with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight"))})
		var arena: TournamentGrounds = null
		var deadline := Time.get_ticks_msec() + 20000
		while (arena == null or arena.room() == null or not arena.room().active) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			arena = get_tree().current_scene as TournamentGrounds
		if arena == null:
			print("[shot] FAIL the Steam room never opened")
			return
		await _wait(2.0)
		await _shot("room-steam")
		arena.room_screen().page._open_friends()
		await _wait(0.5)
		await _shot("friends")
		var friends := arena.room_screen().stack.top() as FriendsPage
		if friends != null and not friends.listed.is_empty():
			friends._invite(int(friends.listed[0].id), String(friends.listed[0].name))
			await _wait(0.3)
			await _shot("friends-invited")
		arena.room_screen().stack.pop()
		# Ride, and be invited mid-pass.
		arena.room().fill_chairs("knight")
		(arena.get_node("MatchSim") as MatchSim).set_local_ready(true, 0)
		await _wait(0.3)
		arena.room().start()
		await _wait(6.0)
		var friend := LobbyCode.steam_id_of(1001)
		SteamLink._on_lobby_invite(friend, LobbyCode.stand_in_lobby(friend), SteamLink.APP_ID)
		await _wait(0.6)
		await _shot("invite-toast")
		arena.open_pause()
		await _wait(0.5)
		await _shot("pause-invite")
		arena.pause_menu().button("JoinInvite").pressed.emit()
		await _wait(0.5)
		await _shot("invite-leave")
		arena.pause_menu().stack.clear()
		arena.close_pause()
		arena.room_screen().leave.emit("", PackedStringArray())
		while _boot() == null or _boot().stack() == null:
			await get_tree().process_frame
		await _wait(1.0)
		# And in the menus: the question as a page.
		SteamLink._on_lobby_invite(friend, LobbyCode.stand_in_lobby(friend), SteamLink.APP_ID)
		await _wait(0.6)
		await _shot("invite-menus")
		_boot().stack().pop()

	## Seat 1 as a knight (M16): "Sir xX_Aldric_Xx", Lucky Peasant, Walnut earned and new, Woodland
	## at 12/25; and a second profile for the pickers.
	func _knight() -> void:
		var store := MenuPages.store
		if store == null:
			return
		var p := store.seated(0)
		store.rename(p.id, "xX_Aldric_Xx")
		store.set_honorific(p.id, "Sir")
		var ledger := StatSheet.new()
		ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 12)
		ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 50)
		ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.NOSCOPES, 1)
		ledger.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.KILLS, 31)
		store.commit(0, ledger)
		store.set_title(p.id, &"lucky_peasant")
		var second := store.seated(1)
		store.rename(second.id, "Brienne")
		store.set_honorific(second.id, "Dame")
		store.create("Cador")
		# Three knights met (M19), so THE ROLL and CHOOSE KNIGHT have something to show.
		for i in [2, 9, 41]:
			store.note_knight(0, Roster.id_for(i), "met")
		store.note_knight(0, Roster.id_for(2), "beaten")
		store.note_knight(0, Roster.id_for(9), "lost")
		store.flush()

	## Numbers for a results page that was never ridden: a shot needs a match, a screenshot needs
	## a page.
	func _fake_tally(room: Room) -> void:
		var t := room.tally
		t.chairs[0][StatSheet.KILLS] = 2
		t.chairs[0][StatSheet.HEADSHOTS] = 1
		t.chairs[1][StatSheet.HORSE_HITS] = 2
		t.chairs[2][StatSheet.NOSCOPES] = 1
		t.chairs[2][StatSheet.KILLS] = 1
		t.chairs[2][StatSheet.DEATHS] = 2
		t.chairs[3][StatSheet.HORSE_HITS] = 4
