extends Node3D
## Entry point and launcher.
##
## Still reports what it came up on, as it did in M0 - the renderer decision in
## docs/DESIGN.md is only worth anything if it stays a checkable claim on every
## target. On top of that it now starts a session, by key or by command line,
## and hands over to the arena.
##
## The lobby is here as of M4, and the command line still does everything it
## did: the harness drives this with flags, a person drives it with the panel or
## with the keys, and a flag that names a rule is shown in the panel rather than
## silently overriding it. See [Lobby].
##
## The flags:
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
##   --wins=N                round wins that take the match, default 3
##   --team=N                riders a team: 1 for the duel, 2 for 2v2 (M5)
##   --bot=KIND              what fills an empty chair (M7): dummy, mobile,
##                           squire, knight, champion
##   --range[=on|off]        stand the practice dummies at each pass range (M7)
##   --players=N             local players: 1, or 2 for splitscreen (M6)
##   --pads=A,B              which pad drives each local player; k for keyboard
##   --render-scale=F        3D resolution per viewport, 0.5 to 1.0 (M6)
##   --profile[=SECONDS]     measure frame time and GPU budget, then print it
##   --ready                 declare ready on arrival, for an unattended run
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
##
## Practice against something that shoots back, which is M7's done-when - and
## with the standing dummies out, for learning what a range looks like:
##
##   tools/godot.sh -- --solo --bot=knight
##   tools/godot.sh -- --solo --bot=dummy --range
##
## Two players on one machine, joining a 2v2 as a team - which is M6's
## done-when, and the thing the flags exist to make unattended:
##
##   tools/godot.sh -- --join --team=2 --players=2 --pads=k,0
##
## And the profiling docs/DESIGN.md schedules at M4, M6 and M11, which has to be
## runnable on a Deck - so it is a flag on the shipped build rather than a
## harness in tools/, which the export filter leaves out. The bare [code]--[/code]
## is required: an exported binary gives the engine everything before it, so
## without the separator none of this reaches [method OS.get_cmdline_user_args]
## and the game boots to the menu instead.
##
##   ./QuickscopeJousting.x86_64 -- --profile=20 --players=2 --team=2

const ARENA := "res://scenes/arena/tournament_grounds.tscn"
const LOBBY := preload("res://scenes/ui/lobby.tscn")

@onready var _label: Label = $UI/Label
var _lobby: Lobby

var _port := NetTransport.DEFAULT_PORT
var _join_address := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _practice := false
## The devices the local players are holding, in slot order. The lobby replaces
## this when somebody claims a chair there; --pads sets it for an unattended run.
var _devices: Array = [{"kind": InputDevice.Kind.KEYBOARD, "pad": -1}]
## 3D resolution per viewport. See [member NetClock.requested_render_scale].
var _render_scale := 1.0
## Seconds to measure the frame budget for, or 0 for not at all. See
## [FrameProfiler].
var _profile_sec := 0.0
## Declare ready without being asked. See [member NetClock.requested_ready].
var _auto_ready := false
## The match rules the host will play under, as the command line left them. The
## lobby shows these and may change them before anything is started; what the
## host actually plays is read back from the panel at that moment.
var _rules := MatchRules.new()
var _status := "H to host · S for solo practice · J to join · Esc to quit"
var _busy := false


func _ready() -> void:
	NetClock.session_failed.connect(_on_session_failed)

	var auto := _parse_args()
	if _profile_sec > 0.0:
		_start_profiler()
	_build_lobby()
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



## The menu, unless this is a headless run - where there is nobody to use it,
## and a Control that cannot measure a font would be built for nothing.
func _build_lobby() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_lobby = LOBBY.instantiate()
	$UI.add_child(_lobby)
	_lobby.show_rules(_rules)
	_lobby.show_address(_join_address)
	_lobby.show_devices(_devices)
	_lobby.host_requested.connect(_on_host_requested)
	_lobby.join_requested.connect(_on_join_requested)


func _on_host_requested(practice: bool) -> void:
	# Read back at the moment the button is pressed, so the panel is the
	# authority on the rules and the command line is only its starting state.
	if _lobby != null:
		_rules = _lobby.rules()
	_practice = practice
	_host()


