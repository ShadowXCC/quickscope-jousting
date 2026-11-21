extends Node
## Photographs first person (M29) in the real arena, at 1280x800 by default. A dev tool: it
## asserts nothing, and the pictures are looked at.
##
##   tools/fp_shots.sh                          # every mode, into /tmp/quickscope-fp-shots
##
## [b]Modes[/b], one practice match each, driven directly after the player's hands are taken off
## (as tools/screenshot.gd does):
## [br]- [code]solo[/code]: the hip view at each pass range, the lean, a scope-in at 180 ms, the
##   wheel, looking down at your own body, the killer's eyes and the bullet cam, and the Tinkerer's
##   new rows and the Crosshair page through the pause menu.
## [br]- [code]duel[/code]: a knight that scopes, seen shouldering through the glass.
## [br]- [code]couch[/code]: a couch pair on one horse, both halves - the primary through the plate's
##   window and the second through its slit - and, once the second is down, its fall and its ride
##   along in the primary's eyes and then the chase camera.
## [br]- [code]night[/code]: the hip view by night.

const ARENA := preload("res://scenes/arena/tournament_grounds.tscn")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")
const SCOPE_AT := 70
const FIRE_AT := 85
const CYCLE_TICKS := 90

var _out := "/tmp/quickscope-fp-shots"
var _mode := "solo"
var _prefix := ""
var _timeout_sec := 150
var _deadline_msec := 0
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 1)
var _players := 1
var _arena: Node
var _sim: MatchSim
var _killcam: Killcam
var _assist: AimAssist
var _riders: Array[Rider] = []
var _taken := {}
var _done := false
var _started_tick := -1
var _passes := 0
var _wheel_from := INF
## The tick the second pass's charge began on.
var _pass2_tick := -1
var _killed := false
var _second_down_tick := -1
var _paging := false


func _ready() -> void:
	# [b]Never the player's own files[/b]: this skips Boot, which is what reads --stats-path and
	# --settings-path, so it sets them itself, under user://tests/ unless told otherwise.
	NetClock.requested_stats_path = "user://tests/fp-shots-progression.json"
	NetClock.requested_settings_path = "user://tests/fp-shots-settings.json"
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg.begins_with("--stats-path="):
			NetClock.requested_stats_path = value
		elif arg.begins_with("--settings-path="):
			NetClock.requested_settings_path = value
		elif arg.begins_with("--out="):
			_out = value
		elif arg.begins_with("--mode="):
			_mode = value
		elif arg.begins_with("--time="):
			_rules.time_of_day = value
		elif arg.begins_with("--split="):
			_prefix = "%s-" % value
	_rules.time_of_day = _rules.time_of_day if _rules.time_of_day != "random" else "noon"
	if _mode == "night":
		_rules.time_of_day = "night"
	_rules.weather = "clear"
	_rules.landscape = "valley"
	_rules.terrain = "plain"
	_rules.bot_key = "knight" if _mode == "duel" else "mobile"
	if _mode == "couch":
		_rules = _with_teams(_rules)
		_players = 2
	DirAccess.make_dir_recursive_absolute(_out)
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 200

	NetClock.request_host(NetTransport.DEFAULT_PORT + 71, 4, null, true, _rules)
	NetClock.requested_loadouts = []
	NetClock.requested_devices = []
	for slot in _players:
		NetClock.requested_devices.append({
			"kind": InputDevice.Kind.KEYBOARD if slot == 0 else InputDevice.Kind.PAD, "pad": slot - 1})
	_arena = ARENA.instantiate()
	_sim = _arena.get_node("MatchSim") as MatchSim
	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.shot_resolved.connect(_on_shot_resolved)
	add_child(_arena)
	_killcam = _arena.get_node("Killcam") as Killcam
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)
	for slot in _sim.local_riders.size():
		_on_local_rider_assigned(_sim.local_riders[slot], slot)
	print("[fp] mode %s, %s, %d local" % [_mode, _rules.time_of_day, _players])


static func _with_teams(rules: MatchRules) -> MatchRules:
	var teams := MatchRules.of(rules.ammo_mode, rules.rounds_per_pass, rules.rounds_to_win, 2)
	for field: String in ["time_of_day", "weather", "landscape", "terrain", "bot_key"]:
		teams.set(field, rules.get(field))
	return teams


func _on_local_rider_assigned(rider: Rider, slot: int) -> void:
	while _riders.size() <= slot:
		_riders.append(null)
	if _riders[slot] == rider:
		return
	_riders[slot] = rider
	var player := rider.get_node_or_null("LocalPlayer%d" % (slot + 1))
	if player != null:
		player.queue_free()
	get_tree().create_timer(1.1).timeout.connect(func() -> void: _sim.set_local_ready(true, slot))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("[fp] slot %d rides lane %s %s" % [slot, RailsPath.lane_name(rider.lane),
		Hitboxes.seat_name(rider.seat)])
	# The bots fill what is left once every player here has a chair, so a couch pair is not split by
	# a knight taking the chair the second player was about to.
	if slot == _players - 1 and _rules.is_teams():
		for _i in MatchSim.TARGETS.size():
			if _sim.fill_bot_lane() < 0:
				break


