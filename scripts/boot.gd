extends Node3D
class_name Boot
## Entry point, launcher, and from M14 the home of the menus.
##
## Still reports what it came up on, as it did in M0 - the renderer decision in
## docs/DESIGN.md is only worth anything if it stays a checkable claim on every
## target. On top of that it starts a session, by command line or from the
## menus, and hands over to the arena.
##
## [b]The menus (M14, docs/UI_FLOW.md).[/b] The main menu and a [MenuStack] of
## pages over a live attract joust ([AttractJoust]), with an intro the first
## time and the menu music under it all. A page decides and this acts: every
## ride comes through [method launch], which tears the attract down, records the
## session intent on [NetClock] and changes scene, the way the lobby's buttons
## did. Leaving a match lands back on the page it was launched from
## (MenuMemory), with the reason if a join failed.
##
## [b]The command line still does everything it did[/b], and skips the menus to
## do it: --host, --join, --solo and --profile go straight to the arena, once -
## coming back from that session lands in the menus rather than starting it
## again. The H / S / J / A keys went with the lobby; the report this screen
## prints moved behind F3 and is still printed to stdout.
##
## The flags:
##
##   --host                  listen
##   --solo                  listen, and fill the other lane with a target
##   --join=ADDRESS          dial a host, default 127.0.0.1; a SteamID with --carrier=steam
##   --carrier=steam|enet    what --host and --join ride over (M23): Steam, or ENet (the default)
##   --code=CODE             join an Open Field room over Steam by its lobby code (M23)
##   --no-steam              Steam off for the run (read by the SteamLink autoload, M23)
##   --steam                 Steam on even headless (tools/steam_live_check.sh)
##   --fake-steam=N[:NAME]   harness: a stand-in Steam, account N, carried over ENet on loopback
##   --steam-log             print what Steam is asked and answers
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
##   --no-viewmodel          draw no hands, for perf_check's A/B of what they cost (M29)
##   --profile[=SECONDS]     measure frame time and GPU budget, then print it
##   --camo=HORSE,RIFLE      paint for the first local player (M8)
##   --camo2=HORSE,RIFLE     paint for the second
##   --stats-path=PATH       where the progression save lives (harness only)
##   --settings-path=PATH    where the settings file lives (harness only)
##   --migrate-port=N        port to listen on if elected host (M9)
##   --token=NAME            what this peer calls itself across a migration
##   --no-migrate            do not take a match over, and do not hand one on
##   --dedicated             run as a dedicated server (M24): headless, nobody in a chair, one
##                           match by its orders; the dedicated_server export always does
##   --orders=PATH           a dedicated server's orders, when QSJ_ORDERS is not set (ServerOrders)
##   --ticket=JWT            join a dedicated server on this ticket (M24): with --join=ADDRESS
##   --reconnect-window=SEC  harness: how long a matchmade client dials a lost server, default 60
##   --ready                 declare ready on arrival, for an unattended run
##   --no-discord            no Discord status (read by the Discord autoload,
##                           scripts/client/discord.gd, v0.13.6)
##   --discord-log           print every Discord status as it is sent
##   --attract[=on|off]      the joust behind the menus regardless of the setting;
##                           headless runs have none unless this says on (M14)
##   --no-intro              skip the intro sting (M14)
##   --menu=KEY[,KEY…]       open these pages over the main menu on arrival, the
##                           keys MenuPages knows (tools/menu_shots.sh) (M14)
##   --profile-menu[=SEC]    measure the main menu with its attract joust instead
##                           of a match - the Deck number M14 owes (M14)
##   --profile-shipped       with either of the two above: keep vsync and the frame
##                           cap as the settings have them, rather than lifting them
##                           to see the headroom - the frame a player gets (v0.18.1)
##   --quality=KEY           low, medium, high for the run, not saved; low picks
##                           what choosing it does: Reduced weather, no torch
##                           shadows (v0.18.1)
##   --weather-fx=KEY        full, reduced, off for the run, not saved (v0.18.1)
##   --torch-shadows=on|off  for the run, not saved (v0.18.1)
##   --room                  open a --host session in a lobby room, as Open Field
##                           does; a --join is shown the host's room if it has one
##                           (M15)
##   --lan=on|off            whether a --room host announces itself on the LAN,
##                           default on (M15)
##   --landscape=KEY         pin the world (M17): valley, countryside, moor, forest
##   --terrain=KEY           hills, bowl, plain
##   --weather=KEY           clear, rain, storm, snow (drawn from M18)
##   --time=KEY              dawn, noon, dusk, night (drawn from M18)
##   --world-seed=N          the seed the host's first world is rolled from
##   --world-log             print every world and its placement hash
##   --name=NAME             what the first local player is called in the room and
##                           on the results, instead of the profile's name (M15)
##   --name2=NAME            the same for the second
##   --crowd=KEY             how big a crowd watches (M20): none, gallery (the default), tourney,
##                           final
##   --tourney=CODE          ride the tourney a code describes, from its draw (M20)
##   --tourney-resume        ride on the tourney seat 1's profile has in progress (M20)
##   --tourney-pilot=TIER    harness: plain bots of TIER ride the people's chairs, so a tourney
##                           rides to its end with nobody at the keys (tools/tourney_check.sh)
##   --tourney-autoride=TIER harness: plain bots of TIER ride the people's own chairs, which stay
##                           the people's - so the record is credited, and a match ends
##   --tourney-withdraw=N    harness: WITHDRAW a few seconds into match N
##   --tourney-yield=N       harness: YIELD a few seconds into match N
##   --road=CODE             ride the Long Road a code describes, from its start (M21)
##   --road-resume           ride on the run seat 1's profile has in progress (M21)
##   --road-pilot=TIER[/TIER] harness: plain bots of TIER ride the person's chairs, the second
##                           tier from the first town on (tools/road_check.sh)
##   --road-autoride=TIER    harness: plain bots of TIER ride the people's own chairs
##   --road-yield=N          harness: YIELD a few seconds into joust N
##   --road-swap             harness: swap the couch pair at the first town
##   --road-take-seat        harness: the first pad takes the knight's seat at the first town
##   --road-lives=N          harness: a fresh run sets off with N lives
##   --road-stop-towns=N     harness: stop once N towns are reached
##   --road-option=N[,N]     harness: which way an unattended map rides at a fork; a list, one a
##                           fork in order (M22), then its last
##   --road-carry=W,H        harness: a fresh run sets off with W wounds and H horse hits
##   --road-set-lives=N      harness: a resumed run, and its last town, have N lives
##   --road-at=S.I           harness: a fresh run sets off at stretch S, step I (0-based; I may be
##                           "last", the gate or the capital)
##   --road-kit=KIT          a fresh run sets off with KIT (M22; the menus offer the unlocked ones)
##   --road-unlock-all       harness: a fresh run's pool holds every unlock (tools/purse_check.sh)
##   --road-give=ID,ID       harness: a fresh run sets off carrying these (gear on the primary,
##                           items in the pack)
##   --road-crowns=N         harness: a fresh run sets off with N crowns a purse
##   --road-events=E,E       harness: the event stops hold these events, in order
##   --road-choose=E:C,E:C   harness: an unattended card at event E makes choice C
##   --road-game=G           harness: every den and tavern deals game G
##   --road-bribe            harness: BRIBE the first blocker a Bribe can wave through
##   --road-spoils           harness: an unattended run takes the first of a boss's spoils (else none)
##   --road-instant          harness: the den's table lands at once, with no animation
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
##
## And the menu, with the joust behind it, which is M14's owed Deck number:
##
##   ./QuickscopeJousting.x86_64 -- --profile-menu=20
##
## And the dedicated server (M24): its orders in the environment on Azure, or in a file here. Its
## export ([code]tools/export.sh server[/code]) is a server and nothing else, with no flag needed:
##
##   tools/godot.sh --headless -- --dedicated --orders=orders.json
##   tools/godot.sh -- --join=127.0.0.1 --ticket=eyJhbGciOi...

