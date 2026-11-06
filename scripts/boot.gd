extends Node3D
## Entry point and launcher.
##
## Still reports what it came up on, as it did in M0 - the renderer decision in
## docs/DESIGN.md is only worth anything if it stays a checkable claim on every
## target. On top of that it now starts a session, by key or by command line,
## and hands over to the arena.
##
## There is no lobby yet; that is M4. Until then the command line is the
## interface the test harness uses and the keys are the interface a person uses:
##
##   --host                  listen
##   --solo                  listen, and fill the other lane with a target
##   --join=ADDRESS          dial a host, default 127.0.0.1
##   --port=N                default 47910
##   --delay=MS              one-way debug link delay, each end
##   --jitter=MS             extra random delay, 0..MS
##   --loss=PCT              unreliable-packet loss, percent
##   --seed=N                make that loss reproducible
##   --ammo=MODE             supply rule: fixed (default), carry, strict
##   --rounds=N              rounds a pass starts with, under --ammo=fixed
##
## Example, two local instances on an 80 ms round trip with 5% loss - which is
## the M1 done-when condition, so it is spelled out here:
##
##   tools/godot.sh -- --host --delay=40 --loss=5
##   tools/godot.sh -- --join --delay=40 --loss=5
##
## And to tune the quickscope on one machine, which is what M2 needs most:
##
##   tools/godot.sh -- --solo

const ARENA := "res://scenes/arena/tournament_grounds.tscn"

@onready var _label: Label = $UI/Label

var _port := NetTransport.DEFAULT_PORT
var _join_address := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _practice := false
## The match rules the host will play under. The lobby (M4) replaces this; until
## then the command line is the only way to pick anything but the default.
var _rules := MatchRules.new()
var _status := "H to host · S for solo practice · J to join 127.0.0.1 · Esc to quit"
var _busy := false


func _ready() -> void:
	NetClock.session_failed.connect(_on_session_failed)

	var auto := _parse_args()
	_refresh()
	print("\n".join(_report()))

	if auto == "":
		return
	# Out of _ready's call stack before changing scenes. The tree is still
	# building this one, and swapping it from in here is what Godot refuses
	# with "parent node is busy adding/removing children".
	await get_tree().process_frame
	if auto == "host":
		_host()
	else:
		_join(_join_address)



func _parse_args() -> String:
	var auto := ""
	for arg in OS.get_cmdline_user_args():
		if arg == "--host":
			auto = "host"
		elif arg == "--solo":
			auto = "host"
			_practice = true
		elif arg == "--join":
			auto = "join"
		elif arg.begins_with("--join="):
			auto = "join"
			_join_address = arg.split("=", true, 1)[1]
		elif arg.begins_with("--port="):
			_port = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--delay="):
			_delay_ms = float(arg.split("=", true, 1)[1])
		elif arg.begins_with("--jitter="):
			_jitter_ms = float(arg.split("=", true, 1)[1])
		elif arg.begins_with("--loss="):
			_loss_pct = float(arg.split("=", true, 1)[1])
		elif arg.begins_with("--seed="):
			_seed = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--ammo="):
			var key := arg.split("=", true, 1)[1]
			var mode := MatchRules.mode_from_key(key)
			if mode < 0:
				# Named rather than ignored: silently playing a rule nobody asked
				# for is how a playtest ends up measuring the wrong game.
				push_error("[boot] unknown --ammo=%s; expected one of %s" % [
					key, ", ".join(MatchRules.MODE_KEYS.keys())])
			else:
				_rules.ammo_mode = mode as MatchRules.AmmoMode
		elif arg.begins_with("--rounds="):
			_rules.rounds_per_pass = int(arg.split("=", true, 1)[1])
	return auto


## Plain ENet unless the link was asked to be made worse, in which case the
## debug wrapper goes in front of it. Both ends have to be started the same way;
## each contributes its own one-way delay to the round trip.
func build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, _seed)


## Records what to connect as and hands over to the arena, which connects once
## its riders are in the tree. See [method NetClock.request_host] for why the
## order matters.
func _host() -> void:
	if _busy:
		return
	_busy = true
	_set_status("hosting %son port %d…" % ["practice " if _practice else "", _port])
	NetClock.request_host(_port, 4, build_transport(), _practice, _rules)
	get_tree().change_scene_to_file(ARENA)


func _join(address: String) -> void:
	if _busy:
		return
	_busy = true
	_set_status("joining %s:%d…" % [address, _port])
	NetClock.request_join(address, _port, build_transport())
	get_tree().change_scene_to_file(ARENA)


func _on_session_failed(reason: String) -> void:
	_busy = false
	_set_status("failed: %s" % reason)


func _set_status(text: String) -> void:
	_status = text
	_refresh()


func _refresh() -> void:
	if _label != null:
		_label.text = "\n".join(_report())


func _report() -> PackedStringArray:
	var lines := PackedStringArray([
		"%s v%s" % [
			ProjectSettings.get_setting("application/config/name", "?"),
			ProjectSettings.get_setting("application/config/version", "?"),
		],
		"M3 — round and pass flow, ammo, wounds",
		"Godot %s" % Engine.get_version_info()["string"],
		"Renderer: %s" % RenderingServer.get_current_rendering_method(),
		"GPU: %s" % RenderingServer.get_video_adapter_name(),
		"Platform: %s (%s)" % [OS.get_name(), OS.get_distribution_name()],
		"Physics tick: %d Hz · net tick: %d Hz" % [Engine.physics_ticks_per_second, NetworkTime.tickrate],
		"Match: %s" % _rules.describe(),
	])
	if _delay_ms > 0.0 or _jitter_ms > 0.0 or _loss_pct > 0.0:
		lines.append("Debug link: %.0f ms one-way (%.0f ms rtt), %.0f ms jitter, %.1f%% loss" % [
			_delay_ms, _delay_ms * 2.0, _jitter_ms, _loss_pct])
	lines.append("")
	lines.append(_status)
	return lines


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_tree().quit()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		match (event as InputEventKey).keycode:
			KEY_H:
				_host()
			KEY_J:
				_join(_join_address)