func _on_shot_resolved(shot: Dictionary) -> void:
	if Damage.is_lethal(int(shot.get("damage", Damage.OUTCOME_NONE))):
		_killed = true


func _on_before_tick_loop() -> void:
	if _done or _riders.is_empty() or _riders[0] == null:
		return
	# The arena binds its players' hands after this node has seen the chair, so they are taken off
	# here, every tick, or they would write the aim back to the keyboard's.
	for slot in _riders.size():
		var hands := _riders[slot].get_node_or_null("LocalPlayer%d" % (slot + 1)) if _riders[slot] != null else null
		if hands != null:
			hands.get_parent().remove_child(hands)
			hands.queue_free()
	var tick := NetworkTime.tick
	var phase := _sim.flow.phase_at(tick)
	if phase == RoundFlow.PHASE_CHARGE and _started_tick < 0:
		_started_tick = tick
	match _mode:
		"solo", "night":
			_solo(tick, phase)
		"duel":
			_duel(tick, phase)
		"couch":
			_couch(tick, phase)


func _on_after_tick_loop() -> void:
	pass


## Ride, aim at the other primary's head, and take what the plan asks for on the way.
func _solo(tick: int, phase: int) -> void:
	var me := _riders[0]
	var gap := _sim.separation()
	me.input.throttle = 1.0
	me.input.strafe = 0.0
	me.input.lean = 0.0
	var target := _sim.rider_for_lane(RailsPath.opposing_lane(me.lane))
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	_aim(me, target, tick)
	me.input.scope = false
	if phase == RoundFlow.PHASE_CHARGE and closing and _passes == 0:
		if gap > 440.0:
			_once("hip-500m")
		elif gap < 425.0 and gap > 395.0:
			me.input.lean = 1.0
			if gap < 405.0:
				_once("lean-400m")
		elif gap < 385.0 and gap > 370.0:
			_once("hip-380m")
		elif gap < 360.0 and gap > 320.0 and _mode == "solo":
			me.input.scope = not _taken.has("scope-full")
			if me.scope_time >= RIFLE.snap_start_seconds():
				_once("scope-180ms")
			if me.scope_time >= 0.3:
				_once("scope-full")
		elif gap < 285.0 and gap > 275.0:
			_once("hip-280m")
		elif gap < 205.0 and gap > 195.0:
			_once("hip-200m")
			if _mode == "night":
				_finish_in(0.5)
		elif gap < 145.0 and gap > 135.0:
			_once("hip-140m")
	if phase == RoundFlow.PHASE_TURN and _mode == "solo":
		_passes = 1
		if _wheel_from == INF:
			_wheel_from = me.mount.heading
		var turned := absf(angle_difference(_wheel_from, me.mount.heading))
		if turned > PI * 0.2:
			_once("wheel-a")
		if turned > PI * 0.5:
			_once("wheel-b")
		if turned > PI * 0.8:
			_once("wheel-c")
	if _passes == 1 and phase == RoundFlow.PHASE_CHARGE and closing and _mode == "solo":
		if _pass2_tick < 0:
			_pass2_tick = tick
		# Looking down at your own body for the first second of the pass.
		if tick - _pass2_tick < 60:
			me.input.aim_pitch = deg_to_rad(-72.0)
			me.input.aim_yaw = deg_to_rad(15.0)
			if tick - _pass2_tick > 40:
				_once("look-down")
			return
		if not _killed:
			var at := (tick - _started_tick) % CYCLE_TICKS
			me.input.scope = at >= SCOPE_AT
			if at == FIRE_AT and gap < 320.0:
				_sim.fire(me)
	if _killed and _killcam != null and _killcam.is_playing():
		if _killcam.replay_tick() > int(_killcam._from_tick) + 12 \
				and _killcam.replay_tick() < int(_killcam._shot_tick) - 6:
			_once("killer-eyes")
		if _killcam._bullet.is_flying() and _killcam._bullet._t > 0.12 and _killcam._bullet._t < 0.3:
			_once("bullet-cam")
		if _killcam._bullet.is_flying() and _killcam._bullet._t > BulletCam.FAST_S + BulletCam.SLOW_S + 0.4:
			_once("bullet-hit")
	if _taken.has("bullet-hit") and not _paging:
		_paging = true
		_pages()


## A knight that scopes: seen through the glass as it shoulders.
func _duel(tick: int, phase: int) -> void:
	var me := _riders[0]
	me.input.throttle = 1.0
	var target := _sim.rider_for_lane(RailsPath.opposing_lane(me.lane))
	_aim(me, target, tick)
	var gap := _sim.separation()
	me.input.scope = gap < 520.0
	if phase == RoundFlow.PHASE_CHARGE and target != null:
		if me.scope_time > 0.3 and target.scope_time > 0.0 and target.scope_time < 0.12:
			_once("opponent-raising")
		if me.scope_time > 0.3 and target.scope_time > Hitboxes.SHOULDERED_AT * RIFLE.scope_in_seconds():
			_once("opponent-shouldered")
			_finish_in(0.4)
	if _killed:
		_finish_in(0.2)