const ARENA := "res://scenes/arena/tournament_grounds.tscn"
## Machines a lobby room takes besides the host's (M15): four chairs, and room on the bench for
## late joiners to watch from. ENet's own cap is far above it.
const ROOM_PEERS := 8
## How long a big confirm's airhorn is given before the scene changes under it.
const LAUNCH_HOLD_SEC := 0.45

@onready var _label: Label = $UI/Label
## The menus (M14): the main menu as the stack's base, the stack, the attract
## joust, the intro and the music. All null on a command-line launch, which skips
## them.
var _menu_root: Control
var _main: MainMenu
var _stack: MenuStack
var _attract: AttractJoust
var _intro: IntroSting
var _music: MenuMusic
## The menus' voice (v0.13.3), and the attract joust's. Null on a headless run.
var _mixer: AudioMixer
## The record and the paint. Opened here because the armory edits it and the
## arena reads it, and this is the screen both are reached from (M8).
var _store: LocalProgressionStore
## --attract: "on", "off", or empty for the setting (and none headless).
var _attract_flag := ""
var _no_intro := false
## --menu: pages to open on arrival.
var _open_route := PackedStringArray()
## --profile-menu: measure the menu rather than a match.
var _profile_menu := false
## --profile-shipped: measure with vsync and the frame cap as the settings have them.
var _profile_shipped := false
## --room and --lan, or what the menus launched (M15).
var _in_room := false
var _lan := true
## --name, --name2: slot -> name for this run, never saved (M15).
var _names := {}
## Whether the command line named a render scale, which then wins over the
## setting for the run (SettingsApply.render_override).
var _render_named := false

var _port := NetTransport.DEFAULT_PORT
var _join_address := "127.0.0.1"
## What --host and --join ride over (M23): "steam", or "" for ENet. The menus' intent carries its
## own.
var _carrier := ""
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
## The command line's tourney (M20): a code, or "resume".
var _tourney_flag := ""
## The command line's Long Road (M21): a code, or "resume".
var _road_flag := ""
## A dedicated server (M24): --dedicated, or the export's own feature tag.
var _dedicated := false
var _orders_path := ""
var _ticket := ""
## Whether --port named one, which a dedicated server's orders then do not override.
var _port_named := false
var _status := "F3 hides this report"
var _busy := false


func _ready() -> void:
	add_to_group(&"boot")
	NetClock.session_failed.connect(_on_session_failed)

	var auto := _parse_args()
	if _dedicated or OS.has_feature("dedicated_server"):
		_start_dedicated.call_deferred()
		return
	# The command line's own session is started once per process: coming back
	# from it (Leave the Lists) lands in the menus rather than starting it again.
	if MenuMemory.auto_done:
		auto = ""
	if _profile_sec > 0.0:
		_start_profiler()
	_open_store()
	_open_settings()
	# The field (M19), read once here so nothing on a match's startup path has to.
	Roster.load_roster()
	MatchSim.knight_drawer = draw_knight
	if _tourney_flag != "" and auto != "" and not _start_tourney_flag():
		auto = ""
	if _road_flag != "" and auto != "" and not _start_road_flag():
		auto = ""
	_refresh()
	print("\n".join(_report()))
	_label.visible = false

	if auto == "":
		_build_menus()
		return
	MenuMemory.auto_done = true
	# Out of _ready's call stack before changing scenes. The tree is still
	# building this one, and swapping it from in here is what Godot refuses
	# with "parent node is busy adding/removing children".
	await get_tree().process_frame
	if auto == "host":
		_host(_practice)
	else:
		_join(_join_address)



