extends Node
## M1 ride check: two processes ride the rails over a real, deliberately bad
## link, and then have to agree about what happened.
##
## This is the automated half of M1's done-when ("two clients ride convincingly
## at a simulated 80 ms / 5% loss"). The other half is riding it, which a test
## cannot do; what a test can do is pin down the three things that would make a
## ride unconvincing, and measure them:
##
## 1. [b]Divergence.[/b] Inputs are zeroed for the last few seconds of the run,
##    which drives lean, weave and speed to exact fixed points. Any
##    disagreement between the two processes about those is real divergence, not
##    sampling skew, so they are compared to 1e-3. Distance keeps growing and is
##    compared with a tolerance the harness derives from the configured latency.
## 2. [b]Teleporting.[/b] Each peer watches every rider's displayed position
##    frame by frame and records how far it ever moved beyond what it could
##    have ridden in that frame. A correction that snaps, or a remote rider
##    that freezes and then catches up, shows up there; riding, however fast,
##    does not. See _measure_smoothness.
## 3. [b]Rollback never engaging.[/b] M0 could not test resimulation, because
##    over loopback input is rarely late enough to need it (seen in 2 of 3
##    runs). Under latency it must happen, so a run with latency that
##    resimulates nothing has not tested what it claims to.
##
## The run also checks that the measured RTT reflects the configured impairment,
## which is what stops the whole thing passing with the debug link silently
## doing nothing.
##
## Driven by tools/ride_check.sh. Arguments:
##   --server / --client     role
##   --port=N                ENet port
##   --connect=ADDRESS       where the client dials, default 127.0.0.1
##   --delay=MS              one-way debug-link delay at this end
##   --jitter=MS             extra random delay, 0..MS
##   --loss=PCT              unreliable-packet loss
##   --seed=N                makes the loss reproducible
##   --ticks=N               network ticks to ride before reporting
##   --settle=N              ticks of zeroed input at the end
##   --timeout=N             seconds before giving up and reporting a hang
##   --fps=N                 frame rate to interpolate at, 0 for uncapped

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")

const DEFAULT_TICKS := 900
const DEFAULT_SETTLE := 180
const DEFAULT_TIMEOUT := 60

## How far a rider's displayed position may move in one frame beyond what it
## could have ridden, in metres, before that frame counts as a jump. About the
## length of a horse's head: a visible twitch, nowhere near a teleport.
const EXCESS_CEILING := 1.5

## How many frames may exceed that ceiling before the ride is judged
## unconvincing.
##
## A count rather than a single worst frame, because the two are different
## claims. One isolated jump is almost always the other process losing a slice
## of wall clock - six paired Godot instances and a proxy on one machine do
## stall occasionally - and the honest reading of that is machine load, not
## netcode. The defects this check exists to catch were never isolated: a
## remote rider predicted from input it never received was corrected on every
## state that arrived, and netfox's display offset applying stale snapshots
## jumped over and over. Both produce jump frames by the hundred, so a small
## allowance costs nothing in sensitivity and buys a test that means the same
## thing on a busy machine as on an idle one.
const JUMP_FRAME_ALLOWANCE := 2

var _is_server := false
var _port := NetTransport.DEFAULT_PORT
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _settle_ticks := DEFAULT_SETTLE
var _timeout_sec := DEFAULT_TIMEOUT
var _fps := 60
var _trace := false

var _sim: MatchSim
var _transport: NetTransport

var _failures: PackedStringArray = []
var _done := false
var _deadline_msec := 0
var _session_up := false
var _lanes_filled_tick := -1
## Tick both peers stop and measure at, chosen by the host.
var _end_tick := 0
var _ride_complete := false
var _my_id := 0
## Measurements taken at the finishing tick; see _capture.
var _final := {}

# lane -> furthest its displayed position has ever moved in one frame beyond
# what it could have ridden, in metres
var _max_excess := {}
# lane -> how many frames moved further than EXCESS_CEILING past what it could ride
var _jump_frames := {}
# lane -> position last frame
var _last_position := {}
var _frames_measured := 0
# lane -> description of the worst jump seen, for diagnosis
var _worst_jump := {}
# lane -> peer that owned it when the lanes filled
var _lane_owner := {}


