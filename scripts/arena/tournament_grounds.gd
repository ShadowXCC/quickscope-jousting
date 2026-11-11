extends Node3D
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

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")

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


func _ready() -> void:
	_arena.build(LAYOUT)

	# How many people are at this machine is something only the lobby or the
	# command line can know, so the sim is told before it asks the host for
	# chairs. See MatchSim.local_players.
	_sim.local_players = maxi(1, NetClock.requested_devices.size())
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

	# One window per player, each with a camera from the first frame - so
	# somebody still waiting for a chair sees the arena rather than a grey void.
	_split = SplitscreenManager.new()
	add_child(_split)
	_split.setup(_sim, NetClock.requested_devices, NetClock.requested_render_scale)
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
	_mixer.set_level(NetClock.requested_volume)
	_audio = ArenaAudio.new()
	_audio.name = "ArenaAudio"
	add_child(_audio)
	_audio.attach(_sim, _mixer, _split.views())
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

	# Connect only now, with the riders already in the tree. Doing it the other
	# way round means the host starts replicating to a peer whose riders do not
	# exist yet; see NetClock.request_host.
	if NetClock.has_pending():
		var err := await NetClock.start_pending()
		if err != OK:
			return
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

	if NetClock.requested_practice:
		_fill_practice_lane()
	# A chair claimed before this scene finished coming up has already fired the
	# signal above, so an unattended run has to be asked once more here - for
	# every player, because a pair is two chairs on the line.
	if NetClock.requested_ready:
		for slot in _sim.local_riders.size():
			_sim.set_local_ready(true, slot)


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
	for i in _sim.local_riders.size():
		var seated := _sim.local_riders[i]
		if not _shots.local_lanes.has(seated.lane):
			_shots.local_lanes.append(seated.lane)
		if i < _split.count():
			_shots.scopes[seated.target_id()] = _split.views()[i].scope()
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
func _on_seat_assigned(target: int, peer_id: int) -> void:
	if peer_id != MatchSim.BOT_PEER_ID or not NetClock.is_server:
		return
	var rider := _sim.rider_for_target(target)
	if rider == null or rider.get_node_or_null("BotRider") != null:
		return
	var bot := _sim.rules.bot()
	var driver := BotRider.new()
	driver.name = "BotRider"
	driver.setup(rider, _sim, bot)
	rider.add_child(driver)
	_bots.append(driver)
	print("[arena] lane %s %s: %s" % [
		RailsPath.lane_name(Hitboxes.lane_of_target(target)),
		Hitboxes.seat_name(Hitboxes.seat_of_target(target)),
		bot.key()])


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


func _on_rules_published(_rules: MatchRules) -> void:
	_raise_dummies()


## A player pressed ready. Ignored by the sim unless it is actually waiting on
## that chair, so it costs nothing to send and needs no state here.
func _on_ready_declared(slot: int) -> void:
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
	if event.is_action_pressed(&"ui_cancel"):
		# First press gives the mouse back, second leaves the match. Quitting
		# straight out of a captured mouse is a good way to lose a session by
		# accident.
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			NetClock.close()
			get_tree().quit()
	elif event.is_action_pressed(&"ride_reset"):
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