## Become a dedicated server (M24): read the orders, listen, and hand over to the arena with nobody
## in a chair. Nothing here opens the progression or settings files - a server has no player to
## keep them for, and a container has nowhere worth writing them.
func _start_dedicated() -> void:
	var orders := ServerOrders.load_from(_orders_path)
	if not orders.ok():
		push_error("[dedicated] cannot start: %s" % orders.why)
		print("[dedicated] cannot start: %s" % orders.why)
		get_tree().quit(2)
		return
	NetClock.dedicated = true
	DedicatedHost.pending_orders = orders
	# A loop with no frame cap spins a vCPU that is paid for; netfox ticks at 60 Hz, so frames past
	# that buy nothing. Set here because SettingsApply, which normally sets it, has no settings to
	# apply on a server.
	Engine.max_fps = NetworkTime.tickrate
	Roster.load_roster()
	MatchSim.knight_drawer = Callable()
	_rules = orders.rules()
	if orders.world_seed != 0:
		NetClock.requested_world_seed = orders.world_seed
	NetClock.requested_mode = "matchmade"
	NetClock.requested_room = true
	NetClock.requested_lan = false
	NetClock.requested_devices = []
	NetClock.requested_names = []
	NetClock.requested_profiles = []
	NetClock.migration_enabled = false
	var port := _port if _port_named else orders.port
	print("[dedicated] listening on UDP %d" % port)
	NetClock.request_host(port, Hitboxes.SEATS_PER_MOUNT * 2 + 4, build_transport(), false, _rules, false)
	get_tree().change_scene_to_file(ARENA)


## A knight for a chair (M19): of [param tier] and [param style] (-1 any), not one in
## [param avoid], favouring knights seat 1's profile has not met (decided at Start M19). See
## [member MatchSim.knight_drawer].
func draw_knight(tier: int, style: int, avoid: Array = []) -> String:
	var profile: Profile = _store.seated(0) if _store != null else null
	var met := func(id: String) -> bool: return profile != null and profile.has_met(id)
	var k := Roster.draw(tier, style, null, met, avoid)
	return k.id if k != null else ""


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
	# A version 1 save migrated on open is written straight back (M16), so the file on disk is the
	# shape this build reads before anything else opens it.
	if _store.has_unsaved():
		var wrote := _store.flush()
		if wrote != OK:
			push_warning("[progression] could not write the migrated save: error %d" % wrote)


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
	# Everything the machine owns, applied once here (M14): the buses, the window,
	# the frame cap, the quality, the lane colours, the menus' text. The command
	# line's volume and render scale win for the run and are not saved.
	SettingsApply.volume_override = _volume if _volume_named else -1.0
	SettingsApply.render_override = _render_scale if _render_named else -1.0
	SettingsApply.apply(_settings.settings)
	SettingsApply.apply_bindings(_settings.bindings)
	AudioMixer.set_level(_volume)
	if not _render_named:
		_render_scale = _settings.settings.render_scale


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


# --- The menus (M14) ---

## Build the main menu, the stack, the attract joust, the music and the intro,
## and come back to wherever the last match was launched from.
func _build_menus() -> void:
	MenuPages.launch = launch
	MenuPages.settings = _settings
	MenuPages.store = _store
	if AudioMixer.available():
		# [b]A mixer for the menus, because the title screen never had one
		# (v0.13.3).[/b] Building the buses twice is not a problem:
		# AudioMixer._build_buses finds them by name.
		_mixer = AudioMixer.new()
		_mixer.name = "AudioMixer"
		_mixer.dry = _audio_log
		add_child(_mixer)
		AudioMixer.apply_levels(_settings.settings, not _volume_named)
	_music = MenuMusic.new()
	_music.dry = _audio_log or not AudioMixer.available()
	add_child(_music)
	_music.start()

	_menu_root = Control.new()
	_menu_root.name = "Menus"
	_menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.theme = UiKit.theme()
	_menu_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	$UI.add_child(_menu_root)
	$UI.move_child(_label, -1)
	_main = MainMenu.new()
	_badge()
	_menu_root.add_child(_main)
	_main.chosen.connect(_on_main_chosen)
	_stack = MenuStack.new()
	_stack.base = [_main]
	_stack.refocus_base = _main.focus_last
	# The badge follows seat 1's profile, which the Armory and Squire Up can change (M16).
	_stack.emptied.connect(_badge)
	_stack.sound.use(_mixer)
	_menu_root.add_child(_stack)

	var live := _settings.settings.menu_background == GameSettings.MenuBackground.LIVE
	var want := _attract_flag == "on" or (_attract_flag != "off" and AudioMixer.available())
	if want or _profile_menu:
		_attract = AttractJoust.make(live or _profile_menu or _attract_flag == "on", _mixer,
			_settings.settings)
		add_child(_attract)
		_attract.kill.connect(_on_attract_kill)

	var route := MenuMemory.route if not MenuMemory.route.is_empty() else _open_route
	MenuMemory.route = PackedStringArray()
	for key in route:
		var page := open_page(key)
		if page == null:
			break
	var top := _stack.top() as MenuPage
	if top != null:
		var note := MenuMemory.take_note()
		var focus := MenuMemory.focus
		MenuMemory.focus = ""
		(func() -> void:
			if note != "":
				top.say(note)
			var row := top.row_named(focus) if focus != "" else null
			if row != null:
				row.grab_focus()).call_deferred()
	var intro := not MenuMemory.intro_played and _settings.settings.intro_sting and not _no_intro \
		and route.is_empty() and AudioMixer.available() and not _profile_menu
	if intro:
		_intro = IntroSting.new()
		_intro.sound = _stack.sound
		_menu_root.add_child(_intro)
		_intro.finished.connect(func() -> void: _main.focus_last())
	MenuMemory.intro_played = true
	# Steam (M23): an invite or Join Game taken while the menus are up joins at once, and one taken
	# during a match left it to come here with the join in hand. A game Steam launched to join a
	# lobby (+connect_lobby) goes there first thing.
	if not SteamLink.join_asked.is_connected(_on_steam_join_asked):
		SteamLink.join_asked.connect(_on_steam_join_asked)
		SteamLink.invited.connect(_on_steam_invited)
		SteamLink.grand_asked.connect(_on_grand_asked)
		SteamLink.party_asked.connect(_on_party_asked)
	# The queue (M26): a match found opens the prompt over whatever page is up, and a server ready
	# rides there. Back from a matchmade ride, Discord stops saying it.
	if not Online.found.is_connected(_on_online_found):
		Online.found.connect(_on_online_found)
		Online.ride.connect(_on_online_ride)
	# Back from a matchmade ride - unless the menus are only passing a ride through, as when a local
	# match was left for one.
	if not MenuMemory.pending_launch.has("ticket"):
		Online.came_back()
	if not MenuMemory.pending_launch.is_empty():
		var intent := MenuMemory.pending_launch
		MenuMemory.pending_launch = {}
		launch.call_deferred(intent)
	elif SteamLink.launch_lobby != 0:
		var lobby := SteamLink.launch_lobby
		SteamLink.launch_lobby = 0
		_on_steam_join_asked.call_deferred(lobby)
	elif SteamLink.launch_grand != "":
		var code := SteamLink.launch_grand
		SteamLink.launch_grand = ""
		_on_grand_asked.call_deferred(code)
	elif SteamLink.launch_party != "":
		var party := SteamLink.launch_party
		SteamLink.launch_party = ""
		_on_party_asked.call_deferred(party)
	# A second player took a town's seat (M21): the arena again, with both devices, straight away.
	if RoadDirector.relaunch != null:
		var run := RoadDirector.relaunch
		RoadDirector.relaunch = null
		(func() -> void: MenuPages.start_road(run, MenuMemory.last_devices)).call_deferred()


