extends Node3D
class_name AttractJoust
## The joust behind the menus (M14, docs/UI_FLOW.md §3): two bots riding real passes in the real
## generated arena, shooting each other, in a closed session - and a cinematic camera that cuts
## to the killcam when one lands.
##
## [b]A real closed session on netfox, decided at Start M14.[/b] The alternatives were a reel
## recorded once and played back, and a puppet loop of its own; both avoid netfox, and both are
## a second picture of the game that drifts from the first. This is the same [MatchSim] the
## arena runs, with nobody seated and bots in both chairs, on a loopback session that takes no
## peers ([method ENetTransport.shut]). The risk the plan named is the teardown: it has to be
## gone before a real session starts. [method shutdown] closes the session and frees the scene,
## which is the same stop-and-start Leave the Lists → Host has always done; tools/menu_check.sh
## rides out of a running attract nine times in one process to keep it honest.
##
## [b]Never a match to anyone else[/b]: no stats are kept (there is no StatsTracker), the heralds'
## horn does not play, and Discord reads the menus - it only looks for a MatchSim at the top of
## the scene, and this one is under Boot.
##
## [b]The still[/b] (Settings › Display › Menu background) is the grounds with no sim at all and
## a camera parked over the lists: the Deck's fallback.

## A kill landed: the music drops (MenuMusic) and, rarely, it was a trick shot.
signal kill(trick: bool)

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const SCENE := preload("res://scenes/menu/attract.tscn")
## One kill in this many is shown as a 360 no-scope (the easter egg). The shot is the bot's
## real one; only the camera and the caption celebrate it.
const TRICK_ODDS := 20
const ORBIT_SEC := 2.2
## Seconds the final score stands before the bots go again.
const REMATCH_SEC := 5.0
## Where the still (Settings › Display › Menu background) stands and looks: high over one end of
## the lists, which is the view that first showed where the ground stopped.
const STILL_AT := Vector3(38.0, 24.0, -40.0)
const STILL_LOOK := Vector3(0.0, 1.0, 20.0)
const STILL_FOV := 60.0

var mixer: AudioMixer
var settings: GameSettings
var view: PlayerView
var rig: AttractRig
## The sim is up and riding.
var running := false
## Force the next kill to be a trick shot (the checks, and a tester who wants to see it).
var trick_next := false
## Kills seen, for the log and the checks.
var kills := 0

var _arena: ArenaBuilder
var _sim: MatchSim
var _layer: CanvasLayer
var _shots: ShotView
var _recorder: ReplayRecorder
var _killcam: Killcam
var _audio: ArenaAudio
var _herald: Herald
var _rng := RandomNumberGenerator.new()
var _orbit := -1.0
var _orbit_ghost: Node3D
var _rematch_at := -1.0
var _still_camera: Camera3D
## Every rematch rolls a new world (docs/UI_FLOW.md §3, M17), put up behind a fade.
var _worlds: WorldSwap


## A joust for the menus. `live` false is the still: the grounds and a camera, no sim.
static func make(live: bool, p_mixer: AudioMixer, p_settings: GameSettings) -> AttractJoust:
	var joust := SCENE.instantiate() as AttractJoust
	joust.mixer = p_mixer
	joust.settings = p_settings
	if not live:
		var sim := joust.get_node("MatchSim")
		joust.remove_child(sim)
		sim.free()
		return joust
	# Asked for before the scene enters the tree, because MatchSim reads its rules in _ready. A
	# tier that shoots, picked fresh each time the menus come up.
	var tier: String = ["knight", "champion", "champion"][randi() % 3]
	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, tier)
	# Two named knights from Knight up, so the demo looks sharp (M19, decided at Start M19).
	var taken: Array = []
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var top: BotDifficulty.Tier = [BotDifficulty.Tier.KNIGHT, BotDifficulty.Tier.BANNERET,
			BotDifficulty.Tier.CHAMPION][randi() % 3]
		var k := Roster.draw(top, -1, null, Callable(), taken)
		if k != null:
			rules.chair_bots[Hitboxes.target_id(lane, 0)] = k.id
			taken.append(k.id)
	NetClock.request_host(0, 4, null, true, rules, true)
	NetClock.requested_mode = "attract"
	return joust


