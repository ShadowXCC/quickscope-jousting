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
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## Where the aim goes: the head clears the horse's neck, so a round lands and
## the round ends. See tools/round_check.sh for why the chest does not.
const HEAD_POINT := Hitboxes.HEAD_CENTRE
## Hold fire until the pair are this close, in metres.
const FIRE_WITHIN_M := 300.0
## The quickscope, in ticks: scope up, then fire as it seats. The 13 ticks
## between them are 216 ms, inside the 180-280 ms snap window.
const SCOPE_AT := 62
const FIRE_AT := 75
const CYCLE_TICKS := 90

var _out := "/tmp/quickscope-shots"
var _rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 1)
var _timeout_sec := 90

var _arena: Node3D
var _sim: MatchSim
var _assist: AimAssist
var _rider: Rider
var _hands_off := false
var _fire_pending := false
var _started_tick := -1
var _taken := {}
var _deadline_msec := 0
var _done := false


func _ready() -> void:
	_parse_args()
	DirAccess.make_dir_recursive_absolute(_out)
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000

	# Practice, so one process is a whole match: the other lane is filled by a
	# TargetRider that rides and never fires.
	NetClock.request_host(NetTransport.DEFAULT_PORT + 70, 4, null, true, _rules)
	# Added as a child rather than switched to, so this node survives to take
	# the pictures. The arena brings up its own session; see its _ready.
	_arena = ARENA.instantiate()
	add_child(_arena)
	await get_tree().process_frame
	_sim = _arena.get_node("MatchSim") as MatchSim
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)
	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.match_ended.connect(_on_match_ended)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg.begins_with("--out="):
			_out = value
		elif arg.begins_with("--wins="):
			_rules.rounds_to_win = maxi(1, int(value))
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)


func _on_local_rider_assigned(rider: Rider) -> void:
	_rider = rider
	_sim.set_local_ready(true)
	# The arena is waiting for a person; there is not one. The LocalPlayer it
	# attached is freed, after which the input below is the only thing writing
	# to the rider.
	var player := rider.get_node_or_null("LocalPlayer")
	if player != null:
		player.queue_free()
	_hands_off = true
	# Nothing should be captured with a cursor grabbed over it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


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
	_drive(_rider, tick)

	var phase := _sim.flow.phase_at(tick)
	# One frame from each thing worth looking at, named for what it shows.
	if phase == RoundFlow.PHASE_CHARGE:
		var gap := _sim.separation()
		if gap > 440.0:
			_capture_once("charge-500m")
		elif gap < 320.0 and gap > 260.0:
			_capture_once("closing-280m")
	elif phase == RoundFlow.PHASE_ROUND_END:
		# Mid-killcam: the replay is into its lead-in by now.
		_capture_once("killcam")


func _drive(rider: Rider, tick: int) -> void:
	rider.input.throttle = 1.0
	rider.input.strafe = 0.0
	rider.input.lean = 0.0

	var target := _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))
	if target != null:
		var aim := _assist.aim_from(rider.heading,
			_led(rider) * RIFLE.sight_offset, _led(target) * HEAD_POINT)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	var position := (tick - _started_tick) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= FIRE_WITHIN_M:
		_fire_pending = true
	if _fire_pending:
		_fire_pending = false
		_sim.fire(rider)


## A rider's pose as it will be once this aim reaches the simulation. The same
## lead tools/round_check.sh takes, and for the same reason.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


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
	# After the frame has actually been drawn, or the texture is last frame's.
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out, name]
	var err := image.save_png(path)
	print("[shot] %s  %dx%d  %s" % [path, image.get_width(), image.get_height(),
		"ok" if err == OK else "error %d" % err])


func _process(_delta: float) -> void:
	if not _done and Time.get_ticks_msec() > _deadline_msec:
		print("[shot] timed out with %d of them taken" % _taken.size())
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	print("[shot] done: %s" % ", ".join(PackedStringArray(_taken.keys())))
	if NetClock.is_up:
		NetworkTime.stop()
	NetClock.close()
	get_tree().quit()
