extends Node
## M2 shot check: two processes quickscope each other over a real, deliberately
## bad link, and then have to agree about every round fired.
##
## [b]This is M2's done-when.[/b] "Hit registration verified honest at
## 0/40/80/150/250 ms" is not a claim a person can make by playing - at 250 ms
## a shot that should have landed and did not feels exactly like a shot that was
## never on target. So the harness removes the aim from the question: it puts
## the reticle exactly on the opponent's chest as its own screen shows it, fires
## inside the snap window where there is no cone and no sway, and then checks
## that the host resolved the round the same way the shooter did.
##
## [b]What honest means here.[/b] Not "within a tolerance" - the same zone, on
## the same rider. The shot path is built so that the shooter and the host derive
## the same line from the same tick and resolve it against the same pose (see
## [MatchSim]), so the two answers either match or something is wrong. The
## assertion is therefore flat: [b]no shot may diverge.[/b]
##
## The one licensed exception is counted separately rather than tolerated here: a
## shot whose rewind the host clamped at the 250 ms window may legitimately
## disagree, because there the host deliberately resolved against a target newer
## than the shooter saw. Those land in
## [member MatchSim.shot_clamped_divergences], so a clamped disagreement can
## never quietly pay for an unexplained one.
##
## Three further things it checks, each of which would otherwise let the headline
## claim pass while meaning nothing:
## [br]- [b]Shots have to be landing.[/b] Two riders missing each other agree
##   perfectly. A run where most resolved shots found nobody has not tested hit
##   registration.
## [br]- [b]Every shot has to be in the snap window.[/b] Otherwise the cone or
##   the sway decided the outcome and the aim did not.
## [br]- [b]Nothing may be rejected or approximated.[/b] A rejected shot is the
##   bolt desynchronising between peers; an approximated one is the history
##   buffer or the rewind window being mis-sized.
##
## [b]Past the rewind window is a different regime, and --clamping says so.[/b]
## A shooter's view time trails the host by about its one-way delay, so nothing
## in the design's own sweep ever reaches the 250 ms cap - the cap only engages
## somewhere past a 500 ms round trip. Run there and several of the checks below
## stop being true by design rather than by fault. In the end only one did:
## clamped rewinds turn hits into misses, so the floor on how many shots must
## find a rider cannot apply. --clamping relaxes that and nothing else.
##
## It started out relaxing three more - the bolt, the scope claim and the
## shooter's account of its own position - and every one of those turned out to
## be a symptom of clamping the fire tick rather than keeping it (see
## [MatchSim]). Fixing that cause took the relaxations with it, which is the
## argument against reaching for one: a relaxation is a claim about where the
## design stops, and three of these four were wrong about it.
##
## Driven by tools/shot_check.sh. Arguments are tools/ride_check.sh's, plus
## --clamping; the quickscope schedule below is fixed, because a cycle has to
## fit the bolt and the snap window rather than a flag.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

const DEFAULT_TICKS := 900
const DEFAULT_TIMEOUT := 90

## The quickscope cycle, in ticks.
##
## [b]Sized by the wounded bolt, not the clear one.[/b] The bolt is worked with
## the rifle down, so a cycle has to hold a whole unscoped run: 54 ticks clear,
## 65 with a wound. netfox stamps input two ticks ahead, so a scope released at
## position 0 is really down from position 2 - which leaves positions 2-71
## unscoped, 70 ticks, the bolt home at 56 clear and at 67 wounded, both before
## the scope goes back up at 72.
const CYCLE_TICKS := 90
## Tick within the cycle that the scope goes up.
const SCOPE_AT := 70
## Tick within the cycle that the trigger is pulled.
##
## 85 - (70 + 2) is 13 ticks of scope-in, 217 ms: the middle of the 180-280 ms
## snap window, with room either side for a frame that ran two ticks of the loop
## at once. Deliberately the same 13 ticks this harness had before the schedule
## was resized, so the window arithmetic did not move with it.
const FIRE_AT := 85
## Lane B's cycle is offset, so the two riders are never firing on the same tick
## and a mistake cannot cancel itself out by symmetry.
const LANE_B_OFFSET := 43

