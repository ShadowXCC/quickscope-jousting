extends Node
## M27's done-when, driven (docs/DESIGN.md "Online play"): a person in a GRAND TOURNEY, from the
## real menus or from a ticket on the command line, with real processes. See tools/grand_check.sh,
## which brings the service up on Compose and runs these several at a time.
##
## [b]The real game[/b]: from Boot, the Online autoload signs in with the stand-in Steam
## ([code]--fake-steam=N:NAME[/code]) at [code]--service=URL[/code], the GRAND TOURNEY page's own
## buttons, the lobby page, the draw shown while the server starts, Boot's matchmade launch, the
## arena, the mirrored bracket, the Reckonings, the end pages. Or ([code]--ticket=[/code]) straight
## onto a server, as Boot does with --ticket, for a tourney an admin started (M25's test server).
## What the driver adds is hands - READY on each bracket it rides next, and a champion [BotRider]
## off its own rider so a match ends inside a check - and eyes: it prints what it saw.
##
##   --plan=public          FIND A TOURNEY; READY (once --people are in); ride it to the spoils; leave
##   --plan=idle            FIND A TOURNEY and never ready: removed after 60 s
##   --plan=open            OPEN A LOBBY; write its code to --code-file; set the rules (--rules=JSON);
##                          READY once --people are in; ride it to the spoils
##   --plan=join            JOIN BY CODE from --code-file; READY; ride it to the spoils
##   --plan=ticket          --ticket=JWT --host= --port=: onto a server directly; ride it
##   --vanish-at=N          quit without a word as match N (1-based) starts riding with this rider in
##                          it: a dropout who never comes back
##   --leave-when-out       LEAVE as soon as knocked out, rather than spectating to the ceremony
##   --team=2               a 2v2 Grand Tourney (M28): FIND A TOURNEY's Size at 2v2
##   --party=lead|join      a duo (M28): lead opens a party and writes its code to --party-file, join
##                          joins by it; the leader's FIND brings both into one lobby as one team
##   --name=NAME --timeout=SEC

const BOOT := "res://scenes/boot.tscn"
const ARENA := "res://scenes/arena/tournament_grounds.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "GrandCheckDriver"
	get_tree().root.add_child.call_deferred(driver)