## The player took a Steam invite or pressed Join Game in Steam (M23): from the menus that is the
## whole decision, so straight to Connecting.
func _on_steam_join_asked(lobby: int) -> void:
	if _stack == null or _busy or not is_inside_tree():
		return
	SteamLink.pending_invite = {}
	launch(steam_join_intent(lobby))


## A Grand Tourney invite taken in Steam, or a launch Steam made for one (M27): to the GRAND TOURNEY
## page, and its JOIN BY CODE with the code, which asks first if the queue is running.
func _on_grand_asked(code: String) -> void:
	if _stack == null or _busy or not is_inside_tree():
		SteamLink.launch_grand = code
		return
	open_page("lists")
	open_page("grand")
	var page := _stack.top() as GrandPage
	if page == null:
		return
	page.code = code
	# Once signed in: the page's own button, as a player would press it.
	var tries := 0
	while is_inside_tree() and Online.link != Online.Link.ONLINE and Online.link != Online.Link.FAILED and tries < 1200:
		tries += 1
		await get_tree().process_frame
	if is_instance_valid(page) and page.is_inside_tree():
		page.join_code(code)


## A partner's party invite taken in Steam, or a launch Steam made for one (M28): to CASUAL JOUST at
## 2v2, and into the party by its code once signed in. The queue page shows the pair.
func _on_party_asked(code: String) -> void:
	if _stack == null or _busy or not is_inside_tree():
		SteamLink.launch_party = code
		return
	QueuePage.sizes["casual"] = 2
	open_page("lists")
	var page := open_page("casual") as QueuePage
	var tries := 0
	while is_inside_tree() and Online.link != Online.Link.ONLINE and Online.link != Online.Link.FAILED and tries < 1200:
		tries += 1
		await get_tree().process_frame
	if is_instance_valid(page) and page.is_inside_tree():
		page.join_party(code)


## An invite arrived while the menus are up: asked first (decided at Start M23).
func _on_steam_invited(from_id: int, lobby: int) -> void:
	if _stack == null or _busy or not is_inside_tree():
		return
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("invite")
	confirm.crumbs = PackedStringArray(["Steam", "Invite"])
	confirm.detail = Lines.line("steam", "invites_you") % SteamLink.name_of(from_id)
	confirm.yes_text = Lines.line("steam", "join", "Join")
	confirm.no_text = Lines.line("steam", "not_now", "Not now")
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		SteamLink.pending_invite = {}
		launch(steam_join_intent(lobby)))
	_stack.push(confirm)


## A match was found (M26): the prompt over whatever page is up. One at a time.
func _on_online_found(mode: String) -> void:
	if _stack == null or not is_inside_tree():
		return
	if _stack.top() is FoundPage:
		return
	var found := FoundPage.new()
	found.mode = mode
	found.crumbs = PackedStringArray(["Online", mode.capitalize()])
	found.discord = Lines.line("online", "found_discord", "Match found")
	_stack.push(found)


## Both accepted and the server listens (M26): ride there.
func _on_online_ride(intent: Dictionary) -> void:
	if _stack == null or not is_inside_tree():
		return
	_busy = false
	launch(intent)


## The intent that joins a Steam lobby's room, with whoever is at this machine.
static func steam_join_intent(lobby: int) -> Dictionary:
	return {"mode": "join", "carrier": "steam", "address": "lobby:%d" % lobby, "room": true,
		"devices": MenuMemory.last_devices if not MenuMemory.last_devices.is_empty() \
			else [MenuMemory.menu_device]}


## Open the page called `key` over whatever is up. Public for the pages, the
## checks and tools/menu_shots.sh, which open pages the way a press does.
func open_page(key: String) -> MenuPage:
	if _stack == null:
		return null
	if key == "rage_quit":
		return _open_rage_quit()
	var page := MenuPages.make(key)
	if page != null:
		_stack.push(page)
	return page


func _on_main_chosen(id: String) -> void:
	open_page(id)


## Rage Quit (docs/UI_FLOW.md §4.7): the safe answer first, and smugger every
## time the player backs out of it this session.
func _open_rage_quit() -> MenuPage:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("rage_quit")
	confirm.crumbs = PackedStringArray(["Exit to desktop"])
	confirm.discord = Lines.discord("rage_quit")
	var stays := Lines.list("rage_quit.stay")
	confirm.no_text = stays[mini(MenuMemory.rage_quit_backs, stays.size() - 1)] if not stays.is_empty() else "Stay"
	confirm.yes_text = Lines.line("rage_quit", "flee", "Quit")
	confirm.detail = Lines.line("rage_quit", "detail", "")
	confirm.confirmed.connect(quit_game)
	confirm.closed.connect(func() -> void: MenuMemory.rage_quit_backs += 1)
	_stack.push(confirm)
	return confirm


