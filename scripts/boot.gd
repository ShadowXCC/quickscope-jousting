extends Node3D
class_name Boot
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
##   --free-ammo[=on|off]    lift the supply: the trigger never comes up empty
##   --players=N             local players: 1, or 2 for splitscreen (M6)
##   --pads=A,B              which pad drives each local player; k for keyboard
##   --render-scale=F        3D resolution per viewport, 0.5 to 1.0 (M6)
##   --volume=F              the whole mix, 0 to 1 (M11)
##   --mute                  the same as --volume=0
##   --audio-log             print every cue instead of playing it (M11)
##   --greybox               draw the primitives instead of the models (M11),
##                           which is how the art pass's frame cost is measured
##   --profile[=SECONDS]     measure frame time and GPU budget, then print it
##   --camo=HORSE,RIFLE      paint for the first local player (M8)
##   --camo2=HORSE,RIFLE     paint for the second
##   --stats-path=PATH       where the progression save lives (harness only)
##   --settings-path=PATH    where the settings file lives (harness only)
##   --migrate-port=N        port to listen on if elected host (M9)
##   --token=NAME            what this peer calls itself across a migration
##   --no-migrate            do not take a match over, and do not hand one on
##   --ready                 declare ready on arrival, for an unattended run
##   --no-discord            no Discord status (read by the Discord autoload,
##                           scripts/client/discord.gd, v0.13.6)
##   --discord-log           print every Discord status as it is sent
##
## And the handover M9's done-when kills a host mid-round to see. Four peers on
## one machine cannot all listen on one port, so a successor is told which one is
## its own; a player on a LAN needs neither flag, because the port the old host
## was on is free the moment it goes:
##
##   tools/godot.sh -- --host --token=host
##   tools/godot.sh -- --join --token=alice --migrate-port=47911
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
const ARMORY := preload("res://scenes/ui/armory.tscn")

@onready var _label: Label = $UI/Label
var _lobby: Lobby
var _armory: Armory
## The menus' voice (v0.13.3). Null on a headless run, where _build_lobby
## returns before building anything at all.
var _mixer: AudioMixer
## The record and the paint. Opened here because the armory edits it and the
## arena reads it, and this is the screen both are reached from (M8).
var _store: LocalProgressionStore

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
## The port this peer would listen on if the host went away, and the name it
## answers to across the handover (M9). Both left alone by anybody playing: the
## default port is the one the session is already on, and the token is minted.
var _migrate_port := 0
var _token := ""
## Whether this peer takes part in a handover at all. See [code]--no-migrate[/code].
var _migrate := true
## Seconds to measure the frame budget for, or 0 for not at all. See
## [FrameProfiler].
var _profile_sec := 0.0
## The whole mix, 0 to 1 (M11).
var _volume := 1.0
## Print every cue rather than playing it. What tools/pageant_check.sh runs on.
var _audio_log := false
## Declare ready without being asked. See [member NetClock.requested_ready].
var _auto_ready := false
## Paint named on the command line, by slot, overriding the save for this run
## only. Left empty by anybody playing.
var _camo_override := {}
## Where the progression save lives. See [member NetClock.requested_stats_path].
var _stats_path := ""
## Where the settings file lives, and what came out of it (v0.13.1).
var _settings_path := ""
var _settings: LocalSettingsStore
## Whether the command line named a volume. [code]--volume[/code] and
## [code]--mute[/code] win over the settings file, which is what keeps
## tools/perf_check.sh and tools/pageant_check.sh behaving however the player
## left the slider.
var _volume_named := false
## The match rules the host will play under, as the command line left them. The
## lobby shows these and may change them before anything is started; what the
## host actually plays is read back from the panel at that moment.
var _rules := MatchRules.new()
var _status := "H to host · S for solo practice · J to join · A for the armory · Esc to quit"
var _busy := false


func _ready() -> void:
	NetClock.session_failed.connect(_on_session_failed)

	var auto := _parse_args()
	if _profile_sec > 0.0:
		_start_profiler()
	_open_store()
	_open_settings()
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



## Open the record.
##
## [b]Opened even on a headless run, where there is no armory to show it in.[/b]
## A harness that drives the game with [code]--camo[/code] still needs the
## loadout to reach the arena, and the arena takes it from [NetClock] - which is
## filled from here. The file itself is only touched if the armory changes
## something: [code]--camo[/code] deliberately does not, for the reason
## [method _session_loadouts] gives.
func _open_store() -> void:
	_store = LocalProgressionStore.new(
		_stats_path if _stats_path != "" else LocalProgressionStore.FILE)
	var err := _store.open()
	if err != OK:
		push_warning("[progression] %s would not open: error %d" % [_store.path, err])