func _ready() -> void:
	_parse_args()
	# [b]This harness is not testing host migration, so it opts out of it.[/b]
	# Its run ends with the host closing its session, which is indistinguishable
	# from a host that was killed - so with migration armed the survivors
	# re-formed the match among themselves instead of reporting, and then
	# compared notes about an arena that had been re-seated underneath them. M6's
	# check failed exactly that way the first time M9 was switched on. The
	# handover is checked where it belongs, in tools/migration_check.sh.
	NetClock.migration_enabled = false
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	# Interpolation quality is a per-frame property, so the check has to run at
	# a believable frame rate rather than as fast as headless will go.
	if _fps > 0:
		Engine.max_fps = _fps
	# Measured after netfox's TickInterpolator has written the frame.
	process_priority = 200

	NetClock.session_failed.connect(_on_session_failed)

	# The sim first, the link second. netfox addresses replicated state by node
	# path, so a peer that connects before its riders exist is sent state for
	# nodes it does not have. See NetClock.request_host.
	_build_sim()

	_transport = _build_transport()
	var err: Error
	if _is_server:
		err = await NetClock.host(_port, 4, _transport)
	else:
		err = await NetClock.join(_connect_to, _port, _transport)
	if err != OK:
		_fail("session would not start: error %d" % err)
		_report()
		return

	_session_up = true
	_my_id = multiplayer.get_unique_id()
	_sim.begin(NetClock.is_server)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg == "--server":
			_is_server = true
		elif arg == "--client":
			_is_server = false
		elif arg.begins_with("--port="):
			_port = int(value)
		elif arg.begins_with("--connect="):
			_connect_to = value
		elif arg.begins_with("--delay="):
			_delay_ms = float(value)
		elif arg.begins_with("--jitter="):
			_jitter_ms = float(value)
		elif arg.begins_with("--loss="):
			_loss_pct = float(value)
		elif arg.begins_with("--seed="):
			_seed = int(value)
		elif arg.begins_with("--ticks="):
			_run_ticks = int(value)
		elif arg.begins_with("--settle="):
			_settle_ticks = int(value)
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)
		elif arg == "--trace":
			_trace = true


func _build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	# Seeded per role so the two ends drop different packets rather than
	# mirroring each other.
	var role_seed := 0 if _seed == 0 else _seed + (0 if _is_server else 7919)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	# The real MatchSim, not a stand-in: lane assignment over random peer ids,
	# the netfox wiring and the rails simulation are what is under test. Only
	# the client layer is left out, because input and cameras are not netcode.
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)

	for lane: int in MatchSim.LANES:
		_max_excess[lane] = -INF


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	# Recorded here, not at the finish. Lane ownership is a fact established
	# when the lanes fill; by the finish the other peer may already have gone,
	# and losing a peer frees its lane - so the host would report a lane owned
	# by nobody purely because it outlived the client by a few ticks.
	for lane: int in MatchSim.LANES:
		_lane_owner[lane] = (_sim.rider_for_lane(lane) as Rider).peer_id
	print("[ride:%s] both lanes filled at tick %d, lanes %s" % [_role(), _lanes_filled_tick, _lane_owner])
	# The host picks the finishing tick and tells the client, so both measure
	# the same moment. Left to themselves they would each start counting when
	# their own lanes filled, which is a round trip apart - and then compare
	# states sampled at different times, which is not a comparison.
	if _is_server:
		_end_tick = _lanes_filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[ride:%s] finishing at tick %d" % [_role(), _end_tick])


func _on_session_failed(reason: String) -> void:
	# Once the ride is over, the other peer going away is how a finished run
	# ends, not a fault.
	if _ride_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


## The host lingers briefly so the client is never orphaned mid-report; the
## client has nothing to wait for and goes straight out.
func _finish() -> void:
	if not _is_server:
		_report()
		return
	var grace := get_tree().create_timer(3.0)
	var left := [false]
	NetClock.peer_left.connect(func(_id: int) -> void: left[0] = true, CONNECT_ONE_SHOT)
	while not left[0] and grace.time_left > 0.0:
		await get_tree().process_frame
	_report()


func _process(delta: float) -> void:
	if _done:
		return

	# Several of the awaits in _ready never return if the other side is absent,
	# so this is what turns a hang into a readable report.
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session: %s, lanes filled: %s, tick %d of %d)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, NetworkTime.tick, _end_tick])
		_report()
		return

	_measure_smoothness(delta)


