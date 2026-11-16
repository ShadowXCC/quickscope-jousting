extends Node
## M15's done-when, driven (docs/DESIGN.md, docs/UI_FLOW.md §4.8-§4.9): a lobby room over a bad
## link, with real processes. See tools/room_check.sh, which starts four of these:
##
##   --role=host  Hal opens a room on the LAN, puts a knight bot in a chair, changes a rule live,
##                presses START, rides, sends the results, shows Cy the door, rides the rematch,
##                and closes the room.
##   --role=join  Ann and Bo find the room by LAN discovery (no address given), sit down, chat,
##                ready, ride, read the same results, go back in, ride again, and are sent home
##                with "The host fled" when Hal closes the room.
##   --role=late  Cy finds the room while the first match is riding: spectates it (the cinematic
##                camera, then riding along), reads the same results, is seated from the bench in
##                the bot's chair - and is shown the door, then tries to come back through the
##                Join page's LAN list and is barred.
##
## [b]The real arena, the real room, the real pages.[/b] Everything goes through
## [TournamentGrounds], [Room] and [RoomScreen] as a player's session does; what the driver adds is
## hands. A rider is ridden by a [BotRider] at champion tier hung off the player's own rider -
## written after [LocalPlayer], so it wins - which is how a harness gets kills in a match it does not
## script. The results page is left with the button a player would press.
##
## The driver hangs off the root so it outlives every change of scene, as tests/menu/menu_check.gd's
## does.

const ARENA := "res://scenes/arena/tournament_grounds.tscn"
const A1 := 0
const A2 := 1
const B1 := 2
const B2 := 3


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "RoomCheckDriver"
	get_tree().root.add_child.call_deferred(driver)


