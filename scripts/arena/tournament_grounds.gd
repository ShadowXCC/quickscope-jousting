extends Node3D
class_name TournamentGrounds
## The playable arena. Builds the grounds, then gives every player at this
## machine a window on it, wired to whichever rider they turn out to own.
##
## Everything here is the client half of the split in docs/DESIGN.md: the
## simulation under [MatchSim] does not know this scene exists, which is what
## will let a dedicated server run it headless.
##
## [b]This scene is also where the match becomes something a person plays.[/b]
## The sim rides as soon as both lanes are filled, which is what the harnesses
## need; a person needs to be asked first. So the arena switches
## [member MatchSim.require_ready] on, puts the prompt on the [Hud], and sends
## the keypress back - the sim stays the arbiter of when a round forms, and the
## only new thing it learns is that somebody pressed something.
##
## [b]From M6 the per-player half of that lives in [SplitscreenManager].[/b] The
## camera, the scope, the HUD and the input were fields here while a machine had
## one player; they are now a [PlayerView] each, one per person on the sofa. What
## is left in this scene is what the whole machine shares: the grounds, the
## recording, the replay, and the keys that belong to nobody in particular.
##
## [b]The pause is one of those shared things (v0.13.1).[/b] There is one window
## and one menu, so either player opens it and it covers both halves - matching
## how this scene already treats leaving, the round reset and adding a bot. What
## the pause actually does depends on who else is in the session, and that
## decision lives here because this is the node that can see both the session
## and the devices: see [method _open_pause].

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const PAUSE_MENU := preload("res://scenes/ui/pause_menu.tscn")
## Where "leave the match" goes. Not preloaded: this scene would then hold the
## title screen open for the whole match, and the point of leaving is to be rid
## of this one.
const BOOT := "res://scenes/boot.tscn"

@onready var _arena: ArenaBuilder = $Arena
@onready var _sim: MatchSim = $MatchSim
@onready var _overlay: DebugOverlay = $DebugOverlay

var _split: SplitscreenManager
var _shots: ShotView
var _recorder: ReplayRecorder
var _killcam: Killcam
## The bots on the line, one per bot-filled chair. A list rather than one,
## because a 2v2 can have three of them: an arena that kept only the last would
## leave two riders sitting still.
var _bots: Array[BotRider] = []
## The save file, opened once for the whole match: the paint this machine's
## players are wearing comes out of it and everything they earn goes back into
## it (M8).
var _store: LocalProgressionStore
var _stats: StatsTracker
var _dresser: CamoDresser
## The sound of the arena, and the herald over it (M11). One mixer for the
## machine, one herald per player.
var _mixer: AudioMixer
var _audio: ArenaAudio
var _heralds: Array[Herald] = []
## The pause menu, and what a player has dialled in (v0.13.1). The settings
## store is opened here for the reason the progression store is: it is edited on
## this screen and read by the windows this screen builds. See _open_settings.
var _pause: PauseMenu
## A Steam invite arriving during a match (M23).
var _invite_toast: InviteToast
## The roster's voice (v0.13.3), through the arena's own mixer.
var _ui_sound := UiSound.through(null)
var _settings: LocalSettingsStore
## The master volume as the settings file last had it (v0.13.2).
##
## [b]So that moving the field-of-view slider cannot undo [code]--mute[/code].[/b]
## [method _on_settings_changed] fires for whichever of the four numbers moved
## and used to push the file's volume to the bus every time, which overwrote the
## level [Boot] put in force from the command line. The level is only touched now
## when this value is what actually changed.
var _volume_dialled := -1.0
## Whether a setting has moved since the file was last written (v0.13.2).
var _settings_dirty := false
## The lobby room (M15, docs/UI_FLOW.md §4.9), in every arena and dormant until there is one, and
## what it puts over the arena: the Pavilion, the results, the chat feed, a spectator's camera.
var _room: Room
var _screen: RoomScreen
## The world around the lists, rebuilt behind a fade whenever the host rolls a new one (M17).
var _worlds: WorldSwap
## The tourney's director (M20): at a fixed path in every arena, like the room, and dormant unless
## this session was launched as a tourney.
var _director: TourneyDirector
## The Long Road's director (M21): at the next fixed path, dormant unless this session is a road.
var _road: RoadDirector
## The Grand Tourney's (M27): at the next fixed path, before the session, dormant unless a tourney
## server speaks - or, on one, its mouthpiece.
var _grand: GrandDirector
## The stands and their crowd (M20), as full as the rules' crowd says.
var _stands: ArenaStands


