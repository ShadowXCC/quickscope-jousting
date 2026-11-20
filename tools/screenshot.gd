extends Node
## Boots the arena on the GPU, rides a scripted pass to a kill, and writes PNGs
## of what was on screen.
##
## A dev tool, not a test: it asserts nothing. What it is for is the half of
## every milestone docs/DESIGN.md calls "feel and performance (manual)" - the
## part that needs eyes rather than a counter. M4 added a HUD and a killcam,
## neither of which a headless harness can see at all, and "the 500 m read on a
## 1280x800 screen" is a question about a picture.
##
##   tools/screenshot.sh                   # the default sweep, 1280x800
##   tools/screenshot.sh --players=2       # splitscreen, two riders driven
##   tools/screenshot.sh --pause           # the pause menu, over a frozen pass
##   tools/screenshot.sh --fall            # a dead rider leaving the horse, side-on
##   tools/screenshot.sh --fall-replay     # the same death in the killcam
##
## [b]It drives the rider directly, after taking the player's hands off.[/b] The
## arena attaches a [LocalPlayer] that samples the keyboard every tick, which
## would overwrite anything scripted here - so that node is freed and the input
## is written the way tools/round_check.sh writes it. That keeps the capture
## deterministic: the same frames come out of every run, which is what makes two
## screenshots worth comparing.
##
## Everything else is the real thing: the real arena scene, the real [MatchSim],
## the real HUD and the real killcam, on the renderer docs/DESIGN.md locks.

const ARENA := preload("res://scenes/arena/tournament_grounds.tscn")
const BOOT := preload("res://scenes/boot.tscn")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## Where the aim goes: the head clears the horse's neck, so a round lands and
## the round ends. See tools/round_check.sh for why the chest does not.
const HEAD_POINT := Hitboxes.HEAD_CENTRE
## Hold fire until the pair are this close, in metres.
const FIRE_WITHIN_M := 300.0
## The quickscope, in ticks: scope up, then fire as it seats. netfox stamps
## input two ticks ahead, so the 15 between them are 13 ticks of scope-in -
## 216 ms, inside the 180-280 ms snap window - and the rest of the cycle is the
## unscoped run the bolt is worked in.
const SCOPE_AT := 70
const FIRE_AT := 85
const CYCLE_TICKS := 90

var _out := "/tmp/quickscope-shots"
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 1)
var _timeout_sec := 90
## Take the boot screen and its lobby instead of riding a match.
var _lobby_only := false
## Take the armory - both tabs - instead of riding a match (M8).
var _armory_only := false
## Open the pause menu mid-pass and photograph both of its panels (v0.13.1).
var _pause_shot := false
## The paint to ride in, or empty for whatever the save file holds (M8).
var _camo := ""
## Watch the weather through the killcam (M18, tools/weather_check.sh): every replay frame must
## read the replay's tick, draw that tick's flash, and play no thunder.
var _weather_probe := false
var _probe := {"live": 0, "replay": 0, "replay_tick_wrong": 0, "flash_wrong": 0, "live_tick_wrong": 0,
	"thunder_in_replay": 0, "flashes_seen": 0}
## Watch the first kill's body leave the horse (v0.18.2): live and side-on with the
## killcam held off, or in the killcam itself. Either way the enemy primary is shot
## first, so in a 2v2 its second is seen reseating, and nothing more is fired.
var _fall_shot := false
var _fall_replay := false
## Seconds after the death each fall frame is taken at: the slump, the topple,
## the landing, the reseat, and the body at rest.
const FALL_FRAMES := [0.05, 0.12, 0.2, 0.27, 0.35, 0.45, 0.6, 1.0, 1.8]
var _victim: Rider = null
## Keep going after the fall for a kill made from the second's chair, and shoot
## its killcam (v0.18.2): the case the maroon replay was reported in. Needs a bot
## that shoots back.
var _second_kill := false
var _second_kill_tick := -1

