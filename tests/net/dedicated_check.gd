extends Node
## M24's done-when, driven (docs/DESIGN.md "Online play"): a player on a dedicated server, over a bad
## link, with real processes. See tools/dedicated_check.sh, which starts the server and these.
##
## [b]The real arena, the real room, the real pages[/b], joined the way the command line joins with
## [code]--ticket[/code] (Boot._join): the ticket presented, the seat token read off it, migration
## off. What the driver adds is hands: a champion [BotRider] hung off the player's own rider once
## the match rides, as tests/net/room_check.gd does, so a match ends inside a check.
##
##   --expect=complete      ride to the results; print their digest; leave by the results page
##   --expect=refused       the ticket is turned away with --line, and no chair was ever held
##   --expect=notice        the server voids the match; sent home with --line
##   --expect=lost          the server dies; sent home with "Server lost. Match void."
##   --expect=away          ride until killed by the harness (tools/dedicated_check.sh SIGKILLs it)
##   --expect=replaced      ride until the same account signs in elsewhere; sent home with --line
##   --target=N             the chair the orders give this account, checked on arrival
##   --ready-after=SEC      press READY this long after sitting down; -1 never (the ready cap)
##   --blip-at=SEC          drop the link this long into the match, in process, and dial back
##   --hold-fire            ride without shooting: an absent opponent is a sitting duck, and a
##                          section about what happens after 60 s needs the match to last that long
##   --fire-after=SEC       hold fire until this long after the server says somebody came back
##   --note=TEXT            complete: the line the results must carry ("Ann forfeits.")
##   --line=TEXT            refused / notice: the line expected on The Lists

const ARENA := "res://scenes/arena/tournament_grounds.tscn"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "DedicatedCheckDriver"
	get_tree().root.add_child.call_deferred(driver)