## The "does it teleport" measurement.
##
## Frame by frame, how far a rider's displayed position moved [i]beyond what it
## could have ridden[/i] in that frame. Riding flat out is at most max_speed
## along the rails and lateral_speed across them, so anything past that is not
## riding - it is a correction being applied, or state arriving in a lump.
##
## Measured as excess distance rather than as apparent speed because that is
## the perceptual quantity: a rider twitching by a few centimetres reads as
## alive, one jumping metres reads as broken, and subtracting the legitimate
## part first means the figure does not change with frame rate. An apparent
## speed, by contrast, is dominated by the legitimate motion at low frame rates
## and says nothing about how far anything actually jumped.
func _measure_smoothness(delta: float) -> void:
	if _sim == null or _sim.start_tick < 0 or delta <= 0.0:
		return
	# Only once the charge is properly under way. Before that a rider's
	# position legitimately moves in ways that are not riding: it is placed on
	# the line, and a joining peer receives its first authoritative state.
	if NetworkTime.tick < _sim.start_tick + 30:
		for lane: int in MatchSim.LANES:
			_last_position[lane] = (_sim.rider_for_lane(lane) as Rider).position
		return

	_frames_measured += 1
	for lane: int in MatchSim.LANES:
		var here: Vector3 = (_sim.rider_for_lane(lane) as Rider).position
		if _last_position.has(lane):
			var moved: float = (here - _last_position[lane]).length()
			# The most a rider could have covered this frame, riding flat out
			# along the rails and across the lane at once.
			var could_have := (TUNING.max_speed + TUNING.lateral_speed) * delta
			var excess := moved - could_have
			if excess > _max_excess[lane]:
				_max_excess[lane] = excess
				_worst_jump[lane] = "tick %d: moved %.2f m in %.1f ms, %.2f m more than it could ride" % [
					NetworkTime.tick, moved, delta * 1000.0, excess]
			if excess > EXCESS_CEILING:
				_jump_frames[lane] = int(_jump_frames.get(lane, 0)) + 1
		_last_position[lane] = here


func _on_before_tick_loop() -> void:
	var tick := NetworkTime.tick
	if _sim == null:
		return

	var rider := _sim.local_rider
	if rider != null:
		_drive(rider, tick)

	if _trace and tick % 30 == 0 and _sim.start_tick >= 0:
		var parts := PackedStringArray()
		for lane: int in MatchSim.LANES:
			var r := _sim.rider_for_lane(lane) as Rider
			# distance is the replicated state; position.z is what is displayed.
			# Printing both separates "state arrived late" from "transform was
			# not refreshed".
			var sync := r.get_node_or_null("RollbackSynchronizer") as RollbackSynchronizer
			parts.append("%s d=%.2f sim=%d stateauth=%d inputauth=%d input=%s age=%d lastin=%d laststate=%d" % [
				RailsPath.lane_name(lane), r.distance, r.sim_ticks,
				r.get_multiplayer_authority(), r.input.get_multiplayer_authority(),
				sync.has_input() if sync else "?",
				sync.get_input_age() if sync else -1,
				sync.get_last_known_input() if sync else -1,
				sync.get_last_known_state() if sync else -1])
		print("[trace:%s] tick %d  %s" % [_role(), tick, " | ".join(parts)])

	# Guarded, because the host lingers after finishing to see the client out
	# and the tick loop keeps running while it waits. Without the guard the
	# whole finish ran again every tick of that wait, re-capturing the
	# measurements later and later - the host reported state from 180 ticks
	# past the agreed finish, which read as a 43 m disagreement with the client.
	if not _ride_complete and _end_tick > 0 and tick >= _end_tick:
		_ride_complete = true
		_capture()
		_check()
		_finish()


## Deterministic riding. Varied enough to exercise the clamps at both edges of
## the lane and to make prediction misses likely, then flat for the last
## [member _settle_ticks] so the comparison has fixed points to land on.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0:
		return
	if tick >= _end_tick - _settle_ticks:
		rider.clear_input()
		return
	var elapsed := tick - _lanes_filled_tick

	# Phased by lane so the two riders are never doing the same thing, which
	# would let a symmetric mistake cancel itself out.
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	rider.input.lean = ([0.0, 1.0, 0.0, -1.0] as Array)[(phase / 50) % 4]
	# Aim is swept too: it is replicated state from M1 on, and M2 builds the
	# rifle on top of it.
	rider.input.aim_yaw = deg_to_rad(20.0 * sin(phase * 0.013))
	rider.input.aim_pitch = deg_to_rad(6.0 * sin(phase * 0.021))