var _arena: Node3D
var _sim: MatchSim
var _assist: AimAssist
## Every chair at this machine, by slot. One for the ordinary sweep, two for
## splitscreen - and both are driven, because a second window showing a rider
## nobody is steering is a picture of half a feature.
var _riders: Array[Rider] = []
var _rider: Rider
## How many players to put at this machine. See NetClock.requested_devices.
var _players := 1
var _hands_off := false
var _fire_pending := false
var _started_tick := -1
var _taken := {}
var _killcam: Killcam
## Tick of the shot the killcam is replaying, -1 until one lands.
var _kill_tick := -1
var _deadline_msec := 0
var _done := false


func _ready() -> void:
	# [b]Never the player's own files (M29)[/b]: this skips Boot, which is what reads --stats-path and
	# --settings-path, so until M29 every match it rode was counted in the real practice record. Its
	# own files under user://tests/ instead.
	NetClock.requested_stats_path = "user://tests/screenshot-progression.json"
	NetClock.requested_settings_path = "user://tests/screenshot-settings.json"
	_parse_args()
	DirAccess.make_dir_recursive_absolute(_out)
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	# [b]This node has to outlive a pause of the tree (v0.13.1).[/b] The pause
	# menu freezes a solo match, which is the whole point of photographing it -
	# and a camera that froze with the match would take no picture of it and
	# then never reach its own timeout either.
	process_mode = Node.PROCESS_MODE_ALWAYS

	if _lobby_only or _armory_only:
		# The menu, with nothing started: the one screen that is not reachable
		# from a match in progress.
		# From M14 the lobby is the main menu and the armory is a page on it;
		# tools/menu_shots.sh photographs every page, and these two stay for the
		# muscle memory. The intro is skipped by not being the first Boot.
		MenuMemory.intro_played = true
		var boot := BOOT.instantiate() as Node3D
		add_child(boot)
		if _armory_only:
			# Both tabs, because the camo pickers and the record are the two
			# halves of M8's screen and a picture of one is a picture of half a
			# feature. The previews turn, so the second shot is also evidence
			# they are live rather than a still.
			await get_tree().process_frame
			var screen := (boot as Boot).open_page("armory") as ArmoryPage
			_capture_in(1.6, "armory-camo")
			await get_tree().create_timer(2.4).timeout
			if screen != null:
				screen.show_tab(1)
			_capture_in(0.6, "armory-record")
			_capture_in(1.4, "quit")
			return
		_capture_in(1.0, "lobby")
		_capture_in(1.8, "quit")
		return

	# Practice, so one process is a whole match: the other chairs are filled by
	# whatever bot the rules name (M7), a mobile target by default.
	NetClock.request_host(NetTransport.DEFAULT_PORT + 70, 4, null, true, _rules)
	# Who is at this machine, which is what decides how many windows the arena
	# builds. The second player is given a pad it does not need: nothing here
	# reads a device, because the LocalPlayers are freed below.
	# The paint, as the arena takes it (M8): a camo named here overrides the save
	# for this run, exactly as --camo does on the real command line.
	NetClock.requested_loadouts = []
	NetClock.requested_devices = []
	for slot in _players:
		NetClock.requested_devices.append({
			"kind": InputDevice.Kind.KEYBOARD if slot == 0 else InputDevice.Kind.PAD,
			"pad": slot - 1})
		if _camo != "":
			NetClock.requested_loadouts.append(_paint())
	# Added as a child rather than switched to, so this node survives to take
	# the pictures. The arena brings up its own session; see its _ready.
	_arena = ARENA.instantiate()
	# Wired before the arena is in the tree, which is not fussiness: a host
	# claims its own lane inside the arena's _ready, so by the first frame the
	# lane has already been assigned and local_rider_assigned has already
	# fired. Connecting afterwards misses it, and the run then waits for ever
	# for a round that is waiting for a Ready nobody sent.
	_sim = _arena.get_node("MatchSim") as MatchSim
	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.match_ended.connect(_on_match_ended)
	_sim.shot_resolved.connect(_on_shot_resolved)
	add_child(_arena)
	_killcam = _arena.get_node("Killcam") as Killcam
	if _fall_shot:
		# The live fall, which the killcam would otherwise cover: it hides the
		# live mounts for as long as it plays.
		_sim.shot_resolved.disconnect(Callable(_killcam, "_on_shot_resolved"))
		# After the rig (100) and the rider views (100), so the camera placed
		# here is the one the frame is drawn from.
		process_priority = 200
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)
	if _weather_probe:
		var weather := (_arena.get_node("Arena") as ArenaBuilder).weather()
		if weather != null:
			weather.struck.connect(func(_s: Lightning.Strike, _at: Vector3) -> void:
				if _killcam.is_playing():
					_probe.thunder_in_replay += 1)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	# And in case the lane was claimed between the instantiate and here.
	if _sim.local_rider != null:
		_on_local_rider_assigned(_sim.local_rider, 0)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg.begins_with("--out="):
			_out = value
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--team="):
			_rules.team_size = clampi(int(value), 1, Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--players="):
			_players = clampi(int(value), 1, Hitboxes.SEATS_PER_MOUNT)
		elif arg.begins_with("--bot="):
			if not BotDifficulty.KEYS.has(value):
				push_error("[shot] unknown --bot=%s" % value)
			else:
				_rules.bot_key = value
		elif arg == "--range" or arg.begins_with("--range="):
			_rules.practice_range = not arg.contains("=") or value == "on"
		elif arg == "--lobby":
			_lobby_only = true
		elif arg == "--armory":
			_armory_only = true
		elif arg == "--pause":
			_pause_shot = true
		elif arg.begins_with("--camo="):
			_camo = value
		# The world (M18), as the real command line takes it: pinned rows and the seed.
		elif arg.begins_with("--weather="):
			_rules.weather = value
		elif arg.begins_with("--time="):
			_rules.time_of_day = value
		elif arg.begins_with("--landscape="):
			_rules.landscape = value
		elif arg.begins_with("--world-seed="):
			NetClock.requested_world_seed = int(value)
		elif arg == "--weather-probe":
			_weather_probe = true
		elif arg == "--fall":
			_fall_shot = true
		elif arg == "--fall-replay":
			_fall_replay = true
		elif arg == "--second-kill":
			_second_kill = true


## [code]--camo=horse_woodland,rifle_walnut[/code]. Named rather than defaulted
## where an id is unknown: a screenshot of the wrong camo is evidence of nothing.
func _paint() -> Loadout:
	var worn := Loadout.starter()
	for part in _camo.split(",", false):
		var id := StringName(part.strip_edges())
		if id == Loadout.BARE:
			return Loadout.make(Loadout.BARE, Loadout.BARE)
		var camo := CamoLibrary.by_id(id)
		if camo == null:
			push_error("[shot] unknown camo %s" % id)
			continue
		worn = worn.with(camo.slot, id)
	return worn


func _on_local_rider_assigned(rider: Rider, slot: int) -> void:
	while _riders.size() <= slot:
		_riders.append(null)
	if _riders[slot] == rider:
		return
	_riders[slot] = rider
	if slot == 0:
		_rider = rider

	# The arena is waiting for a person; there is not one. The LocalPlayer it
	# attached is freed, after which the input below is the only thing writing
	# to the rider. Named by slot since M6, because a machine may have two.
	var player := rider.get_node_or_null("LocalPlayer%d" % (slot + 1))
	if player != null:
		player.queue_free()
	# Readied per chair, because a machine with two players is two chairs
	# waiting - and a round that forms for one of them does not form.
	get_tree().create_timer(1.1).timeout.connect(
		func() -> void: _sim.set_local_ready(true, slot))
	if slot != 0:
		return

	if _pause_shot:
		# Mid-pass rather than on the line: the claim the picture has to carry
		# is that this is a menu over a match in progress, not a title screen.
		_capture_in(3.4, "pause-menu")
		_capture_in(4.8, "pause-settings")
		_capture_in(6.2, "quit")

	# On the line first, so the prompt the arena shows while it waits for a
	# rider to say it is ready gets into the sweep, then ready a moment later.
	_capture_in(0.7, "on-the-line")
	_hands_off = true
	# Nothing should be captured with a cursor grabbed over it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# [b]A 2v2 needs three more chairs filled, and the arena only fills one.[/b]
	# Practice fills the first free seat; the rest are asked for here so the
	# picture has a second in front of this rider and a pair opposite - which is
	# the whole of what M5 changed about what a screen shows.
	if _rules.is_teams():
		for _i in MatchSim.TARGETS.size():
			if _sim.fill_bot_lane() < 0:
				break


func _on_shot_resolved(shot: Dictionary) -> void:
	if Damage.is_lethal(int(shot.get("damage", Damage.OUTCOME_NONE))):
		if (_fall_shot or _fall_replay) and _victim != null:
			if _second_kill and _second_kill_tick < 0 \
					and int(shot.get("seat_of", -1)) == Hitboxes.SEAT_SECOND:
				_second_kill_tick = int(shot.get("tick", -1))
				print("[shot] a second killed at tick %d" % _second_kill_tick)
				_capture_in(4.0, "quit")
			return
		_kill_tick = int(shot.get("tick", -1))
		if _fall_shot or _fall_replay:
			_victim = _sim.rider_for_target(Hitboxes.target_id(
				int(shot.get("target", -1)), int(shot.get("seat", -1))))
			print("[shot] fall: %s died at tick %d" % [_victim.describe(), _kill_tick])
			if not _second_kill:
				_capture_in(3.0, "quit")


func _on_match_ended(_winner: int, _wins: Dictionary) -> void:
	# The scoreboard and its rematch prompt, then out.
	_capture_in(1.2, "match-end")
	_capture_in(2.2, "quit")


func _on_before_tick_loop() -> void:
	if _rider == null or not _hands_off or _done:
		return
	var tick := NetworkTime.tick
	if _started_tick < 0:
		_started_tick = tick
	for seated: Rider in _riders:
		if seated != null:
			_drive(seated, tick)

	var phase := _sim.flow.phase_at(tick)
	# One frame from each thing worth looking at, named for what it shows.
	if phase == RoundFlow.PHASE_CHARGE:
		var gap := _sim.separation()
		if gap > 440.0:
			_capture_once("charge-500m")
		elif gap < 320.0 and gap > 260.0:
			_capture_once("closing-280m")
		# [b]The frame the snap window opens on.[/b] The only one that settles
		# whether the glass centre is the shot line, because the scope-in lasts
		# 260 ms and the window opens at 180 - so every quickscope in this game
		# is fired part-way through the blend, and a view that is honest only at
		# full zoom is honest for no shot anybody takes. Nothing had ever looked
		# at this moment: it is how a rotation blend that left the camera 7.9
		# degrees off the shot line here survived eleven milestones, and why
		# v0.11.2 added CameraRig.basis_lead - retired at M29, when the view
		# became the eye at every blend. Captured before scoped-live, which is the
		# settled picture and was never the one at risk.
		if _rider.scope_time > RIFLE.snap_start_seconds():
			_capture_once("scoped-window")
		# The live scoped view, for comparison with the killcam's: both are the
		# same CameraRig at the same sight offset, so anything in front of one
		# is in front of the other.
		if _rider.scope_time > 0.22:
			_capture_once("scoped-live")
	elif phase == RoundFlow.PHASE_ROUND_END and _killcam != null and _killcam.is_playing():
		# Two frames of the replay: the lead-in, where the killer is still
		# settling, and the shot itself - which is the frame that shows whether
		# the tracer and the victim are where the host said they were. The
		# second is taken off the replay's own clock rather than off the phase's,
		# because the replay starts on the kill and the phase starts a few ticks
		# later.
		if _killcam.replay_tick() < _kill_tick:
			_capture_once("killcam")
		else:
			_capture_once("killcam-shot")


## Whichever opposing rider is the shot: the second while it lives, then the
## primary. In a duel there is only ever the one.
func _target_for(rider: Rider, tick: int) -> Rider:
	var theirs := RailsPath.opposing_lane(rider.lane)
	var order := [Hitboxes.SEAT_SECOND, Hitboxes.SEAT_PRIMARY]
	if _fall_shot or _fall_replay:
		order = [Hitboxes.SEAT_PRIMARY, Hitboxes.SEAT_SECOND]
	for seat: int in order:
		var found := _sim.rider_for_target(Hitboxes.target_id(theirs, seat))
		if found != null and found.is_occupied() and found.is_alive_at(tick):
			return found
	return _sim.rider_for_lane(theirs)


func _drive(rider: Rider, tick: int) -> void:
	rider.input.throttle = 1.0
	rider.input.strafe = 0.0
	rider.input.lean = 0.0

	# [b]The screen first, which is what a 2v2 actually plays like.[/b] A round
	# aimed at the enemy primary's chest meets its second's head anyway, so the
	# second is the shot until it is down - and aiming past it would leave this
	# capture riding pass after pass without a kill, and so without a killcam.
	var target := _target_for(rider, tick)
	if target != null:
		var aim := _assist.aim_from(rider.mount.heading,
			_led(rider) * rider.sight_offset_at(tick), _led(target) * HEAD_POINT)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	var position := (tick - _started_tick) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	if _victim != null:
		# One death is the picture. Scope down, so the view is not the glass.
		rider.input.scope = false
		return
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT - 1 and closing and _sim.separation() <= FIRE_WITHIN_M:
		_capture_fire(rider, tick)
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending = true
	if _fire_pending:
		_fire_pending = false
		_sim.fire(rider)


## The live scope a tick before a shot (v0.18.3), with the second's plate job.
##
## [b]A tick early, because the shot starts a killcam.[/b] The host resolves at
## once, and a kill hands the window to the replay before this frame is drawn.
## This is the live frame to set beside [code]killcam-shot[/code]: the old
## [code]scoped-live[/code] is taken at 450 m, before any second screens, and
## that gap is how a plate filling the scope at 176 m read as a killcam bug.
##
## [b]A replay still running is cut short for it.[/b] In 2v2 the first kill
## plays a killcam while the round goes on, and the next shot is usually fired
## under it - so without the skip the one live frame that matters is never drawn.
func _capture_fire(rider: Rider, tick: int) -> void:
	if rider != _rider or _killcam == null or _sim.flow.phase_at(tick) != RoundFlow.PHASE_CHARGE:
		return
	if _killcam.is_playing():
		_killcam.skip()
	var gap := _sim.separation()
	var job := "no second"
	var second := rider.mount.occupant(Hitboxes.SEAT_SECOND) as Rider
	if second != null and second.holds_shield_at(tick):
		var bot := second.get_node_or_null("BotRider") as BotRider
		job = "second covers %s, plate pitch %.0f deg, glass %s" % [
			Hitboxes.seat_name(bot.covering()) if bot != null else "?",
			rad_to_deg(second.shield_pitch), "up" if second.glass_up_at(tick) else "down"]
	print("[shot] scoped-fire at %.0f m: %s" % [gap, job])
	_capture_once("scoped-fire-%03dm" % roundi(gap))


## A rider's pose as it will be once this aim reaches the simulation. The same
## lead tools/round_check.sh takes, and for the same reason.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	var pose := Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)
	# And the rider's own chair on it, which a second does not share with its
	# primary.
	return pose * Transform3D(Basis(), rider.seat_offset_at(NetworkTime.tick))


func _capture_once(name: String) -> void:
	if _taken.has(name):
		return
	_taken[name] = true
	_capture(name)


func _capture_in(seconds: float, name: String) -> void:
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if name == "quit":
			_finish()
		else:
			_capture(name))


