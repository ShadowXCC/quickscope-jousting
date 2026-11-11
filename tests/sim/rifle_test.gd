extends GdUnitTestSuite
## The rifle: the accuracy curve, the bolt, and the shot line.
##
## These are the numbers docs/DESIGN.md calls "the whole game" - a wide cone at
## the hip, a spike of perfect accuracy as the scope settles, then sway-governed
## precision if you hold it. They are also the numbers the shooter and the host
## have to derive identically from nothing but a tick, so determinism is tested
## as hard as the shape of the curve is.

const TICK := 1.0 / 60.0

## A long pass, for turning degrees into metres. The first pass opens at 500 m.
const LONG_RANGE_M := 490.0

var _tuning: RifleTuning
var _rider_tuning: RiderTuning
var _rails: RailsPath
var _rifle: Rifle


func before_test() -> void:
	_tuning = RifleTuning.new()
	_rider_tuning = RiderTuning.new()
	_rails = RailsPath.with_layout(ArenaLayout.new())
	_rifle = auto_free(Rifle.new()) as Rifle
	_rifle.configure(RailsPath.LANE_A, _tuning)


# --- The accuracy curve ---

func test_the_hip_is_the_full_cone() -> void:
	assert_float(_rifle.cone_deg(0.0)).is_equal_approx(_tuning.hipfire_cone_deg, 0.0001)
	# And no sway: hipfire is inaccurate, not unsteady.
	assert_float(_rifle.sway_scale(0.0)).is_equal(0.0)


func test_the_cone_closes_as_the_rifle_comes_up() -> void:
	var half := _tuning.snap_start_seconds() * 0.5
	assert_float(_rifle.cone_deg(half)).is_equal_approx(_tuning.hipfire_cone_deg * 0.5, 0.0001)
	# Monotone the whole way, or the curve has a notch a player could not learn.
	var previous := _tuning.hipfire_cone_deg + 1.0
	for i in 20:
		var cone := _rifle.cone_deg(_tuning.snap_start_seconds() * i / 19.0)
		assert_float(cone).is_less_equal(previous)
		previous = cone


func test_the_snap_window_is_perfect() -> void:
	for scope_time: float in [_tuning.snap_start_seconds(),
			(_tuning.snap_start_seconds() + _tuning.snap_end_seconds()) * 0.5,
			_tuning.snap_end_seconds()]:
		assert_bool(_rifle.in_snap_window(scope_time)).override_failure_message(
			"%.3f s should be inside the snap window" % scope_time).is_true()
		assert_float(_rifle.cone_deg(scope_time)).is_equal(0.0)
		assert_float(_rifle.sway_scale(scope_time)).is_equal(0.0)


func test_too_early_is_not_in_the_window() -> void:
	assert_bool(_rifle.in_snap_window(_tuning.snap_start_seconds() - TICK)).is_false()
	assert_float(_rifle.cone_deg(_tuning.snap_start_seconds() - TICK)).is_greater(0.0)


func test_past_the_window_the_aim_is_true_but_unsteady() -> void:
	# The difference docs/DESIGN.md draws: not inaccurate, just not still.
	var late := _tuning.snap_end_seconds() + _tuning.sway_ramp_ms * 0.001
	assert_bool(_rifle.in_snap_window(late)).is_false()
	assert_float(_rifle.cone_deg(late)).is_equal(0.0)
	assert_float(_rifle.sway_scale(late)).is_equal_approx(1.0, 0.0001)
	# And it ramps rather than switching on.
	assert_float(_rifle.sway_scale(_tuning.snap_end_seconds() + _tuning.sway_ramp_ms * 0.0005)) \
		.is_between(0.4, 0.6)


func test_braking_is_what_steadies_a_held_scope() -> void:
	# The mind-game layer: brake to line up a long shot, sprint to deny one.
	var braked := _rifle.speed_factor(_rider_tuning.min_speed, _rider_tuning)
	var galloping := _rifle.speed_factor(_rider_tuning.max_speed, _rider_tuning)
	assert_float(braked).is_equal_approx(_tuning.sway_at_min_speed, 0.0001)
	assert_float(galloping).is_equal_approx(_tuning.sway_at_max_speed, 0.0001)
	assert_float(braked).is_less(galloping)