## Everything _report prints, captured at the finishing tick. The host lingers
## after that to see the client out, and losing the client clears its lane - so
## reading these at print time would report a lane owned by nobody.
func _capture() -> void:
	_final = {
		"tick": NetworkTime.tick,
		"rtt_ms": NetworkTime.remote_rtt * 1000.0,
		"frames": _frames_measured,
	}
	for lane: int in MatchSim.LANES:
		var rider := _sim.rider_for_lane(lane) as Rider
		if rider == null:
			continue
		_final[lane] = {
			"peer": _lane_owner.get(lane, rider.peer_id),
			"d": rider.distance,
			"lat": rider.lateral,
			"v": rider.speed,
			"latv": rider.lateral_velocity,
			"lean": rider.lean,
			"ay": rider.aim_yaw,
			"sim": rider.sim_ticks,
			"resim": rider.resim_ticks,
			"excess": _max_excess.get(lane, 0.0),
			"jumps": int(_jump_frames.get(lane, 0)),
		}


func _check() -> void:
	if _lanes_filled_tick < 0:
		_fail("both lanes were never filled")
		return
	if _sim.start_tick < 0:
		_fail("the charge was never scheduled")
		return

	# 1. Rollback has to have engaged - but only once the link is bad enough
	#    that it must.
	#
	#    Resimulation happens when input arrives too late to apply in time.
	#    netfox's input_delay timestamps input two ticks into the future, so a
	#    link whose one-way delay is under about two ticks (33 ms at 60 Hz) can
	#    legitimately never resimulate: the input delay covered the latency,
	#    which is what it is for. Demanding resimulation there would fail a run
	#    for working well. Above that threshold input must sometimes be late,
	#    and a run that still resimulates nothing has not tested rollback.
	var resim_threshold_ms := 1000.0 * NetworkRollback.input_delay / NetworkTime.tickrate
	if _delay_ms > resim_threshold_ms:
		var resims := 0
		for lane: int in MatchSim.LANES:
			resims += (_sim.rider_for_lane(lane) as Rider).resim_ticks
		if resims == 0:
			_fail("no resimulation at %.0f ms one-way, past the %.0f ms the input delay covers: rollback never engaged"
				% [_delay_ms, resim_threshold_ms])

	# 2. Measured RTT has to reflect the configured link, or the debug transport
	#    is silently doing nothing and every other number here is worthless.
	if not _is_server and _delay_ms > 0.0:
		var rtt_ms := NetworkTime.remote_rtt * 1000.0
		var want := _delay_ms * 2.0
		if rtt_ms < want * 0.6 or rtt_ms > want * 1.8 + 30.0:
			_fail("measured rtt %.1f ms does not match the %.0f ms configured link" % [rtt_ms, want])

	# 3. Nothing may have teleported.
	#
	#    EXCESS_CEILING is what separates a twitch from a jump. Corrections of
	#    some size are inherent to predicting from input that arrives late, and
	#    the measured worst case across the whole sweep - 0 to 250 ms rtt with
	#    5% loss, through both impairment instruments - is under a metre. The
	#    bugs this is here to catch were two orders of magnitude bigger: a
	#    remote rider predicted from input it never received jumped about 21 m,
	#    and a stale snapshot applied from netfox's display offset jumped 65 m.
	for lane: int in MatchSim.LANES:
		var jumps := int(_jump_frames.get(lane, 0))
		if jumps > JUMP_FRAME_ALLOWANCE:
			_fail("lane %s jumped on %d of %d frames (worst %.2f m past the %.2f m ceiling): it does not ride convincingly"
				% [RailsPath.lane_name(lane), jumps, _frames_measured, _max_excess[lane], EXCESS_CEILING])

	if _frames_measured < 60:
		_fail("only %d frames were measured; not enough to judge smoothness" % _frames_measured)

	# 4. The riders rode, and each was driven the way this peer is supposed to
	#    drive it.
	#
	#    The host simulates every rider, because it receives everyone's input
	#    and is the authority. A client simulates only its own and takes the
	#    other from authoritative state - that is the data flow in
	#    docs/DESIGN.md, "predict own rider, interpolate remote riders". So
	#    both directions are worth asserting: a rider that should have been
	#    simulated and was not is a dead rider, and a rider that was simulated
	#    on a peer with no input for it is prediction from nothing, which is
	#    the bug that made remote riders jump about 21 m on the first run.
	var line := _sim.rails.start_distance(LAYOUT.separation_for_pass(0))
	for lane: int in MatchSim.LANES:
		var rider := _sim.rider_for_lane(lane) as Rider
		var name := RailsPath.lane_name(lane)
		if rider.distance <= line + 1.0:
			_fail("lane %s never left the line (d=%.2f, started at %.2f)" % [name, rider.distance, line])

		var should_simulate := _is_server or rider.input.is_multiplayer_authority()
		if should_simulate and rider.sim_ticks == 0:
			_fail("lane %s should be simulated on the %s and never was" % [name, _role()])
		if not should_simulate and rider.sim_ticks > 0:
			_fail("lane %s was simulated %d ticks on a peer that receives no input for it: it is being predicted from nothing"
				% [name, rider.sim_ticks])

	# 5. The snapshot that keeps host migration possible has to survive a round
	#    trip, checked against live state rather than in the abstract.
	var restored := MatchState.from_bytes(_sim.snapshot().to_bytes())
	if restored == null:
		_fail("MatchState did not survive a round trip through bytes")
	else:
		for lane: int in MatchSim.LANES:
			var snap: MatchState.RiderSnapshot = restored.riders.get(lane)
			var rider := _sim.rider_for_lane(lane) as Rider
			if snap == null or not is_equal_approx(snap.distance, rider.distance):
				_fail("MatchState round trip lost lane %s" % RailsPath.lane_name(lane))