## Out of the game, the settings written first.
func quit_game() -> void:
	if _settings != null:
		_settings.touch()
		_settings.flush()
	if _attract != null:
		_attract.shutdown()
	NetClock.close()
	get_tree().quit()


func _on_attract_kill(trick: bool) -> void:
	if _music != null:
		_music.drop()
	if trick and _stack != null:
		_stack.sound.big()
		if _stack.fx != null and not UiKit.reduced_flashing():
			var view := get_viewport().get_visible_rect().size
			for i in 6:
				var at := Vector2(view.x * (0.55 + 0.07 * i), view.y * (0.3 + 0.08 * (i % 3)))
				_stack.fx.sparkle(at, 0.8)


## Ride (M14). The one way out of the menus into a match: a page hands over what
## it decided, and this tears the attract down, records the intent where the
## arena will read it, and changes scene - the same order the lobby's buttons
## kept, because the arena is what starts the session.
##
## The intent: {"mode": duel|practice|couch|host|join, "rules", "devices",
## "practice", "closed", "fill", "port", "address"}.
func launch(intent: Dictionary) -> void:
	if _busy:
		return
	# An Open Field room and the queue do not mix (decided at planning: nobody is pulled out of a
	# session other people are in): asked first, and the queue goes (M26).
	if bool(intent.get("room", false)) and not bool(intent.get("closed", false)) and Online.is_queued() \
			and String(intent.get("mode", "")) in ["host", "join"] and not bool(intent.get("queue_left", false)):
		_ask_leave_queue(intent)
		return
	_busy = true
	var focused := UiKit.focus_owner(_stack) if _stack != null else null
	MenuMemory.leave_from(_stack.route() if _stack != null else PackedStringArray(),
		String(focused.name) if focused != null else "")
	# A matchmade ride (M26) comes back to its queue page, whatever page accepted it.
	if intent.has("ticket"):
		_ticket = String(intent.ticket)
		MenuMemory.leave_from(PackedStringArray(["lists", String(intent.get("matchmade", "casual"))]), "")
	_devices = intent.get("devices", _devices)
	MenuMemory.last_devices = _devices
	if intent.has("rules"):
		_rules = intent.rules as MatchRules
	_practice = bool(intent.get("practice", false))
	_in_room = bool(intent.get("room", false))
	_carrier = String(intent.get("carrier", ""))
	_lan = bool(intent.get("lan", true))
	NetClock.requested_mode = String(intent.get("mode", ""))
	NetClock.requested_fill = bool(intent.get("fill", false))
	if _settings != null:
		_settings.touch()
		_settings.flush()
	print("[menu] launch %s" % JSON.stringify({"mode": intent.get("mode", ""),
		"rules": _rules.describe(), "devices": _devices.size(),
		"closed": intent.get("closed", false), "address": intent.get("address", ""),
		"carrier": intent.get("carrier", "enet")}))
	# The airhorn, given a moment before the scene - and the mixer - go.
	if _mixer != null:
		await get_tree().create_timer(LAUNCH_HOLD_SEC).timeout
	if _attract != null:
		_attract.shutdown()
		_attract = null
		await get_tree().process_frame
	if _music != null:
		_music.stop()
	_busy = false
	if String(intent.get("mode", "")) == "join":
		_port = int(intent.get("port", _port))
		_join(String(intent.get("address", _join_address)))
	else:
		_port = int(intent.get("port", _port))
		_host(bool(intent.get("closed", false)))


## "Leave the queue?" before an Open Field room (M26).
func _ask_leave_queue(intent: Dictionary) -> void:
	if _stack == null:
		return
	var confirm := ConfirmPage.new()
	confirm.title = Lines.line("online", "leave_queue_title", "Leave the queue?")
	confirm.crumbs = PackedStringArray(["Online", "Queue"])
	confirm.detail = Lines.line("online", "leave_queue_detail", "A room and the queue don't mix.")
	confirm.no_text = Lines.line("online", "stay_queued", "Stay queued")
	confirm.yes_text = Lines.line("online", "leave_queue", "Leave queue")
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		Online.cancel()
		var go := intent.duplicate()
		go["queue_left"] = true
		launch(go))
	_stack.push(confirm)


## The command line's tourney (M20): drawn from a code, or the draft seat 1's profile has.
func _start_tourney_flag() -> bool:
	var t: Tourney = null
	if _tourney_flag == "resume":
		_store.seated(0)
		var found := TourneyStore.beside(_store.path).find(_store)
		t = found[1] as Tourney if not found.is_empty() else null
		if t == null:
			push_error("[boot] --tourney-resume: no tourney in progress for %s" % _store.seated(0).id)
	else:
		t = Tourney.from_code(_tourney_flag)
		if t == null:
			push_error("[boot] --tourney=%s does not read as a code" % _tourney_flag)
	if t == null:
		return false
	TourneyDirector.pending = t
	_rules = TourneyDirector.first_rules(t)
	NetClock.requested_mode = "tourney"
	return true