func test_sway_stays_inside_its_amplitude() -> void:
	var amp := deg_to_rad(_tuning.sway_amp_deg)
	for tick in range(0, 2000, 7):
		var sway := _rifle.sway_at(float(tick) * TICK, 1.0)
		assert_float(absf(sway.x)).is_less_equal(amp + 0.0001)
		assert_float(absf(sway.y)).is_less_equal(amp + 0.0001)


func test_sway_is_smooth_between_ticks() -> void:
	# The view is drawn from this at 60 Hz, so a step between neighbouring ticks
	# would read as a judder rather than a drift. Three hundredths of a degree a
	# tick is 0.26 m at 500 m - under half a head - so the drift can be tracked
	# rather than merely endured.
	for tick in range(0, 600):
		var a := _rifle.sway_at(float(tick) * TICK, 1.0)
		var b := _rifle.sway_at(float(tick + 1) * TICK, 1.0)
		assert_float(rad_to_deg((b - a).length())).is_less(0.03)


func test_the_two_riders_never_sway_in_step() -> void:
	var other := auto_free(Rifle.new()) as Rifle
	other.configure(RailsPath.LANE_B, _tuning)
	var apart := 0
	for tick in range(0, 600, 13):
		if (_rifle.sway_at(float(tick) * TICK, 1.0) - other.sway_at(float(tick) * TICK, 1.0)).length() > 1e-5:
			apart += 1
	assert_int(apart).is_greater(40)


# --- Determinism: the property the whole shot path rests on ---

func test_the_same_shot_derives_the_same_spread_twice() -> void:
	var again := auto_free(Rifle.new()) as Rifle
	again.configure(RailsPath.LANE_A, _tuning)
	for tick in range(1000, 1200):
		assert_vector(_rifle.cone_deviation(tick, 6.0)) \
			.is_equal(again.cone_deviation(tick, 6.0))


func test_different_ticks_and_lanes_spread_differently() -> void:
	var other := auto_free(Rifle.new()) as Rifle
	other.configure(RailsPath.LANE_B, _tuning)
	var distinct := {}
	for tick in range(500, 600):
		distinct[_rifle.cone_deviation(tick, 6.0)] = true
		assert_vector(_rifle.cone_deviation(tick, 6.0)).is_not_equal(other.cone_deviation(tick, 6.0))
	# Not a constant dressed up as a hash.
	assert_int(distinct.size()).is_greater(90)


func test_spread_stays_inside_the_cone() -> void:
	var cone := deg_to_rad(6.0)
	var furthest := 0.0
	for tick in range(0, 4000):
		var deviation := _rifle.cone_deviation(tick, 6.0)
		assert_float(deviation.length()).is_less_equal(cone + 1e-9)
		furthest = maxf(furthest, deviation.length())
	# And really does use the whole of it, rather than hugging the middle.
	assert_float(furthest).is_greater(cone * 0.97)


func test_a_zero_cone_is_exactly_centred() -> void:
	# Inside the snap window there is no spread at all, not a small one.
	for tick in range(0, 200):
		assert_vector(_rifle.cone_deviation(tick, 0.0)).is_equal(Vector2.ZERO)


# --- The bolt ---
#
# The bolt is worked with the rifle down, so every question here is asked of a
# fire tick and the carrier's scope pair together. These are the tests that pin
# the rule: Rifle.cycle_start treats a scope that came up after the shot as
# proof that the cycle ran, which is only sound while Rider._advance_scope
# refuses to let it up before then.

## The resting pair: the scope has been down for longer than any cycle.
const REST_UP := Rider.SCOPE_NEVER_UP
const REST_DOWN := Rider.SCOPE_DOWN_SINCE


func test_the_bolt_starts_clear() -> void:
	assert_bool(_rifle.can_fire(0, REST_UP, REST_DOWN)).is_true()
	assert_int(_rifle.bolt_remaining(0, REST_UP, REST_DOWN)).is_equal(0)
	assert_bool(_rifle.spent_and_scoped(REST_UP, REST_DOWN)).is_false()
	assert_int(_rifle.cycle_start(REST_UP, REST_DOWN)).is_equal(Rifle.NEVER)