func _ready() -> void:
	process_priority = 200
	_arena = $Arena as ArenaBuilder
	_sim = get_node_or_null("MatchSim") as MatchSim
	_arena.build(LAYOUT)
	if _sim == null:
		_build_still()
		return
	_rng.randomize()
	_sim.local_players = 0
	_sim.local_loadouts = []
	# A gallery behind the menus (M20, decided at planning), ducked under the music with the rest.
	var stands := ArenaStands.new()
	stands.setup(LAYOUT)
	_arena.add_child(stands)
	stands.set_level(1)
	_layer = CanvasLayer.new()
	_layer.name = "View"
	_layer.layer = -1
	add_child(_layer)
	view = PlayerView.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(view)
	view.setup(_sim, 0, null, SettingsApply.render_scale(), settings)
	# The herald's line shows; the rest of a player's HUD is about a player there is not.
	for child in view.hud().get_children():
		if child is CanvasItem:
			(child as CanvasItem).visible = child.name == "Herald"
	view.fit_hud.call_deferred()
	# The veil over the view and under the menus, which live on Boot's own canvas.
	_worlds = WorldSwap.new()
	_worlds.name = "WorldSwap"
	add_child(_worlds)
	_worlds.setup(_arena, _layer)
	rig = AttractRig.new()
	rig.name = "AttractRig"
	rig.sim = _sim
	view.use_rig(rig)

	_shots = ShotView.new()
	_shots.name = "ShotView"
	add_child(_shots)
	_shots.attach(_sim)
	var views: Array[PlayerView] = [view]
	if mixer != null:
		_audio = ArenaAudio.new()
		_audio.name = "ArenaAudio"
		add_child(_audio)
		_audio.attach(_sim, mixer, views)
		_audio.crowd_reacted.connect(func(_kind: StringName, amount: float) -> void:
			stands.cheer(amount))
		_worlds.swapped.connect(_audio.set_world)
		AudioMixer.duck(true)
	# The weather and the hour roll with every rematch (M18), so idling in the menus shows them off.
	var weather := _arena.weather()
	if weather != null:
		view.watch_weather(weather)
		weather.tick_source = func() -> int:
			return _killcam.replay_tick() if _killcam != null and _killcam.is_playing() \
				else NetworkTime.tick
		weather.live_source = func() -> bool: return _killcam == null or not _killcam.is_playing()
		if _audio != null:
			weather.struck.connect(_audio.thunder)
	_herald = Herald.new()
	_herald.name = "Herald"
	add_child(_herald)
	_herald.watch(_sim, 0)
	# The banner without the horn (docs/UI_FLOW.md §2.3).
	_herald.announced.connect(func(line: String, _sting: StringName, _weight: int) -> void: view.say(line))
	_recorder = ReplayRecorder.new()
	_recorder.name = "ReplayRecorder"
	add_child(_recorder)
	_recorder.setup(_sim)
	_killcam = Killcam.new()
	_killcam.name = "Killcam"
	add_child(_killcam)
	_killcam.views = views
	_killcam.setup(_sim, _recorder, _shots)
	_killcam.started.connect(_on_killcam_started)
	_killcam.finished.connect(func() -> void: _orbit = -1.0)
	_worlds.hold = func() -> bool: return _killcam != null and _killcam.is_playing()
	_sim.world_published.connect(_worlds.want)

	_sim.seat_assigned.connect(_on_seat_assigned)
	_sim.match_ended.connect(func(_w: int, _wins: Dictionary) -> void: _rematch_at = REMATCH_SEC)
	_sim.round_started.connect(func(number: int) -> void:
		if number == 1:
			_show_names())
	var err: int = await NetClock.start_pending()
	if err != OK or not is_inside_tree():
		print("[attract] no session: error %d" % err)
		return
	_sim.begin(true)
	var filled := _sim.fill_bot_seats()
	running = true
	print("[attract] %d bots riding, %s" % [filled, NetClock.describe()])


func _build_still() -> void:
	# A world of its own, rolled each time the menus come up (M17): there is no host to roll one.
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_arena.raise_world(WorldPick.resolve(WorldPick.RANDOM, WorldPick.RANDOM, WorldPick.RANDOM,
		WorldPick.RANDOM, rng, NetClock.requested_world_seed))
	_still_camera = Camera3D.new()
	_still_camera.name = "Still"
	_still_camera.fov = STILL_FOV
	_still_camera.far = Vista.FAR_PLANE
	add_child(_still_camera)
	_still_camera.global_position = STILL_AT
	_still_camera.look_at(STILL_LOOK, Vector3.UP)
	_still_camera.current = true
	if _arena.weather() != null:
		_arena.weather().watch(0, func() -> Camera3D: return _still_camera)


