extends GdUnitTestSuite
## Rewind, and the cap on it.
##
## Two claims from docs/DESIGN.md are settled here, and they pull in opposite
## directions on purpose:
##
## [br]1. [b]Favour the shooter.[/b] A shot is resolved against where the target
##    was when the shooter fired, so a player does not have to lead their own
##    latency.
## [br]2. [b]Not indefinitely.[/b] "Verify the rewind window clamp: a 400 ms-ping
##    client must not be able to kill someone who reached cover 300 ms ago." The
##    cap is 250 ms, and the arithmetic below is exactly that sentence: 24 ticks
##    of rewind asked for, 15 allowed.
##
## Also here: the tilt barrier really being low cover, and the host's resolution
## matching the shooter's prediction when both look at the same tick - which is
## the equality the whole shot path is built to produce.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

## The scenario, in ticks. 15 is the 250 ms window at 60 Hz; 24 is the 400 ms a
## high-ping client would want.
const FIRST_TICK := 100
## How long the barrier is in these scenarios. They all describe riders part way
## down the first pass, so it is the first pass's barrier. The length is an
## argument to a rewind now, because the barrier is exactly as long as the pass
## being ridden and is withdrawn altogether through a turnaround - so a shot has
## to be resolved against the barrier as it stood when it was fired. See
## RoundFlow.barrier_length_at.
const BARRIER := 500.0
const WINDOW_TICKS := 15
const HIGH_PING_TICKS := 24

var _layout: ArenaLayout
var _rails: RailsPath
var _tuning: RifleTuning
var _lag: LagCompensation
var _victim: Mount


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_tuning = RifleTuning.new()
	_lag = LagCompensation.create(_rails, StaticWorld.from_layout(_layout), _tuning)

	_victim = auto_free(MOUNT_SCENE.instantiate())
	_victim.configure(RailsPath.LANE_B, _rails, RiderTuning.new(), _tuning)
	add_child(_victim)
	# One rider, in the saddle: these claims are all about the 1v1 geometry, and
	# an empty chair has no volumes at all.
	(_victim.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).peer_id = 2

	# The target weaves from the tilt out across the lane over the 24 ticks a
	# 400 ms link would want rewound. Distance is held still so that only the
	# weave decides a hit: along the lane the motion is down the shooter's own
	# ray and would barely move the silhouette.
	for step in HIGH_PING_TICKS + 1:
		_victim.distance = 250.0
		_victim.lateral = lerpf(2.0, 10.0, float(step) / HIGH_PING_TICKS)
		_victim.lean = 0.0
		_victim.speed = 14.0
		_victim.apply_transform()
		_lag.record(RailsPath.LANE_B, FIRST_TICK + step, _victim)


## Where the victim's head was at [param tick].
func _head_at(tick: int) -> Vector3:
	var sample := _lag.history_for(RailsPath.LANE_B).at(tick)
	return sample.pose(_rails, RailsPath.LANE_B) * Hitboxes.HEAD_CENTRE


## A shooter 200 m down the other lane, level with the head.
func _shooter_eye() -> Vector3:
	return Vector3(-2.0, Hitboxes.HEAD_CENTRE.y, -100.0)


func _aimed_at(point: Vector3) -> Vector3:
	return (point - _shooter_eye()).normalized()


func test_the_window_is_two_hundred_and_fifty_milliseconds() -> void:
	assert_int(_lag.rewind_limit()).is_equal(WINDOW_TICKS)


func test_a_shot_inside_the_window_is_resolved_where_the_shooter_saw_it() -> void:
	# Ten ticks of rewind - about 170 ms, a perfectly ordinary link. The shooter
	# put the reticle on the head it could see, and that is what it gets.
	var fire_tick := FIRST_TICK + 10
	var aimed := _aimed_at(_head_at(FIRST_TICK))
	var resolution := _lag.resolve_at(RailsPath.LANE_A, fire_tick, FIRST_TICK, _shooter_eye(), aimed, BARRIER)

	assert_bool(resolution.clamped).is_false()
	assert_int(resolution.rewound_to).is_equal(FIRST_TICK)
	assert_int(resolution.rewind_ticks).is_equal(10)
	assert_int(resolution.hit.zone).override_failure_message(
		"favour-the-shooter failed: aimed at the head the shooter saw and got %s" % resolution.hit.zone_name()
	).is_equal(Hitboxes.ZONE_HEAD)
	assert_int(resolution.hit.lane).is_equal(RailsPath.LANE_B)