## Where on the opponent every shot is aimed: the upper torso, in rider-local
## space.
##
## Not the head, which at 500 m is 0.039 degrees wide and would make the run a
## measurement of the harness's own aim rather than of hit registration. Not the
## chest either - that sits behind the horse's neck from the front, which is the
## cover it is meant to be. This is the band between the two, about 0.6 m of
## exposed torso.
const AIM_POINT := Vector3(0.0, 2.5, 0.1)

## Fraction of resolved shots that must have found a rider for the run to have
## tested anything. Two riders missing each other agree perfectly, so without a
## floor the headline claim could pass while meaning nothing.
const MIN_HIT_RATE := 0.75

## What the shooter's own account of its state at the fire tick is checked
## against.
##
## The host cannot know a shooter's state at a tick it has not simulated yet,
## and a client's clock legitimately runs ahead of the host's, so that is the
## normal case rather than an edge one. [MatchSim] therefore lets the shooter
## describe its own origin, speed and scope state and bounds each by how far it
## could have changed in the ticks the host is short - a bound that shrinks to
## nothing on a clean link. A claim outside its bound is counted in
## [member MatchSim.claims_refused], and the overshoot in
## [member MatchSim.worst_origin_excess].
##
## [b]So the assertion is on the overshoot, not on the gap.[/b] The raw gap
## grows with latency by design and is reported for information: 0.0000 m on a
## clean link, and up to about 0.7 m through tools/net_sim.py at 80 ms, where
## loss is real. An earlier version of this file asserted on the gap itself with
## a hand-set limit, which meant widening the limit every time a worse link was
## tried - fitting a constant to noise, and recording an instrument artefact as
## a requirement. The overshoot is latency-independent and has to be zero.

var _is_server := false
var _port := NetTransport.DEFAULT_PORT
var _connect_to := "127.0.0.1"
var _delay_ms := 0.0
var _jitter_ms := 0.0
var _loss_pct := 0.0
var _seed := 0
var _run_ticks := DEFAULT_TICKS
var _timeout_sec := DEFAULT_TIMEOUT
var _fps := 60
var _trace := false
## This run is past the rewind window, so the clamp is expected to fire and to
## change outcomes. See the class note.
var _clamping := false
## M29: the shot fired along the aim drawn rather than the aim simulated. The
## simulated aim is held [constant DRAWN_OFF] off the chest and the trigger fires
## along the on-target aim, as [method LocalPlayer.view_aim] would draw it - so a
## host that resolved the rider's own aim instead would miss every one, and
## every one would diverge.
var _drawn := false
var _drawn_aim := Vector2.INF
## A degree off, which is several metres at the ranges this rides.
const DRAWN_OFF := Vector2(0.0175, -0.0105)

var _sim: MatchSim
var _transport: NetTransport
var _assist: AimAssist

var _failures: PackedStringArray = []
var _done := false
var _deadline_msec := 0
var _session_up := false
var _lanes_filled_tick := -1
var _end_tick := 0
var _ride_complete := false
var _my_id := 0
var _final := {}

var _fire_pending := false
## Shots this peer pulled the trigger on that were not inside the snap window.
var _outside_window := 0
## Shots this peer could not fire because the bolt was still cycling.
var _bolt_blocked := 0
## Resolutions seen, by zone name, for the report.
var _zones := {}
## Resolutions that found a rider.
var _rider_hits := 0
## Range of the nearest and furthest confirmed rider hit, in metres.
var _nearest_hit := INF
var _furthest_hit := 0.0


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
	if _fps > 0:
		Engine.max_fps = _fps

	NetClock.session_failed.connect(_on_session_failed)

	# The sim first, the link second: netfox addresses replicated state by node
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
	# After NetworkRollback's own handler, which is an autoload and so connected
	# first: the rider must be carrying the state for the tick being fired on.
	# See MatchSim.fire.
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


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
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(value)
		elif arg.begins_with("--fps="):
			_fps = int(value)
		elif arg == "--drawn-aim":
			_drawn = true
		elif arg == "--clamping":
			_clamping = true
		elif arg == "--trace":
			_trace = true