func test_a_hip_shot_cycles_from_the_fire_tick() -> void:
	# A no-scope is fired with the rifle already down, so the cycle starts on
	# the fire tick and the bolt behaves exactly as it did before the rule.
	var cycle := _rifle.bolt_ticks()
	assert_int(cycle).is_equal(54)  # 900 ms at 60 Hz
	_rifle.note_shot(100)
	assert_int(_rifle.cycle_start(REST_UP, REST_DOWN)).is_equal(100)
	assert_bool(_rifle.can_fire(100, REST_UP, REST_DOWN)).is_false()
	assert_bool(_rifle.can_fire(100 + cycle - 1, REST_UP, REST_DOWN)).is_false()
	assert_bool(_rifle.can_fire(100 + cycle, REST_UP, REST_DOWN)).is_true()
	assert_int(_rifle.bolt_remaining(100, REST_UP, REST_DOWN)).is_equal(cycle)


func test_a_scoped_shot_does_not_cycle_the_bolt() -> void:
	# Scoped since 90, fired at 100, and the scope never comes down. The rifle
	# stays spent for as long as the player keeps the glass up - which is the
	# whole point of the rule, and the only way out is to let go.
	_rifle.note_shot(100)
	assert_bool(_rifle.spent_and_scoped(90, 50)).is_true()
	assert_int(_rifle.cycle_start(90, 50)).is_equal(Rifle.NEVER)
	for tick: int in [100, 100 + _rifle.bolt_ticks(), 10000]:
		assert_bool(_rifle.can_fire(tick, 90, 50)) \
			.override_failure_message("the bolt cleared itself at tick %d with the scope still up" % tick) \
			.is_false()
	# And nothing is counting down, because nothing has started.
	assert_int(_rifle.bolt_remaining(10000, 90, 50)).is_equal(0)


func test_the_cycle_runs_from_the_unscope() -> void:
	var cycle := _rifle.bolt_ticks()
	_rifle.note_shot(100)
	# Scoped since 90, released at 105: the bolt is worked from 105.
	assert_int(_rifle.cycle_start(90, 105)).is_equal(105)
	assert_bool(_rifle.spent_and_scoped(90, 105)).is_false()
	assert_bool(_rifle.can_fire(105 + cycle - 1, 90, 105)).is_false()
	assert_bool(_rifle.can_fire(105 + cycle, 90, 105)).is_true()
	# Which is five ticks later than measuring from the fire tick would have
	# cleared it - the five the player spent deciding to come off the glass.
	assert_bool(_rifle.can_fire(100 + cycle, 90, 105)).is_false()


func test_scoping_back_in_does_not_un_cycle_the_bolt() -> void:
	var cycle := _rifle.bolt_ticks()
	_rifle.note_shot(100)
	# Released at 105, so the bolt is home at 159 and the gate lets the scope
	# back up there. From that point the rifle is loaded and stays loaded,
	# whatever the scope does next.
	assert_bool(_rifle.can_fire(105 + cycle, 90, 105)).is_true()
	assert_bool(_rifle.can_fire(200, 159, 105)).is_true()
	assert_bool(_rifle.can_fire(500, 159, 400)).is_true()


func test_a_late_shot_message_does_not_restart_the_cycle() -> void:
	# The host simulated the release at 105 from the shooter's own input long
	# before the reliable message for the shot at 100 arrived. Learning of the
	# shot now must not start the cycle now, or the shooter is charged the
	# delay - which is the whole reason the bolt is derived from the pair rather
	# than replicated.
	var cycle := _rifle.bolt_ticks()
	_rifle.note_shot(100)
	assert_int(_rifle.cycle_start(90, 105)).is_equal(105)
	assert_bool(_rifle.can_fire(105 + cycle - 1, 90, 105)).is_false()
	assert_bool(_rifle.can_fire(105 + cycle, 90, 105)).is_true()


func test_a_newer_pair_only_ever_forgives() -> void:
	# The host asks at the fire tick while holding the pair as it stands now,
	# which may be newer than that tick. A newer pair can turn blocked into
	# clear and never the reverse, because the only way the scope can have come
	# up past the shot is a re-scope the gate allowed - and it allows one only
	# once the cycle is home. That is what lets the host ask with live values
	# and no bound at all.
	_rifle.note_shot(100)
	assert_bool(_rifle.can_fire(120, 90, 105)).is_false()
	assert_bool(_rifle.can_fire(120, 159, 105)).is_true()