## The command line's Long Road (M21): rolled from a code, or the run seat 1's profile has.
func _start_road_flag() -> bool:
	var run: RoadRun = null
	if _road_flag == "resume":
		_store.seated(0)
		var found := RoadStore.beside(_store.path).find(_store)
		run = found[1] as RoadRun if not found.is_empty() else null
		if run == null:
			push_error("[boot] --road-resume: no run in progress for %s" % _store.seated(0).id)
	else:
		var r := Road.from_code(_road_flag)
		if r == null:
			push_error("[boot] --road=%s does not read as a code" % _road_flag)
		else:
			# The kit and the pool (M22): a harness may name either; otherwise Plain, and what seat 1's
			# record has unlocked.
			var sheet := _store.sheet_for(_store.seated(0).id)
			var pool: Array = Array(RoadUnlocks.unlocked(sheet))
			if RoadDirector.unlock_all:
				pool = RoadUnlocks.TABLE.map(func(e: Dictionary) -> String: return String(e.id))
			run = RoadRun.start(r, RoadDirector.start_kit, pool)
			RoadDirector.give_harness(run)
			if RoadDirector.start_at != "":
				var at := RoadDirector.start_at.split(".")
				run.place_at(at[0].to_int(), -1 if at.size() < 2 or at[1] == "last" else at[1].to_int())
			run.profiles.append(_store.seated(0).id)
			if run.people() > 1:
				run.profiles.append(_store.seated(1).id)
			RoadStore.beside(_store.path).put(run.profiles[0], run)
	if run == null:
		return false
	RoadDirector.pending = run
	_rules = RoadDirector.first_rules(run)
	NetClock.requested_mode = "road"
	return true


## The stack, the main menu, the attract and the music, for the checks and tools.
func stack() -> MenuStack:
	return _stack


func main_menu() -> MainMenu:
	return _main


func attract() -> AttractJoust:
	return _attract


func music() -> MenuMusic:
	return _music


## What Discord says while this screen is up (docs/UI_FLOW.md §6): the page on
## top's line, or the main menu's.
func menu_line() -> String:
	# Queued (M26): the queue is what the player is doing, whatever page is up.
	var queue := Online.queue_line()
	if queue != "" and not (_stack != null and _stack.top() is FoundPage):
		return queue
	var top := _stack.top() as MenuPage if _stack != null else null
	if top != null and top.discord != "":
		return top.discord
	return Lines.discord("main")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"debug_report"):
		_label.visible = not _label.visible
		_refresh()
		get_viewport().set_input_as_handled()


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
		elif arg.begins_with("--carrier="):
			_carrier = "steam" if arg.split("=", true, 1)[1] == "steam" else ""
		elif arg.begins_with("--code="):
			auto = "join"
			_carrier = "steam"
			_join_address = "lobby:%d" % LobbyCode.decode(arg.split("=", true, 1)[1])
		elif arg.begins_with("--port="):
			_port = int(arg.split("=", true, 1)[1])
			_port_named = true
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
			if Roster.is_id(bot_key) and Roster.has(bot_key):
				# A knight by id (M19): "--bot=k042".
				_rules.bot_key = bot_key
			elif not BotDifficulty.KEYS.has(bot_key):
				# Named rather than ignored, for the reason an unknown --ammo is:
				# quietly practising against a different opponent from the one
				# asked for is how a tier comparison measures nothing.
				push_error("[boot] unknown --bot=%s; expected one of %s" % [
					bot_key, ", ".join(BotDifficulty.KEYS.keys())])
			else:
				_rules.bot_key = bot_key
		elif arg.begins_with("--style="):
			# Named knights for the tier's chairs (M19): "random" or a style. Without it a tier key
			# is a plain bot, which is what every harness rides.
			var style := arg.split("=", true, 1)[1].strip_edges().to_lower()
			if style == "random" or BotStyle.PICKS.has(BotStyle.from_name(style)):
				_rules.bot_style = style
			else:
				push_error("[boot] unknown --style=%s; expected random, %s" % [style,
					", ".join(BotStyle.PICKS.map(func(st: int) -> String: return BotStyle.name_of(st)))])
		elif arg.begins_with("--landscape=") or arg.begins_with("--terrain=") \
				or arg.begins_with("--weather=") or arg.begins_with("--time="):
			_world_flag(arg)
		elif arg.begins_with("--world-seed="):
			NetClock.requested_world_seed = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--quality=") or arg.begins_with("--weather-fx=") \
				or arg.begins_with("--torch-shadows="):
			_preset_flag(arg)
		elif arg == "--profile-shipped":
			_profile_shipped = true
		elif arg == "--world-log":
			NetClock.requested_world_log = true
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
		elif arg == "--no-viewmodel":
			Viewmodel.disabled = true
		elif arg.begins_with("--render-scale="):
			_render_scale = clampf(float(arg.split("=", true, 1)[1]), 0.5, 1.0)
			_render_named = true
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
		elif arg == "--dedicated":
			_dedicated = true
		elif arg.begins_with("--orders="):
			_orders_path = arg.split("=", true, 1)[1]
		elif arg.begins_with("--ticket="):
			_ticket = arg.split("=", true, 1)[1].strip_edges()
		elif arg.begins_with("--reconnect-window="):
			TournamentGrounds.reconnect_window = clampf(float(arg.split("=", true, 1)[1]), 1.0, 600.0)
		elif arg == "--no-migrate":
			# For measuring what a migration is worth: the same run with nothing
			# standing by to take the match over. See HostMigration.
			_migrate = false
		elif arg == "--ready":
			_auto_ready = true
		elif arg == "--attract" or arg.begins_with("--attract="):
			_attract_flag = arg.split("=", true, 1)[1].to_lower() if arg.contains("=") else "on"
		elif arg == "--no-intro":
			_no_intro = true
		elif arg == "--room":
			_in_room = true
		elif arg.begins_with("--lan="):
			var lan := arg.split("=", true, 1)[1].to_lower()
			_lan = lan != "off" and lan != "0" and lan != "false"
		elif arg.begins_with("--name="):
			_names[0] = arg.split("=", true, 1)[1]
		elif arg.begins_with("--name2="):
			_names[1] = arg.split("=", true, 1)[1]
		elif arg.begins_with("--crowd="):
			var crowd := arg.split("=", true, 1)[1].strip_edges().to_lower()
			if MatchRules.CROWDS.has(crowd):
				_rules.crowd = crowd
			else:
				push_error("[boot] unknown --crowd=%s; expected one of %s" % [crowd, ", ".join(MatchRules.CROWDS)])
		elif arg.begins_with("--tourney="):
			_tourney_flag = arg.split("=", true, 1)[1].strip_edges()
			auto = "host"
			_practice = true
		elif arg == "--tourney-resume":
			_tourney_flag = "resume"
			auto = "host"
			_practice = true
		elif arg.begins_with("--tourney-pilot="):
			TourneyDirector.pilot = arg.split("=", true, 1)[1].strip_edges().to_lower()
		elif arg.begins_with("--tourney-autoride="):
			TourneyDirector.autoride = arg.split("=", true, 1)[1].strip_edges().to_lower()
		elif arg.begins_with("--tourney-withdraw="):
			TourneyDirector.act_withdraw = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--tourney-yield="):
			TourneyDirector.act_yield = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--road="):
			_road_flag = arg.split("=", true, 1)[1].strip_edges()
			auto = "host"
			_practice = true
		elif arg == "--road-resume":
			_road_flag = "resume"
			auto = "host"
			_practice = true
		elif arg.begins_with("--road-pilot="):
			RoadDirector.pilot = arg.split("=", true, 1)[1].strip_edges().to_lower()
		elif arg.begins_with("--road-autoride="):
			RoadDirector.autoride = arg.split("=", true, 1)[1].strip_edges().to_lower()
		elif arg.begins_with("--road-yield="):
			RoadDirector.act_yield = int(arg.split("=", true, 1)[1])
		elif arg == "--road-swap":
			RoadDirector.act_swap = true
		elif arg == "--road-take-seat":
			RoadDirector.act_take_seat = true
		elif arg.begins_with("--road-lives="):
			RoadDirector.start_lives = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--road-stop-towns="):
			RoadDirector.stop_after_towns = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--road-carry="):
			var carry := arg.split("=", true, 1)[1].split(",")
			RoadDirector.start_carry = [int(carry[0]), int(carry[1]) if carry.size() > 1 else 0]
		elif arg.begins_with("--road-at="):
			RoadDirector.start_at = arg.split("=", true, 1)[1].strip_edges()
		elif arg.begins_with("--road-set-lives="):
			RoadDirector.set_lives = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--road-option="):
			var picks := arg.split("=", true, 1)[1].split(",", false)
			RoadMapPage.auto_option = int(picks[picks.size() - 1]) if picks.size() > 0 else 0
			if picks.size() > 1:
				RoadMapPage.auto_options = Array(picks).map(func(p: String) -> int: return int(p))
		elif arg.begins_with("--road-kit="):
			RoadDirector.start_kit = StringName(arg.split("=", true, 1)[1].strip_edges().to_lower())
		elif arg == "--road-unlock-all":
			RoadDirector.unlock_all = true
		elif arg.begins_with("--road-give="):
			RoadDirector.start_give = Array(arg.split("=", true, 1)[1].split(",", false))
		elif arg.begins_with("--road-crowns="):
			RoadDirector.start_crowns = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--road-events="):
			RoadDirector.force_events = Array(arg.split("=", true, 1)[1].split(",", false))
		elif arg.begins_with("--road-choose="):
			for pair: String in arg.split("=", true, 1)[1].split(",", false):
				var kv := pair.split(":")
				if kv.size() == 2:
					RoadDirector.event_choices[kv[0]] = kv[1]
		elif arg.begins_with("--road-game="):
			RoadGames.forced = arg.split("=", true, 1)[1].strip_edges().to_lower()
		elif arg == "--road-bribe":
			RoadDirector.act_bribe = true
		elif arg == "--road-spoils":
			RoadDirector.act_spoils = true
		elif arg == "--road-instant":
			RoadGameView.instant = true
		elif arg.begins_with("--menu="):
			_open_route = PackedStringArray(arg.split("=", true, 1)[1].split(",", false))
		elif arg == "--profile-menu" or arg.begins_with("--profile-menu="):
			_profile_sec = float(arg.split("=", true, 1)[1]) if arg.contains("=") else 20.0
			_profile_menu = true
			_no_intro = true
	return auto