func _capture(name: String) -> void:
	# The two pause shots open the menu on their way past, so the picture is of
	# the real screen the real key puts up rather than a scene stood up beside
	# it. See TournamentGrounds.open_pause.
	if name == "pause-menu" and _arena != null:
		(_arena as Node).call("open_pause")
	elif name == "pause-settings" and _arena != null:
		var menu: PauseMenu = (_arena as Node).call("pause_menu")
		if menu != null:
			(menu.get_node("Screen/Main/Panel/Settings") as Button).pressed.emit()
	# After the frame has actually been drawn, or the texture is last frame's.
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out, name]
	var err := image.save_png(path)
	print("[shot] %s  %dx%d  %s" % [path, image.get_width(), image.get_height(),
		"ok" if err == OK else "error %d" % err])


func _process(_delta: float) -> void:
	if _weather_probe and not _done:
		_probe_weather()
	if _victim != null and not _done:
		_watch_the_fall()
	if not _done and Time.get_ticks_msec() > _deadline_msec:
		print("[shot] timed out with %d of them taken" % _taken.size())
		_finish()


## The fall frames (v0.18.2). Live, from a camera that follows the body; in the
## replay, through the killcam as the player sees it, on the replay's clock.
func _watch_the_fall() -> void:
	if _second_kill_tick >= 0:
		if _killcam != null and _killcam.is_playing():
			var into := _killcam.replay_tick() - _second_kill_tick
			if into >= -60:
				_capture_once("by-second-lead")
			if into >= -2:
				_capture_once("by-second-shot")
		return
	var at := -1.0
	if _fall_replay:
		if _killcam == null or not _killcam.is_playing():
			return
		at = float(_killcam.replay_tick() - _kill_tick) / NetworkTime.tickrate
	else:
		at = float(NetworkTime.tick - _kill_tick) / NetworkTime.tickrate
		_frame_the_body()
	for i in FALL_FRAMES.size():
		var when: float = FALL_FRAMES[i]
		if at >= when:
			_capture_once("%s-%02d-%04dms" % ["replay-fall" if _fall_replay else "fall",
				i, roundi(when * 1000.0)])