func test_a_wound_lengthens_the_cycle_from_the_unscope() -> void:
	assert_int(_rifle.bolt_ticks(1)).is_equal(65)  # docs/DESIGN.md's +20%
	_rifle.note_shot(100)
	assert_bool(_rifle.can_fire(105 + 64, 90, 105, 1)).is_false()
	assert_bool(_rifle.can_fire(105 + 65, 90, 105, 1)).is_true()


func test_noting_the_same_shot_twice_changes_nothing() -> void:
	# The shooter charges the bolt when it fires and the host confirms the same
	# tick back, so this gets called twice for one shot by design.
	_rifle.note_shot(100)
	_rifle.note_shot(100)
	_rifle.note_shot(80)
	assert_int(_rifle.shots_fired).is_equal(1)
	assert_int(_rifle.last_shot_tick).is_equal(100)


# --- The shot line ---

## The headings of the two sides of the tilt, which is what a rider riding one
## of them is facing. Named here because from M3 the heading is passed to
## [method Rifle.line_for] rather than derived from a lane: a rider swaps sides
## at every turnaround and is part-way between the two throughout one.
var _yaw_a := PI
var _yaw_b := 0.0


func test_the_shot_line_is_reproducible() -> void:
	var pose := Hitboxes.pose_of(_rails, RailsPath.LANE_A, 200.0, 3.0, 0.1, _yaw_a)
	var first := _rifle.line_for(_yaw_a, pose, 777, 0.2, -0.05, 0.4, 15.0, _rider_tuning)
	var second := _rifle.line_for(_yaw_a, pose, 777, 0.2, -0.05, 0.4, 15.0, _rider_tuning)
	assert_vector(first[0] as Vector3).is_equal(second[0] as Vector3)
	assert_vector(first[1] as Vector3).is_equal(second[1] as Vector3)


func test_a_level_shot_points_down_the_lane() -> void:
	var pose := Hitboxes.pose_of(_rails, RailsPath.LANE_A, 100.0, 2.0, 0.0, _yaw_a)
	# In the snap window, so no cone and no sway to perturb it.
	var line := _rifle.line_for(_yaw_a, pose, 10, 0.0, 0.0, _tuning.snap_start_seconds(), 14.0, _rider_tuning)
	# Lane A rides toward +Z, so that is where it should be looking.
	assert_vector(line[1] as Vector3).is_equal_approx(Vector3(0.0, 0.0, 1.0), Vector3.ONE * 0.0001)


func test_pitch_is_positive_upward() -> void:
	var pose := Hitboxes.pose_of(_rails, RailsPath.LANE_B, 100.0, 2.0, 0.0, _yaw_b)
	var line := _rifle.line_for(_yaw_b, pose, 10, 0.0, deg_to_rad(20.0), _tuning.snap_start_seconds(), 14.0, _rider_tuning)
	assert_float((line[1] as Vector3).y).is_greater(0.0)


func test_lean_moves_where_you_shoot_from_and_not_where_you_shoot() -> void:
	# The claim Rifle and RiderView both document, asserted once.
	var upright := Hitboxes.pose_of(_rails, RailsPath.LANE_B, 100.0, 4.0, 0.0, _yaw_b)
	var leaning := Hitboxes.pose_of(_rails, RailsPath.LANE_B, 100.0, 4.0, deg_to_rad(25.0), _yaw_b)
	var scope := _tuning.snap_start_seconds()
	var a := _rifle.line_for(_yaw_b, upright, 42, 0.1, 0.02, scope, 14.0, _rider_tuning)
	var b := _rifle.line_for(_yaw_b, leaning, 42, 0.1, 0.02, scope, 14.0, _rider_tuning)
	assert_vector(b[1] as Vector3).is_equal_approx(a[1] as Vector3, Vector3.ONE * 1e-9)
	assert_float(((b[0] as Vector3) - (a[0] as Vector3)).length()).is_greater(0.3)


# --- Zoom ---