## A chair the bots took needs something driving it, as the arena does (TournamentGrounds).
func _on_seat_assigned(target: int, peer_id: int) -> void:
	if peer_id != MatchSim.BOT_PEER_ID or not NetClock.is_server:
		return
	var rider := _sim.rider_for_target(target)
	if rider == null or rider.get_node_or_null("BotRider") != null:
		return
	var driver := BotRider.new()
	driver.name = "BotRider"
	driver.setup(rider, _sim, _sim.rules.bot_for(target))
	rider.add_child(driver)


func _on_killcam_started(ghost: Rider) -> void:
	kills += 1
	var trick := trick_next or _rng.randi_range(1, TRICK_ODDS) == 1
	trick_next = false
	print("[attract] kill %d%s" % [kills, " · trick shot" if trick else ""])
	if trick:
		view.show_replay_caption(Lines.deal("trick_shot"))
		_orbit = 0.0
		_orbit_ghost = ghost
	kill.emit(trick)


## "Ser N0sc0pe vs Dame Lagspike" (M19): who is riding, said for a few seconds as each match
## starts. Empty when either chair holds no knight.
func versus_line() -> String:
	if _sim == null or _sim.rules == null:
		return ""
	var a := _sim.rules.knight_for(Hitboxes.target_id(RailsPath.LANE_A, 0))
	var b := _sim.rules.knight_for(Hitboxes.target_id(RailsPath.LANE_B, 0))
	if a == null or b == null:
		return ""
	return Lines.line("misc", "vs", "%s vs %s") % [a.short_name(), b.short_name()]


const NAMES_SEC := 4.0
var _names_left := -1.0


func _show_names() -> void:
	var line := versus_line()
	if line == "" or view == null:
		return
	view.show_replay_caption(line)
	_names_left = NAMES_SEC
	print("[attract] %s" % line)


func _process(delta: float) -> void:
	if _names_left >= 0.0:
		_names_left -= delta
		if _names_left < 0.0 and view != null and (_killcam == null or not _killcam.is_playing()):
			view.hide_replay_caption()
	if _rematch_at >= 0.0:
		_rematch_at -= delta
		if _rematch_at < 0.0 and running and NetClock.is_server:
			_sim.restart_match()
	if _orbit >= 0.0 and view != null and is_instance_valid(_orbit_ghost):
		# After the replay rig has placed its camera this frame (this node runs at 200, the rig
		# at 100): swing it once round the shooter, looking in.
		_orbit += delta
		var replay := view.replay_rig()
		var camera := replay.camera() if replay != null else null
		# Inside the lead-in (M29): the bullet cam takes the window at the trigger.
		var span := minf(ORBIT_SEC, maxf(0.5, _killcam.lead_in_seconds()))
		if camera != null and _orbit < span:
			# Outside the shooter now, so the whole of it is drawn and no hands are (M29): the rig
			# set an eye's mask on this camera a moment ago.
			camera.cull_mask = (CameraRig.ALL_LAYERS & ~Weather.VIEW_LAYERS & ~Viewmodel.LAYERS) \
				| view.weather_bit()
			var pivot := _orbit_ghost.global_position + Vector3.UP * 1.6
			var turn := Basis(Vector3.UP, TAU * _orbit / span)
			var offset := camera.global_position - pivot
			camera.global_position = pivot + turn * Vector3(offset.x, 0.0, offset.z).normalized() * 4.5 \
				+ Vector3.UP * 0.6
			camera.look_at(pivot, Vector3.UP)


## Gone, and its session with it, before anything else starts one. The caller lets a frame
## pass after this, so the freed sim's nodes are out of the tree before the next scene's arrive.
func shutdown() -> void:
	running = false
	AudioMixer.duck(false)
	if _sim != null:
		NetClock.close()
	queue_free()


## The world changer, for the checks and the shot tools.
func worlds() -> WorldSwap:
	return _worlds


func arena() -> ArenaBuilder:
	return _arena


## The sim, for the checks and the profiler.
func sim() -> MatchSim:
	return _sim