func test_a_four_hundred_millisecond_rewind_is_cut_to_the_window() -> void:
	var fire_tick := FIRST_TICK + HIGH_PING_TICKS
	var resolution := _lag.resolve_at(RailsPath.LANE_A, fire_tick, FIRST_TICK,
		_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)), BARRIER)

	assert_bool(resolution.clamped).is_true()
	assert_int(resolution.rewind_ticks).is_equal(WINDOW_TICKS)
	assert_int(resolution.rewound_to).is_equal(fire_tick - WINDOW_TICKS)


func test_a_high_ping_shooter_cannot_hit_where_the_target_was_four_hundred_milliseconds_ago() -> void:
	# The unfairness the cap exists to bound. The shot is aimed exactly at a
	# head that was really there 400 ms earlier, and misses, because the target
	# is only rewound 250 ms - by which point it has weaved three metres away.
	var fire_tick := FIRST_TICK + HIGH_PING_TICKS
	var resolution := _lag.resolve_at(RailsPath.LANE_A, fire_tick, FIRST_TICK,
		_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)), BARRIER)

	assert_int(resolution.hit.zone).override_failure_message(
		"a 400 ms rewind was honoured: resolved %s" % resolution.hit.describe()
	).is_equal(Hitboxes.ZONE_NONE)
	# And the same shot would have landed if the cap were not there, which is
	# what makes the test above about the cap rather than about the aim.
	var uncapped := Hitboxes.resolve_rider(_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)),
		_lag.history_for(RailsPath.LANE_B).at(FIRST_TICK).pose(_rails, RailsPath.LANE_B),
		RailsPath.LANE_B, _tuning.max_range_m)
	assert_int(uncapped.zone).is_equal(Hitboxes.ZONE_HEAD)


func test_a_view_time_in_the_future_is_not_honoured() -> void:
	# A client whose clock has run ahead, or one trying it on. Rewinding
	# forwards would resolve a shot against a target's future.
	var resolution := _lag.resolve_at(RailsPath.LANE_A, FIRST_TICK + 5, FIRST_TICK + 20,
		_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)), BARRIER)
	assert_int(resolution.rewound_to).is_equal(FIRST_TICK + 5)
	assert_int(resolution.rewind_ticks).is_equal(0)


func test_a_tick_with_no_sample_is_answered_and_flagged() -> void:
	# Better a nearby answer than a shot that silently fails to resolve - but
	# the caller is told, because it means the buffer or the window is
	# mis-sized rather than that the shot was wrong.
	var resolution := _lag.resolve_at(RailsPath.LANE_A, FIRST_TICK, FIRST_TICK - 50,
		_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)), BARRIER)
	assert_bool(resolution.approximated).is_true()


func test_the_tilt_is_real_low_cover() -> void:
	# Riders pass on opposite sides of a barrier at x = 0, so every shot between
	# them crosses it. A level shot at horse height crosses below the 1.2 m top
	# and stops there; the same shot at head height passes over.
	var low_origin := Vector3(-2.0, 1.0, -100.0)
	var horse: Vector3 = _lag.history_for(RailsPath.LANE_B).at(FIRST_TICK) \
		.pose(_rails, RailsPath.LANE_B) * Vector3(0.0, 1.0, 0.0)
	var blocked := _lag.resolve_at(RailsPath.LANE_A, FIRST_TICK, FIRST_TICK,
		low_origin, (horse - low_origin).normalized(), BARRIER)
	assert_int(blocked.hit.zone).override_failure_message(
		"a shot at horse height across the tilt resolved as %s" % blocked.hit.zone_name()
	).is_equal(Hitboxes.ZONE_WORLD)
	assert_bool(blocked.hit.is_rider()).is_false()

	var over := _lag.resolve_at(RailsPath.LANE_A, FIRST_TICK, FIRST_TICK,
		_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)), BARRIER)
	assert_int(over.hit.zone).is_equal(Hitboxes.ZONE_HEAD)