func _ready() -> void:
	# A dedicated server has nobody to draw for (M24): its own, much shorter, composition.
	if NetClock.dedicated:
		_ready_dedicated()
		return
	_arena.build(LAYOUT)
	# The stands are their own node beside the dressing (M20), up behind the veil with the world.
	_stands = ArenaStands.new()
	_stands.setup(LAYOUT)
	_arena.add_child(_stands)
	if NetClock.is_server and NetClock.requested_rules != null:
		_stands.set_level(NetClock.requested_rules.crowd_level(), NetClock.requested_rules.crowd_scale)
	# Before the session, so the first world the host publishes is caught - and behind its veil from
	# the first frame, so nobody sees the bare field the world is about to stand around.
	var veil := CanvasLayer.new()
	veil.name = "WorldVeil"
	# Over the views and their HUDs (2) and the chat feed (3), under the room's pages (9) and the
	# pause menu (10), which have to stay readable while a world changes behind them.
	veil.layer = 8
	add_child(veil)
	_worlds = WorldSwap.new()
	_worlds.name = "WorldSwap"
	add_child(_worlds)
	_worlds.setup(_arena, veil)
	_worlds.hold = func() -> bool: return _killcam != null and _killcam.is_playing()
	_sim.world_published.connect(_worlds.want)

	# How many people are at this machine is something only the lobby or the
	# command line can know, so the sim is told before it asks the host for
	# chairs. See MatchSim.local_players.
	_sim.local_players = maxi(1, NetClock.requested_devices.size())
	# A tourney seats the people its next match has (M20): a benched couch player has no chair.
	var tourney := TourneyDirector.pending if NetClock.requested_mode == "tourney" else null
	if tourney != null:
		# No round forms under the draw or the bracket: the director starts each match when its
		# page comes down (RIDE, NEXT MATCH).
		_sim.hold_start = true
		_sim.local_players = tourney.lineup_for(tourney.next_ride()).size()
		if TourneyDirector.pilot != "":
			# Harness only: the people's chairs are the pilot's bots, so nobody here takes one.
			_sim.local_players = 0
	# A Long Road seats the people its run has (M21), and no round forms under its map.
	var road := RoadDirector.pending if NetClock.requested_mode == "road" else null
	if road != null:
		_sim.hold_start = true
		_sim.local_players = road.people()
		if RoadDirector.pilot != "":
			_sim.local_players = 0
	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.seat_assigned.connect(_on_seat_assigned)
	# A person is watching, so the first round waits to be asked for. See the
	# class comment, and MatchSim.require_ready for why this is not the default.
	_sim.require_ready = true
	# The paint, before the sim is told anything: what this machine's players are
	# wearing is declared as part of asking for a chair, so the save file has to
	# be open before [method MatchSim.begin] runs. See _open_store.
	_open_store()
	# The paint goes on in CamoDresser rather than here, so the armory check
	# exercises the same rule this scene does. See CamoDresser.
	_dresser = CamoDresser.new()
	_dresser.name = "CamoDresser"
	add_child(_dresser)
	_dresser.attach(_sim)
	_overlay.setup(_sim)
	# Before the windows, because what a player dialled in is what their camera
	# comes up on.
	_open_settings()

	# One window per player, each with a camera from the first frame - so
	# somebody still waiting for a chair sees the arena rather than a grey void.
	_split = SplitscreenManager.new()
	add_child(_split)
	_split.setup(_sim, NetClock.requested_devices, NetClock.requested_render_scale,
		_settings.settings)
	_split.ready_declared.connect(_on_ready_declared)
	_split.seat_requested.connect(_on_seat_requested)
	_split.skip_requested.connect(_on_skip_requested)

	_shots = ShotView.new()
	_shots.name = "ShotView"
	add_child(_shots)
	_shots.attach(_sim)

	# [b]The sound, and the herald over it (M11).[/b] One mixer for the machine
	# - there is one set of speakers however many people are on the sofa - and
	# one [Herald] per player, because what just happened to one of them did not
	# necessarily happen to the other.
	_mixer = AudioMixer.new()
	_mixer.name = "AudioMixer"
	_mixer.dry = NetClock.requested_audio_log
	add_child(_mixer)
	# Every bus at its setting, then the Master at the run's own level, which the command line
	# may hold (SettingsApply.volume_override).
	SettingsApply.apply(_settings.settings)
	SettingsApply.apply_bindings(_settings.bindings)
	AudioMixer.set_level(NetClock.requested_volume)
	_audio = ArenaAudio.new()
	_audio.name = "ArenaAudio"
	add_child(_audio)
	_audio.attach(_sim, _mixer, _split.views())
	_worlds.swapped.connect(_audio.set_world)
	_audio.crowd_reacted.connect(func(_kind: StringName, amount: float) -> void: _stands.cheer(amount))
	# The weather (M18): rain on every window, lightning on the match's tick - or the killcam's,
	# so a replay shows the flash its tick had - and thunder from where the bolt landed.
	var weather := _arena.weather()
	if weather != null:
		for view: PlayerView in _split.views():
			view.watch_weather(weather)
		weather.tick_source = func() -> int:
			return _killcam.replay_tick() if _killcam != null and _killcam.is_playing() \
				else NetworkTime.tick
		weather.live_source = func() -> bool: return _killcam == null or not _killcam.is_playing()
		weather.struck.connect(_audio.thunder)
	for view: PlayerView in _split.views():
		var herald := Herald.new()
		herald.name = "Herald%d" % (view.slot + 1)
		add_child(herald)
		herald.watch(_sim, view.slot)
		# The line goes to that player's own half of the screen and the horn
		# goes to the one set of speakers, which is why they are wired apart.
		herald.announced.connect(_on_announced.bind(view))
		_heralds.append(herald)

	# Recording starts with the arena and runs for the whole match: a killcam
	# cannot ask for the seconds before it was wanted.
	_recorder = ReplayRecorder.new()
	_recorder.name = "ReplayRecorder"
	add_child(_recorder)
	_recorder.setup(_sim)

	_killcam = Killcam.new()
	_killcam.name = "Killcam"
	add_child(_killcam)
	# Every window watches the same replay. See Killcam.views.
	_killcam.views = _split.views()
	_killcam.setup(_sim, _recorder, _shots)

	# Built and hidden rather than instanced on the keypress, for the reason
	# Boot gives for the armory (see Boot._build_lobby): doing the work when
	# the key is pressed is a stall on the one screen that must not have one.
	_pause = PAUSE_MENU.instantiate()
	add_child(_pause)
	_pause.setup(_settings)
	_pause.sound(_mixer)
	_ui_sound.use(_mixer)
	_pause.resumed.connect(_close_pause)
	_pause.settings_changed.connect(_on_settings_changed)
	_pause.leave_requested.connect(_on_leave_requested)
	_pause.quit_requested.connect(_on_quit_requested)

	# The room, before the session: it is addressed by path like everything else, and a host's first
	# word to a joiner may be its room (M15). See Room.
	_room = Room.new()
	add_child(_room)
	# The Grand Tourney's mirror (M27), before the session for the same reason: a tourney server's
	# first word may be its bracket. Dormant unless one speaks.
	_grand = GrandDirector.new()
	add_child(_grand)

	# Connect only now, with the riders already in the tree. Doing it the other
	# way round means the host starts replicating to a peer whose riders do not
	# exist yet; see NetClock.request_host.
	#
	# [b]A join that fails goes back to the Join page with the reason (M14).[/b]
	# It used to return here and strand the player in an empty arena with no
	# way out but Escape; docs/UI_FLOW.md §4.3 names this line.
	if NetClock.has_pending():
		var joining := not NetClock.requested_closed and NetClock.requested_join_address != "" \
			and NetClock.requested_mode == "join"
		if joining:
			_show_connecting()
		# Only while connecting: once the session is up, a host going away is the migration's
		# business (M9), exactly as it was.
		NetClock.session_failed.connect(_on_session_failed)
		var err := await NetClock.start_pending()
		if NetClock.session_failed.is_connected(_on_session_failed):
			NetClock.session_failed.disconnect(_on_session_failed)
		_hide_connecting()
		if err != OK:
			return
	# A matchmade client dials its server again if the link goes (M24), rather than migrating.
	if NetClock.requested_ticket != "" and not NetClock.is_server:
		NetClock.reconnect_armed = true
		NetClock.server_lost.connect(_on_server_lost)
		# Once the results are in, the server leaving is the end of the evening, not a lost link.
		# A Grand Tourney's server rides many matches (M27): only its end is the end - see GrandDirector.
		_room.results_ready.connect(func(_data: Dictionary) -> void:
			if _room.mode != "grand":
				NetClock.reconnect_armed = false)
	# Watching before the first chair is claimed, so a bot filling one is seen:
	# the bucket a match counts in is decided by whether anything in the arena is
	# not a person. See StatsTracker.
	_stats = StatsTracker.new()
	_stats.name = "StatsTracker"
	add_child(_stats)
	_stats.configure(_sim, _store)

	_sim.begin(NetClock.is_server)

	# The dummies are the host's choice and arrive with the rules, so they go up
	# once the session is up rather than with the grounds. On a client that is
	# after the host has said what match this is; see MatchSim._apply_practice_range.
	_sim.rules_published.connect(_on_rules_published)
	_raise_dummies()

	# Practice fills every empty chair, and so does Same Couch's 2v2 (M14), which is not called
	# practice: the pair are on one horse and the other is the bots'.
	if NetClock.requested_practice or NetClock.requested_fill:
		_fill_practice_lane()
	# A chair claimed before this scene finished coming up has already fired the
	# signal above, so an unattended run has to be asked once more here - for
	# every player, because a pair is two chairs on the line.
	if NetClock.requested_ready:
		for slot in _sim.local_riders.size():
			_sim.set_local_ready(true, slot)

	# The room, or just the results for a session that has none (M15).
	_room.begin(_sim, NetClock.requested_room and NetClock.is_server, NetClock.requested_closed,
		NetClock.requested_lan)
	_screen = RoomScreen.new()
	add_child(_screen)
	_screen.setup(_sim, _room, _split, _killcam, _mixer)
	_screen.spoils = _spoils
	_screen.covering_changed.connect(_on_covering_changed)
	_screen.leave.connect(_on_screen_leave)
	_screen.ride_again.connect(_on_ride_again)
	_pause.room = _room
	# Always in the tree, at one path; it wakes only for a tourney (M20).
	_director = TourneyDirector.new()
	add_child(_director)
	_director.setup(self, _sim, _room, _screen, _split, _store, _stats, _worlds, _mixer, _arena)
	if _director.active:
		_pause.tourney = true
		for view: PlayerView in _split.views():
			view.hud().in_tourney = true
		_pause.yield_requested.connect(_director.yield_match)
		_pause.withdraw_requested.connect(_director.withdraw)
	_grand.setup(self, _sim, _room, _screen, _split, _store, _stats, _worlds, _mixer, _arena)
	_road = RoadDirector.new()
	add_child(_road)
	_road.setup(self, _sim, _room, _screen, _split, _store, _stats, _worlds, _mixer, _arena)
	if _road.active:
		_pause.road = true
		for view: PlayerView in _split.views():
			view.hud().in_tourney = true
			view.hud().road = _road
		_pause.yield_requested.connect(_road.yield_joust)
		_pause.withdraw_requested.connect(_road.save_and_quit)
	if _screen.is_covering():
		_on_covering_changed(true)
	# Steam invites during a match (M23).
	_invite_toast = InviteToast.new()
	_invite_toast.name = "InviteToast"
	add_child(_invite_toast)
	_pause.join_invite_requested.connect(func() -> void:
		var invite := SteamLink.pending_invite
		if not invite.is_empty():
			_ask_leave_for(int(invite.lobby), SteamLink.name_of(int(invite.from))))
	SteamLink.invited.connect(_on_steam_invited)
	SteamLink.join_asked.connect(_on_steam_join_asked)
	# A Grand Tourney invite (M27) waits for the menus: its code is taken there.
	SteamLink.grand_asked.connect(func(code: String) -> void:
		SteamLink.launch_grand = code
		_invite_toast.show_line(Lines.line("grand", "invite_later", "Grand Tourney invite · join from the menus")))
	# A party invite (M28) waits for the menus too.
	SteamLink.party_asked.connect(func(code: String) -> void:
		SteamLink.launch_party = code
		_invite_toast.show_line(Lines.line("online", "party_later", "Party invite · join from the menus")))
	# The queue running in the background (M26): a match found during a local one asks first, over
	# the pause menu, and accepting leaves this match by its own way out.
	if not _sim.matchmade:
		Online.found.connect(_on_online_found)
		Online.ride.connect(leave_for_matchmade)
		_pause.leave_queue_requested.connect(func() -> void: Online.cancel())


