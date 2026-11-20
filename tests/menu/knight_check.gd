extends Node
## M16's done-when, driven (docs/DESIGN.md, docs/UI_FLOW.md §4.5-§4.6): the real game from Boot,
## by pad, as tools/menu_check.sh drives M14's. See tools/knight_check.sh, which runs it in these
## modes:
##
##   --mode=profiles-write  a version 1 save, migrated on boot: the Armory shows both profiles and
##                          the camo worn at the update; a profile is renamed on the on-screen
##                          keyboard, another is made, given an honorific and made seat 1's, and a
##                          third is struck out - all by pad
##   --mode=profiles-read   a fresh process finds every one of those on disk and on the badge
##   --mode=bind-write      the Bindings page by pad: Speed up to the Up arrow and the pad's Y,
##                          Ready to K, Fire to RB (a clash, which swaps)
##   --mode=bind-read       a fresh process: the bindings are in the action map, the Up arrow
##                          rides a keyboard player's horse and W no longer does, a pad player's
##                          Y does and RB no longer does, and the ready prompt names K
##   --mode=unlock-read     after a real match of people: Walnut is earned and new and can be put
##                          on (--expect-walnut=earned), or still 49/50 and refused (=locked)
##   --mode=spoils          a Duel by pad on a save one death short of a practice title: the
##                          Reckoning announces it, with the airhorn
##
## [b]Pad input only, injected as the engine would deliver it[/b] - the M14 driver's rule - except
## where a keyboard is the point (a key being captured, a keyboard player riding).