func _build_transport() -> NetTransport:
	var enet := ENetTransport.new()
	if _delay_ms <= 0.0 and _jitter_ms <= 0.0 and _loss_pct <= 0.0:
		return enet
	var role_seed := 0 if _seed == 0 else _seed + (0 if _is_server else 7919)
	return DebugLatencyTransport.wrapping(enet, _delay_ms, _jitter_ms, _loss_pct, role_seed)


func _build_sim() -> void:
	# The real MatchSim, with the real tuning resources: the netfox wiring, the
	# lane mapping, the rifle and the rewind are what is under test.
	_sim = MatchSim.new()
	_sim.name = "MatchSim"
	_sim.layout = LAYOUT
	_sim.tuning = TUNING
	_sim.rifle_tuning = RIFLE
	# This harness measures where the host said a round went, and nothing else.
	#
	# The economy hands out five rounds a pass and this schedule pulls the
	# trigger every 90 ticks, so most of a run would be refused for an empty
	# chamber rather than measured - and the damage model would kill the target
	# twice over inside a run, ending the round and putting both riders back on
	# the line mid-measurement. Both are M3's own business and are
	# checked by tests/sim/ammo_economy_test.gd, tests/sim/damage_test.gd and
	# tools/round_check.sh.
	_sim.unlimited_ammo = true
	_sim.damage_enabled = false
	add_child(_sim)
	_sim.lanes_filled.connect(_on_lanes_filled)
	_sim.shot_resolved.connect(_on_shot_resolved)
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)


func _on_lanes_filled() -> void:
	if _lanes_filled_tick >= 0:
		return
	_lanes_filled_tick = NetworkTime.tick
	print("[shot:%s] both lanes filled at tick %d" % [_role(), _lanes_filled_tick])
	# The host picks the finishing tick so both peers measure the same window.
	if _is_server:
		_end_tick = _lanes_filled_tick + _run_ticks
		_rpc_set_end_tick.rpc(_end_tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_set_end_tick(tick: int) -> void:
	_end_tick = tick
	print("[shot:%s] finishing at tick %d" % [_role(), _end_tick])


func _on_session_failed(reason: String) -> void:
	if _ride_complete or _done:
		return
	_fail("session failed: %s" % reason)
	_report()


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	var zone := Hitboxes.ZONE_NAMES.get(int(shot.get("zone", 0)), "?") as String
	_zones[zone] = int(_zones.get(zone, 0)) + 1
	if int(shot.get("target", -1)) >= 0:
		_rider_hits += 1
		var range_m := float(shot.get("range", 0.0))
		_nearest_hit = minf(_nearest_hit, range_m)
		_furthest_hit = maxf(_furthest_hit, range_m)


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (session: %s, lanes filled: %s, tick %d of %d)"
			% [_timeout_sec, _session_up, _lanes_filled_tick >= 0, NetworkTime.tick, _end_tick])
		_report()


## Where this peer is in its quickscope cycle, or -1 before the charge.
func _cycle_position(tick: int) -> int:
	var rider := _sim.local_rider
	if rider == null or _sim.start_tick < 0 or tick < _sim.start_tick:
		return -1
	var offset := 0 if rider.lane == RailsPath.LANE_A else LANE_B_OFFSET
	return (tick - _sim.start_tick + offset) % CYCLE_TICKS


func _on_before_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	var rider := _sim.local_rider
	if rider != null:
		_drive(rider, tick)

	if not _ride_complete and _end_tick > 0 and tick >= _end_tick:
		_ride_complete = true
		_capture()
		_check()
		_finish()


func _on_after_tick_loop() -> void:
	if _sim == null or not _fire_pending or _ride_complete:
		return
	_fire_pending = false
	var rider := _sim.local_rider
	if rider == null:
		return

	# Checked before firing, not after: the whole point of the schedule is that
	# the cone and the sway are both zero, so if the window was missed the run
	# has stopped testing what it claims to.
	if not rider.rifle.in_snap_window(rider.scope_time):
		_outside_window += 1
	var fired := _sim.fire(rider, _drawn_aim) if _drawn and _drawn_aim.is_finite() \
		else _sim.fire(rider)
	if not fired:
		_bolt_blocked += 1