## The barrier is as long as the pass and withdrawn through a turnaround, so the
## mesh follows what the simulation resolves shots against - both derived from
## the same tick, so they cannot drift apart.
##
## Through a killcam the tick is the replay's, for the same reason: the lists
## were a different length two seconds ago, and a replay of a pass ridden inside
## a 280 m barrier must not be staged inside a 500 m one.
func _process(_delta: float) -> void:
	if _sim == null or _arena == null:
		return
	_arena.set_barrier_length(_sim.barrier_length_at(_killcam.replay_tick()
		if _killcam != null and _killcam.is_playing() else NetworkTime.tick))


## A chair at this machine changed hands. The window is wired by
## [SplitscreenManager]; what is left here is the arena-wide bookkeeping.
func _on_local_rider_assigned(_rider: Rider, slot: int) -> void:
	# Which lanes are "ours", for telling our own tracers apart, and which scope
	# a hit marker belongs to. Rebuilt whole rather than appended to: a couch
	# pair can be on two lanes at once, and either of them can change chairs.
	_shots.local_lanes.clear()
	_shots.scopes.clear()
	_shots.muzzles.clear()
	for i in _sim.local_riders.size():
		var seated := _sim.local_riders[i]
		if not _shots.local_lanes.has(seated.lane):
			_shots.local_lanes.append(seated.lane)
		if i < _split.count():
			_shots.scopes[seated.target_id()] = _split.views()[i].scope()
			# Its own tracer from its own hands (M29).
			_shots.muzzles[seated.target_id()] = _split.views()[i]
	# The audio tells its own tracers apart the same way, and for the same
	# reason: your own rifle is heard at the muzzle and everybody else's is
	# heard across the lists a second later.
	if _audio != null:
		_audio.local_lanes = _shots.local_lanes.duplicate()

	# Only if somebody here is aiming with it. Two pad players never want the
	# cursor taken away from them.
	if _split.uses_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if NetClock.requested_ready:
		_sim.set_local_ready(true, slot)