func test_the_hosts_answer_matches_the_shooters_prediction() -> void:
	# The equality M2 exists to produce. The shooter resolves against the pose
	# on its screen; the host resolves against its history for the tick that
	# pose was sent under. Same zone, same target, same range - not within a
	# tolerance.
	var tick := FIRST_TICK + 5
	var sample := _lag.history_for(RailsPath.LANE_B).at(tick)
	# Put the live rider where that sample says it was, which is what a client
	# holding that state would have on screen.
	_victim.distance = sample.distance
	_victim.lateral = sample.lateral
	_victim.lean = sample.lean
	_victim.apply_transform()

	var origin := _shooter_eye()
	var aimed := _aimed_at(_head_at(tick))
	var predicted := _lag.resolve_live(RailsPath.LANE_A,
		{RailsPath.LANE_B: _victim}, origin, aimed, BARRIER, tick)
	var resolved := _lag.resolve_at(RailsPath.LANE_A, tick, tick, origin, aimed, BARRIER)

	assert_int(resolved.hit.zone).is_equal(predicted.zone)
	assert_int(resolved.hit.lane).is_equal(predicted.lane)
	assert_float(resolved.hit.distance).is_equal_approx(predicted.distance, 1e-9)


func test_a_shooter_is_never_hit_by_its_own_shot() -> void:
	# The sight sits inside the shooter's own torso capsule, so without the
	# exclusion every shot would resolve at zero range against the rider that
	# fired it.
	_lag.record(RailsPath.LANE_A, FIRST_TICK, _victim)
	var resolution := _lag.resolve_at(RailsPath.LANE_A, FIRST_TICK, FIRST_TICK,
		_shooter_eye(), _aimed_at(_head_at(FIRST_TICK)), BARRIER)
	assert_int(resolution.hit.lane).is_not_equal(RailsPath.LANE_A)


# --- The ring buffer itself ---

func test_the_history_keeps_a_window_and_forgets_the_rest() -> void:
	var history := _lag.history_for(RailsPath.LANE_B)
	assert_int(history.newest_tick()).is_equal(FIRST_TICK + HIGH_PING_TICKS)
	assert_object(history.at(FIRST_TICK)).is_not_null()
	assert_object(history.at(FIRST_TICK - 1)).is_null()

	# Past the capacity the oldest slots are reused, and a stale slot must not
	# answer for the tick that now maps onto it.
	for step in range(HitboxHistory.CAPACITY + 10):
		_lag.record(RailsPath.LANE_B, 1000 + step, _victim)
	assert_object(history.at(1000)).is_null()
	assert_object(history.at(1000 + HitboxHistory.CAPACITY + 9)).is_not_null()


func test_a_resimulated_tick_overwrites_its_own_sample() -> void:
	# netfox resimulates past ticks when late input arrives, and the history has
	# to describe the past the host now believes in rather than the one it
	# briefly believed in.
	var history := _lag.history_for(RailsPath.LANE_B)
	var before := history.at(FIRST_TICK + 3).lateral
	_victim.lateral = 11.5
	_lag.record(RailsPath.LANE_B, FIRST_TICK + 3, _victim)
	assert_float(history.at(FIRST_TICK + 3).lateral).is_not_equal(before)
	assert_float(history.at(FIRST_TICK + 3).lateral).is_equal_approx(11.5, 0.0001)
	# And recording an older tick does not rewrite what the newest tick is.
	assert_int(history.newest_tick()).is_equal(FIRST_TICK + HIGH_PING_TICKS)