## Open the settings file and apply what is in it (v0.13.1).
##
## [b]Applied here, at startup, because two of these four numbers have nowhere
## else to be applied.[/b] The volume is the process-wide Master bus and the
## title screen has no mixer; the field of view and the two sensitivities are
## read by the windows the arena builds, which open a store of their own. So
## what this does is the volume, and then hands the rest on through
## [member NetClock.requested_settings_path] so the arena opens the same file.
##
## [b]The command line still wins.[/b] [code]--volume[/code] and
## [code]--mute[/code] are how every check in tools/ runs quietly, and a saved
## setting that overrode them would make a harness's volume depend on what the
## developer last dialled in.
func _open_settings() -> void:
	_settings = LocalSettingsStore.new(
		_settings_path if _settings_path != "" else LocalSettingsStore.FILE)
	var err := _settings.open()
	if err != OK:
		push_warning("[settings] %s would not open: error %d" % [_settings.path, err])
	if not _volume_named:
		_volume = _settings.settings.master_volume
	AudioMixer.set_level(_volume)


## [code]--camo=horse_woodland,rifle_walnut[/code].
##
## Named rather than ignored where an id is unknown, for the reason an unknown
## [code]--ammo[/code] or [code]--bot[/code] is: quietly riding in a different
## camo from the one asked for makes a screenshot evidence of nothing.
func _set_camo(slot: int, list: String) -> void:
	var parts := list.split(",", false)
	var worn := Loadout.starter()
	for part in parts:
		var id := StringName(part.strip_edges())
		var camo := CamoLibrary.by_id(id)
		if id == Loadout.BARE:
			# Applies to both slots: "no paint" is the one id that fits either,
			# and asking for it twice is how you would otherwise have to say it.
			worn = Loadout.make(Loadout.BARE, Loadout.BARE)
		elif camo == null:
			push_error("[boot] unknown camo %s; expected one of %s" % [
				id, ", ".join(CamoLibrary.all().map(
					func(one: CamoDefinition) -> String: return String(one.id)))])
		else:
			worn = worn.with(camo.slot, id)
	_camo_override[clampi(slot, 0, ProgressionStore.SLOTS - 1)] = worn


## Show the armory. Public because tools/screenshot.gd opens it to photograph
## it, and a dev tool reaching into a private handler is how a refactor breaks a
## tool nobody runs in CI.
func open_armory() -> void:
	if _armory == null:
		return
	_lobby.hide()
	_armory.show()
	_refresh()


## The armory, if this screen has one. Null on a headless run.
func armory() -> Armory:
	return _armory


func _on_armory_requested() -> void:
	open_armory()


func _on_armory_closed() -> void:
	if _armory == null:
		return
	_armory.hide()
	_lobby.show()
	_refresh()


func _armory_is_open() -> bool:
	return _armory != null and _armory.visible