## A herald spoke. The line goes on that player's HUD and the horn goes to the
## speakers.
##
## [b]Only one horn, however many people are watching.[/b] Two heralds calling
## the same round on a splitscreen machine would blow the same note twice, a
## frame apart, which is a flam rather than a fanfare. Slot 0's horn is the one
## that sounds; both players still read their own line, which is the half that
## differs between them.
func _on_announced(line: String, sting: StringName, _weight: int, view: PlayerView) -> void:
	view.say(line)
	# Said out loud as well as shown, in the same shape as every other subsystem
	# in this project: a line on a HUD is invisible to a harness, and M11's
	# done-when is partly a claim about what the herald calls things.
	if view.slot == 0:
		print("[herald] %s" % line)
	if sting != &"" and _mixer != null and view.slot == 0:
		_mixer.play_flat(sting, AudioMixer.HERALD)


## A line on every player's HUD, with the horn (M22: the Long Road's SECOND WIND and REMOUNT).
func herald_say(line: String) -> void:
	for herald: Herald in _heralds:
		herald.say(line, SoundBank.HORN_SHORT, Herald.Weight.KILL)


## A chair claimed by [constant MatchSim.BOT_PEER_ID] needs something filling in
## its input, and that something is host-side. Wired from the assignment signal
## rather than from [method _fill_practice_lane] so that it also covers a chair
## the host fills later - which is the one place M7's bots appear, exactly where
## M2's note said they would.
##
## [b]What kind of bot is the rules' business, not this scene's.[/b] The host
## picked it in the lobby or on the command line and broadcast it with the seat
## mapping, so every peer can say what it is watching and a bot cannot differ
## between two accounts of the same match. See [member MatchRules.bot_key].
func _on_seat_assigned(_target: int, _peer_id: int) -> void:
	_drive_bots()


## [b]Every chair, every time it could have changed (M15).[/b] Until the lobby room a bot sat
## down once and never got up; now a bot makes way for a person who arrives, the host takes one
## out of a chair, or swaps a squire for a champion without the chair changing hands. So the
## drivers are reconciled with the table whenever the seats or the rules move: a bot's chair has
## a driver of its own tier, and any other chair has none.
func _drive_bots() -> void:
	if not NetClock.is_server or _sim == null:
		return
	for target: int in SeatTable.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null:
			continue
		var driver := rider.get_node_or_null("BotRider") as BotRider
		if _sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
			if driver != null:
				_bots.erase(driver)
				rider.remove_child(driver)
				driver.queue_free()
				# Left as it was, the bot's last throttle would drive the chair until somebody
				# else's input arrives - or for ever, if nobody sits down.
				rider.input.clear()
			continue
		var bot := _sim.rules.bot_for(target)
		if driver != null and driver.bot != null and driver.bot.key() == bot.key():
			continue
		if driver != null:
			_bots.erase(driver)
			rider.remove_child(driver)
			driver.queue_free()
		driver = BotRider.new()
		driver.name = "BotRider"
		driver.setup(rider, _sim, bot)
		rider.add_child(driver)
		_bots.append(driver)
		print("[arena] lane %s %s: %s%s" % [
			RailsPath.lane_name(Hitboxes.lane_of_target(target)),
			Hitboxes.seat_name(Hitboxes.seat_of_target(target)),
			bot.key(), " (%s, %s)" % [bot.describe(), BotStyle.name_of(bot.style)] \
				if bot.knight_id != "" else ""])


## Fill every chair nobody is in, so practice is the match the rules describe.
func _fill_practice_lane() -> void:
	var filled := _sim.fill_bot_seats()
	if filled == 0:
		print("[arena] no free chair for a bot")
	else:
		print("[arena] %d bot(s) on the line: %s" % [filled, _sim.rules.bot().key()])


## Stand the practice dummies up, or take them down, to match the rules.
##
## The simulation already holds them - they are part of what a shot resolves
## against ([member LagCompensation.practice]) - so this is only the meshes. They
## are built from the same [PracticeRange] the rays are tested against, which is
## the discipline [ArenaBuilder] already keeps for the barrier and the rails.
func _raise_dummies() -> void:
	if _arena == null or _sim == null or _sim.lag == null:
		return
	_arena.build_dummies(_sim.lag.practice)


func _on_rules_published(rules: MatchRules) -> void:
	_raise_dummies()
	if _stands != null and rules != null:
		_stands.set_level(rules.crowd_level(), rules.crowd_scale)
	# A chair's bot is a rule (M15): a new tier for a chair already held is a new driver.
	_drive_bots()


## A player pressed ready. Ignored by the sim unless it is actually waiting on
## that chair, so it costs nothing to send and needs no state here.
func _on_ready_declared(slot: int) -> void:
	# The roster is a selection screen without being a menu (v0.13.3), so it
	# gets the menus' sounds: cycling to the next chair is the selection moving,
	# and declaring ready is one of the big confirms that get the airhorn (M14,
	# docs/UI_FLOW.md §2.3). Wired here rather than in SplitscreenManager, which
	# reads hands and has no business holding a mixer.
	_ui_sound.big()
	_sim.set_local_ready(true, slot)