## Put the window's camera beside the dead rider's body, looking at it from the
## outside of the lane and above, so both sides of the horse can be seen.
func _frame_the_body() -> void:
	var view: PlayerView = _killcam.views[0] if not _killcam.views.is_empty() else null
	var camera := view.camera() if view != null else null
	var art := _victim.get_node_or_null("Visual/KnightArt") as Node3D
	if camera == null or art == null:
		return
	var hip := art.global_transform * FigureSpec.RIDER_HIP
	var heading := RiderFall.heading_basis(_victim.mount.global_basis)
	var from := hip + heading.x * 6.5 + Vector3.UP * 4.5 - heading.z * 3.0
	camera.global_transform = Transform3D(Basis(), from).looking_at(
		hip - heading.z * 0.5 + Vector3.DOWN * 0.5, Vector3.UP)
	camera.fov = 55.0
	camera.cull_mask = 0xFFFFF


## One frame of the weather, against what it should be reading (M18).
func _probe_weather() -> void:
	var arena := _arena.get_node_or_null("Arena") as ArenaBuilder
	var weather := arena.weather() if arena != null else null
	if weather == null or weather.pick == null or weather.atmosphere == null \
			or not weather.atmosphere.lightning:
		return
	var replaying := _killcam != null and _killcam.is_playing()
	var reading := weather.tick()
	if replaying:
		_probe.replay += 1
		if reading != _killcam.replay_tick():
			_probe.replay_tick_wrong += 1
	else:
		_probe.live += 1
		if absi(reading - NetworkTime.tick) > 1:
			_probe.live_tick_wrong += 1
	# The flash on screen is the one for the tick the weather last drew at, whichever that was.
	var want := Lightning.flash_at(weather.pick.seed, weather.drawn_tick, weather.rate, SettingsApply.calm)
	var drawn := arena.daylight().flash_amount()
	if weather.drawn_tick >= 0 and absf(want - drawn) > 0.001:
		_probe.flash_wrong += 1
	if drawn > 0.01:
		_probe.flashes_seen += 1


func _finish() -> void:
	if _done:
		return
	if _weather_probe:
		print("WEATHER probe %s" % JSON.stringify(_probe))
	_done = true
	print("[shot] done: %s" % ", ".join(PackedStringArray(_taken.keys())))
	if NetClock.is_up:
		NetworkTime.stop()
	NetClock.close()
	get_tree().quit()