## The menu, unless this is a headless run - where there is nobody to use it,
## and a Control that cannot measure a font would be built for nothing.
func _build_lobby() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# [b]A mixer for the menus, because the title screen never had one
	# (v0.13.3).[/b] The only AudioMixer in the game was the arena's, built and
	# torn down with the match - so the lobby and the armory had nothing to
	# play through and were silent whatever they were asked to do. This one
	# lives as long as Boot does. Building the buses twice is not a problem:
	# AudioMixer._build_buses finds them by name and no-ops if they are there,
	# which is what lets the arena build its own over the top of this.
	_mixer = AudioMixer.new()
	_mixer.name = "AudioMixer"
	_mixer.dry = NetClock.requested_audio_log
	add_child(_mixer)

	_lobby = LOBBY.instantiate()
	$UI.add_child(_lobby)
	_lobby.sound(_mixer)
	_lobby.show_rules(_rules)
	_lobby.show_address(_join_address)
	_lobby.show_devices(_devices)
	_lobby.host_requested.connect(_on_host_requested)
	_lobby.join_requested.connect(_on_join_requested)
	_lobby.armory_requested.connect(_on_armory_requested)

	# Built now and hidden, rather than instanced when asked for. The previews
	# are two SubViewports with their own worlds and the camo patterns are
	# generated on load; doing all of that on a button press is a visible stall
	# on the one screen that has nothing else to do.
	_armory = ARMORY.instantiate()
	_armory.hide()
	$UI.add_child(_armory)
	_armory.setup(_store)
	_armory.sound(_mixer)
	_armory.closed.connect(_on_armory_closed)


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
		elif arg == "--free-ammo" or arg.begins_with("--free-ammo="):
			var free := arg.split("=", true, 1)[1].to_lower() if arg.contains("=") else "on"
			_rules.free_ammunition = free != "off" and free != "0" and free != "false"
		elif arg.begins_with("--players="):
			_set_players(clampi(int(arg.split("=", true, 1)[1]), 1,
				Hitboxes.SEATS_PER_MOUNT))
		elif arg.begins_with("--pads="):
			_set_pads(arg.split("=", true, 1)[1])
		elif arg.begins_with("--volume="):
			_volume = clampf(float(arg.split("=", true, 1)[1]), 0.0, 1.0)
			_volume_named = true
		elif arg == "--mute":
			_volume = 0.0
			_volume_named = true
		elif arg == "--audio-log":
			_audio_log = true
		elif arg == "--greybox":
			ArtLibrary.greybox = true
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
		elif arg.begins_with("--camo="):
			_set_camo(0, arg.split("=", true, 1)[1])
		elif arg.begins_with("--camo2="):
			_set_camo(1, arg.split("=", true, 1)[1])
		elif arg.begins_with("--stats-path="):
			_stats_path = arg.split("=", true, 1)[1]
		elif arg.begins_with("--settings-path="):
			_settings_path = arg.split("=", true, 1)[1]
		elif arg.begins_with("--migrate-port="):
			_migrate_port = clampi(int(arg.split("=", true, 1)[1]), 0, 65535)
		elif arg.begins_with("--token="):
			_token = arg.split("=", true, 1)[1].strip_edges()
		elif arg == "--no-migrate":
			# For measuring what a migration is worth: the same run with nothing
			# standing by to take the match over. See HostMigration.
			_migrate = false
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
	NetClock.requested_volume = _volume
	NetClock.requested_audio_log = _audio_log
	# The paint, from whichever of the armory and the command line last touched
	# it - which is the same store either way, so there is nothing to reconcile.
	NetClock.requested_loadouts = _session_loadouts()
	NetClock.requested_stats_path = _stats_path
	NetClock.requested_settings_path = _settings_path
	# Identity and the successor's port, for a handover (M9). The token is only
	# overridden when a flag named one: NetClock mints one for itself, and a
	# harness names them so a log reads "alice" rather than a number.
	NetClock.requested_migration_port = _migrate_port
	if not _token.is_empty():
		NetClock.player_token = _token
	NetClock.migration_enabled = _migrate


## What this machine's players will wear this session.
##
## [b][code]--camo[/code] overrides the save without writing to it, and that is
## deliberate.[/b] A flag is for a screenshot, a harness run or a look at
## something; the armory is where a choice is made. A flag that rewrote the save
## would mean taking one screenshot silently changed what the player wears next
## time they started the game, which nobody would connect to the flag.
func _session_loadouts() -> Array:
	var out: Array = []
	for slot in range(ProgressionStore.SLOTS):
		if _camo_override.has(slot):
			out.append(_camo_override[slot] as Loadout)
		else:
			out.append(_store.loadout(slot))
	return out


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
		# From project.godot rather than written here: this line said
		# "M11 - the art pass, the sound and the herald" for three milestones
		# after M11, on the screen, because a milestone name in code has nothing
		# to keep it honest (v0.13.2).
		str(ProjectSettings.get_setting("application/config/description", "")),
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
	if _store != null:
		lines.append("Paint: %s%s" % [(_session_loadouts()[0] as Loadout).describe(),
			"  (--camo)" if _camo_override.has(0) else ""])
	lines.append("")
	lines.append(_status)
	return lines


func _describe_devices() -> String:
	var parts := PackedStringArray()
	for spec: Dictionary in _devices:
		parts.append(InputDevice.describe_spec(spec))
	return " · ".join(parts)


func _unhandled_key_input(event: InputEvent) -> void:
	# The armory takes Esc for itself before this runs (see Armory), so reaching
	# here with it open means it has already closed. Hosting and joining are
	# still refused while it is up: a key press belongs to the screen in front.
	if _armory_is_open():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_tree().quit()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		match (event as InputEventKey).keycode:
			KEY_A:
				_on_armory_requested()
			KEY_H:
				_on_host_requested(false)
			KEY_S:
				# Solo practice, which the boot screen has advertised since M2.
				_on_host_requested(true)
			KEY_J:
				_on_join_requested(_join_address)