## A couch pair on one horse: the plate raised over the primary's head, then held level for the
## second; then the second goes down and rides along.
func _couch(tick: int, phase: int) -> void:
	if _riders.size() < 2 or _riders[1] == null:
		return
	var primary := _riders[0]
	var second := _riders[1]
	if primary.mount != second.mount:
		print("[fp] the couch pair are on two horses; nothing to photograph")
		_finish_in(0.1)
		return
	if primary.seat != Hitboxes.SEAT_PRIMARY:
		var swap := primary
		primary = second
		second = swap
	primary.input.throttle = 1.0
	var gap := _sim.separation()
	var target := _sim.rider_for_lane(RailsPath.opposing_lane(primary.lane))
	_aim(primary, target, tick)
	_aim(second, target, tick)
	primary.input.scope = false
	second.input.scope = false
	if phase != RoundFlow.PHASE_CHARGE or _second_down_tick >= 0:
		_couch_after(tick, primary, second)
		return
	if gap > 400.0:
		# Raised fully, over the primary's head: the primary looks through the window.
		second.input.throttle = 1.0
		second.input.strafe = 0.0
		if gap < 440.0 and second.shield_pitch > Hitboxes.SHIELD_ARC - 0.01:
			_once("plate-raised")
	elif gap > 300.0:
		# Level, in front of the second: it looks through the slit.
		# Steered back to level in proportion, so it settles rather than overshooting and stopping.
		second.input.throttle = clampf(-second.shield_pitch * 6.0, -1.0, 1.0)
		if gap < 340.0 and absf(second.shield_pitch) < 0.05:
			_once("plate-level")
	elif gap > 260.0:
		second.input.scope = true
		if second.scope_time > 0.3:
			_once("second-glass")
	else:
		_second_down_tick = tick
		second.die(tick)
		print("[fp] the second is down at tick %d" % tick)


func _couch_after(tick: int, _primary: Rider, _second: Rider) -> void:
	if _second_down_tick < 0:
		return
	var since := float(tick - _second_down_tick) / NetworkTime.tickrate
	if since > 0.1:
		_once("fall-a")
	if since > 0.3:
		_once("fall-b")
	if since > CameraRig.FALL_S + 0.6:
		_once("ride-along-eyes")
	if since > CameraRig.FALL_S + 0.9 and not _taken.has("chase-on"):
		_taken["chase-on"] = true
		var split := _arena.get("_split") as SplitscreenManager
		if split != null:
			for view: PlayerView in split.views():
				view.toggle_chase()
	if since > CameraRig.FALL_S + 1.4:
		_once("ride-along-chase")
		_finish_in(0.3)


func _aim(rider: Rider, target: Rider, tick: int) -> void:
	if target == null:
		return
	var aim := _assist.aim_from(rider.mount.heading,
		rider.mount.pose() * rider.sight_offset_at(tick), target.pose_at(tick) * Hitboxes.HEAD_CENTRE)
	rider.input.aim_yaw = aim.x
	rider.input.aim_pitch = aim.y


## The pause menu's Settings: the Controls tab, the Display tab, and the Crosshair page.
func _pages() -> void:
	await get_tree().create_timer(1.2).timeout
	_arena.call("open_pause")
	await get_tree().create_timer(0.5).timeout
	var menu: PauseMenu = _arena.call("pause_menu")
	if menu == null:
		_finish_in(0.2)
		return
	menu.button("Settings").pressed.emit()
	await get_tree().create_timer(0.6).timeout
	var page := menu.stack.top() as TinkererPage
	if page != null:
		page.show_tab(0)
		await get_tree().create_timer(0.4).timeout
		await _capture("tinkerer-controls")
		page.show_tab(2)
		await get_tree().create_timer(0.4).timeout
		await _capture("tinkerer-display")
		# The first-person rows are at the bottom of the tab: focus the last, so the page scrolls to it.
		var split := page.row_named("Couch split")
		if split != null:
			split.grab_focus()
			await get_tree().create_timer(0.4).timeout
			await _capture("tinkerer-display-rows")
		page._open_crosshair()
		await get_tree().create_timer(0.8).timeout
		await _capture("crosshair-page")
		await get_tree().create_timer(1.3).timeout
		await _capture("crosshair-page-dim")
	_finish_in(0.2)


func _once(name: String) -> void:
	if _taken.has(name):
		return
	_taken[name] = true
	_capture(name)


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s%s-%s.png" % [_out, _prefix, _mode, name]
	var err := image.save_png(path)
	print("[shot] %s %s" % [path.get_file(), "ok" if err == OK else "error %d" % err])


func _finish_in(seconds: float) -> void:
	if _done:
		return
	_done = true
	get_tree().create_timer(seconds, true, false, true).timeout.connect(func() -> void:
		print("[shot] done: %s" % ", ".join(_taken.keys()))
		get_tree().quit())


func _process(_delta: float) -> void:
	if not _done and Time.get_ticks_msec() > _deadline_msec:
		print("[shot] timed out with %d taken: %s" % [_taken.size(), ", ".join(_taken.keys())])
		_finish_in(0.1)