class Driver extends Node:
	var me := "Ann"
	var ticket := ""
	var port := 47960
	## Where the server is: this machine for the M24 check, a container group's public IP on Azure (M25).
	var host := "127.0.0.1"
	var delay := 40.0
	var jitter := 8.0
	var loss := 5.0
	var seed := 20261119
	var timeout_sec := 300
	var expect := "complete"
	var want_target := -1
	var ready_after := 0.0
	var blip_at := -1.0
	var note := ""
	var line := ""
	var hold_fire := false
	var fire_after := -1.0
	var _back_msec := -1
	var checks := 0
	var failures := 0
	var _deadline := 0
	var _step := "starting"
	var _seated_msec := -1
	var _riding_msec := -1
	var _blipped := false
	var _ever_seated := false

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		if DisplayServer.get_name() == "headless":
			get_tree().root.size = Vector2i(1280, 800)
		var stats := ""
		var settings := ""
		for arg in OS.get_cmdline_user_args():
			var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
			if arg.begins_with("--name="):
				me = value
			elif arg.begins_with("--ticket="):
				ticket = value
			elif arg.begins_with("--port="):
				port = int(value)
			elif arg.begins_with("--host="):
				host = value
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
			elif arg.begins_with("--expect="):
				expect = value
			elif arg.begins_with("--target="):
				want_target = int(value)
			elif arg.begins_with("--ready-after="):
				ready_after = float(value)
			elif arg.begins_with("--blip-at="):
				blip_at = float(value)
			elif arg == "--hold-fire":
				hold_fire = true
			elif arg.begins_with("--fire-after="):
				fire_after = float(value)
				hold_fire = true
			elif arg.begins_with("--note="):
				note = value
			elif arg.begins_with("--line="):
				line = value
			elif arg.begins_with("--reconnect-window="):
				TournamentGrounds.reconnect_window = float(value)
			elif arg.begins_with("--stats-path="):
				stats = value
			elif arg.begins_with("--settings-path="):
				settings = value
		Engine.max_fps = 60
		NetClock.requested_names = [me]
		NetClock.requested_devices = [{"kind": InputDevice.Kind.KEYBOARD, "pad": -1}]
		NetClock.requested_volume = 0.0
		NetClock.requested_audio_log = true
		NetClock.requested_stats_path = stats
		NetClock.requested_settings_path = settings
		_deadline = Time.get_ticks_msec() + timeout_sec * 1000
		print("DEDI %s (%s): %.0f ms rtt, %.0f ms jitter, %.0f%% loss" % [me, expect, delay * 2.0, jitter, loss])
		_join()

	# --- Reporting ---

	func check(ok: bool, what: String) -> bool:
		checks += 1
		print("DEDI %s %s: %s" % ["ok  " if ok else "FAIL", me, what])
		if not ok:
			failures += 1
		return ok

	func finish() -> void:
		print("DEDI %s checks=%d failures=%d" % [me, checks, failures])
		print("DEDI %s %s" % [me.to_upper(), "PASS" if failures == 0 and checks > 0 else "FAIL"])
		NetClock.close()
		get_tree().quit(0 if failures == 0 else 1)

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() > _deadline:
			check(false, "timed out: %s" % _step)
			finish()
			return
		if seated() and not _ever_seated:
			_ever_seated = true
			_seated_msec = Time.get_ticks_msec()
		_keep_ready()
		_ride_bots()
		_blip()

	func until(cond: Callable, what: String, sec: float) -> bool:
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

	func seated() -> bool:
		return sim() != null and not sim().local_riders.is_empty()

	func riding() -> bool:
		return room() != null and room().active and room().phase == Room.Phase.RIDING

	func home_with(text: String) -> bool:
		if boot() == null or boot().stack() == null:
			return false
		var top := boot().stack().top() as MenuPage
		return top != null and top.note_label != null and top.note_label.text == text

	func home_note() -> String:
		if boot() == null or boot().stack() == null:
			return "?"
		var top := boot().stack().top() as MenuPage
		return top.note_label.text if top != null and top.note_label != null else "?"

	# --- Hands ---

	func _keep_ready() -> void:
		if not seated() or room() == null or room().phase != Room.Phase.OPEN or ready_after < 0.0:
			return
		if (Time.get_ticks_msec() - _seated_msec) / 1000.0 < ready_after:
			return
		for slot in sim().local_riders.size():
			if not sim().is_ready(sim().local_riders[slot].target_id()):
				sim().set_local_ready(true, slot)

	func _ride_bots() -> void:
		if not riding() or not seated():
			return
		if _riding_msec < 0:
			_riding_msec = Time.get_ticks_msec()
		if hold_fire:
			# Fire again once the other player has been back a while, if asked: the room says so.
			if fire_after >= 0.0 and _back_msec < 0 and room() != null \
					and room().chat.any(func(e: Dictionary) -> bool: return String(e.text).ends_with(" is back.")):
				_back_msec = Time.get_ticks_msec()
			if _back_msec < 0 or (Time.get_ticks_msec() - _back_msec) / 1000.0 < fire_after:
				return
		for rider: Rider in sim().local_riders:
			if rider.get_node_or_null("HarnessBot") == null:
				var brain := BotRider.new()
				brain.name = "HarnessBot"
				brain.setup(rider, sim(), BotDifficulty.from_key("champion"))
				rider.add_child(brain)

	## The link drops, in process: what a Wi-Fi blip does. NetClock hears the server go exactly as it
	## would from ENet, and the arena dials back on the same ticket.
	func _blip() -> void:
		if _blipped or blip_at < 0.0 or _riding_msec < 0 or not NetClock.is_up:
			return
		if (Time.get_ticks_msec() - _riding_msec) / 1000.0 < blip_at:
			return
		_blipped = true
		print("DEDI %s drops the link" % me)
		NetClock._on_server_disconnected()

	func transport() -> NetTransport:
		var enet := ENetTransport.new()
		if delay <= 0.0 and jitter <= 0.0 and loss <= 0.0:
			return enet
		return DebugLatencyTransport.wrapping(enet, delay, jitter, loss, seed + me.hash() % 7919)

	# --- The run ---

	func _join() -> void:
		# As Boot._join does with --ticket.
		var claims := JoinTicket.peek(ticket)
		NetClock.migration_enabled = false
		NetClock.request_join(host, port, transport())
		NetClock.requested_ticket = ticket
		NetClock.player_token = JoinTicket.seat_token(String(claims.get("mid", "")), String(claims.get("sub", "")))
		NetClock.requested_room = true
		NetClock.requested_mode = "join"
		get_tree().change_scene_to_file(ARENA)
		await wait(0.5)
		match expect:
			"refused":
				await _refused()
			"notice":
				await _notice()
			"lost":
				await _lost()
			"away":
				await _away()
			"replaced":
				await _replaced()
			_:
				await _complete()
		finish()

	func _arrive() -> bool:
		if not await until(seated, "a chair", 60.0):
			return false
		var target := sim().local_riders[0].target_id()
		print("DEDI %s sits in %d" % [me, target])
		if want_target >= 0:
			check(target == want_target, "seated where the orders say: chair %d (%d)" % [want_target, target])
		check(not sim().seats.holds(1, target) and sim().seats.seats_of(1).is_empty(),
			"the server takes no chair")
		return true

	func _complete() -> void:
		if not await _arrive():
			return
		# The chair can be granted a moment before the room's state arrives: over the internet (M25's
		# Azure check) one client read an empty mode here, then rode the match to its end.
		await until(func() -> bool: return room() != null and room().mode != "", "the room's state", 10.0)
		check(room() != null and room().matchmade and room().mode != "", "a %s room on a dedicated server" % room().mode)
		# Only before the match: a player coming back mid-match has no Pavilion to read.
		if room().phase != Room.Phase.RIDING:
			await _pavilion()
		if not await until(riding, "the match", 120.0):
			return
		if blip_at >= 0.0:
			var target := sim().local_riders[0].target_id()
			await until(func() -> bool: return _blipped, "the blip", blip_at + 30.0)
			await until(func() -> bool: return NetClock.is_up and seated(), "back on the server", 60.0)
			check(seated() and sim().local_riders[0].target_id() == target,
				"back in the same chair after the blip (%d)" % (sim().local_riders[0].target_id() if seated() else -1))
		if not await until(func() -> bool: return screen() != null and screen().results_page != null,
				"the results page", float(timeout_sec)):
			return
		var data := room().results
		print("DEDI %s results=%s" % [me, Room.results_digest(data)])
		var page := screen().results_page
		check(page.matchmade, "the results page is a matchmade one")
		if note != "":
			check(String(data.get("note", "")) == note, "the results say \"%s\" (\"%s\")" % [note, data.get("note", "")])
		_no_migration()
		page.main_menu.emit()
		await until(func() -> bool: return boot() != null, "home", 30.0)

	## The Pavilion on a dedicated server shows the chair the orders gave, as text: the server refuses
	## a move, so there is nothing to choose.
	func _pavilion() -> void:
		# Found by name: a label is not a row the focus walks, so row_named cannot see it. And only a
		# live one: a rebuilt page's old rows wait to be freed under the same name, and the first
		# build can come before the chair does ("on the bench").
		var found := func() -> Label:
			if screen() == null or screen().page == null:
				return null
			for n: Node in screen().page.find_children("Seat0*", "Label", true, false):
				if not n.is_queued_for_deletion() and (n as Label).text.contains("Lane"):
					return n as Label
			return null
		await until(func() -> bool: return found.call() != null or riding(), "the Pavilion's chair", 30.0)
		if riding() and found.call() == null:
			return
		var seat: Label = found.call()
		check(seat != null, "the Pavilion shows the chair the orders gave, not a choice (%s)" % (seat.text if seat != null else "none"))
		check(screen().page.find_children("Seat0*", "Button", true, false).is_empty(), "and offers no other")

	func _refused() -> void:
		await until(func() -> bool: return boot() != null and boot().stack() != null, "sent home", 60.0)
		await wait(0.5)
		check(not _ever_seated, "never held a chair")
		check(home_with(line), "sent home with \"%s\" (\"%s\")" % [line, home_note()])

	func _notice() -> void:
		await until(func() -> bool: return boot() != null and boot().stack() != null, "sent home", float(timeout_sec))
		await wait(0.5)
		check(home_with(line), "sent home with \"%s\" (\"%s\")" % [line, home_note()])

	func _lost() -> void:
		if not await _arrive():
			return
		if not await until(riding, "the match", 120.0):
			return
		await until(func() -> bool: return arena() != null and arena()._reconnecting, "the server going", float(timeout_sec))
		check(true, "the link went, and the arena is dialling back")
		_no_migration()
		await until(func() -> bool: return boot() != null and boot().stack() != null, "sent home", float(timeout_sec))
		await wait(0.5)
		var want := Lines.line("online", "server_lost")
		check(home_with(want), "sent home with \"%s\" (\"%s\")" % [want, home_note()])

	func _away() -> void:
		if not await _arrive():
			return
		await until(riding, "the match", 120.0)
		print("DEDI %s rides, waiting to be killed" % me)
		await until(func() -> bool: return false, "the end", float(timeout_sec))

	func _replaced() -> void:
		if not await _arrive():
			return
		await until(riding, "the match", 120.0)
		print("DEDI %s rides, waiting to be signed in elsewhere" % me)
		await until(func() -> bool: return boot() != null and boot().stack() != null, "sent home", float(timeout_sec))
		await wait(0.5)
		check(home_with(line), "sent home with \"%s\" (\"%s\")" % [line, home_note()])
		check(not NetClock.reconnect_armed and not NetClock.is_up, "not dialling back")

	func _no_migration() -> void:
		var m := sim().migration if sim() != null else null
		check(m != null and m.order.is_empty() and not NetClock.migration_armed,
			"no succession order was sent (%s)" % (m.describe_order() if m != null else "?"))