func _on_join_requested(address: String) -> void:
	# A client is told the rules by the host (see MatchSim), so nothing in the
	# panel but the address matters here.
	_join(address if address != "" else _join_address)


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
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(arg.split("=", true, 1)[1]))
		elif arg.begins_with("--team="):
			_rules.team_size = clampi(int(arg.split("=", true, 1)[1]), 1,
				Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--bot="):
			var bot_key := arg.split("=", true, 1)[1].strip_edges().to_lower()
			if not BotDifficulty.KEYS.has(bot_key):
				# Named rather than ignored, for the reason an unknown --ammo is:
				# quietly practising against a different opponent from the one
				# asked for is how a tier comparison measures nothing.
				push_error("[boot] unknown --bot=%s; expected one of %s" % [
					bot_key, ", ".join(BotDifficulty.KEYS.keys())])
			else:
				_rules.bot_key = bot_key
		elif arg == "--range" or arg.begins_with("--range="):
			var value := arg.split("=", true, 1)[1].to_lower() if arg.contains("=") else "on"
			_rules.practice_range = value != "off" and value != "0" and value != "false"
		elif arg.begins_with("--players="):
			_set_players(clampi(int(arg.split("=", true, 1)[1]), 1,
				Hitboxes.SEATS_PER_MOUNT))
		elif arg.begins_with("--pads="):
			_set_pads(arg.split("=", true, 1)[1])
		elif arg.begins_with("--render-scale="):
			_render_scale = clampf(float(arg.split("=", true, 1)[1]), 0.5, 1.0)
		elif arg == "--profile" or arg.begins_with("--profile="):
			_profile_sec = float(arg.split("=", true, 1)[1]) if arg.contains("=") else 20.0
			# A profiling run is unattended by definition: it is a number being
			# measured, not a match being played, so it rides on arrival and
			# fills the other chairs itself.
			auto = "host"
			_practice = true
			_auto_ready = true
		elif arg == "--ready":
			_auto_ready = true
	return auto


## Put the profiler somewhere that survives the change to the arena.
##
## On the tree root rather than in this scene: [method Node.add_child] on the
## root outlives [method SceneTree.change_scene_to_file], which frees the current
## scene and everything under it. The same problem [member NetClock.requested_practice]
## solves for the session intent, solved the way a node has to solve it.
func _start_profiler() -> void:
	var profiler := FrameProfiler.new()
	profiler.name = "FrameProfiler"
	profiler.seconds = _profile_sec
	get_tree().root.add_child.call_deferred(profiler)


## How many players are at this machine, keeping whatever devices have already
## been named and filling the rest in with pads.
##
## [b]Pads for the extra players, because the mouse exists once.[/b] A second
## player given the keyboard would be sharing a cursor and a WASD with the first,
## which is not two players - it is one player with two riders.
func _set_players(count: int) -> void:
	while _devices.size() > count:
		_devices.pop_back()
	while _devices.size() < count:
		_devices.append({"kind": InputDevice.Kind.PAD, "pad": _devices.size() - 1})


## [code]--pads=k,0[/code]: the keyboard for the first player and pad 0 for the
## second. Sets how many local players there are as well as what they hold, so it
## can be given on its own.
func _set_pads(list: String) -> void:
	var claimed: Array = []
	for part in list.split(",", false):
		var token := part.strip_edges().to_lower()
		if token == "k" or token == "kb" or token == "keyboard":
			claimed.append({"kind": InputDevice.Kind.KEYBOARD, "pad": -1})
		elif token.is_valid_int():
			claimed.append({"kind": InputDevice.Kind.PAD, "pad": int(token)})
		else:
			push_error("[boot] unknown --pads entry %s; expected k or a pad number" % token)
	if claimed.is_empty():
		return
	while claimed.size() > Hitboxes.SEATS_PER_MOUNT:
		claimed.pop_back()
	_devices = claimed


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
	if _lobby != null:
		_lobby.set_busy(true)
	_set_status("hosting %son port %d…" % ["practice " if _practice else "", _port])
	_hand_over_devices()
	NetClock.requested_ready = _auto_ready
	NetClock.request_host(_port, 4, build_transport(), _practice, _rules)
	get_tree().change_scene_to_file(ARENA)


func _join(address: String) -> void:
	if _busy:
		return
	_busy = true
	if _lobby != null:
		_lobby.set_busy(true)
	_set_status("joining %s:%d…" % [address, _port])
	_hand_over_devices()
	NetClock.requested_ready = _auto_ready
	NetClock.request_join(address, _port, build_transport())
	get_tree().change_scene_to_file(ARENA)


## Hand the device claims to the arena. See
## [member NetClock.requested_devices].
func _hand_over_devices() -> void:
	# The panel is the authority while there is one, exactly as it is for the
	# rules: somebody who sat down after the command line was parsed is a player.
	if _lobby != null:
		_devices = _lobby.devices()
	NetClock.requested_devices = _devices
	NetClock.requested_render_scale = _render_scale


func _on_session_failed(reason: String) -> void:
	_busy = false
	if _lobby != null:
		_lobby.set_busy(false)
		_lobby.say("Failed: %s" % reason)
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
		"M7 — bots and practice",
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
	lines.append("Local: %s" % _describe_devices())
	lines.append("")
	lines.append(_status)
	return lines


func _describe_devices() -> String:
	var parts := PackedStringArray()
	for spec: Dictionary in _devices:
		parts.append(InputDevice.describe_spec(spec))
	return " · ".join(parts)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_tree().quit()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		match (event as InputEventKey).keycode:
			KEY_H:
				_on_host_requested(false)
			KEY_S:
				# Advertised on the boot screen since M2 and never wired up.
				_on_host_requested(true)
			KEY_J:
				_on_join_requested(_join_address)