## [code]--landscape=valley[/code] and its three siblings (M17): pin one world row, or name
## [code]random[/code]. An unknown key is named and ignored, as an unknown --bot is.
func _world_flag(arg: String) -> void:
	var parts := arg.trim_prefix("--").split("=", true, 1)
	var row := parts[0]
	var key := StringName(parts[1].strip_edges().to_lower())
	var keys: Array[StringName] = {"landscape": WorldPick.LANDSCAPES, "terrain": WorldPick.TERRAINS,
		"weather": WorldPick.WEATHERS, "time": WorldPick.TIMES}[row]
	if key != WorldPick.RANDOM and not keys.has(key):
		push_error("[boot] unknown --%s=%s; expected random or one of %s" % [row, key,
			", ".join(PackedStringArray(keys))])
		return
	match row:
		"landscape":
			_rules.landscape = String(key)
		"terrain":
			_rules.terrain = String(key)
		"weather":
			_rules.weather = String(key)
		"time":
			_rules.time_of_day = String(key)


## [code]--quality=low[/code], [code]--weather-fx=reduced[/code] and
## [code]--torch-shadows=off[/code] (v0.18.1): a preset for the run, held over the settings by
## [SettingsApply] and never saved - so a Deck arm measures the preset it names and not the one
## somebody last chose. An unknown key is named and ignored.
func _preset_flag(arg: String) -> void:
	var parts := arg.trim_prefix("--").split("=", true, 1)
	var key := parts[1].strip_edges().to_lower()
	var table: Dictionary = {
		"quality": {"low": GameSettings.Quality.LOW, "medium": GameSettings.Quality.MEDIUM,
			"high": GameSettings.Quality.HIGH},
		"weather-fx": {"full": GameSettings.WeatherEffects.FULL,
			"reduced": GameSettings.WeatherEffects.REDUCED, "off": GameSettings.WeatherEffects.OFF},
		"torch-shadows": {"on": 1, "off": 0},
	}[parts[0]]
	if not table.has(key):
		push_error("[boot] unknown --%s=%s; expected one of %s" % [parts[0], key,
			", ".join(PackedStringArray(table.keys()))])
		return
	match parts[0]:
		"quality":
			SettingsApply.quality_override = table[key]
		"weather-fx":
			SettingsApply.weather_override = table[key]
		"torch-shadows":
			SettingsApply.torch_override = table[key]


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
	profiler.shipped = _profile_shipped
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
	# Steam when the session asked for it (M23): the menus' carrier, or --carrier and --code.
	var base: NetTransport = SteamTransport.make() if _carrier == "steam" else ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return base
	return DebugLatencyTransport.wrapping(base, _delay_ms, _jitter_ms, _loss_pct, _seed)