func test_the_scope_ramps_from_hip_to_scoped() -> void:
	assert_float(_tuning.fov_for(0.0)).is_equal_approx(_tuning.fov_hip, 0.001)
	assert_float(_tuning.fov_for(1.0)).is_equal_approx(_tuning.fov_scoped, 0.001)
	# Monotone, and in magnification rather than in degrees - so the halfway
	# point is well below the arithmetic mean of the two angles.
	assert_float(_tuning.fov_for(0.5)).is_less((_tuning.fov_hip + _tuning.fov_scoped) * 0.5)
	var previous := _tuning.fov_hip + 1.0
	for i in 21:
		var fov := _tuning.fov_for(i / 20.0)
		assert_float(fov).is_less_equal(previous)
		previous = fov


func test_aim_slows_in_proportion_to_the_zoom() -> void:
	assert_float(_tuning.aim_scale_for(0.0)).is_equal_approx(1.0, 0.0001)
	# 75 to 14 degrees magnifies 6.25 times, so the aim has to move about that
	# much slower or a flick learned at the hip is unusable scoped.
	#
	# docs/DESIGN.md calls this "~5.4x", which is 75 divided by 14 - the ratio of
	# the angles. What an eye reads is the ratio of their tangents, because that
	# is how much of the screen a given slice of the world covers, and that comes
	# out at 6.25. The number here is the one the view actually delivers.
	var scoped := _tuning.aim_scale_for(1.0)
	assert_float(1.0 / scoped).is_between(6.1, 6.4)


func test_scope_blend_tracks_the_scope_in() -> void:
	assert_float(_rifle.scope_blend(0.0)).is_equal(0.0)
	assert_float(_rifle.scope_blend(_tuning.scope_in_seconds() * 0.5)).is_equal_approx(0.5, 0.0001)
	assert_float(_rifle.scope_blend(_tuning.scope_in_seconds())).is_equal(1.0)
	assert_float(_rifle.scope_blend(10.0)).is_equal(1.0)


## The angular half-width of a torso at [constant LONG_RANGE_M], in degrees:
## how far off a shot may be there and still land.
func _torso_half_width_deg() -> float:
	return rad_to_deg(atan(Hitboxes.TORSO_RADIUS / LONG_RANGE_M))


func test_the_snap_window_has_two_edges() -> void:
	# The first playtest reported the window feeling generous - shots landed
	# whatever the timing - and the cause was an asymmetry rather than a width.
	# Firing early ate the full cone and missed by metres; firing late met a sway
	# that ramped in so gently it was nearly free, so the natural thing to do -
	# wait until the scope feels settled - always worked. This pins both edges.
	var half_width := _torso_half_width_deg()
	var speed := _rifle.speed_factor(_rider_tuning.base_speed, _rider_tuning)

	# 30 ms early: the cone alone has to be enough to miss.
	var early := _rifle.cone_deg(_tuning.snap_start_seconds() - 0.03)
	assert_float(early).override_failure_message(
		"a shot 30 ms early had a %.4f deg cone, under the %.4f deg a torso subtends at %.0f m"
		% [early, half_width, LONG_RANGE_M]).is_greater(half_width)

	# 50 ms late: sway has to be past it too, or the window has no trailing edge.
	var late := _rifle.sway_scale(_tuning.snap_end_seconds() + 0.05) * speed * _tuning.sway_amp_deg
	assert_float(late).override_failure_message(
		"a shot 50 ms late drifted %.4f deg, inside the %.4f deg a torso subtends at %.0f m: the window has no trailing edge"
		% [late, half_width, LONG_RANGE_M]).is_greater(half_width)

	# And on time it is exactly perfect, not merely good.
	var on_time := (_tuning.snap_start_seconds() + _tuning.snap_end_seconds()) * 0.5
	assert_float(_rifle.cone_deg(on_time)).is_equal(0.0)
	assert_float(_rifle.sway_scale(on_time)).is_equal(0.0)


func test_the_window_closes_as_the_scope_finishes_seating() -> void:
	# Firing "as it settles" is the mechanic, so the perfect moment should not
	# outlast the scope-in animation.
	assert_float(_tuning.snap_end_ms).is_less_equal(_tuning.scope_in_ms + 25.0)
	assert_float(_tuning.snap_start_ms).is_less(_tuning.snap_end_ms)
