extends Node
## Photographs the pages a player meets on a dedicated server (M24, docs/UI_FLOW.md §4.13 "Built at
## M24"), in the real game at 1280x800: the Pavilion and its chat, the feed when the other player
## drops and a knight rides for them, RECONNECTING… when the server dies, the Reckoning with
## "Odo forfeits.", and The Lists with each way a match ends early. A dev tool: it asserts nothing.
##
##   tools/dedicated_shots.sh              # into /tmp/quickscope-dedicated-shots
##
## This window is Wrenfield. The driver starts the server (headless, --dedicated, from this
## project) and the other player (tests/net/dedicated_check.tscn, headless) as child processes,
## mints their tickets with [JoinTicket], and kills them when a picture needs it. Look at every
## picture: the checks can all pass on a page that looks wrong.

const BOOT := "res://scenes/boot.tscn"
const ARENA := "res://scenes/arena/tournament_grounds.tscn"
const PORT := 47970
const WREN := "76561190000000007"
const ODO := "76561190000000008"


func _ready() -> void:
	var driver := Driver.new()
	driver.name = "DedicatedShotsDriver"
	get_tree().root.add_child.call_deferred(driver)
	get_tree().change_scene_to_file.call_deferred(BOOT)


class Driver extends Node:
	var out := "/tmp/quickscope-dedicated-shots"
	var tmp := "/tmp"
	var _count := 0
	var _key := JoinTicket.new_key()
	var _build := String(ProjectSettings.get_setting("application/config/version", ""))
	var _children: Array[int] = []
	var _match := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--out="):
				out = arg.split("=", true, 1)[1]
			elif arg.begins_with("--tmp="):
				tmp = arg.split("=", true, 1)[1]
		DirAccess.make_dir_recursive_absolute(out)
		# Short, so the void is a few seconds away rather than a minute.
		TournamentGrounds.reconnect_window = 8.0
		_run()

	func _exit_tree() -> void:
		for pid in _children:
			OS.kill(pid)

	# --- Plumbing ---

	func _wait(sec: float) -> void:
		await get_tree().create_timer(sec, true, false, true).timeout

	func _until(cond: Callable, what: String, sec: float) -> bool:
		var stop := Time.get_ticks_msec() + int(sec * 1000.0)
		while not cond.call():
			if Time.get_ticks_msec() > stop:
				print("[shot] gave up waiting for %s" % what)
				return false
			await get_tree().process_frame
		return true

	func _shot(name: String) -> void:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		_count += 1
		var path := "%s/%02d-%s.png" % [out, _count, name]
		image.save_png(path)
		print("[shot] %s" % path.get_file())

	func _boot() -> Boot:
		return get_tree().current_scene as Boot

	func _arena() -> TournamentGrounds:
		return get_tree().current_scene as TournamentGrounds

	func _screen() -> RoomScreen:
		return _arena().room_screen() if _arena() != null else null

	func _room() -> Room:
		return _arena().room() if _arena() != null else null

	## The Pavilion up, with this player's chair and both players in it.
	func _pavilion_full() -> bool:
		if _screen() == null or _screen().page == null or _room() == null:
			return false
		return _screen().page.find_child("Seat0", true, false) != null and _room().members.size() >= 2

	func _feed_has(text: String) -> bool:
		return _screen() != null and Array(_screen().feed.texts()).any(func(t: String) -> bool: return t.contains(text))

	func _home() -> bool:
		return _boot() != null and _boot().stack() != null and _boot().stack().top() != null

	func _godot(args: PackedStringArray) -> int:
		var all := PackedStringArray(["--path", ProjectSettings.globalize_path("res://"), "--headless"])
		all.append_array(args)
		var pid := OS.create_process(OS.get_executable_path(), all)
		_children.append(pid)
		return pid

	func _kill(pid: int) -> void:
		OS.kill(pid)
		_children.erase(pid)

	func _ticket(account: String, persona: String, key := PackedByteArray()) -> String:
		var c := JoinTicket.claims_for("m-shots-%d" % _match, account, persona,
			int(Time.get_unix_time_from_system()), _build)
		return JoinTicket.mint(_key if key.is_empty() else key, c)

	## A server for match number [member _match], with [param extra] over the orders.
	func _server(mode: String, extra := {}) -> int:
		_match += 1
		var orders := {"match": "m-shots-%d" % _match, "mode": mode, "team": 1,
			"seats": [{"account": WREN, "target": 0}, {"account": ODO, "target": 2}],
			"port": PORT, "wins": 9, "linger_sec": 3, "ticket_key": JoinTicket.key_text(_key)}
		orders.merge(extra, true)
		var path := "%s/orders-%d.json" % [tmp, _match]
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify(orders))
		f.close()
		var pid := _godot(PackedStringArray(["--", "--dedicated", "--orders=%s" % path, "--port=%d" % PORT]))
		await _wait(2.5)
		return pid

	## The other player, headless: tests/net/dedicated_check.tscn riding Odo's chair.
	func _odo(args: Array, account := ODO) -> int:
		var all := PackedStringArray(["res://tests/net/dedicated_check.tscn", "--", "--name=Odo",
			"--ticket=%s" % _ticket(account, "Odo"), "--port=%d" % PORT, "--delay=0", "--jitter=0",
			"--loss=0", "--no-discord", "--no-steam", "--mute", "--timeout=300",
			"--stats-path=%s/odo-%d.json" % [tmp, _match], "--settings-path=%s/odo-set.json" % tmp])
		for a: String in args:
			all.append(a)
		return _godot(all)

	## Wrenfield joins on [param ticket], the way Boot._join does with --ticket.
	func _join(ticket: String) -> void:
		var claims := JoinTicket.peek(ticket)
		NetClock.migration_enabled = false
		NetClock.requested_names = ["Ser Wrenfield"]
		NetClock.requested_titles = ["The Unhorsed"]
		NetClock.requested_devices = [{"kind": InputDevice.Kind.KEYBOARD, "pad": -1}]
		NetClock.requested_stats_path = "%s/wren-stats.json" % tmp
		NetClock.requested_settings_path = "%s/wren-settings.json" % tmp
		NetClock.request_join("127.0.0.1", PORT, ENetTransport.new())
		NetClock.requested_ticket = ticket
		NetClock.player_token = JoinTicket.seat_token(String(claims.get("mid", "")), String(claims.get("sub", "")))
		NetClock.requested_room = true
		NetClock.requested_mode = "join"
		get_tree().change_scene_to_file(ARENA)
		await _wait(0.5)

	# --- The pictures ---

	func _run() -> void:
		await _until(func() -> bool: return _boot() != null and _boot().stack() != null, "the menus", 30.0)
		await _wait(1.0)
		await _casual()
		await _ranked()
		await _no_show()
		await _refused()
		await _elsewhere()
		print("[shot] done: %d" % _count)
		get_tree().quit()

	## The Pavilion, the drop and the knight on the feed, then the server dies.
	func _casual() -> void:
		var server := await _server("casual", {"ready_sec": 10, "return_sec": 10})
		var odo := _odo(["--expect=away", "--ready-after=-1", "--hold-fire"])
		await _wait(1.5)
		await _join(_ticket(WREN, "Wrenfield"))
		await _until(_pavilion_full, "the Pavilion", 30.0)
		await _wait(1.0)
		await _shot("pavilion")
		_screen().page._open_chat()
		await _wait(0.6)
		await _shot("pavilion-chat")
		_screen().stack.pop()
		await _wait(0.3)
		var sim := _arena().get_node("MatchSim") as MatchSim
		sim.set_local_ready(true, 0)
		await _wait(1.0)
		await _shot("pavilion-ready")
		await _until(func() -> bool: return _room().phase == Room.Phase.COUNTDOWN, "the ready cap", 20.0)
		await _wait(0.4)
		await _shot("pavilion-countdown")
		await _until(func() -> bool: return _room().phase == Room.Phase.RIDING, "the match", 20.0)
		await _wait(4.0)
		_kill(odo)
		await _until(func() -> bool: return _feed_has("dropped"), "the drop on the feed", 20.0)
		await _wait(0.5)
		await _shot("feed-dropped")
		await _until(func() -> bool: return _feed_has("A knight rides for"), "the knight on the feed", 30.0)
		await _wait(0.5)
		await _shot("feed-knight")
		_kill(server)
		await _until(func() -> bool: return _arena() != null and _arena()._reconnecting, "the server going", 30.0)
		await _wait(1.0)
		await _shot("reconnecting")
		await _until(_home, "home", 30.0)
		await _wait(1.0)
		await _shot("lists-server-lost")

	## A ranked forfeit, and its Reckoning.
	func _ranked() -> void:
		var server := await _server("ranked", {"ready_sec": 5, "return_sec": 8})
		var odo := _odo(["--expect=away", "--ready-after=-1", "--hold-fire"])
		await _wait(1.5)
		await _join(_ticket(WREN, "Wrenfield"))
		await _until(func() -> bool: return _room() != null and _room().phase == Room.Phase.RIDING, "the match", 40.0)
		await _wait(3.0)
		_kill(odo)
		await _until(func() -> bool: return _screen() != null and _screen().results_page != null, "the Reckoning", 60.0)
		await _wait(1.2)
		await _shot("results-forfeit")
		_screen().results_page.main_menu.emit()
		# MAIN MENU lands on the main menu itself, which is no page on the stack.
		await _until(func() -> bool: return _boot() != null and _boot().stack() != null, "home", 20.0)
		await _wait(1.0)
		_kill(server)

	func _no_show() -> void:
		var server := await _server("ranked", {"join_sec": 6})
		await _join(_ticket(WREN, "Wrenfield"))
		await _until(_home, "home", 30.0)
		await _wait(1.0)
		await _shot("lists-no-show")
		_kill(server)

	func _refused() -> void:
		var server := await _server("casual")
		await _join(_ticket(WREN, "Wrenfield", JoinTicket.new_key()))
		await _until(_home, "home", 30.0)
		await _wait(1.0)
		await _shot("lists-ticket-refused")
		_kill(server)

	func _elsewhere() -> void:
		var server := await _server("casual", {"ready_sec": 600})
		await _join(_ticket(WREN, "Wrenfield"))
		await _until(func() -> bool: return _screen() != null and _screen().page != null, "the Pavilion", 30.0)
		await _wait(1.0)
		# Wrenfield again, from another machine.
		var twin := _odo(["--expect=away", "--ready-after=-1"], WREN)
		await _until(_home, "home", 30.0)
		await _wait(1.0)
		await _shot("lists-signed-in-elsewhere")
		_kill(twin)
		_kill(server)