## [b]The roster, asked for on the line rather than in the menu.[/b] M5 decided
## players claim the chair they want, and the lobby cannot offer that: it runs
## before the session exists, so it does not know how many people there are, let
## alone which chairs they are in. The arena does, and it is where the other
## riders are visible - the same reasoning that put readiness here (see
## [member MatchSim.require_ready]).
##
## Refused by the host unless the chair is free and offered by the team size, so
## asking for a chair somebody else is in does nothing. From M6 the request
## carries which player is asking, or one half of a sofa would throw the other
## out of its chair.
func _on_seat_requested(target: int, slot: int) -> void:
	_ui_sound.move()
	_sim.request_seat(target, slot)


func _on_skip_requested() -> void:
	if _killcam != null:
		_killcam.skip()


## The keys that belong to the machine rather than to a player: leaving,
## resetting the round, and adding a bot.
##
## [b]Readiness, the roster and the killcam skip have moved out of here.[/b] They
## are per-player, and this function cannot be: an [InputEvent] arriving at the
## arena has already lost which device sent it as far as the action map is
## concerned, so one player pressing ready would have readied both chairs. They
## are read off each player's own device in [SplitscreenManager] and arrive here
## as signals. What is left is deliberately shared - there is one window to
## close, one round to put back on the line, and one arena to add a bot to.
func _unhandled_input(event: InputEvent) -> void:
	# [b]A page over the arena owns the keys (M15).[/b] The room, the results and the chat handle
	# their own; nothing here may answer under them - the pause menu least of all, which would open
	# over the room with a second way out.
	if _screen != null and _screen.is_covering():
		return
	if event.is_action_pressed(&"pause_menu"):
		# Escape, or the pad's Start. One menu for the machine, whichever
		# player asked for it - the same way leaving, resetting the round and
		# adding a bot are already machine-wide. See _open_pause.
		get_viewport().set_input_as_handled()
		_open_pause()
		return
	# [b]Nothing below this line while the menu is up.[/b] An online pause does not
	# freeze the tree, so without this the round could be restarted, a bot added,
	# and the readiness floor answered, all from inside an open menu. Offline was
	# safe only by accident, a frozen tree never reaching this function at all
	# (v0.13.2). [PauseMenu] handles its own keys first and consumes the press
	# that closes it, so returning here cannot trap a player in the menu.
	if _pause != null and _pause.is_open():
		return
	# In a room the room starts matches, seats people and readies them; the machine-wide keys below
	# are the command line's playtest keys, and would go round it.
	if _room != null and _room.active:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _split != null and _split.uses_mouse() \
				and not _sim.local_riders.is_empty():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	# A tourney's matches are the director's to start and end (M20): no playtest keys. The Long
	# Road's too (M21).
	if (_director != null and _director.active) or (_road != null and _road.active):
		return
	if event.is_action_pressed(&"ride_reset"):
		# One key, two jobs, decided by whether there is a match left to ride:
		# a finished match restarts at nothing all, and anything else puts the
		# current round back on the line. The second is the playtest key M1
		# added; the first is the rematch M4's scoreboard offers.
		if _sim.match_over():
			_sim.restart_match()
		else:
			_sim.restart_round()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_B:
		# Add a bot to a host already running, for when the second player has
		# not turned up.
		_fill_practice_lane()
	elif _ready_press(event):
		# Anything at all, while exactly one chair here is waiting. The named key
		# still works and is still what a splitscreen pair is told to press; this
		# is the floor under it, so a player cannot be left reading a prompt that
		# nothing they try answers.
		_sim.set_local_ready(true, _sim.sole_awaiting_slot())
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		# The cursor is handed back by the menu; a click on a player's half of the
		# screen is how the game takes it again. The menu-open case this used to
		# guard against itself is covered by the return at the top of this
		# function now, which covers every other key as well (v0.13.2).
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _split != null \
				and _split.uses_mouse():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Whether [param event] should be taken as "ready", on the strength of there
## being exactly one chair here that could have meant it.
##
## [b]Why this exists at all.[/b] The prompt said ENTER and Enter did nothing:
## [method InputDevice.just_pressed] could never report an edge, so the only way
## into a match was the round-reset key, which starts a round without anybody
## being ready. That bug is fixed, but a prompt whose single key is the single
## point of failure is the part worth not rebuilding.
##
## A mouse button counts only once the cursor is already captured, because while
## it is visible the click's job is to take it back - see the branch below, and
## [code]LocalPlayer._process[/code], which refuses the trigger for the same
## reason. Echoes are ignored so a held key readies one chair, not both halves
## of a sofa in turn.
func _ready_press(event: InputEvent) -> bool:
	if _sim == null or _sim.sole_awaiting_slot() < 0:
		return false
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).pressed \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	return false


# --- The pause (v0.13.1) ---

## Open the menu. Public because tools/screenshot.gd opens it to photograph it,
## and because a dev tool reaching into a private handler is how a refactor
## breaks a tool nobody runs in CI - the same argument [method Boot.open_armory]
## is public for.
func open_pause() -> void:
	_open_pause()


func close_pause() -> void:
	_close_pause()


## The menu itself, for a tool that wants to photograph the settings panel.
func pause_menu() -> PauseMenu:
	return _pause


## Put the menu up, and stop the match if stopping it would stop nobody else.
##
## [b]Offline it freezes, online it only covers.[/b] A solo or practice session
## is one person's time and genuinely stops ([method NetClock.freeze]); a
## session with real peers keeps riding, because the alternative is either
## stopping three other people's pass or quietly playing on with the player's
## hands off the controls while they believe the game is paused. The menu says
## which of the two it is, in a line, because it is the one thing a player most
## needs told.
##
## [b]The input is suspended either way.[/b] A frozen tree already stops the
## devices by stopping their [code]_process[/code]; an online pause does not,
## and a held trigger under an open menu would be a shot nobody asked for. See
## [member InputDevice.suspended] - and note that swallowing the event cannot do
## this job, because per-player input is polled rather than read off the queue.
func _open_pause() -> void:
	if _pause == null or _pause.is_open():
		return
	if _split != null:
		_split.set_input_suspended(true)
	# The cursor comes back first: it is the only way to use the menu, and on a
	# frozen tree nothing else is going to hand it over.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var solo := NetClock.is_solo()
	if solo:
		NetClock.freeze()
	_pause.conditions = _sim.world_pick.describe() if _sim != null and _sim.world_pick != null else ""
	_pause.open(solo)
	print("[pause] %s" % ("the match is stopped" if solo else "the pass rides on"))