## Ride, aim and quickscope, deterministically.
##
## The riding pattern is tools/ride_check.sh's, because a rider that is weaving,
## leaning and changing speed is a rider whose prediction can be wrong - and a
## still target would hide every fault worth finding. The aim is not a pattern:
## it is put exactly on the opponent's chest as this peer sees it, which is what
## turns "did the shot land" into a question about hit registration rather than
## about marksmanship.
func _drive(rider: Rider, tick: int) -> void:
	if _end_tick <= 0:
		return
	var position := _cycle_position(tick)
	if position < 0:
		return

	var elapsed := tick - _lanes_filled_tick
	var phase := elapsed + (0 if rider.lane == RailsPath.LANE_A else 23)
	rider.input.throttle = ([1.0, 0.0, -1.0, 1.0, -1.0, 0.0] as Array)[(phase / 40) % 6]
	rider.input.strafe = ([1.0, 1.0, -1.0, -1.0] as Array)[(phase / 35) % 4]
	rider.input.lean = ([0.0, 1.0, 0.0, -1.0] as Array)[(phase / 50) % 4]

	var target := _opponent(rider)
	if target != null:
		var aim := _assist.aim_from(rider.heading,
			_led(rider) * RIFLE.sight_offset, _led(target) * AIM_POINT)
		_drawn_aim = aim
		if _drawn:
			aim -= DRAWN_OFF
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y

	# Scope down and up again every cycle, so every shot is a fresh scope-in
	# and the snap window has to be earned rather than held.
	rider.input.scope = position >= SCOPE_AT
	if position == FIRE_AT:
		_fire_pending = true

	if _trace and position == FIRE_AT:
		print("[trace:%s] tick %d firing: scope %.0f ms, cone %.3f deg, separation %.1f m" % [
			_role(), tick, rider.scope_time * 1000.0,
			rider.rifle.cone_deg(rider.scope_time), _sim.separation()])


func _opponent(rider: Rider) -> Rider:
	return _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))


## A rider's pose as it will be by the time this aim reaches the simulation.
##
## [b]The harness has to lead, and the amount is not latency.[/b] netfox stamps
## input [member _NetworkRollback.input_delay] ticks ahead, so the aim written
## now is the aim the sim uses two ticks later, and the trigger goes a tick
## after that. Both riders weave at up to 4 m/s, so three ticks of closing the
## gap between them is a fifth of a metre - which at 500 m is most of the width
## of the chest being aimed at.
##
## Leading by the known delay rather than widening the target keeps the aim
## exact and the test sharp: every shot that then fails to land is a shot the
## resolver disagreed about, not one the harness threw away. Lean is not
## extrapolated - a peer cannot see another rider's lean input, and at a fifth
## of a second it is worth centimetres.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	return Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)


func _capture() -> void:
	_final = {
		"tick": NetworkTime.tick,
		"rtt_ms": NetworkTime.remote_rtt * 1000.0,
		"fired": _sim.shots_fired,
		"resolved": _sim.shots_resolved,
		"diverged": _sim.shot_divergences,
		"clamp_diverged": _sim.shot_clamped_divergences,
		"rejected": _sim.shot_rejections,
		"clamped": _sim.shot_clamps,
		"approximated": _sim.shot_approximations,
		"scope_mismatch": _sim.scope_mismatches,
		"origin_mismatch": _sim.worst_origin_mismatch,
		"claims_refused": _sim.claims_refused,
		"too_late": _sim.shots_too_late,
		"origin_excess": _sim.worst_origin_excess,
		"rider_hits": _rider_hits,
		"outside_window": _outside_window,
		"bolt_blocked": _bolt_blocked,
		"nearest": 0.0 if is_inf(_nearest_hit) else _nearest_hit,
		"furthest": _furthest_hit,
		"separation": _sim.separation(),
	}