func _report() -> void:
	if _done:
		return
	_done = true

	# Machine-readable; tools/ride_check.sh parses these.
	if _final.is_empty():
		_capture()

	print("RIDE role=%s" % _role())
	print("RIDE tick=%d" % _final.get("tick", 0))
	print("RIDE unique_id=%d" % _my_id)
	print("RIDE rtt_ms=%.2f" % _final.get("rtt_ms", 0.0))
	print("RIDE frames=%d" % _final.get("frames", 0))
	print("RIDE link=%s" % (_transport.describe() if _transport != null else "none"))

	for lane: int in MatchSim.LANES:
		if not _final.has(lane):
			continue
		var key := RailsPath.lane_name(lane).to_lower()
		var r: Dictionary = _final[lane]
		print("RIDE %s_peer=%d" % [key, r["peer"]])
		print("RIDE %s_d=%.4f" % [key, r["d"]])
		print("RIDE %s_lat=%.4f" % [key, r["lat"]])
		print("RIDE %s_v=%.4f" % [key, r["v"]])
		print("RIDE %s_latv=%.4f" % [key, r["latv"]])
		print("RIDE %s_lean=%.4f" % [key, r["lean"]])
		print("RIDE %s_ay=%.4f" % [key, r["ay"]])
		print("RIDE %s_sim=%d" % [key, r["sim"]])
		print("RIDE %s_resim=%d" % [key, r["resim"]])
		print("RIDE %s_excess=%.3f" % [key, r["excess"]])
		print("RIDE %s_jumps=%d" % [key, r["jumps"]])
		if _worst_jump.has(lane):
			print("RIDE %s_worst=%s" % [key, _worst_jump[lane]])

	if _transport is DebugLatencyTransport:
		var stats := (_transport as DebugLatencyTransport).stats()
		print("RIDE sent=%d" % stats.get("sent", 0))
		print("RIDE dropped=%d" % stats.get("dropped", 0))

	for f in _failures:
		print("RIDE FAIL %s" % f)
	print("RIDE result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	# quit() only takes effect at the end of the frame, so the tick loop would
	# otherwise run once more and try to replicate against a peer that is on
	# its way out. Stop the clock, then drop the replicated nodes, then the
	# link - in that order.
	if NetClock.is_up:
		NetworkTime.stop()
	if _sim != null:
		_sim.queue_free()
		_sim = null
	NetClock.close()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _role() -> String:
	return "server" if _is_server else "client"


func _fail(msg: String) -> void:
	_failures.append(msg)