class Driver extends Node:
	var me := "Ann"
	var plan := "public"
	var timeout_sec := 1800
	var code_file := ""
	var rules_json := ""
	var people := 2
	var ticket := ""
	var host := "127.0.0.1"
	var port := 47910
	var vanish_at := -1
	var leave_when_out := false
	var team := 1
	var party := ""
	var party_file := ""
	var delay := 0.0
	var jitter := 0.0
	var loss := 0.0
	var stats_path := ""
	var settings_path := ""
	var checks := 0
	var failures := 0
	var _deadline := 0
	var _step := "starting"
	var _rides := 0
	var _last_key := ""
	var _last_digest := ""
	var _printed_finish := false

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		if DisplayServer.get_name() == "headless":
			get_tree().root.size = Vector2i(1280, 800)
		for arg in OS.get_cmdline_user_args():
			var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
			match arg.get_slice("=", 0):
				"--name":
					me = value
				"--plan":
					plan = value
				"--timeout":
					timeout_sec = int(value)
				"--code-file":
					code_file = value
				"--rules":
					rules_json = value
				"--people":
					people = int(value)
				"--ticket":
					ticket = value
				"--host":
					host = value
				"--port":
					port = int(value)
				"--vanish-at":
					vanish_at = int(value)
				"--leave-when-out":
					leave_when_out = true
				"--team":
					team = int(value)
				"--party":
					party = value
				"--party-file":
					party_file = value
				"--link-delay":
					delay = float(value)
				"--link-jitter":
					jitter = float(value)
				"--link-loss":
					loss = float(value)
				"--stats-path":
					stats_path = value
				"--settings-path":
					settings_path = value
		Engine.max_fps = 60
		_deadline = Time.get_ticks_msec() + timeout_sec * 1000
		Online.said.connect(func(line: String) -> void: print("GRAND %s heard: %s" % [me, line]))
		print("GRAND %s plan=%s service=%s" % [me, plan, Online.url])
		if plan == "ticket":
			_join_ticket.call_deferred()
		else:
			get_tree().change_scene_to_file.call_deferred(BOOT)
			_run.call_deferred()

	# --- Reporting ---

	func check(ok: bool, what: String) -> bool:
		checks += 1
		if not ok:
			failures += 1
		print("GRAND %s %s %s" % [me, "ok  " if ok else "FAIL", what])
		return ok

	func finish() -> void:
		print("GRAND %s done: %d checks, %d failures" % [me, checks, failures])
		Online.cancel()
		Online.grand_leave()
		await wait(0.5)
		get_tree().quit(0 if failures == 0 else 1)

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() > _deadline:
			check(false, "timed out at: %s" % _step)
			_deadline = Time.get_ticks_msec() + 600000
			finish()
			return
		_watch()
		_hands()

	func until(cond: Callable, what: String, sec: float) -> bool:
		_step = what
		var end := Time.get_ticks_msec() + int(sec * 1000.0)
		while Time.get_ticks_msec() < end:
			if cond.call():
				return true
			await get_tree().process_frame
		return check(false, "%s within %.0f s" % [what, sec])

	func wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	# --- What there is to look at ---

	func boot() -> Boot:
		return get_tree().current_scene as Boot

	func arena() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func sim() -> MatchSim:
		var a := arena()
		return a.get_node_or_null("MatchSim") as MatchSim if a != null else null

	func room() -> Room:
		var a := arena()
		return a.room() if a != null and a.is_inside_tree() else null

	func mirror() -> GrandDirector:
		var a := arena()
		return a.grand_director() if a != null and a.is_inside_tree() else null

	func top() -> MenuPage:
		var b := boot()
		return b.stack().top() as MenuPage if b != null and b.stack() != null else null

	func screen_top() -> MenuPage:
		var a := arena()
		if a == null or a.room_screen() == null:
			return null
		return a.room_screen().stack.top() as MenuPage

	# --- Eyes: every new state, once ---

	func _watch() -> void:
		var g := mirror()
		if g == null or not g.active or g.tourney == null:
			return
		var d := g.tourney.digest()
		if d != _last_digest:
			_last_digest = d
			print("GRAND %s digest=%s results=%d phase=%s key=%s" % [me, d, g.tourney.results.size(),
				TourneyDirector.Phase.keys()[g.phase], g.key])
		if g.out() and not _printed_finish and g.me >= 0:
			_printed_finish = true
			print("GRAND %s placing=%s" % [me, g.tourney.placing_text_of_player(g.me)])

	# --- Hands ---

	## READY on a bracket this rider rides next; a champion's hands once the match rides.
	func _hands() -> void:
		var g := mirror()
		var s := sim()
		if g == null or not g.active or s == null:
			return
		if g.phase == TourneyDirector.Phase.BRACKET and g.riding_next() and not s.local_riders.is_empty():
			var page := screen_top() as GrandBracketPage
			if page != null and not page.is_queued_for_deletion() and page.get_node_or_null(^"%Ready") == null:
				page.ready_up()
			elif not s.is_ready(s.local_riders[0].target_id()):
				g.ready_up()
		if room() != null and room().phase == Room.Phase.RIDING:
			if g.key != _last_key and g.riding_next():
				_last_key = g.key
				_rides += 1
				print("GRAND %s rides %s (%s), ride %d" % [me, g.key, g.tourney.round_name(g.key), _rides])
				if _rides == vanish_at:
					print("GRAND %s vanishes" % me)
					get_tree().quit(0)
					return
			for rider: Rider in s.local_riders:
				# Fresh hands each ride: between matches the server seats this rider again, and the view
				# builds new keyboard hands that connect after any bot's and would write over its input.
				var old := rider.get_node_or_null("HarnessBot")
				if old != null and old.get_meta(&"ride", "") != g.key:
					rider.remove_child(old)
					old.queue_free()
					old = null
				if old == null:
					var brain := BotRider.new()
					brain.name = "HarnessBot"
					brain.set_meta(&"ride", g.key)
					brain.setup(rider, s, BotDifficulty.from_key("champion"))
					rider.add_child(brain)

	# --- The runs ---

	func _run() -> void:
		if not await until(func() -> bool: return top() != null or (boot() != null and boot().main_menu() != null), "the menus", 60.0):
			return finish()
		await wait(0.5)
		boot().open_page("lists")
		boot().open_page("grand")
		if not await until(func() -> bool: return Online.link == Online.Link.ONLINE or Online.link == Online.Link.FAILED,
				"signed in", 200.0):
			return finish()
		if not check(Online.link == Online.Link.ONLINE, "online (%s)" % Online.link_error):
			return finish()
		await until(func() -> bool: return top() is GrandPage, "the Grand Tourney page", 15.0)
		# The page's own word that a press would take: the service has said hello and the switch is open.
		await until(func() -> bool: return top() is GrandPage and (top() as GrandPage).ready_to_go(), "FIND A TOURNEY lit", 60.0)
		GrandPage.team = team
		if party != "" and not await _pair_up():
			return finish()
		match plan:
			"idle":
				await _idle()
			"open":
				await _open()
			"join":
				await _join_code()
			_:
				await _public()
		finish()

	func lobby_page() -> GrandLobbyPage:
		return top() as GrandLobbyPage

	## A duo (M28): the leader's party code, written for the other, who joins by it.
	func _pair_up() -> bool:
		if party == "lead":
			Online.party_open()
			if not await until(func() -> bool: return String(Online.party.get("code", "")) != "", "a party code", 20.0):
				return false
			var f := FileAccess.open(party_file, FileAccess.WRITE)
			f.store_string(String(Online.party.code))
			f.close()
		else:
			if not await until(func() -> bool: return FileAccess.file_exists(party_file) and FileAccess.get_file_as_string(party_file) != "",
					"the leader's party code", 120.0):
				return false
			Online.party_join(FileAccess.get_file_as_string(party_file).strip_edges())
		if not await until(func() -> bool: return Online.in_party(), "a pair", 120.0):
			return false
		print("GRAND %s in a party with %s, riding %s" % [me, Online.party_partner().get("name", "?"), Online.party_seat()])
		return true

	func _public() -> void:
		# A duo's second waits: the leader's FIND brings both into one lobby (M28).
		if party != "join":
			(top() as GrandPage).find()
		if not await until(func() -> bool: return lobby_page() != null, "the lobby page", 120.0):
			return
		check(String(Online.lobby.get("kind", "")) == "public", "a public lobby")
		if team == 2:
			check(int(Online.lobby.get("team", 1)) == 2, "a 2v2 lobby")
		# Ready only once everyone the check means to be here is: two ready people start a lobby at once.
		if not await until(func() -> bool: return (Online.lobby.get("members", []) as Array).size() >= people,
				"%d people in the lobby" % people, 240.0):
			return
		await wait(1.0)
		lobby_page().toggle_ready()
		await _through()

	func _idle() -> void:
		(top() as GrandPage).find()
		if not await until(func() -> bool: return lobby_page() != null, "the lobby page", 20.0):
			return
		# A holder, not a String: a lambda captures a local by value, so assigning one inside it is lost.
		var said := {"line": ""}
		Online.said.connect(func(line: String) -> void: said["line"] = line)
		if not await until(func() -> bool: return Online.lobby.is_empty(), "removed from the lobby", 200.0):
			return
		await wait(0.5)
		print("GRAND %s removed: %s" % [me, said.line])
		check(said.line == "Removed: not ready in time.", "told \"Removed: not ready in time.\" (%s)" % said.line)
		check(top() is GrandPage, "back on the Grand Tourney page")

	func _open() -> void:
		(top() as GrandPage).open_lobby()
		if not await until(func() -> bool: return lobby_page() != null and String(Online.lobby.get("code", "")) != "",
				"a private lobby with a code", 20.0):
			return
		var code := String(Online.lobby.code)
		print("GRAND %s code=%s" % [me, code])
		check(bool(Online.lobby.get("lead", false)), "the leader")
		if code_file != "":
			var f := FileAccess.open(code_file, FileAccess.WRITE)
			f.store_string(code)
			f.close()
		if rules_json != "":
			var r: Variant = JSON.parse_string(rules_json)
			if r is Dictionary:
				Online.grand_rules(r as Dictionary)
				await until(func() -> bool:
					var now: Dictionary = Online.lobby.get("rules", {})
					for k: Variant in r:
						if str(now.get(k, "")) != str((r as Dictionary)[k]):
							return false
					return true, "the rules set", 15.0)
		if not await until(func() -> bool: return (Online.lobby.get("members", []) as Array).size() >= people,
				"%d people in" % people, 240.0):
			return
		await wait(1.0)
		lobby_page().toggle_ready()
		await _through()

	func _join_code() -> void:
		if not await until(func() -> bool: return FileAccess.file_exists(code_file) and FileAccess.get_file_as_string(code_file) != "",
				"the leader's code", 120.0):
			return
		var code := FileAccess.get_file_as_string(code_file).strip_edges()
		(top() as GrandPage).join_code(code)
		if not await until(func() -> bool: return lobby_page() != null, "the lobby by code %s" % code, 20.0):
			return
		check(String(Online.lobby.get("kind", "")) == "private", "a private lobby, joined by its code")
		check(not bool(Online.lobby.get("lead", true)), "not the leader")
		await wait(1.0)
		lobby_page().toggle_ready()
		await _through()

	## Ready: the draw over the menus while the server starts, then the server, then the tourney.
	func _through() -> void:
		if not await until(func() -> bool: return not Online.grand_draw.is_empty(), "the draw", 400.0):
			return
		var t := Online.grand_tourney()
		print("GRAND %s draw=%s people=%d teams=%d" % [me, t.digest() if t != null else "?", t.config.online if t != null else 0,
			t.config.teams if t != null else 0])
		if t != null and team == 2:
			var e := t.entrant_of(t.player_of(Online.steam_id))
			print("GRAND %s team=%s" % [me, t.name_of(e) if e >= 0 else "?"])
			check(t.config.teams == 2 and e >= 0, "a 2v2 draw, with this player in a team (%s)" % (t.name_of(e) if e >= 0 else "?"))
		check(top() is TourneyDrawPage, "the draw shown over the menus while the server starts")
		await _ride_tourney(t)

	func _join_ticket() -> void:
		var claims := JoinTicket.peek(ticket)
		# Never the player's own save: Boot reads these for the other plans, and this one skips Boot.
		# Without them a run wrote its matches into the real progression.json (found at M27).
		NetClock.requested_stats_path = stats_path if stats_path != "" else "user://tests/grand_%s.stats.json" % me
		NetClock.requested_settings_path = settings_path if settings_path != "" else "user://tests/grand_%s.settings.json" % me
		NetClock.requested_names = [me]
		NetClock.requested_devices = [{"kind": InputDevice.Kind.KEYBOARD, "pad": -1}]
		NetClock.requested_volume = 0.0
		NetClock.requested_audio_log = true
		NetClock.migration_enabled = false
		var enet := ENetTransport.new()
		var transport: NetTransport = enet if delay <= 0.0 and loss <= 0.0 \
			else DebugLatencyTransport.wrapping(enet, delay, jitter, loss, 27 + me.hash() % 7919)
		NetClock.request_join(host, port, transport)
		NetClock.requested_ticket = ticket
		NetClock.player_token = JoinTicket.seat_token(String(claims.get("mid", "")), String(claims.get("sub", "")))
		NetClock.requested_room = true
		NetClock.requested_mode = "join"
		get_tree().change_scene_to_file(ARENA)
		await wait(0.5)
		await _ride_tourney(null)
		finish()

	## On the server: the bracket mirrored, every match ridden or watched, the end pages, The Lists.
	func _ride_tourney(drawn: Tourney) -> void:
		if not await until(func() -> bool: return mirror() != null and mirror().active, "the tourney server's word", 300.0):
			return
		var g := mirror()
		check(g.me >= 0, "in the tourney as player %d" % g.me)
		if drawn != null:
			# The server drew it again from its orders: the same bracket the menus showed.
			var same := Tourney.from_wire(drawn.to_dict())
			check(JSON.stringify([same.entrants, same.slots]) == JSON.stringify([g.tourney.entrants, g.tourney.slots]),
				"the server's draw is the one shown while it started")
		if leave_when_out:
			if not await until(func() -> bool: return mirror() == null or mirror().out(), "knocked out", float(timeout_sec)):
				return
			await wait(2.0)
			print("GRAND %s leaves when out: %s" % [me, mirror().tourney.placing_text_of_player(mirror().me)])
			mirror().leave_tourney()
			await until(func() -> bool: return boot() != null, "home", 60.0)
			return
		if not await until(func() -> bool: return mirror() != null and mirror().phase == TourneyDirector.Phase.END,
				"the end", float(timeout_sec)):
			return
		print("GRAND %s final digest=%s" % [me, mirror().tourney.digest()])
		print("GRAND %s champion=%s" % [me, mirror().tourney.name_of(mirror().tourney.champion())])
		# The Reckoning gives way; then the final bracket, YOUR ROAD, the ceremony and the spoils.
		var seen := {}
		while boot() == null:
			var page := screen_top()
			var name: String = "none" if page == null else String((page.get_script() as Script).get_global_name())
			if not seen.has(name):
				seen[name] = true
				print("GRAND %s page %s" % [me, name])
			var a := arena()
			if a != null and a.room_screen() != null and a.room_screen().results_page != null \
					and is_instance_valid(a.room_screen().results_page):
				a.room_screen().results_page.press_onward()
			elif page is TourneyPage:
				if page is TourneySpoilsPage:
					for line in (page as TourneySpoilsPage).lines:
						print("GRAND %s spoils: %s" % [me, line])
				(page as TourneyPage).press_on()
			elif g._ceremony != null:
				g._ceremony._end()
			await wait(1.0)
			if Time.get_ticks_msec() > _deadline:
				return
		check(seen.has("TourneyRoadPage") and seen.has("TourneySpoilsPage"), "your road and the spoils (%s)" % ", ".join(seen.keys()))
		await until(func() -> bool: return top() != null, "home", 30.0)
		print("GRAND %s home on %s" % [me, top().key if top() != null else "?"])