## Take it down again, exactly reversing the above.
func _close_pause() -> void:
	if _pause == null or not _pause.is_open():
		return
	_pause.close()
	_flush_settings()
	# Thawed before the hands go back on: the realignment inside thaw() writes
	# netfox's tick counter, and a device that answered a frame early would be
	# read against a tick that is about to move.
	NetClock.thaw()
	if _split != null:
		_split.set_input_suspended(false)
	if _split != null and _split.uses_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("[pause] riding on at tick %d" % NetworkTime.tick)


## A slider moved. The settings object is held live by every window, so what is
## left is the two things that are not a number in a view: the Master bus, and
## the file.
##
## [b]Flushed on every change, not on the way out[/b], for the reason the armory
## gives: a player who dials something in and then kills the process should not
## lose it, and the file is a few hundred bytes written through a temporary.
func _on_settings_changed() -> void:
	if _settings == null:
		return
	# The machine's half is already applied by the Tinkerer (SettingsApply); what is left is the
	# per-player half, which every window holds a copy of.
	_volume_dialled = _settings.settings.master_volume
	if _split != null:
		_split.apply_settings(_settings.settings)
	# [b]Applied live, written on the way out.[/b] Every slider step used to run a
	# full atomic save - temporary, read back, parsed, two renames - so one drag of
	# the mouse slider was about 77 of them, and an unwritable path said so 77
	# times. The file is still written before anything that ends the session, so
	# what the armory's note promises - that a player who dials something in does
	# not lose it - still holds (v0.13.2).
	_settings_dirty = true


## Write the settings file if anything moved. Called from every way out of the
## menu, and from both ways out of the match (v0.13.2).
func _flush_settings() -> void:
	if _settings == null or not _settings_dirty:
		return
	_settings_dirty = false
	_settings.touch()
	var err := _settings.flush()
	if err != OK and _split != null:
		_split.say("Could not save settings: error %d" % err)


# --- The room's pages (M15) ---

## A page went up over the arena or came down: the hands come off the controls under it, and the
## cursor is the page's while it is up.
func _on_covering_changed(covering: bool) -> void:
	if _split != null:
		_split.set_input_suspended(covering)
	if covering:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif _split != null and _split.uses_mouse() and not _sim.local_riders.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Out of the room or off the results page: where to, and what to say there.
func _on_screen_leave(note: String, route: PackedStringArray) -> void:
	if route.size() == 1 and route[0] == RoomScreen.TO_MAIN:
		MenuMemory.route = PackedStringArray()
	elif not route.is_empty():
		MenuMemory.route = route
	# A note needs a page to be said on, and a command-line session has no route: land on Join, as
	# a failed join already does (M14).
	if note != "" and MenuMemory.route.is_empty():
		MenuMemory.route = PackedStringArray(["lists", "open_field", "join"])
	_back_to_menus(note)


## The results page's RIDE AGAIN, for a session that is not a room: the rematch R always was.
func _on_ride_again() -> void:
	if NetClock.is_server and _sim.match_over():
		_sim.restart_match()


## What Discord says while a page is over the arena (docs/UI_FLOW.md §6), or empty for the match.
func menu_line() -> String:
	return _screen.menu_line() if _screen != null else ""


## The tourney's director, for the checks and tools/menu_shots.sh.
func director() -> TourneyDirector:
	return _director


## The Long Road's director (M21), for Discord, the checks and tools/road_shots.sh.
func road_director() -> RoadDirector:
	return _road


## The Grand Tourney's mirror (M27), for Discord, the checks and tools/grand_shots.sh; on a server,
## its mouthpiece.
func grand_director() -> GrandDirector:
	return _grand


## The world changer, for the checks and the shot tools.
func worlds() -> WorldSwap:
	return _worlds


func arena() -> ArenaBuilder:
	return _arena


## The room, for the checks and tools/menu_shots.sh.
func room() -> Room:
	return _room


func room_screen() -> RoomScreen:
	return _screen


# --- The dedicated server (M24, docs/DESIGN.md "Online play") ---

## The server's director, on a dedicated server only.
var _dedicated: DedicatedHost


## A dedicated server's arena: the sim, the room and the director, at the paths a client's arena has
## them (RPCs are addressed by path), and nothing a person would look at or listen to.
##
## [b]What is left out, and why it matters.[/b] The grounds are never built and the riders' and
## horses' views stand still: there is no window. No splitscreen, shot view, mixer, heralds,
## recorder, killcam, pause menu or camo dresser - all of it is somebody's screen or speakers. No
## [StatsTracker] either: its save would write a progression file into the container every round.
## The bots are driven, because a casual leaver's knight rides here.
func _ready_dedicated() -> void:
	set_process(false)
	set_process_unhandled_input(false)
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	_quiet_views()
	_sim.local_players = 0
	_sim.require_ready = true
	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.rules_published.connect(func(_rules: MatchRules) -> void: _drive_bots())
	_room = Room.new()
	add_child(_room)
	_grand = GrandDirector.new()
	add_child(_grand)
	var orders := DedicatedHost.pending_orders
	# A Grand Tourney's server (M27) rides a whole tourney; a joust's, one match.
	if orders.is_grand():
		var host := GrandHost.new()
		host.director = _grand
		_dedicated = host
	else:
		_dedicated = DedicatedHost.new()
	add_child(_dedicated)
	# Gated before the port opens, so nobody is ever dealt a chair a ticket did not earn.
	_sim.matchmade = true
	var err: Error = await NetClock.start_pending()
	if err != OK:
		print("[dedicated] could not listen: error %d" % err)
		get_tree().quit(3)
		return
	_sim.begin(true)
	_room.mode = orders.mode
	_dedicated.setup(_sim, _room, orders)
	_room.begin(_sim, true)
	if orders.is_grand():
		# Nothing rides until the tourney's first match is set up behind the bracket.
		_room.hold()