class Driver extends Node:
	var role := "host"
	var me := "Hal"
	var port := 47950
	var delay := 40.0
	var jitter := 8.0
	var loss := 5.0
	var seed := 20261113
	var timeout_sec := 480
	var team := 2
	var wins := 1
	var checks := 0
	var failures := 0
	var _deadline := 0
	var _step := "starting"
	var _last_ready_msec := 0
	## Whether this peer saw the host's rule change, and was un-readied after it.
	var _saw_rule := false
	var _unreadied := false
	var _results_seen := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		if DisplayServer.get_name() == "headless":
			get_tree().root.size = Vector2i(1280, 800)
		var stats := ""
		var settings := ""
		for arg in OS.get_cmdline_user_args():
			var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
			if arg.begins_with("--role="):
				role = value
			elif arg.begins_with("--name="):
				me = value
			elif arg.begins_with("--port="):
				port = int(value)
			elif arg.begins_with("--delay="):
				delay = float(value)
			elif arg.begins_with("--jitter="):
				jitter = float(value)
			elif arg.begins_with("--loss="):
				loss = float(value)
			elif arg.begins_with("--seed="):
				seed = int(value)
			elif arg.begins_with("--timeout="):
				timeout_sec = int(value)
			elif arg.begins_with("--team="):
				team = int(value)
			elif arg.begins_with("--wins="):
				wins = int(value)
			elif arg.begins_with("--stats-path="):
				stats = value
			elif arg.begins_with("--settings-path="):
				settings = value
		Engine.max_fps = 60
		NetClock.player_token = me.to_lower()
		NetClock.requested_names = [me]
		NetClock.requested_devices = [{"kind": InputDevice.Kind.KEYBOARD, "pad": -1}]
		NetClock.requested_volume = 0.0
		NetClock.requested_audio_log = true
		NetClock.requested_stats_path = stats
		NetClock.requested_settings_path = settings
		_deadline = Time.get_ticks_msec() + timeout_sec * 1000
		print("ROOM %s (%s): %.0f ms rtt, %.0f ms jitter, %.0f%% loss" % [me, role, delay * 2.0, jitter, loss])
		match role:
			"host":
				_host()
			"join":
				_join()
			_:
				_late()

	# --- Reporting ---

	func check(ok: bool, what: String) -> bool:
		checks += 1
		print("ROOM %s %s: %s" % ["ok  " if ok else "FAIL", me, what])
		if not ok:
			failures += 1
		return ok

	func finish() -> void:
		print("ROOM %s checks=%d failures=%d" % [me, checks, failures])
		print("ROOM %s %s" % [me.to_upper(), "PASS" if failures == 0 and checks > 0 else "FAIL"])
		NetClock.close()
		get_tree().quit(0 if failures == 0 else 1)

	var _status_at := 0

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() > _deadline:
			check(false, "timed out: %s" % _step)
			finish()
			return
		_keep_ready()
		_ride_bots()
		if in_room() and room().phase == Room.Phase.RIDING and Time.get_ticks_msec() > _status_at:
			_status_at = Time.get_ticks_msec() + 10000
			var parts := PackedStringArray()
			for rider: Rider in sim().local_riders:
				var brain := rider.get_node_or_null("HarnessBot") as BotRider
				parts.append("%s rifle=%s fire=%s scope=%.2f in=%s shots=%d hits=%d" % [
					Hitboxes.seat_name(Hitboxes.seat_of_target(rider.target_id())),
					rider.holds_rifle_at(NetworkTime.tick), sim().can_fire(rider, NetworkTime.tick),
					rider.scope_time, rider.input.scope, brain.shots if brain else -1, brain.hits if brain else -1])
			print("ROOM status %s tick %d phase %s: %s" % [me, NetworkTime.tick,
				RoundFlow.PHASE_NAMES.get(sim().flow.phase_at(NetworkTime.tick), "?"), " | ".join(parts)])

	## Wait for `cond`, saying what is being waited for if it never comes.
	func until(cond: Callable, what: String, sec := 90.0) -> bool:
		_step = what
		var stop := Time.get_ticks_msec() + int(sec * 1000.0)
		while not cond.call():
			if Time.get_ticks_msec() > stop:
				return check(false, "waited %.0fs for: %s" % [sec, what])
			await get_tree().process_frame
		return true

	func wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	# --- What there is to look at ---

	func arena() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func room() -> Room:
		var a := arena()
		return a.room() if a != null and a.is_inside_tree() else null

	func screen() -> RoomScreen:
		var a := arena()
		return a.room_screen() if a != null else null

	func sim() -> MatchSim:
		var a := arena()
		return a.get_node_or_null("MatchSim") as MatchSim if a != null else null

	func boot() -> Boot:
		return get_tree().current_scene as Boot

	func in_room() -> bool:
		return room() != null and room().active and screen() != null

	func seated() -> bool:
		return sim() != null and not sim().local_riders.is_empty()

	func humans_seated() -> int:
		var n := 0
		for target: int in SeatTable.TARGETS:
			if sim().seats.peer_of(target) > 0:
				n += 1
		return n

	func all_humans_ready() -> bool:
		var any := false
		for target: int in SeatTable.TARGETS:
			if sim().seats.peer_of(target) > 0:
				any = true
				if not sim().is_ready(target):
					return false
		return any

	func member(name: String) -> Dictionary:
		for m: Dictionary in room().members:
			if (m.names as Array).has(name):
				return m
		return {}

	# --- Hands ---

	## Ready whenever the room is open and this player is seated and not ready - after any rule
	## change un-readies them, the way a player presses READY again.
	func _keep_ready() -> void:
		if not in_room() or room().phase != Room.Phase.OPEN or not seated():
			return
		if screen().results_page != null or role == "late":
			return
		if Time.get_ticks_msec() - _last_ready_msec < 700:
			return
		for slot in sim().local_riders.size():
			if not sim().is_ready(sim().local_riders[slot].target_id()):
				_last_ready_msec = Time.get_ticks_msec()
				sim().set_local_ready(true, slot)

	## Once a match rides, every rider here is ridden by a bot's brain: a champion in the saddle, and
	## a dummy in a second's chair.
	##
	## [b]Dummies in front, so a match ends inside a check.[/b] Measured at Start M15: two bot
	## seconds holding plates up turn a 2v2 into minutes of grazes and shields - the primaries fire
	## two rounds a pass and the plates take them - and the subject here is the room, not the
	## shield wall. A dummy rides and never raises its plate, so the champions settle a round in a
	## few passes. (Lane B's second is the host's dummy bot, for the same reason.)
	func _ride_bots() -> void:
		if not in_room() or room().phase != Room.Phase.RIDING:
			return
		for rider: Rider in sim().local_riders:
			if rider.get_node_or_null("HarnessBot") == null:
				var brain := BotRider.new()
				brain.name = "HarnessBot"
				var key := "champion" if Hitboxes.seat_of_target(rider.target_id()) == Hitboxes.SEAT_PRIMARY else "dummy"
				brain.setup(rider, sim(), BotDifficulty.from_key(key))
				rider.add_child(brain)

	func transport(as_host: bool) -> NetTransport:
		var enet := ENetTransport.new()
		if delay <= 0.0 and jitter <= 0.0 and loss <= 0.0:
			return enet
		return DebugLatencyTransport.wrapping(enet, delay, jitter, loss, seed + (0 if as_host else me.hash() % 7919))

	## Listen on the LAN until a room that is not this one is heard; its announcement.
	func discover() -> Dictionary:
		var scout := LanScout.new()
		add_child(scout)
		var found := {}
		var heard := func() -> bool:
			for r: Dictionary in scout.listed():
				if String(r.id) != NetClock.player_token:
					found.merge(r)
					return true
			return false
		await until(heard, "a room on the LAN", 30.0)
		scout.queue_free()
		return found

	func read_results(nth: int) -> void:
		await until(func() -> bool: return _results_seen >= nth or (room() != null and room().matches >= nth and role == "host"),
			"the results of match %d" % nth, 300.0)
		await until(func() -> bool: return screen() != null and screen().results_page != null,
			"the results page of match %d" % nth, 30.0)
		var data := room().results
		print("ROOM results%d=%s" % [nth, Room.results_digest(data)])
		check((data.get("riders", []) as Array).size() >= 3, "the results name every rider (%d)" % (data.get("riders", []) as Array).size())
		check(String(screen().results_page.title) != "", "the results page says whose match it was: %s" % screen().results_page.title)
		await wait(1.0)
		# What a player presses: TO THE PAVILION.
		var to_room := screen().results_page.get_node_or_null("Margin/Column/Content/Main/Footer/Actions/ToRoom") as Button
		if not check(to_room != null, "the results page offers the way back to the room"):
			screen().results_page.to_room.emit()
		else:
			to_room.pressed.emit()
		await until(func() -> bool: return screen() != null and screen().results_page == null \
			and room().me().get("reading", true) == false, "back in the room after match %d" % nth, 30.0)

	func _count_results(_data: Dictionary) -> void:
		_results_seen += 1

	func _watch_rules(rules: MatchRules) -> void:
		if rules.free_ammunition and not _saw_rule:
			_saw_rule = true

	func _watch_ready(_r: Dictionary) -> void:
		if _saw_rule and not _unreadied and seated():
			for rider: Rider in sim().local_riders:
				if not sim().is_ready(rider.target_id()):
					_unreadied = true

	func _wire(r: Room) -> void:
		r.results_ready.connect(_count_results)
		sim().rules_published.connect(_watch_rules)
		sim().ready_changed.connect(_watch_ready)

	# --- The host: Hal ---

	func _host() -> void:
		var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, wins, team, "knight")
		NetClock.request_host(port, Boot.ROOM_PEERS, transport(true), false, rules, false)
		NetClock.requested_room = true
		NetClock.requested_lan = true
		get_tree().change_scene_to_file(ARENA)
		if not await until(in_room, "the room opens", 30.0):
			return finish()
		_wire(room())
		check(room().hosting and room().phase == Room.Phase.OPEN, "the host's room is open")
		check(room().beacon != null, "the room is announced on the LAN")
		check(screen().page != null and screen().is_covering(), "the Pavilion page is over the arena")
		await until(func() -> bool: return room().members.size() >= 3 and humans_seated() >= 3,
			"Ann and Bo in the room and seated", 90.0)
		check(not member("Ann").is_empty() and not member("Bo").is_empty(), "the roster names Ann and Bo")
		# A tier of the host's choosing in one chair, not the rules' knight in every empty one.
		check(room().seat_bot(B2, "dummy"), "a dummy bot sits in lane B's second chair")
		await until(func() -> bool: return sim().rules.bot_key_for(B2) == "dummy" \
			and (sim().rider_for_target(B2).get_node_or_null("BotRider") as BotRider) != null \
			and (sim().rider_for_target(B2).get_node_or_null("BotRider") as BotRider).bot.key() == "dummy",
			"the dummy rides its chair", 10.0)
		await until(all_humans_ready, "everyone ready", 60.0)
		# A rule changed live: free ammunition, which is also what lets a 2v2 of bots end inside a
		# check - two plates soak up a fixed supply for minutes (measured at Start M15).
		var changed := sim().rules.copy()
		changed.free_ammunition = true
		room().set_rules(changed)
		var anybody_ready := false
		for target: int in SeatTable.TARGETS:
			if sim().seats.peer_of(target) > 0 and sim().is_ready(target):
				anybody_ready = true
		check(not anybody_ready, "a rule changed live un-readies everyone")
		await until(func() -> bool: return room().chat.size() >= 2, "Ann's and Bo's words", 60.0)
		await until(all_humans_ready, "everyone ready again", 60.0)
		await _start("the first match")
		await wait(4.0)
		room().say("Hold the line, lads")
		await read_results(1)
		# Everybody back, and Cy - who watched from the bench - seated in the bot's chair.
		await until(func() -> bool: return not member("Cy").is_empty() and room().is_seated(int(member("Cy").peer)),
			"Cy seated from the bench", 60.0)
		check(sim().seats.peer_of(B2) == int(member("Cy").peer), "the bot made way for Cy in lane B's second chair")
		await until(func() -> bool:
			for m: Dictionary in room().members:
				if bool(m.reading):
					return false
			return true, "everyone back from the results", 60.0)
		# A moment for Cy to see itself back in the room and seated, before the door.
		await wait(4.0)
		var cy_peer := int(member("Cy").peer)
		check(room().kick("cy"), "Hal shows Cy the door")
		await until(func() -> bool: return not multiplayer.get_peers().has(cy_peer) and member("Cy").is_empty() \
			and sim().seats.seats_of(cy_peer).is_empty(), "Cy gone: no peer, no member, no chair", 20.0)
		check(true, "a kicked peer is gone")
		await until(func() -> bool: return room().barred_knocks >= 1, "Cy's knock at a barred door", 90.0)
		await until(func() -> bool: return member("Cy").is_empty() and humans_seated() == 3,
			"Cy turned away again", 20.0)
		room().seat_bot(B2, "dummy")
		await until(all_humans_ready, "everyone ready for the rematch", 60.0)
		await _start("the rematch")
		await read_results(2)
		await until(func() -> bool:
			for m: Dictionary in room().members:
				if bool(m.reading):
					return false
			return true, "everyone back from the rematch's results", 60.0)
		await wait(1.0)
		print("ROOM Hal closes the room")
		screen().leave.emit("", PackedStringArray())
		await until(func() -> bool: return boot() != null, "home", 20.0)
		check(not NetClock.is_up, "the room is closed")
		finish()

	func _start(what: String) -> void:
		await until(func() -> bool:
			if room().phase == Room.Phase.RIDING:
				return true
			if room().phase == Room.Phase.OPEN and room().can_start():
				room().start()
			return false, "START for %s" % what, 90.0)
		check(room().phase == Room.Phase.RIDING, "%s rides after the countdown" % what)
		await until(func() -> bool: return sim().flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING,
			"%s's first round on the line" % what, 20.0)

	# --- A joiner: Ann, Bo ---

	func _join() -> void:
		var found := await discover()
		if not check(not found.is_empty(), "found a room on the LAN: %s at %s:%d" % [
				found.get("name", "?"), found.get("address", "?"), int(found.get("port", 0))]):
			return finish()
		NetClock.request_join(String(found.address), int(found.port), transport(false))
		NetClock.requested_room = true
		get_tree().change_scene_to_file(ARENA)
		if not await until(in_room, "the host's room", 30.0):
			return finish()
		_wire(room())
		check(room().host_name() == "Hal", "in Hal's room (%s)" % room().host_name())
		await until(seated, "a chair", 30.0)
		check(screen().page != null, "the Pavilion page is up")
		if me == "Ann":
			room().quick(0)
		else:
			room().say("gg from Bo")
		await until(func() -> bool: return room().chat.size() >= 2, "both lines of chat", 60.0)
		var words := room().chat.map(func(e: Dictionary) -> String: return String(e.text))
		check(words.has(Room.quick_line(0)) and words.has("gg from Bo"),
			"the chat reached everybody: %s" % ", ".join(words))
		await until(func() -> bool: return room().phase == Room.Phase.RIDING, "the first match", 120.0)
		check(_saw_rule and _unreadied, "the host's live rule change arrived and un-readied this player")
		check(not screen().is_covering(), "the room page is down while the match rides")
		await until(func() -> bool:
			return Array(screen().feed.texts()).any(func(t: String) -> bool: return t.ends_with("Hold the line, lads")),
			"the host's words on the feed mid-match", 30.0)
		check(screen().feed.live, "chat shows on the feed while the match rides: %s" % ", ".join(screen().feed.texts()))
		check(not Array(screen().feed.texts()).any(func(t: String) -> bool: return t.ends_with("gg from Bo")),
			"what was said in the room is not said again on the feed")
		await read_results(1)
		check(room().phase == Room.Phase.OPEN, "back in the room for a rematch")
		await until(func() -> bool: return room().phase == Room.Phase.RIDING, "the rematch", 180.0)
		check(true, "the rematch rides")
		await read_results(2)
		await until(func() -> bool: return boot() != null and boot().stack() != null, "home when the room closes", 120.0)
		await wait(0.5)
		var top := boot().stack().top() as MenuPage
		check(top != null and String(top.key) == "join" and top.note_label.text == Lines.line("misc", "host_fled"),
			"sent home to Join with \"%s\"" % (top.note_label.text if top != null else "?"))
		finish()

	# --- The late joiner: Cy ---

	func _late() -> void:
		var found := await discover()
		if not check(not found.is_empty() and String(found.get("phase", "")) == "riding",
				"found a room on the LAN with a match riding (%s)" % found.get("phase", "?")):
			return finish()
		NetClock.request_join(String(found.address), int(found.port), transport(false))
		NetClock.requested_room = true
		get_tree().change_scene_to_file(ARENA)
		if not await until(in_room, "the host's room", 30.0):
			return finish()
		_wire(room())
		check(room().phase == Room.Phase.RIDING, "the match was already riding")
		await until(func() -> bool: return screen().spectating, "spectating", 20.0)
		check(sim().local_riders.is_empty(), "a late joiner has no horse")
		var view: PlayerView = screen().split.views()[0]
		check(view.rig() is AttractRig, "the cinematic camera")
		await wait(2.0)
		screen().ride_along(1)
		check(screen().riding_along >= 0 and view.rig().rider != null and not (view.rig() is AttractRig),
			"riding along with lane %s" % (RailsPath.lane_name(Hitboxes.lane_of_target(screen().riding_along)) if screen().riding_along >= 0 else "-"))
		await wait(2.0)
		screen().ride_along(-1)
		check(view.rig() is AttractRig, "and back to the cinematic camera")
		await read_results(1)
		await until(seated, "a chair once the match is over", 30.0)
		check(seated() and sim().local_riders[0].target_id() == B2, "seated in the bot's chair")
		await until(func() -> bool: return boot() != null and boot().stack() != null, "shown the door", 120.0)
		await wait(0.5)
		var top := boot().stack().top() as JoinPage
		check(top != null and top.note_label.text == Lines.line("misc", "kicked"),
			"sent to Join with \"%s\"" % (top.note_label.text if top != null else "?"))
		# Back through the Join page's own LAN list, as a player would.
		await until(func() -> bool:
			var page := boot().stack().top() as JoinPage
			return page != null and not page.lan_rooms().is_empty(), "the room on Join's LAN list", 20.0)
		var page := boot().stack().top() as JoinPage
		var b := page.lan_button(String(found.address), int(found.port))
		if not check(b != null, "the room is on the LAN list (%s)" % ", ".join(page.lan_rooms())):
			return finish()
		b.pressed.emit()
		await until(func() -> bool: return arena() != null, "dialling back in", 20.0)
		await until(func() -> bool: return boot() != null and boot().stack() != null, "turned away", 60.0)
		await wait(0.5)
		top = boot().stack().top() as JoinPage
		check(top != null and top.note_label.text == Lines.line("misc", "barred"),
			"barred, and told so: \"%s\"" % (top.note_label.text if top != null else "?"))
		finish()