const BOOT := "res://scenes/boot.tscn"
const MenuCheck := preload("res://tests/menu/menu_check.gd")
const KEYS := "Margin/Column/Content/Main/Scroll/Frame/Rows/Body/Keys/Key_%d"
const BAR := "Margin/Column/Content/Main/Scroll/Frame/Rows/Body/Bar/%s"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "KnightCheckDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends MenuCheck.Driver:
	var expect_walnut := ""

	func _ready() -> void:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--expect-walnut="):
				expect_walnut = arg.split("=", true, 1)[1]
		super._ready()

	func _run() -> void:
		if not await await_boot():
			finish()
			return
		match mode:
			"profiles-write":
				await profiles_write()
			"profiles-read":
				await profiles_read()
			"bind-write":
				await bind_write()
			"bind-read":
				await bind_read()
			"unlock-read":
				await unlock_read()
			"spoils":
				await spoils()
			"field":
				await field()
			_:
				check(false, "a mode called %s" % mode)
		finish()

	func store() -> LocalProgressionStore:
		return MenuPages.store

	func badge() -> String:
		var menu := boot().main_menu()
		return "%s / %s" % [menu.badge.text, menu.badge_title.text]

	func armory() -> ArmoryPage:
		return top() as ArmoryPage

	## The pad's way to a tab: the bumpers.
	func to_tab(name: String) -> void:
		var page := armory()
		var want := ArmoryPage.TABS.find(name)
		for i in 4:
			if page.tab == want:
				break
			await press(JOY_BUTTON_RIGHT_SHOULDER if page.tab < want else JOY_BUTTON_LEFT_SHOULDER)
			await _frames(3)
		check(page.tab == want, "on the Armory's %s tab" % name)

	## Step a spinner by pad until it shows `value`.
	func spin_to(name: String, value: Variant) -> bool:
		var spinner := row(name) as Button
		await walk_to(spinner)
		for i in 10:
			spinner = row(name) as Button
			if spinner != null and UiKit.spinner_value(spinner) == value:
				return true
			await press(JOY_BUTTON_DPAD_RIGHT)
			await _frames(2)
		spinner = row(name) as Button
		return check(spinner != null and UiKit.spinner_value(spinner) == value,
			"stepped %s to %s" % [name, value])

	## Type on the on-screen keyboard a pad's A opens: X `clear` times, then `text`, then Done.
	func type_on_keyboard(clear: int, text: String) -> void:
		await await_page_kind(KeyboardPage)
		var keyboard := top() as KeyboardPage
		if not check(keyboard != null, "A on a name opens the on-screen keyboard"):
			return
		for i in clear:
			await press(JOY_BUTTON_X)
		for c in text:
			var lower := c.to_lower()
			if (c != lower) != keyboard._shift:
				await choose(keyboard.get_node(BAR % "Shift") as Control)
			await choose(keyboard.get_node(KEYS % lower.unicode_at(0)) as Control)
		if keyboard._shift:
			await choose(keyboard.get_node(BAR % "Shift") as Control)
		check(keyboard.text.ends_with(text), "typed %s on the keyboard (%s)" % [text, keyboard.text])
		await choose(keyboard.get_node(BAR % "Done") as Control)
		await _frames(4)

	# --- Profiles ---

	func profiles_write() -> void:
		var s := store()
		check(s.loaded_version == 1, "the save on disk was version 1")
		var disk: Variant = JSON.parse_string(FileAccess.get_file_as_string(s.path))
		check(disk is Dictionary and int((disk as Dictionary).get("version", 0)) == LocalProgressionStore.VERSION,
			"Boot wrote the migrated save as version %d straight away" % LocalProgressionStore.VERSION)
		check(badge() == "Aldric / Prestige Squire", "the badge is Aldric, a Prestige Squire (%s)" % badge())

		await choose(main_button("armory"))
		await await_page("armory")
		var items: Array = (row("Profile") as Button).get_meta(&"items")
		check(items.size() == 2 and String(items[0][1]) == "Aldric · P1" and String(items[1][1]) == "Brienne · P2",
			"the Armory shows both profiles (%s)" % [items.map(func(i: Array) -> String: return String(i[1]))])
		check(UiKit.spinner_value(row("Horse") as Button) == &"horse_woodland",
			"Aldric still wears the Woodland he never earned: grandfathered")
		check(row("Horse").get_meta(&"items")[1][1] == "Woodland",
			"a grandfathered camo is neither locked nor new in the picker")

		# Rename Aldric on the on-screen keyboard.
		await to_tab("Knight")
		var field := UiKit.field_of(armory().body.get_node("Name") as Control)
		await choose(field)
		await type_on_keyboard(0, "son")
		check(s.profile_name(0) == "Aldricson", "Aldric was renamed by pad (%s)" % s.profile_name(0))

		# A new knight: made, named, Ser, and seat 1's.
		await choose(row("New"))
		await _frames(4)
		check(s.count() == 3, "NEW KNIGHT made a third profile")
		var made := armory().profile_id()
		check(made == s.profiles()[2].id, "the page shows the new knight")
		await choose(UiKit.field_of(armory().body.get_node("Name") as Control))
		await type_on_keyboard(12, "Cador")
		check(s.profile(made).name == "Cador", "the new knight is called Cador (%s)" % s.profile(made).name)
		await spin_to("Honorific", "Ser")
		check(s.profile(made).honorific == "Ser", "Cador is a Ser")
		await choose(row("RideAs"))
		check(s.seat_id(0) == made, "RIDE AS THIS made Cador seat 1's")

		# Strike Brienne out: asked first, with the safe answer focused.
		var brienne := s.profiles()[1].id
		await spin_to("Profile", brienne)
		await choose(row("Delete"))
		await await_page_kind(ConfirmPage)
		check(top() is ConfirmPage and focus() != null and focus().name == "No",
			"STRIKE OUT asks first, with Keep it focused")
		await choose(row("Yes"))
		await _frames(4)
		check(s.profile(brienne) == null and s.count() == 2, "Brienne was struck from the rolls")

		await press(JOY_BUTTON_B)
		await await_main()
		check(badge() == "Ser Cador / Prestige Squire", "the badge is seat 1's new knight (%s)" % badge())
		check(not s.has_unsaved(), "every change was on disk before the menu closed")

	func profiles_read() -> void:
		var s := store()
		check(s.loaded_version == LocalProgressionStore.VERSION, "a fresh process reads the current version")
		var names := s.profiles().map(func(p: Profile) -> String: return p.display_name())
		check(names == ["Aldricson", "Ser Cador"], "the profiles came back: %s" % [names])
		check(s.seated(0).name == "Cador", "Cador is still seat 1's")
		check(badge() == "Ser Cador / Prestige Squire", "and on the badge (%s)" % badge())
		var aldric := s.profiles()[0]
		check(aldric.stats.value(StatSheet.PEOPLE, StatSheet.COMBINED, StatSheet.KILLS) == 12,
			"Aldricson's record survived the migration and the edits")
		check(aldric.loadout.horse == &"horse_woodland" and s.may_wear(aldric, &"horse_woodland"),
			"and he still wears the grandfathered Woodland")
		check(not s.may_wear(aldric, &"horse_ash"), "while a camo he never wore stays locked")

	# --- Bindings ---

	func bindings_page() -> BindingsPage:
		return top() as BindingsPage

	## Start a capture on a cell by pad, then deliver `event` to it.
	func capture(cell: String, event: InputEvent) -> void:
		var page := bindings_page()
		await choose(page.find_child(cell, true, false) as Control)
		await _wait(0.25)
		check(page.capturing(), "A on %s waits for a press" % cell)
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(3)
		if event is InputEventKey:
			var up := event.duplicate() as InputEventKey
			up.pressed = false
			Input.parse_input_event(up)
		elif event is InputEventJoypadButton:
			var up := event.duplicate() as InputEventJoypadButton
			up.pressed = false
			Input.parse_input_event(up)
		Input.flush_buffered_events()
		await _frames(3)
		check(not page.capturing(), "the press was taken")

	func key_event(code: Key, pressed := true) -> InputEventKey:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		return e

	func pad_event(button: JoyButton, pressed := true) -> InputEventJoypadButton:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = button
		e.pressed = pressed
		e.pressure = 1.0 if pressed else 0.0
		return e

	func bind_write() -> void:
		await choose(main_button("tinkerer"))
		await await_page("tinkerer")
		await choose(row("Bindings"))
		await await_page("bindings")
		var b := MenuPages.settings.bindings
		await capture("Keys_ride_sprint", key_event(KEY_UP))
		check(Bindings.name_of(b.event_of(&"ride_sprint", Bindings.Column.KEYS)) == "Up", "Speed up is the Up arrow")
		await capture("Pad_ride_sprint", pad_event(JOY_BUTTON_Y))
		check(Bindings.name_of(b.event_of(&"ride_sprint", Bindings.Column.PAD)) == "Y", "and the pad's Y")
		await capture("Keys_match_ready", key_event(KEY_K))
		check(Bindings.name_of(b.event_of(&"match_ready", Bindings.Column.KEYS)) == "K", "Ready is K")
		# A clash: RB is nobody's now Speed up has Y, so take one that is - LB, Slow down's.
		await capture("Pad_fire", pad_event(JOY_BUTTON_LEFT_SHOULDER))
		check(Bindings.name_of(b.event_of(&"fire", Bindings.Column.PAD)) == "LB", "Fire is LB")
		check(Bindings.name_of(b.event_of(&"ride_brake", Bindings.Column.PAD)) == "RT",
			"and Slow down took Fire's RT in the swap")
		check(bindings_page().note_label.text == "Fire and Slow down swapped.",
			"the page said so (%s)" % bindings_page().note_label.text)
		# Esc cancels a capture and binds nothing.
		var before := JSON.stringify(b.to_dict())
		await choose(bindings_page().find_child("Keys_scope", true, false) as Control)
		await _wait(0.25)
		Input.parse_input_event(key_event(KEY_ESCAPE))
		Input.flush_buffered_events()
		await _frames(3)
		Input.parse_input_event(key_event(KEY_ESCAPE, false))
		await _frames(3)
		check(not bindings_page().capturing() and JSON.stringify(b.to_dict()) == before,
			"Esc left a capture with nothing bound")
		check(String(top().key) == "bindings", "and did not close the page")
		await press(JOY_BUTTON_B)
		await await_page("tinkerer")
		await press(JOY_BUTTON_B)
		await await_main()
		var disk: Variant = JSON.parse_string(FileAccess.get_file_as_string(MenuPages.settings.path))
		check(disk is Dictionary and int(disk.get("version", 0)) == LocalSettingsStore.VERSION \
				and (disk.bindings as Dictionary).has("ride_sprint"),
			"the bindings are in settings.json, version %d" % LocalSettingsStore.VERSION)

	## Hold `event` for a moment in the arena and read the seat 1 rider's throttle.
	func throttle_with(arena: TournamentGrounds, press_event: InputEvent, release_event: InputEvent) -> float:
		Input.parse_input_event(press_event)
		Input.flush_buffered_events()
		await _wait(0.4)
		var sim := arena.get_node("MatchSim") as MatchSim
		var rider: Rider = sim.local_riders[0] if not sim.local_riders.is_empty() else null
		var got := rider.input.throttle if rider != null else 0.0
		Input.parse_input_event(release_event)
		Input.flush_buffered_events()
		await _wait(0.3)
		return got

	func bind_read() -> void:
		var sprint := InputMap.action_get_events(&"ride_sprint")
		check(sprint.any(func(e: InputEvent) -> bool: return e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_UP),
			"after a restart Speed up is the Up arrow in the action map")
		check(not sprint.any(func(e: InputEvent) -> bool: return e is InputEventKey and (e as InputEventKey).physical_keycode == KEY_W),
			"and W is not")
		check(Hud.key_name(&"match_ready", false) == "K", "the ready prompt names K (%s)" % Hud.key_name(&"match_ready", false))

		# A keyboard player: the last press on the menus is a key, so the Duel seats the keyboard.
		await choose(main_button("ride_alone"))
		await await_page("ride_alone")
		await choose(tile("duel"))
		await await_page("duel")
		await walk_to(tile("knight"))
		Input.parse_input_event(key_event(KEY_ENTER))
		Input.flush_buffered_events()
		await _frames(2)
		Input.parse_input_event(key_event(KEY_ENTER, false))
		# The reveal card (M19): ENTER again on RIDE, still by keyboard.
		await revealed(BotDifficulty.Tier.KNIGHT, "the Duel")
		Input.parse_input_event(key_event(KEY_ENTER))
		Input.flush_buffered_events()
		await _frames(2)
		Input.parse_input_event(key_event(KEY_ENTER, false))
		var arena := await await_arena()
		if arena == null:
			return
		await _wait(1.0)
		var up := await throttle_with(arena, key_event(KEY_UP), key_event(KEY_UP, false))
		check(up > 0.5, "the Up arrow rides a keyboard player's horse on (throttle %.2f)" % up)
		var w := await throttle_with(arena, key_event(KEY_W), key_event(KEY_W, false))
		check(absf(w) < 0.01, "and W no longer does (throttle %.2f)" % w)
		await leave(arena)
		await await_boot()

		# A pad player: the pad's Y now, not RB.
		await await_page("duel")
		await choose(tile("knight"))
		await revealed(BotDifficulty.Tier.KNIGHT, "the Duel")
		await choose(row("Ride"))
		arena = await await_arena()
		if arena == null:
			return
		await _wait(1.0)
		var y := await throttle_with(arena, pad_event(JOY_BUTTON_Y), pad_event(JOY_BUTTON_Y, false))
		check(y > 0.5, "the pad's Y rides a pad player's horse on (throttle %.2f)" % y)
		var rb := await throttle_with(arena, pad_event(JOY_BUTTON_RIGHT_SHOULDER), pad_event(JOY_BUTTON_RIGHT_SHOULDER, false))
		check(absf(rb) < 0.01, "and RB no longer does (throttle %.2f)" % rb)
		await leave(arena)
		await await_boot()

	# --- Unlocks ---

	func unlock_read() -> void:
		var s := store()
		var kills := s.stats(0).value(StatSheet.PEOPLE, StatSheet.COMBINED, StatSheet.KILLS)
		var earned := expect_walnut == "earned"
		check(kills == (50 if earned else 49), "the record holds %d kills against people" % kills)
		await choose(main_button("armory"))
		await await_page("armory")
		var items: Array = (row("Rifle") as Button).get_meta(&"items")
		var walnut: Array = items.filter(func(i: Array) -> bool: return i[0] == &"rifle_walnut")[0]
		var mixer: AudioMixer = boot()._mixer
		var buzzes := mixer.cues_for(SoundBank.DENIED).size() if mixer != null else 0
		await walk_to(row("Rifle"))
		check(armory().showcase.frame == ArmoryShowcase.Frame.RIFLE, "the Rifle picker brought the camera in")
		await press(JOY_BUTTON_DPAD_RIGHT)
		await _frames(3)
		var worn := s.loadout(0).rifle
		if earned:
			check(String(walnut[1]) == "Walnut · new", "Walnut is earned and new (%s)" % walnut[1])
			check(worn == &"rifle_walnut", "and goes on (%s)" % worn)
			var disk := LocalProgressionStore.new(s.path)
			disk.open()
			check(disk.loadout(0).rifle == &"rifle_walnut", "and is on disk")
			check(not s.is_new(s.seated(0), &"rifle_walnut"), "and is not new once worn")
		else:
			check(String(walnut[1]) == "Walnut · 49/50 kills", "Walnut is locked at 49/50 (%s)" % walnut[1])
			check(worn != &"rifle_walnut", "and stepping onto it does not put it on (%s)" % worn)
			check(armory().note_label.text == "Not earned yet: 49/50 kills vs people.",
				"the page says what it wants (%s)" % armory().note_label.text)
			if mixer != null:
				check(mixer.cues_for(SoundBank.DENIED).size() > buzzes, "with the denied buzz")
		await press(JOY_BUTTON_B)
		await await_main()

	# --- The spoils ---

	func spoils() -> void:
		var s := store()
		check(not TitleBook.owns(&"bots_favourite", s.stats(0)), "one death short of The Bots' Favourite")
		await choose(main_button("ride_alone"))
		await await_page("ride_alone")
		await choose(tile("duel"))
		await await_page("duel")
		# A Rusher, not the luck of the draw (v0.20.2). An Ambusher Champion holds its rounds for a
		# back and takes them at 300-500 m, and against a rider that neither moves nor shoots it
		# killed once in 240 s on 0.20.1 and 0.20.2 alike - a quarter of the Champions, and a quarter
		# of these runs, timed out before the Reckoning.
		await spin_to("Style", "rusher")
		await choose(tile("champion"))
		var drawn := await revealed(BotDifficulty.Tier.CHAMPION, "the Duel")
		await choose(row("Ride"))
		var arena := await await_arena()
		if arena == null:
			return
		var sim := arena.get_node("MatchSim") as MatchSim
		var deadline := Time.get_ticks_msec() + 240000
		var page: ResultsPage = null
		while page == null and Time.get_ticks_msec() < deadline:
			# Ready for every round, and nothing else: the champion does the rest.
			if sim.awaiting_ready(0):
				sim.set_local_ready(true, 0)
			await _wait(0.5)
			var screen := arena.room_screen()
			page = screen.results_page if screen != null else null
		if not check(page != null, "the Duel ended on the Reckoning"):
			return
		await _wait(0.5)
		var lines := Array(page.spoils)
		print("KNIGHT spoils %s" % [lines])
		check(lines.has("%s earned the title The Bots' Favourite" % s.display_name(0)),
			"the Reckoning announces the title (%s)" % [lines])
		check(page.body.get_node_or_null("Spoil0") != null, "as a line on the page")
		var mixer := arena.get_node_or_null("AudioMixer") as AudioMixer
		check(mixer != null and mixer.cues_for(SoundBank.AIRHORN).size() > 0, "with the airhorn")
		check(TitleBook.owns(&"bots_favourite", s.stats(0)) or _disk_owns_title(s.path),
			"and the save has earned it")
		# The knight (M19): named on the Reckoning, its tier and style where a title goes, and the
		# match in the record against it.
		var k := Roster.knight(drawn)
		var named := (page.results.get("riders", []) as Array).filter(func(r: Dictionary) -> bool:
			return bool(r.get("bot", false)))
		check(k != null and named.size() == 1 and String(named[0].name) == k.full_name() \
			and String(named[0].title) == k.label(),
			"the Reckoning names the knight (%s)" % [named])
		var disk := LocalProgressionStore.new(s.path)
		disk.open()
		check(disk.seated(0).record_of(drawn, "met") == 1 and disk.seated(0).has_met(drawn),
			"the save has met %s once (%s)" % [drawn, disk.seated(0).knights])

	## M19's walk: a version 2 save migrated; by pad, a Duel by tier and style with no redraw, then
	## by CHOOSE KNIGHT; THE ROLL with one knight met and the rest hidden.
	func field() -> void:
		var s := store()
		check(s.loaded_version == 2, "the save on disk was version 2")
		var disk: Variant = JSON.parse_string(FileAccess.get_file_as_string(s.path))
		check(disk is Dictionary and int((disk as Dictionary).get("version", 0)) == LocalProgressionStore.VERSION,
			"Boot wrote it as version %d straight away" % LocalProgressionStore.VERSION)
		check(FileAccess.file_exists(s.path + ".v2"), "and kept the version 2 file beside it")
		check(s.seated(0).knights_met() == 0, "seat 1 has met nobody yet")

		await choose(main_button("ride_alone"))
		await await_page("ride_alone")
		await choose(tile("duel"))
		await await_page("duel")
		# CHOOSE KNIGHT with nobody met says so.
		await choose(tile("choose_knight"))
		await await_page_kind(KnightBrowserPage)
		check(top() is KnightBrowserPage and top().body.get_node_or_null("NoneMet") != null,
			"CHOOSE KNIGHT says no knight has been met")
		await press(JOY_BUTTON_B)
		await await_page("duel")
		# A Banneret Rusher, by pad.
		await spin_to("Style", "rusher")
		await choose(tile("banneret"))
		var first := await revealed(BotDifficulty.Tier.BANNERET, "a Banneret pick")
		var k := Roster.knight(first)
		check(k != null and k.style == BotStyle.Style.RUSHER, "a Rusher (%s)" % (k.label() if k else "none"))
		var card := top() as RevealPage
		check(card != null and card.showcase != null and card.showcase.knight == k \
			and (card.showcase.is_flying_banner() or not _draws_art()),
			"the card stands it on the showcase%s" % (" under its banner" if _draws_art() else ""))
		# No redraw, not even by going back.
		await press(JOY_BUTTON_B)
		await await_page("duel")
		await choose(tile("banneret"))
		var again := await revealed(BotDifficulty.Tier.BANNERET, "the same pick")
		check(again == first, "backing out and asking again shows the same knight (%s, %s)" % [first, again])
		await choose(row("Ride"))
		var arena := await await_arena()
		if arena == null:
			return
		var sim := arena.get_node("MatchSim") as MatchSim
		var bots := sim.bot_seats()
		check(bots.size() == 1 and sim.rules.bot_key_for(bots[0]) == first,
			"the Duel's other chair is %s" % first)
		var driver := sim.rider_for_target(bots[0]).get_node_or_null("BotRider") as BotRider if not bots.is_empty() else null
		check(driver != null and driver.bot.knight_id == first and driver.bot.style == BotStyle.Style.RUSHER \
			and driver.bot.tier == BotDifficulty.Tier.BANNERET, "and it rides as a Banneret Rusher")
		check(CamoDresser.device_of(sim, bots[0]) == k.device, "under its own device")
		await leave(arena)
		await await_boot()
		# Met, as a finished match would leave it (tools/knight_check.sh's spoils run rides one). On
		# the store Boot holds now: coming back from the arena opened the file again.
		store().note_knight(0, first, "met")
		store().flush()

		await await_page("duel")
		await choose(tile("choose_knight"))
		await await_page_kind(KnightBrowserPage)
		var browser := top() as KnightBrowserPage
		var rows: Array = browser.body.get_children().filter(func(c: Node) -> bool: return c.has_meta(&"knight")) \
			if browser != null else []
		check(rows.size() == 1 and String(rows[0].get_meta(&"knight")) == first,
			"CHOOSE KNIGHT lists the one knight met (%d rows)" % rows.size())
		if rows.size() == 1:
			await choose(rows[0] as Control)
		arena = await await_arena()
		if arena == null:
			return
		sim = arena.get_node("MatchSim") as MatchSim
		check(sim.rules.bot_key == first, "CHOOSE KNIGHT rides against %s" % first)
		await leave(arena)
		await await_boot()
		await await_page("duel")
		await press(JOY_BUTTON_B)
		await await_page("ride_alone")
		await press(JOY_BUTTON_B)
		await await_main()

		# THE ROLL.
		await choose(main_button("armory"))
		await await_page("armory")
		await to_tab("The Roll")
		var page := armory()
		var met_line := page.body.get_node_or_null("Met") as Label
		check(met_line != null and met_line.text.begins_with("1 of 128"), "THE ROLL says %s" % (met_line.text if met_line else "nothing"))
		# The 128, and from M21 the road folk under them in a section of their own.
		var roll_rows: Array = page.body.get_children().filter(func(c: Node) -> bool: return c.has_meta(&"knight"))
		var all := roll_rows.filter(func(c: Node) -> bool: return Roster.is_id(String(c.get_meta(&"knight"))))
		var folk := roll_rows.filter(func(c: Node) -> bool: return Roster.is_folk_id(String(c.get_meta(&"knight"))))
		var hidden := all.filter(func(c: Node) -> bool:
			return (c as Button).accessibility_name.begins_with(KnightCard.HIDDEN_NAME))
		check(all.size() == Roster.SIZE and hidden.size() == Roster.SIZE - 1,
			"all 128 are listed, 127 of them hidden (%d, %d)" % [all.size(), hidden.size()])
		check(folk.size() == Roster.folk().size() and page.body.get_node_or_null("RoadFolk") != null,
			"the road folk are listed apart, under their own heading (%d)" % folk.size())
		var mine := all.filter(func(c: Node) -> bool: return String(c.get_meta(&"knight")) == first)
		if mine.size() == 1:
			# Focused directly: a Banneret is ninety rows down, past walk_to's patience, and the
			# pad's way through a list is proven above.
			(mine[0] as Control).grab_focus()
			await _frames(3)
			check(page.showcase.knight == k and (page.showcase.is_flying_banner() or not _draws_art()),
				"focusing it stands it on the showcase%s" % (" under its banner" if _draws_art() else ""))
			var note := page.body.get_node_or_null("KnightRecord") as Label
			check(note != null and note.text.begins_with("Met 1"), "with the record (%s)" % (note.text if note else ""))
		var stranger := all.filter(func(c: Node) -> bool: return String(c.get_meta(&"knight")) != first)
		if not stranger.is_empty():
			(stranger[0] as Control).grab_focus()
			await _frames(3)
			check(not page.showcase.is_flying_banner() and page.showcase._shadowed,
				"an unmet one is a shadow with no banner")
		await press(JOY_BUTTON_B)
		await await_main()

	## Whether this run draws the generated art at all: a headless one draws greybox, with no
	## banner cloth to fly a device on (tools/menu_shots.sh shows the banners).
	func _draws_art() -> bool:
		return ArtLibrary.prop(DressingSpec.BANNER) != null

	func _disk_owns_title(path: String) -> bool:
		var disk := LocalProgressionStore.new(path)
		disk.open()
		return TitleBook.owns(&"bots_favourite", disk.stats(0))