## The riders' and horses' views, stopped and hidden: a server has nothing to animate them for.
func _quiet_views() -> void:
	for mount: Mount in _sim.mounts.values():
		var stack: Array[Node] = [mount]
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			if node is MountView or node is RiderView:
				node.process_mode = Node.PROCESS_MODE_DISABLED
				(node as Node3D).visible = false
				continue
			stack.append_array(node.get_children())


## The server, for the checks.
func dedicated_host() -> DedicatedHost:
	return _dedicated


# --- A matchmade client's way back (M24) ---

## How long a client keeps dialling its server: as long as the server holds the chair.
const RECONNECT_SEC := 60.0
## Seconds between tries.
const REDIAL_SEC := 2.0
## A harness may shorten the wait (--reconnect-window).
static var reconnect_window := RECONNECT_SEC
var _reconnecting := false


## The server went. Dial it again on the same ticket for as long as it would hold the chair; give up
## with "Server lost. Match void." Nothing the player does is lost meanwhile: the clock is stopped,
## so the arena stands still under the page.
func _on_server_lost() -> void:
	if _reconnecting:
		return
	_reconnecting = true
	var address := NetClock.requested_join_address
	var port := NetClock.session_port()
	var until := Time.get_ticks_msec() + int(reconnect_window * 1000.0)
	_show_connecting(true)
	print("[arena] the server went; dialling %s:%d for %d s" % [address, port, int(reconnect_window)])
	var tries := 0
	while _reconnecting and Time.get_ticks_msec() < until:
		tries += 1
		var err := await NetClock.rejoin(address, port)
		if not _reconnecting:
			return
		if err == OK:
			_reconnecting = false
			_hide_connecting()
			print("[arena] back on the server after %d tr%s" % [tries, "y" if tries == 1 else "ies"])
			_sim.resume_session(false)
			_room.rejoined()
			return
		await get_tree().create_timer(REDIAL_SEC).timeout
	if not _reconnecting:
		return
	_reconnecting = false
	print("[arena] the server is gone: the match is void")
	_hide_connecting()
	MenuMemory.route = PackedStringArray(["lists"])
	_back_to_menus(Lines.line("online", "server_lost", "Server lost. Match void."))


# --- Connecting, and a join that fails (M14) ---

var _connecting: CanvasLayer


## "Connecting…" over the arena while a join waits for the host, with a way back.
func _show_connecting(again := false) -> void:
	_connecting = CanvasLayer.new()
	_connecting.name = "Connecting"
	_connecting.layer = PauseMenu.LAYER + 1
	add_child(_connecting)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UiKit.theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_connecting.add_child(root)
	var stack := MenuStack.new()
	root.add_child(stack)
	stack.sound.use(_mixer)
	var page := MenuPage.new()
	page.title = Lines.title("reconnecting" if again else "connecting")
	page.crumbs = PackedStringArray(["Online", "Reconnecting"]) if again \
		else PackedStringArray(["Multiplayer", "Private", "Join", "Connecting"])
	page.back_text = "Leave" if again else "Turn back"
	page.discord = "Joining a joust"
	page.dim = 0.85
	page.closed.connect(_cancel_join)
	stack.push(page)
	if again:
		page.add_text(Lines.line("online", "reconnecting", "Link lost. Riding back to the server…"), &"Strong")
		return
	var to := NetClock.requested_join_address
	if to.begins_with("lobby:"):
		# A Steam room is named by its code, never by a number nobody typed (M23).
		to = Lines.line("steam", "connecting_code", "the room %s") % LobbyCode.encode(int(to.trim_prefix("lobby:")))
	page.add_text(Lines.line("misc", "connecting") % to, &"Strong")


func _hide_connecting() -> void:
	if _connecting != null:
		_connecting.queue_free()
		_connecting = null


## Back to the menus, on the page the join was made from, saying why.
func _back_to_menus(note: String) -> void:
	_flush_settings()
	NetClock.thaw()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	NetClock.close()
	if note != "":
		MenuMemory.note = note
	get_tree().change_scene_to_file(BOOT)


func _cancel_join() -> void:
	_reconnecting = false
	_hide_connecting()
	_back_to_menus("")


# --- Steam invites during a match (M23, decided at Start M23: asked first) ---

## An invite arrived. Over a riding pass, a toast and a JOIN on the pause menu; over the room or the
## results, where the pause menu cannot open, the question at once.
func _on_steam_invited(from_id: int, lobby: int) -> void:
	var who := SteamLink.name_of(from_id)
	if _screen != null and _screen.is_covering():
		_ask_leave_for(lobby, who)
		return
	_invite_toast.show_line(Lines.line("steam", "invite_toast") % who)


## The player took an invite, or pressed Join Game, in Steam's own UI: the pause menu first, then
## the question - the match is theirs to leave, not Steam's.
func _on_steam_join_asked(lobby: int) -> void:
	SteamLink.pending_invite = {}
	_ask_leave_for(lobby, Lines.line("steam", "connecting_code", "the room %s") % LobbyCode.encode(lobby))


func _ask_leave_for(lobby: int, who: String) -> void:
	var on: MenuStack = null
	if _screen != null and _screen.is_covering():
		on = _screen.stack
	elif _pause != null:
		_open_pause()
		on = _pause.stack
	if on == null:
		return
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("leave_for_invite")
	confirm.crumbs = PackedStringArray(["Steam", "Invite"])
	confirm.detail = Lines.line("steam", "leave_match") % who
	confirm.no_text = Lines.line("steam", "stay", "Stay")
	confirm.yes_text = Lines.line("steam", "join", "Join")
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		leave_for_join(lobby))
	on.push(confirm)


## Leave this match for a Steam room, by the match's own way out - so a tourney keeps its draft and
## the Long Road its run, and both come back to this joust through their saves - with the join
## carried to the menus (MenuMemory), which start it as soon as they are up. Public for the checks.
func leave_for_join(lobby: int) -> void:
	SteamLink.pending_invite = {}
	MenuMemory.pending_launch = Boot.steam_join_intent(lobby)
	print("[arena] leaving for a Steam room")
	if _director != null and _director.active:
		_director.withdraw()
	elif _road != null and _road.active:
		_road.save_and_quit()
	else:
		_on_leave_requested()