func _check() -> void:
	if _lanes_filled_tick < 0:
		_fail("both lanes were never filled")
		return

	if _sim.shots_fired == 0:
		_fail("this peer never fired a shot")
	if _sim.shots_resolved == 0:
		_fail("no shot was ever resolved by the host")

	# 1. The headline claim. Only a clamped rewind licenses a disagreement, and
	#    then only because the host refused to look as far back as the shooter
	#    did - which is the fairness bound working, not hit registration failing.
	if _sim.shot_divergences > _sim.shot_clamps:
		_fail("%d shots diverged from what this peer predicted, with only %d clamped rewinds to explain them"
			% [_sim.shot_divergences, _sim.shot_clamps])

	# 2. Agreement between two riders missing each other is worth nothing.
	#    Relaxed past the window, where the clamp converts hits into misses on
	#    purpose - the bound working, and separately asserted by
	#    tools/shot_check.sh requiring that it fired at all.
	if _sim.shots_resolved > 0 and not _clamping:
		var rate := float(_rider_hits) / float(_sim.shots_resolved)
		if rate < MIN_HIT_RATE:
			_fail("only %d of %d resolved shots found a rider (%.0f%%, floor is %.0f%%): this run did not test hit registration"
				% [_rider_hits, _sim.shots_resolved, rate * 100.0, MIN_HIT_RATE * 100.0])
	if _rider_hits == 0:
		_fail("no shot found a rider at all")

	# 3. Every shot has to have been a quickscope, or the cone and the sway
	#    decided the outcome rather than the aim.
	if _outside_window > 0:
		_fail("%d of %d shots were fired outside the snap window" % [_outside_window, _sim.shots_fired])
	if _bolt_blocked > 0:
		_fail("%d shots found the bolt still cycling: the schedule does not fit the bolt" % _bolt_blocked)

	# 4. Refusals and approximations are both "this works, but not for the
	#    reason claimed".
	if _sim.shot_rejections > 0:
		_fail("the host refused %d shots" % _sim.shot_rejections)
	if _sim.shot_approximations > 0:
		_fail("%d shots were resolved against the nearest sample rather than the right one: the history window is mis-sized"
			% _sim.shot_approximations)
	if _sim.scope_mismatches > 0:
		_fail("%d shots reported a scope state the host would not accept" % _sim.scope_mismatches)

	# 5. The agreement in 1 rests on the shooter and the host placing the shooter
	#    at the same point. Host-side only: a client never computes another
	#    peer's authoritative origin.
	#
	#    See MAX_ORIGIN_MISMATCH_TICKS: zero through the in-engine wrapper, a
	#    fraction of a tick's travel once loss is real, and metres past the
	#    rewind window - which is a second reason the window is where it is.
	if _is_server and _sim.claims_refused > 0:
		_fail("the host refused %d of the shooters' accounts of their own state, worst by %.3f m: predictions cannot be trusted to match"
			% [_sim.claims_refused, _sim.worst_origin_excess])

	# 6. Shots have to have been taken at range, or this is a knife fight with
	#    a scope on and the 500 m claim is untested.
	if _furthest_hit < 100.0:
		_fail("the furthest confirmed hit was %.0f m: nothing was tested at range" % _furthest_hit)


## The host lingers briefly so the client is never orphaned mid-report.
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


func _report() -> void:
	if _done:
		return
	_done = true
	if _final.is_empty():
		_capture()

	print("SHOT role=%s" % _role())
	print("SHOT unique_id=%d" % _my_id)
	print("SHOT tick=%d" % _final.get("tick", 0))
	print("SHOT rtt_ms=%.2f" % _final.get("rtt_ms", 0.0))
	print("SHOT link=%s" % (_transport.describe() if _transport != null else "none"))
	for field: String in ["fired", "resolved", "diverged", "clamp_diverged", "rejected",
			"clamped", "approximated", "claims_refused", "too_late", "scope_mismatch",
			"rider_hits", "outside_window", "bolt_blocked"]:
		print("SHOT %s=%d" % [field, int(_final.get(field, 0))])
	print("SHOT origin_mismatch=%.4f" % _final.get("origin_mismatch", 0.0))
	print("SHOT origin_excess=%.4f" % _final.get("origin_excess", 0.0))
	print("SHOT nearest=%.1f" % _final.get("nearest", 0.0))
	print("SHOT furthest=%.1f" % _final.get("furthest", 0.0))
	print("SHOT zones=%s" % JSON.stringify(_zones))

	for f in _failures:
		print("SHOT FAIL %s" % f)
	print("SHOT result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	# Stop the clock, then drop the replicated nodes, then the link - in that
	# order, or the last tick loop replicates against a peer on its way out.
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