## Seat 1's knight on the main menu's badge: "Sir Aldric" over "Prestige Squire" (M16).
func _badge() -> void:
	if _main == null:
		return
	if _store == null:
		_main.set_profile("")
		return
	_main.set_profile(_store.display_name(0), TitleBook.text(_store.title_of(0)))


## Records what to connect as and hands over to the arena, which connects once
## its riders are in the tree. See [method NetClock.request_host] for why the
## order matters.
##
## [b]A closed session takes no peers and opens no port on the LAN[/b] (M14,
## docs/UI_FLOW.md §5): Duel, Practice, Same Couch, and --solo and --profile from
## the command line. --host and Open Field's Host listen.
func _host(closed := false) -> void:
	if _busy:
		return
	_busy = true
	_set_status("hosting %s%s…" % ["practice " if _practice else "",
		"closed" if closed else "on port %d" % _port])
	_hand_over_devices(closed)
	NetClock.requested_ready = _auto_ready
	NetClock.request_host(_port, ROOM_PEERS if _in_room else 4, build_transport(), _practice, _rules, closed)
	if closed:
		NetClock.migration_enabled = false
	NetClock.requested_room = _in_room
	NetClock.requested_lan = _lan
	get_tree().change_scene_to_file(ARENA)


func _join(address: String) -> void:
	if _busy:
		return
	_busy = true
	_set_status("joining %s…" % (address if _carrier == "steam" else "%s:%d" % [address, _port]))
	if _ticket != "":
		# A matchmade join (M24): no migration among strangers, and a way back on the ticket instead.
		_migrate = false
	_hand_over_devices()
	if _ticket != "":
		var claims := JoinTicket.peek(_ticket)
		NetClock.requested_ticket = _ticket
		NetClock.player_token = JoinTicket.seat_token(String(claims.get("mid", "")), String(claims.get("sub", "")))
		print("[boot] matchmade join: match %s as %s" % [claims.get("mid", "?"), claims.get("sub", "?")])
	NetClock.requested_ready = _auto_ready
	NetClock.request_join(address, _port, build_transport())
	NetClock.requested_room = _in_room
	get_tree().change_scene_to_file(ARENA)


## Hand the device claims to the arena. See
## [member NetClock.requested_devices].
## [param closed]: the session about to start takes no peers (a Duel, the couch, practice), which
## decides whose names its players go by (M23). Passed in, not read off NetClock: NetClock still
## holds the session before this one - the menus' attract joust, which is always closed.
func _hand_over_devices(closed := false) -> void:
	NetClock.requested_devices = _devices
	NetClock.requested_render_scale = _render_scale
	NetClock.requested_volume = _volume
	NetClock.requested_audio_log = _audio_log
	# The paint, from whichever of the armory and the command line last touched
	# it - which is the same store either way, so there is nothing to reconcile.
	NetClock.requested_loadouts = _session_loadouts()
	NetClock.requested_stats_path = _stats_path
	NetClock.requested_settings_path = _settings_path
	# What the room and the results call this machine's players: their profiles - "Sir Aldric",
	# wearing a title (M16) - unless the command line named them for this run (M15), which names
	# them plainly and with no title.
	var names: Array = []
	var titles: Array = []
	var profiles: Array = []
	for slot in range(_devices.size()):
		var seat := mini(slot, ProgressionStore.SLOTS - 1)
		var named := String(_names.get(slot, ""))
		var title := ""
		if named == "" and _store != null:
			named = _store.display_name(seat)
			title = TitleBook.text(_store.title_of(seat))
			# Online, the first player is who Steam says they are (M23): the Steam name with the
			# profile's honorific and title, "Ser ShadowXCC · The Unhorsed". A second player at
			# this machine has no Steam account of their own, and keeps their profile's name.
			if slot == 0 and _online_names(closed):
				var honorific := _store.seated(seat).honorific
				named = "%s %s" % [honorific, SteamLink.persona] if honorific != "" else SteamLink.persona
		names.append(named)
		titles.append(title)
		if _store != null:
			profiles.append(_store.seated(seat).id)
	NetClock.requested_names = names
	NetClock.requested_titles = titles
	NetClock.requested_profiles = profiles
	# The seats the menus picked are remembered for the next run (settled at Start M16: per seat).
	if _store != null and _store.has_unsaved():
		_store.flush()
	# Identity and the successor's port, for a handover (M9). The token is only
	# overridden when a flag named one: NetClock mints one for itself, and a
	# harness names them so a log reads "alice" rather than a number.
	NetClock.requested_migration_port = _migrate_port
	if not _token.is_empty():
		NetClock.player_token = _token
	NetClock.migration_enabled = _migrate


## Whether this session's names are Steam's (M23): Steam is up, and the session is Open Field's -
## online, with people from elsewhere. A Duel, the couch, a tourney or the Long Road is about the
## profiles, and keeps their names.
func _online_names(closed: bool) -> bool:
	return SteamLink.up and NetClock.requested_mode in ["host", "join", ""] and not closed and not _practice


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
	var top := _stack.top() as MenuPage if _stack != null else null
	if top != null:
		top.say("Failed: %s" % reason)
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