# --- The queue during a local match (M26, decided at planning) ---

## A match was found while this one rides: the pause menu first, which takes the riders' hands off,
## then the prompt on it - or on the room screen, when a page already covers the arena.
func _on_online_found(mode: String) -> void:
	var on: MenuStack = null
	if _screen != null and _screen.is_covering():
		on = _screen.stack
	elif _pause != null:
		_open_pause()
		on = _pause.stack
	if on == null or on.top() is FoundPage:
		return
	var found := FoundPage.new()
	found.mode = mode
	found.crumbs = PackedStringArray(["Online", mode.capitalize()])
	on.push(found)


## Both accepted: leave this match by its own way out - a tourney keeps its draft and the Long Road
## its run, and the rounds ridden stay in the record, as on a quit - with the ride carried to the
## menus, which start it at once. Public for the checks.
func leave_for_matchmade(intent: Dictionary) -> void:
	MenuMemory.pending_launch = intent
	print("[arena] leaving for a matchmade %s match" % String(intent.get("matchmade", "")))
	if _director != null and _director.active:
		_director.withdraw()
	elif _road != null and _road.active:
		_road.save_and_quit()
	else:
		_on_leave_requested()


func _on_session_failed(reason: String) -> void:
	if NetClock.session_failed.is_connected(_on_session_failed):
		NetClock.session_failed.disconnect(_on_session_failed)
	print("[arena] session failed: %s" % reason)
	_hide_connecting()
	# Back to where it was launched from; a command-line session has no route, and lands on the
	# Join or Host page with the reason rather than looping on the same address.
	var joining := NetClock.requested_join_address != ""
	if MenuMemory.route.is_empty():
		MenuMemory.route = PackedStringArray(["lists", "open_field", "join" if joining else "host"])
	_back_to_menus(Lines.line("misc", "join_failed") % reason if joining else "Failed: %s" % reason)


func _on_leave_requested() -> void:
	_flush_settings()
	# Thawed, then closed, then out. NetClock.close() lifts a pause of its own
	# accord as well, but leaving a frozen tree behind for the next scene is
	# the kind of thing that works until somebody reorders these three lines.
	NetClock.thaw()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	NetClock.close()
	get_tree().change_scene_to_file(BOOT)


func _on_quit_requested() -> void:
	_flush_settings()
	NetClock.thaw()
	NetClock.close()
	get_tree().quit()


## Open the settings file and take this machine's four numbers out of it.
##
## A store per screen, opened where it is used - the same argument
## [method _open_store] makes about the record, and for the same reason: [Boot]
## opens one to apply the volume at startup, this opens one for the pause menu
## to write through, and the two never exist at the same time.
func _open_settings() -> void:
	_settings = LocalSettingsStore.new(
		NetClock.requested_settings_path if NetClock.requested_settings_path != "" \
			else LocalSettingsStore.FILE)
	var err := _settings.open()
	if err != OK:
		# Said out loud and carried on, exactly as an unreadable record is: four
		# numbers back at their defaults is not a reason to refuse a match.
		print("[settings] %s would not open: error %d" % [_settings.path, err])
	print("[settings] %s · %s" % [_settings.describe(), _settings.settings.describe()])
	_volume_dialled = _settings.settings.master_volume


## What this machine's players earned in the match just ended (M16), as the results page says it:
## "Sir Aldric earned Woodland", "Sir Aldric earned the title Noscope Paladin".
func _spoils() -> Array:
	var out: Array = []
	# The Long Road's purse and renown for the joust (M22), first.
	if _road != null and _road.active:
		out.append_array(Array(_road.results_lines()))
	if _stats == null or _store == null:
		return out
	for slot in range(mini(_sim.local_players, ProgressionStore.SLOTS)):
		var who := _store.display_name(slot)
		for id: StringName in _stats.newly_earned(slot):
			if TitleBook.has(id):
				out.append(Lines.line("results", "earned_title", "%s earned the title %s") % [who, TitleBook.text(id)])
			else:
				var camo := CamoLibrary.by_id(id)
				out.append(Lines.line("results", "earned_camo", "%s earned %s") % [who,
					camo.display_name if camo != null else String(id)])
	return out


## Open the progression save and take this machine's paint out of it.
##
## [b]A store per screen rather than one on an autoload, deliberately.[/b] The
## armory in [Boot] writes the file and this reads it, and the two never exist at
## the same time - changing scenes frees the first. A singleton holding the
## record open for the whole process would buy nothing and would make "what is in
## the file" and "what is in memory" two different questions for the rest of the
## project.
func _open_store() -> void:
	_store = LocalProgressionStore.new(
		NetClock.requested_stats_path if NetClock.requested_stats_path != "" \
			else LocalProgressionStore.FILE)
	var err := _store.open()
	if err != OK:
		# Said out loud and then carried on: a record that would not load is a
		# cosmetic and statistical loss, not a reason to refuse a match.
		print("[progression] %s would not open: error %d" % [_store.path, err])
	# [b]A loadout handed over in NetClock wins over the file, and in practice
	# that means --camo and only --camo.[/b] A camo chosen in the armory is
	# already in this file - that screen shares Boot's store and flushes on every
	# change - so the two agree and there is nothing to reconcile. What cannot be
	# in the file is a camo named on the command line, because Boot deliberately
	# does not write those: see Boot._session_loadouts.
	# The profile each seat rides as, as the menus picked it (M16): the tracker credits these.
	for slot in range(mini(NetClock.requested_profiles.size(), ProgressionStore.SLOTS)):
		_store.set_seat(slot, String(NetClock.requested_profiles[slot]))
	var chosen: Array = NetClock.requested_loadouts
	var worn: Array = []
	for slot in range(_sim.local_players):
		if slot < chosen.size() and chosen[slot] is Loadout:
			worn.append((chosen[slot] as Loadout).resolved())
		else:
			worn.append(_store.loadout(slot))
	_sim.local_loadouts = worn
	print("[progression] %s · paint %s" % [_store.describe(),
		" · ".join(worn.map(func(one: Loadout) -> String: return one.describe()))])
