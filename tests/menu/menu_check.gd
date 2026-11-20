extends Node
## M14's done-when, driven (docs/DESIGN.md, docs/UI_FLOW.md §7): the real game, from Boot, with
## nothing but pad input. See tools/menu_check.sh, which runs it in three modes:
##
##   --mode=walk            every page by pad; Duel, every Practice preset, Same Couch, Host and
##                          Join land in the arena with the rules each page promised; a Duel opens
##                          no port on the LAN; a join to nobody comes back to Join with the reason
##   --mode=settings-write  every setting on every Tinkerer tab changed by pad, then saved
##   --mode=settings-read   a fresh process: every setting came back, and reached its bus, its
##                          viewport or the player's view
##
## [b]Pad input only, injected as the engine would deliver it[/b] (Input.parse_input_event):
## A, B, Start, the d-pad and the bumpers on pad 0. The driver never presses a button by calling
## it and never grabs the focus; it reads where the focus is and steers the d-pad towards what
## it wants, which is the only way a player can reach anything.
##
## The driver hangs off the root so it outlives every change of scene the menus make.

const BOOT := "res://scenes/boot.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "MenuCheckDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var mode := "walk"
	var expect_path := ""
	var host_port := 48420
	var join_port := 48430
	var dead_port := 48439
	var failures := 0
	var checks := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		# A headless window is 64x64, and the walk steers by where things are on the screen: give
		# it the Deck's, so the menus lay out as they would for a player.
		if DisplayServer.get_name() == "headless":
			get_tree().root.size = Vector2i(1280, 800)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--mode="):
				mode = arg.split("=", true, 1)[1]
			elif arg.begins_with("--expect="):
				expect_path = arg.split("=", true, 1)[1]
			elif arg.begins_with("--check-host-port="):
				host_port = int(arg.split("=", true, 1)[1])
			elif arg.begins_with("--check-join-port="):
				join_port = int(arg.split("=", true, 1)[1])
			elif arg.begins_with("--check-dead-port="):
				dead_port = int(arg.split("=", true, 1)[1])
		_run()

	# --- Reporting ---

	func check(ok: bool, what: String) -> bool:
		checks += 1
		if ok:
			print("MENU ok   %s" % what)
		else:
			failures += 1
			print("MENU FAIL %s" % what)
		return ok

	func finish() -> void:
		print("MENU checks=%d failures=%d" % [checks, failures])
		print("MENU %s %s" % [mode.to_upper(), "PASS" if failures == 0 and checks > 0 else "FAIL"])
		NetClock.close()
		get_tree().quit(0 if failures == 0 else 1)

	# --- The pad ---

	func _button(index: JoyButton, pressed: bool) -> void:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = index
		e.pressed = pressed
		e.pressure = 1.0 if pressed else 0.0
		Input.parse_input_event(e)
		Input.flush_buffered_events()

	func press(index: JoyButton) -> void:
		_button(index, true)
		await _frames(2)
		_button(index, false)
		await _frames(3)

	func _frames(n: int) -> void:
		for i in n:
			await get_tree().process_frame

	func _wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	func focus() -> Control:
		return get_viewport().gui_get_focus_owner()

	## Steer the d-pad until `target` has the focus. Greedy by position, which walks a column, a
	## wrapping chain and the keyboard's grid alike.
	func walk_to(target: Control) -> bool:
		if target == null:
			return check(false, "walk to a control that is not there")
		var trail := PackedStringArray()
		for step in 40:
			var here := focus()
			trail.append(String(here.name) if here != null else "-")
			if here == target:
				return true
			if here == null:
				await press(JOY_BUTTON_DPAD_DOWN)
				continue
			var a := here.get_global_rect().get_center()
			var b := target.get_global_rect().get_center()
			var d := b - a
			if absf(d.y) > minf(here.size.y, target.size.y) * 0.5:
				await press(JOY_BUTTON_DPAD_DOWN if d.y > 0.0 else JOY_BUTTON_DPAD_UP)
			else:
				await press(JOY_BUTTON_DPAD_RIGHT if d.x > 0.0 else JOY_BUTTON_DPAD_LEFT)
		return check(focus() == target, "walked to %s (by %s)" % [target.name, " ".join(trail.slice(0, 12))])

	func choose(target: Control) -> void:
		if await walk_to(target):
			await press(JOY_BUTTON_A)

	# --- Where things are ---

	func boot() -> Boot:
		return get_tree().current_scene as Boot

	func top() -> MenuPage:
		var b := boot()
		return b.stack().top() as MenuPage if b != null and b.stack() != null else null

	func await_boot() -> bool:
		var deadline := Time.get_ticks_msec() + 20000
		while (boot() == null or boot().stack() == null) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _frames(4)
		return check(boot() != null, "back in the menus")

	func await_page(key: String) -> bool:
		var deadline := Time.get_ticks_msec() + 5000
		while (top() == null or String(top().key) != key) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _frames(3)
		return check(top() != null and String(top().key) == key, "on the %s page" % key)

	func await_main() -> bool:
		var deadline := Time.get_ticks_msec() + 5000
		while (boot() == null or boot().stack().depth() > 0) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _frames(3)
		return check(boot() != null and boot().stack().depth() == 0, "on the main menu")

	func await_arena() -> TournamentGrounds:
		var deadline := Time.get_ticks_msec() + 20000
		while not (get_tree().current_scene is TournamentGrounds) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		var arena := get_tree().current_scene as TournamentGrounds
		if not check(arena != null, "rode into the arena"):
			return null
		deadline = Time.get_ticks_msec() + 15000
		while not NetClock.is_up and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _wait(0.5)
		return arena

	## Start, down to LEAVE THE LISTS, A: the way a player leaves a match.
	func leave(arena: TournamentGrounds) -> void:
		await press(JOY_BUTTON_START)
		await _frames(3)
		check(arena.pause_menu().is_open(), "Start opened the pause menu")
		await choose(arena.pause_menu().button("Leave"))

	## B on the Pavilion, then the confirm's yes: the way a player leaves a lobby room (M15).
	func leave_room(arena: TournamentGrounds) -> void:
		var screen := arena.room_screen()
		check(screen != null and screen.page != null and screen.is_covering(), "the Pavilion is up over the arena")
		if screen == null:
			return
		await press(JOY_BUTTON_B)
		await _frames(3)
		var confirm := screen.stack.top() as ConfirmPage
		check(confirm != null and focus() != null and focus().name == "No",
			"B on the Pavilion asks first, with the safe answer focused")
		if confirm != null:
			await choose(confirm.row_named("Yes"))

	## The room this ride landed in, as promised: hosting or not, local or not.
	func room_is(what: String, arena: TournamentGrounds, hosting: bool, local: bool) -> void:
		var deadline := Time.get_ticks_msec() + 10000
		while (arena.room() == null or not arena.room().active) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _frames(3)
		var room := arena.room()
		check(room != null and room.active and room.hosting == hosting and room.local == local,
			"%s lands in a lobby room (hosting %s, local %s)" % [what, hosting, local])

	func main_button(id: String) -> Button:
		return boot().main_menu().buttons.get(id)

	func tile(id: String) -> Button:
		var page := top() as TilePage
		return page.tile(id) if page != null else null

	func row(name: String) -> Control:
		return top().row_named(name) if top() != null else null

	# --- What a launch promised ---

	func rules_are(what: String, want: MatchRules, practice: bool, closed: bool, fill := false) -> void:
		var got: MatchRules = NetClock.requested_rules.copy() if NetClock.requested_rules else null
		# The chairs are the host's to fill once the match is up (M19: a drawn knight's id), so the
		# page's promise is everything else.
		if got != null:
			got.chair_bots.clear()
		check(got != null and got.to_dict() == want.to_dict(),
			"%s rides %s (asked %s)" % [what, got.to_dict() if got else "nothing", want.to_dict()])
		check(NetClock.requested_practice == practice, "%s practice=%s" % [what, practice])
		check(NetClock.requested_closed == closed and NetClock.is_closed() == closed,
			"%s closed=%s (%s)" % [what, closed, NetClock.describe()])
		check(NetClock.requested_fill == fill, "%s fill=%s" % [what, fill])

	## This process's UDP sockets, as `ss` sees them: local addresses.
	func sockets() -> PackedStringArray:
		var out: Array = []
		OS.execute("ss", ["-H", "-u", "-a", "-n", "-p"], out, true)
		var mine := PackedStringArray()
		var pid := "pid=%d," % OS.get_process_id()
		for line: String in (String(out[0]) if not out.is_empty() else "").split("\n"):
			if line.contains(pid):
				var parts := line.split(" ", false)
				if parts.size() >= 4:
					mine.append(parts[3])
		return mine

	func no_lan_port(what: String) -> void:
		var open := sockets()
		# Loopback, however the socket spells it: ENet binds dual-stack, so 127.0.0.1 shows up
		# as the IPv4-mapped [::ffff:127.0.0.1].
		var lan := Array(open).filter(func(a: String) -> bool:
			return not a.begins_with("127.0.0.1:") and not a.begins_with("[::1]:") \
				and not a.begins_with("[::ffff:127.0.0.1]:"))
		check(not open.is_empty() and lan.is_empty(),
			"%s opens no port on the LAN (sockets: %s)" % [what, ", ".join(open)])

	# --- The runs ---

	func _run() -> void:
		if not await await_boot():
			finish()
			return
		match mode:
			"walk":
				await walk()
			"settings-write":
				await settings_write()
			"settings-read":
				await settings_read()
			"probe":
				# A dev aid, not a check: PROBE_PAGE=custom prints a page's focus chain and where
				# each row is, which is the first thing to look at when a walk goes astray.
				var page := boot().open_page(String(OS.get_environment("PROBE_PAGE")))
				await _frames(5)
				for c: Control in page._focus_list():
					var t := UiKit.focus_target(c)
					if t != null:
						var below := t.get_node_or_null(t.focus_neighbor_bottom)
						print("PROBE %s -> %s (%s) visible=%s rect=%s" % [t.name, t.focus_neighbor_bottom,
							below.name if below else "NULL", t.is_visible_in_tree(), t.get_global_rect()])
				print("PROBE viewport %s" % get_viewport().get_visible_rect())
			"room-probe":
				# A dev aid, not a check: Same Couch's room, what has the focus, any tooltip over it, and
				# whether the first B reaches the page (M15: a tooltip used to swallow it).
				boot().launch({"mode": "couch", "room": true, "closed": true, "devices": [MenuMemory.menu_device],
					"rules": MatchRules.new()})
				var arena := await await_arena()
				await _wait(1.0)
				var screen := arena.room_screen()
				var f := focus()
				print("PROBE page=%s focus=%s depth=%d" % [screen.page, f.name if f else "none", screen.stack.depth()])
				for w in get_tree().root.find_children("*", "Window", true, false):
					print("PROBE window %s visible=%s at %s" % [w.get_path(), (w as Window).visible, (w as Window).position])
				await press(JOY_BUTTON_B)
				await _frames(3)
				print("PROBE after the first B: top=%s depth=%d" % [screen.stack.top(), screen.stack.depth()])
			_:
				check(false, "a mode called %s" % mode)
		finish()

	func walk() -> void:
		# The attract joust has to be up and riding, or tearing it down is not being tested.
		var deadline := Time.get_ticks_msec() + 15000
		while (boot().attract() == null or not boot().attract().running) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		check(boot().attract() != null and boot().attract().running, "the attract joust is riding")
		check(NetClock.is_closed(), "the attract joust is a closed session (%s)" % NetClock.describe())
		await _wait(1.0)

		# Duel: Ride Alone › Duel › Knight.
		await choose(main_button("ride_alone"))
		await await_page("ride_alone")
		await choose(tile("duel"))
		await await_page("duel")
		await choose(tile("knight"))
		# M19: a Knight-tier knight is drawn and revealed, with RIDE and no redraw.
		var drawn := await revealed(BotDifficulty.Tier.KNIGHT, "the Duel")
		await choose(row("Ride"))
		var arena := await await_arena()
		if arena == null:
			return
		check(NetClock.requested_mode == "duel", "the Duel says it is a duel")
		rules_are("Duel", MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, drawn).in_private(), true, true)
		no_lan_port("a Duel")
		check(arena.get_node("MatchSim").bot_seats().size() == 1, "a bot is in the other chair")
		await leave(arena)
		await await_boot()
		await await_page("duel")
		check(focus() != null and focus().name == "Knight", "back on the tier that was picked")
		await press(JOY_BUTTON_B)
		await await_page("ride_alone")
		# A locked tile is focusable, buzzes and stays put.
		await choose(tile("story"))
		check(String(top().key) == "ride_alone" and top().note_label.visible, "a locked tile says why and goes nowhere")
		# The Long Road (M21): the tile goes to its setup, RIDE sets off with the map up over the
		# arena and no round forming under it, and Back asks first, then saves and quits - after
		# which the tile offers RESUME and NEW ROAD.
		await choose(tile("long_road"))
		await await_page("long_road")
		check(top() is RoadSetupPage, "THE LONG ROAD opens its setup with no run in progress")
		await choose(row("Go"))
		var road_arena := await await_arena()
		if road_arena == null:
			return
		check(NetClock.requested_mode == "road", "the Long Road says it is a road")
		no_lan_port("the Long Road")
		var road := road_arena.road_director()
		var road_by := Time.get_ticks_msec() + 15000
		while (road == null or road.phase != RoadDirector.Phase.MAP) and Time.get_ticks_msec() < road_by:
			await get_tree().process_frame
		await _frames(4)
		check(road != null and road.active and road.screen.stack.top() is RoadMapPage,
			"the map is up over the arena")
		check(road_arena.get_node("MatchSim").hold_start, "no round forms under the map")
		await press(JOY_BUTTON_B)
		await _frames(3)
		var quit := road.screen.stack.top() as ConfirmPage if road != null else null
		check(quit != null and focus() != null and focus().name == "No",
			"Back on the map asks first, with Keep riding focused")
		if quit != null:
			await choose(quit.row_named("Yes"))
		await await_boot()
		await await_page("ride_alone")
		await choose(tile("long_road"))
		await await_page("long_road")
		check(tile("resume_road") != null and tile("new_road") != null,
			"with a run in progress the tile offers RESUME and NEW ROAD")
		await press(JOY_BUTTON_B)
		await await_page("ride_alone")
		await press(JOY_BUTTON_B)
		await await_main()

		# Training Yard: every preset.
		await choose(main_button("yard"))
		await await_page("yard")
		for preset: Array in [["pell", MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "dummy", true, true).in_fair_weather().in_private()],
				["moving", MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "mobile", false, true).in_fair_weather().in_private()]]:
			await choose(tile(String(preset[0])))
			arena = await await_arena()
			if arena == null:
				return
			rules_are(String(preset[0]).capitalize(), preset[1] as MatchRules, true, true)
			no_lan_port(String(preset[0]))
			await leave(arena)
			await await_boot()
			await await_page("yard")
		await choose(tile("spar"))
		await await_page("spar")
		await choose(tile("champion"))
		drawn = await revealed(BotDifficulty.Tier.CHAMPION, "Sparring")
		await choose(row("Ride"))
		arena = await await_arena()
		if arena == null:
			return
		rules_are("Sparring", MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 99, 1, drawn, false, true).in_fair_weather().in_private(), true, true)
		await leave(arena)
		await await_boot()
		await await_page("spar")
		await press(JOY_BUTTON_B)
		await await_page("yard")
		await choose(tile("custom"))
		await await_page("custom")
		# One rule changed by the d-pad: first to 3 becomes first to 5.
		if await walk_to(row("First to")):
			await press(JOY_BUTTON_DPAD_RIGHT)
		await choose(row("Go"))
		arena = await await_arena()
		if arena == null:
			return
		rules_are("Custom", MenuPrefs.with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 5, 1, "knight").in_fair_weather()).in_private(), true, true)
		var custom_sim := arena.get_node("MatchSim") as MatchSim
		var seated: Array = custom_sim.bot_seats().map(func(t: int) -> Knight: return custom_sim.rules.knight_for(t))
		check(seated.size() == 1 and seated[0] != null and (seated[0] as Knight).tier == BotDifficulty.Tier.KNIGHT,
			"Custom's empty chair holds a named Knight (%s)" % [seated.map(func(k: Knight) -> String:
				return k.full_name() if k else "a plain bot")])
		await leave(arena)
		await await_boot()
		await await_page("custom")
		await press(JOY_BUTTON_B)
		await press(JOY_BUTTON_B)
		await await_main()

		# The Lists: CASUAL and RANKED go somewhere (M26). This run has no Steam, so each page says so
		# and offers nothing to press; tools/queue_check.sh rides them against a real service.
		await choose(main_button("lists"))
		await await_page("lists")
		for mode: String in ["casual", "ranked"]:
			await choose(tile(mode))
			await await_page(mode)
			var qp := (get_tree().current_scene as Boot).stack().top() as QueuePage
			var said := qp.find_child("Status", true, false) as Label if qp != null else null
			check(said != null and said.text == SteamLink.off_reason,
				"%s without Steam says \"%s\" (%s)" % [mode, SteamLink.off_reason, said.text if said else "no page"])
			check(qp != null and qp.row_named("Find") == null, "%s offers no FIND A JOUST without Steam" % mode)
			await press(JOY_BUTTON_B)
			await await_page("lists")
		# The GRAND TOURNEY (M27), the same way: no Steam, so it says so and offers nothing to press.
		await choose(tile("grand"))
		await await_page("grand")
		var gp := (get_tree().current_scene as Boot).stack().top() as GrandPage
		var g_said := gp.find_child("Status", true, false) as Label if gp != null else null
		check(g_said != null and g_said.text == SteamLink.off_reason,
			"grand without Steam says \"%s\" (%s)" % [SteamLink.off_reason, g_said.text if g_said else "no page"])
		check(gp != null and gp.row_named("Find") == null, "grand offers no FIND A TOURNEY without Steam")
		await press(JOY_BUTTON_B)
		await await_page("lists")

		# The Lists: Same Couch.
		await choose(tile("couch"))
		await await_page("couch")
		await choose(row("Next"))
		arena = await await_arena()
		if arena == null:
			return
		rules_are("Same Couch", MenuPrefs.with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight")), false, true)
		check(NetClock.requested_mode == "couch", "Same Couch says it is couch play")
		await room_is("Same Couch", arena, true, true)
		no_lan_port("Same Couch")
		await leave_room(arena)
		await await_boot()
		await await_page("couch")
		await press(JOY_BUTTON_B)
		await await_page("lists")

		# Open Field: Host.
		await choose(tile("open_field"))
		await await_page("open_field")
		await choose(tile("host"))
		await await_page("host")
		await choose(row("Go"))
		arena = await await_arena()
		if arena == null:
			return
		rules_are("Host", MenuPrefs.with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight")), false, false)
		await room_is("Host", arena, true, false)
		check(arena.room().beacon != null, "a Host's room is announced on the LAN")
		var open := sockets()
		check(Array(open).any(func(a: String) -> bool:
				return a.ends_with(":%d" % host_port) and not a.begins_with("127.") \
					and not a.contains("127.0.0.1]")),
			"a Host listens on the LAN on port %d (sockets: %s)" % [host_port, ", ".join(open)])
		await leave_room(arena)
		await await_boot()
		await await_page("host")
		await press(JOY_BUTTON_B)
		await await_page("open_field")

		# Open Field: Join, from Recent - the host tools/menu_check.sh started.
		await choose(tile("join"))
		await await_page("join")
		# The room tools/menu_check.sh's host opened is heard on the LAN (M15).
		var heard_by := Time.get_ticks_msec() + 8000
		while Time.get_ticks_msec() < heard_by and not Array((top() as JoinPage).lan_rooms()).any(
				func(a: String) -> bool: return a.ends_with(":%d" % join_port)):
			await get_tree().process_frame
		check(Array((top() as JoinPage).lan_rooms()).any(func(a: String) -> bool: return a.ends_with(":%d" % join_port)),
			"Join lists the host's room on the LAN (%s)" % ", ".join((top() as JoinPage).lan_rooms()))
		await choose(row("Recent0"))
		arena = await await_arena()
		if arena == null:
			return
		check(NetClock.is_up and not NetClock.is_server, "a Join is connected to the host (%s)" % NetClock.describe())
		check(NetClock.requested_join_address == "127.0.0.1", "it joined the address it was given")
		await room_is("Join", arena, false, false)
		await leave_room(arena)
		await await_boot()
		await await_page("join")

		# A failed join: the port typed on the on-screen keyboard, to a port nobody is on.
		var field := row("Port") as LineEdit
		await walk_to(field)
		await press(JOY_BUTTON_A)
		await await_page_kind(KeyboardPage)
		var keyboard := top() as KeyboardPage
		if keyboard != null:
			for i in 8:
				await press(JOY_BUTTON_X)
			for c in str(dead_port):
				await choose(keyboard.get_node("Margin/Column/Content/Main/Scroll/Frame/Rows/Body/Keys/Key_%d" % c.unicode_at(0)) as Control)
			check(keyboard.text == str(dead_port), "typed %s on the keyboard (%s)" % [dead_port, keyboard.text])
			await choose(keyboard.get_node("Margin/Column/Content/Main/Scroll/Frame/Rows/Body/Bar/Done") as Control)
		await await_page("join")
		check(field.text == str(dead_port), "the port came back from the keyboard (%s)" % field.text)
		await choose(row("Go"))
		var deadline2 := Time.get_ticks_msec() + 10000
		while not (get_tree().current_scene is TournamentGrounds) and Time.get_ticks_msec() < deadline2:
			await get_tree().process_frame
		await await_boot()
		await await_page("join")
		check(top().note_label.visible and top().note_label.text.begins_with("Couldn't join"),
			"a failed join is back on Join with the reason (%s)" % top().note_label.text)
		await press(JOY_BUTTON_B)
		await press(JOY_BUTTON_B)
		await press(JOY_BUTTON_B)
		await await_main()

		# The Armory and the Tinkerer open and close by pad.
		for id: String in ["armory", "tinkerer"]:
			await choose(main_button(id))
			await await_page(id)
			await press(JOY_BUTTON_RIGHT_SHOULDER)
			check((top() as TabbedPage).tab == 1, "the bumper changed the %s's tab" % id)
			await press(JOY_BUTTON_B)
			await await_main()

		# B on the main menu asks before quitting, and staying is the answer it starts on.
		await press(JOY_BUTTON_B)
		check(top() is ConfirmPage, "B on the main menu opens Rage Quit rather than quitting")
		check(focus() != null and focus().name == "No", "the safe answer has the focus")
		await press(JOY_BUTTON_A)
		await await_main()

	## The reveal card (M19) up, with a knight of [param tier] (-1 any) on it: its id, or "".
	func revealed(tier: int, what: String) -> String:
		await await_page_kind(RevealPage)
		var card := top() as RevealPage
		var k: Knight = card.knight if card != null else null
		check(k != null and (tier < 0 or k.tier == tier),
			"%s reveals a named knight (%s)" % [what, k.full_name() + " · " + k.label() if k else "none"])
		check(focus() != null and focus().name == "Ride", "the card has RIDE focused")
		return k.id if k != null else ""

	func await_page_kind(kind: Variant) -> void:
		var deadline := Time.get_ticks_msec() + 3000
		while not is_instance_of(top(), kind) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await _frames(3)

	# --- Settings ---

	func settings_write() -> void:
		await choose(main_button("tinkerer"))
		await await_page("tinkerer")
		var page := top() as TinkererPage
		var store := MenuPages.settings
		for t in page.tabs.size():
			if t > 0:
				await press(JOY_BUTTON_RIGHT_SHOULDER)
			await _frames(4)
			# By place, found afresh each time (M18): Quality at Low picks the weather's rows too and
			# rebuilds the tab, which frees every row a list taken up front would still be holding.
			# Not by name - every slider row is called Slider.
			var count := _settings_rows(page).size()
			for i in count:
				var rows := _settings_rows(page)
				if not check(rows.size() == count, "the tab still has its %d rows" % count):
					break
				var c: Control = rows[i]
				var label := String(c.accessibility_name) if String(c.accessibility_name) != "" \
					else String(c.name)
				if c.name == "Window":
					# Not here: a check that takes the user's screen fullscreen is a check nobody
					# runs twice. Its round trip is the file's, which the unit suite covers.
					continue
				var before := JSON.stringify(store.settings.to_dict())
				await walk_to(c)
				var is_check := c is CheckButton
				if is_check:
					await press(JOY_BUTTON_A)
				else:
					await press(JOY_BUTTON_DPAD_RIGHT)
					if JSON.stringify(store.settings.to_dict()) == before:
						await press(JOY_BUTTON_DPAD_LEFT)
						await press(JOY_BUTTON_DPAD_LEFT)
				check(JSON.stringify(store.settings.to_dict()) != before, "the pad changed %s" % label)
			if t == 0:
				await crosshair_write(page, store)
		await press(JOY_BUTTON_B)
		await await_main()
		var file := FileAccess.open(expect_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(store.settings.to_dict()))
		file.close()
		check(not store.has_unsaved(), "the settings were written on the way out")
		print("MENU wrote %s" % JSON.stringify(store.settings.to_dict()))

	## Every row on the tab showing that a setting lives on: the focus targets, less Reset and Back,
	## and the two buttons that open a page of their own.
	func _settings_rows(page: TinkererPage) -> Array[Control]:
		var out: Array[Control] = []
		for child in page.body.get_children():
			var t := UiKit.focus_target(child as Control) if child is Control else null
			if t != null and t.name != "Reset" and t.name != "Bindings" and t.name != "Crosshair":
				out.append(t)
		return out

	## The Crosshair page (M29), by pad: a preset, then every row changed, then back to Controls.
	func crosshair_write(page: TinkererPage, store: LocalSettingsStore) -> void:
		var open := page.row_named("Crosshair")
		if not check(open != null, "Controls has a Crosshair row"):
			return
		await walk_to(open)
		await press(JOY_BUTTON_A)
		await _frames(6)
		var cross := top() as CrosshairPage
		if not check(cross != null, "the Crosshair page opened"):
			return
		var before := JSON.stringify(store.settings.to_dict())
		await walk_to(cross.row_named("Pinprick"))
		await press(JOY_BUTTON_A)
		await _frames(6)
		check(store.settings.crosshair_preset() == "pinprick", "the pad picked the Pinprick preset")
		check(JSON.stringify(store.settings.to_dict()) != before, "a preset changed the crosshair")
		var count := _cross_rows(cross).size()
		for i in count:
			var rows := _cross_rows(cross)
			if not check(rows.size() == count, "the Crosshair page still has its %d rows" % count):
				break
			var c: Control = rows[i]
			before = JSON.stringify(store.settings.to_dict())
			await walk_to(c)
			if c is CheckButton:
				await press(JOY_BUTTON_A)
			else:
				await press(JOY_BUTTON_DPAD_RIGHT)
				if JSON.stringify(store.settings.to_dict()) == before:
					await press(JOY_BUTTON_DPAD_LEFT)
					await press(JOY_BUTTON_DPAD_LEFT)
			check(JSON.stringify(store.settings.to_dict()) != before,
				"the pad changed the crosshair's %s" % String(c.accessibility_name))
		await press(JOY_BUTTON_B)
		await _frames(6)
		check(top() == page, "back on the Tinkerer from the Crosshair page")

	func _cross_rows(page: CrosshairPage) -> Array[Control]:
		var out: Array[Control] = []
		for child in page.body.get_children():
			var t := UiKit.focus_target(child as Control) if child is Control else null
			if t != null and not String(t.name).begins_with("Preset"):
				out.append(t)
		return out

	func settings_read() -> void:
		var want: Variant = JSON.parse_string(FileAccess.get_file_as_string(expect_path))
		if not check(want is Dictionary, "the expected settings were written"):
			return
		var expected := GameSettings.from_dict(want as Dictionary)
		var got := MenuPages.settings.settings
		for field in GameSettings.fields():
			var a: Variant = got.get(field)
			var b: Variant = expected.get(field)
			check((a is float and b is float and is_equal_approx(a, b)) or a == b,
				"%s survived the restart (%s)" % [field, a])
		check(got.equals(expected), "every setting came back as it was left")
		# The machine's half: buses, frame cap, vsync, the root viewport, the menus.
		for bus: StringName in AudioMixer.LEVELS:
			var level := float(got.get(AudioMixer.LEVELS[bus]))
			check(level <= 0.0001 or is_equal_approx(AudioMixer.bus_db(bus), linear_to_db(level)),
				"the %s bus is at %.2f (%.1f dB)" % [bus, level, AudioMixer.bus_db(bus)])
		check(is_equal_approx(AudioMixer.bus_db(&"Master"), linear_to_db(maxf(0.0001, got.master_volume))),
			"the Master bus is at the master volume")
		check(Engine.max_fps == got.fps_cap, "the frame cap is %d" % Engine.max_fps)
		check((DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED) == got.vsync,
			"vsync is %s" % got.vsync)
		check(is_equal_approx(get_viewport().scaling_3d_scale, got.render_scale),
			"the window renders at %.2f" % get_viewport().scaling_3d_scale)
		check(get_viewport().msaa_3d == SettingsApply.msaa(), "the window's multisampling follows the quality")
		var base := maxi(1, roundi(2.0 * minf(get_viewport().get_visible_rect().size.x / 1280.0,
			get_viewport().get_visible_rect().size.y / 800.0)))
		check(UiKit.body_scale() == maxi(1, base + int(UiKit.TEXT_STEPS[got.text_size])),
			"the menus' text is at %dx" % UiKit.body_scale())
		check((UiKit.gamer() == ThemeDB.fallback_font) == got.plain_font, "plain font is %s" % got.plain_font)
		check(MountView.colour_blind == got.colour_blind, "the lane colours follow colour-blind")
		# The weather's two (M18): what the rain, the scope's drops and the torch pool read.
		check(SettingsApply.weather_effects == got.weather_effects,
			"the weather effects are %d" % SettingsApply.weather_effects)
		check(SettingsApply.torch_shadows == got.torch_shadows, "torch shadows are %s" % got.torch_shadows)
		check(SettingsApply.calm == got.reduced_flashing, "the lightning follows reduced flashing")
		var still := got.menu_background == GameSettings.MenuBackground.STILL
		check(boot().attract() != null and (boot().attract().sim() == null) == still,
			"the menu background is %s" % ("a still" if still else "the live joust"))
		# The player's half, in a match: a Duel by pad, then what its view was handed.
		await choose(main_button("ride_alone"))
		await await_page("ride_alone")
		await choose(tile("duel"))
		await await_page("duel")
		await choose(focus())
		await revealed(-1, "the Duel")
		await choose(row("Ride"))
		var arena := await await_arena()
		if arena == null:
			return
		var view: PlayerView = arena._split.views()[0]
		await _wait(1.0)
		check(is_equal_approx(view.rig().hip_fov, got.fov_hip), "the view's hip field of view is %.0f" % view.rig().hip_fov)
		var player: LocalPlayer = view._player
		if check(player != null, "the view has a player's hands"):
			check(is_equal_approx(player.mouse_sensitivity, got.mouse_sensitivity), "mouse aim reached the player")
			check(is_equal_approx(player.stick_sensitivity, got.stick_sensitivity), "stick aim reached the player")
			check(player.invert_y == got.invert_y, "invert Y reached the player")
			check(player.scope_toggle == got.scope_toggle, "the scope mode reached the player")
		var vp := view.get_node("Viewport") as SubViewport
		check(is_equal_approx(vp.scaling_3d_scale, got.render_scale), "the view renders at %.2f" % vp.scaling_3d_scale)
		check(vp.msaa_3d == SettingsApply.msaa(), "the view's multisampling follows the quality")
		var lane := MountView.colour_of(RailsPath.LANE_A)
		check(lane == (MountView.COLOUR_BLIND_LANES if got.colour_blind else MountView.LANE_COLOURS)[RailsPath.LANE_A],
			"lane A is coloured for colour-blind=%s" % got.colour_blind)
		await leave(arena)
		await await_boot()
