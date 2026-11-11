extends GdUnitTestSuite
## Rails riding, stepped directly with no netcode in the way.
##
## [method Mount.advance] and [method Rider.advance] are deliberately separable
## from netfox so they can be driven like this - and so a future headless
## dedicated server can step them. All of these run a fixed 60 Hz tick by hand.
##
## Named for the mount since M5, because that is what owns the riding: the horse
## carries the rails scalars and the seats on it carry aim, scope and condition.

const TICK := 1.0 / 60.0
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _mount: Mount
## The primary, which is the seat that drives. See [method Mount.driver_seat_at].
var _rider: Rider
var _tuning: RiderTuning
var _layout: ArenaLayout


func before_test() -> void:
	_layout = ArenaLayout.new()
	_layout.lane_length = 700.0
	_layout.lane_width = 12.0
	_layout.rider_clearance = 0.9
	_layout.start_lateral = 2.0
	_layout.pass_separations = PackedFloat32Array([500.0])

	_tuning = RiderTuning.new()

	# The real scene rather than a bare Mount, so that a node the simulation
	# depends on - a seat, its input, the rifle - cannot be added to the game and
	# left out of the tests without anything noticing.
	_mount = auto_free(MOUNT_SCENE.instantiate()) as Mount
	_mount.configure(RailsPath.LANE_A, RailsPath.with_layout(_layout), _tuning, RifleTuning.new())
	# In the tree so the @onready references resolve, as they do in play.
	add_child(_mount)
	_rider = _mount.seat_at(Hitboxes.SEAT_PRIMARY)
	# Somebody has to be in the chair: an empty one has no driver, which is what
	# makes docs/DESIGN.md's short-handed 2v1 work and what stops an unclaimed
	# lane riding off on its own.
	_rider.peer_id = 1
	_mount.place_for_pass(500.0)


## Ticks are handed out in order, as netfox's rollback does: the rider reads the
## round timeline for the tick it is simulating.
var _tick := 0


## The horse first and then its riders, which is the order netfox ticks them in:
## the root is pushed to the front of the node list, so the rails are current
## before a seat advances its aim against them.
func _run(ticks: int) -> void:
	for _i in range(ticks):
		_mount.advance(TICK, _tick)
		for rider: Node in _mount.seats():
			rider.advance(TICK, _tick)
		_tick += 1


func test_starts_on_the_line_at_the_gallop() -> void:
	assert_float(_mount.distance).is_equal_approx(100.0, 0.0001)
	assert_float(_mount.lateral).is_equal_approx(2.0, 0.0001)
	assert_float(_mount.speed).is_equal_approx(_tuning.base_speed, 0.0001)
	assert_float(_mount.lean).is_equal_approx(0.0, 0.0001)


func test_neutral_throttle_holds_the_base_gallop() -> void:
	_run(120)
	assert_float(_mount.speed).is_equal_approx(_tuning.base_speed, 0.0001)
	# Two seconds at 14 m/s.
	assert_float(_mount.distance).is_equal_approx(100.0 + _tuning.base_speed * 2.0, 0.01)


func test_sprint_and_brake_reach_their_limits_and_stop_there() -> void:
	_rider.input.throttle = 1.0
	_run(300)
	assert_float(_mount.speed).is_equal_approx(_tuning.max_speed, 0.0001)

	_rider.input.throttle = -1.0
	_run(300)
	assert_float(_mount.speed).is_equal_approx(_tuning.min_speed, 0.0001)


func test_braking_is_sharper_than_accelerating() -> void:
	# The throttle mind-game depends on this asymmetry: stabilising for a long
	# shot costs less time than recovering from it.
	_rider.input.throttle = 1.0
	_run(6)
	var gained := _mount.speed - _tuning.base_speed

	_mount.place_for_pass(500.0)
	_rider.input.throttle = -1.0
	_run(6)
	var lost := _tuning.base_speed - _mount.speed

	assert_float(lost).is_greater(gained)
	# And at the rates the tuning actually states.
	assert_float(gained).is_equal_approx(_tuning.accel * 6.0 * TICK, 0.0001)
	assert_float(lost).is_equal_approx(_tuning.brake * 6.0 * TICK, 0.0001)


func test_weave_runs_out_at_the_tilt_and_at_the_rail() -> void:
	# Toward the tilt: stops at the rider's clearance, not on top of it.
	_rider.input.strafe = -1.0
	_run(600)
	assert_float(_mount.lateral).is_equal_approx(_layout.rider_clearance, 0.0001)
	# Velocity is zeroed on contact, so the next input answers immediately
	# instead of fighting momentum that has nowhere to go.
	assert_float(_mount.lateral_velocity).is_equal_approx(0.0, 0.0001)

	_rider.input.strafe = 1.0
	_run(600)
	assert_float(_mount.lateral).is_equal_approx(_layout.lane_width, 0.0001)
	assert_float(_mount.lateral_velocity).is_equal_approx(0.0, 0.0001)


func test_weave_reaches_the_tuned_top_speed() -> void:
	_rider.input.strafe = 1.0
	_run(60)
	assert_float(_mount.lateral_velocity).is_equal_approx(_tuning.lateral_speed, 0.0001)


func test_lean_reaches_the_tuned_limit_both_ways() -> void:
	_rider.input.lean = 1.0
	_run(120)
	assert_float(rad_to_deg(_mount.lean)).is_equal_approx(_tuning.lean_max_deg, 0.0001)

	_rider.input.lean = -1.0
	_run(120)
	assert_float(rad_to_deg(_mount.lean)).is_equal_approx(-_tuning.lean_max_deg, 0.0001)


func test_lean_costs_weave_speed() -> void:
	# docs/DESIGN.md: lean is cover paid for with mobility - 30% of it.
	_rider.input.strafe = 1.0
	_run(60)
	var upright := _mount.lateral_velocity

	_mount.place_for_pass(500.0)
	_rider.input.lean = 1.0
	_run(120)          # settle into a full lean first
	_rider.input.strafe = 1.0
	_run(60)
	var leaning := _mount.lateral_velocity

	assert_float(leaning).is_less(upright)
	assert_float(leaning).is_equal_approx(upright * (1.0 - _tuning.lean_lateral_penalty), 0.001)


func test_aim_is_clamped_to_what_a_rider_can_bring_the_rifle_to() -> void:
	_rider.input.aim_pitch = deg_to_rad(90.0)
	_rider.input.aim_yaw = deg_to_rad(900.0)
	_run(1)
	assert_float(rad_to_deg(_rider.aim_pitch)).is_equal_approx(_tuning.aim_pitch_max_deg, 0.0001)
	assert_float(rad_to_deg(_rider.aim_yaw)).is_equal_approx(_tuning.aim_yaw_limit_deg, 0.0001)

	_rider.input.aim_pitch = deg_to_rad(-90.0)
	_rider.input.aim_yaw = deg_to_rad(-900.0)
	_run(1)
	assert_float(rad_to_deg(_rider.aim_pitch)).is_equal_approx(_tuning.aim_pitch_min_deg, 0.0001)
	assert_float(rad_to_deg(_rider.aim_yaw)).is_equal_approx(-_tuning.aim_yaw_limit_deg, 0.0001)


func test_running_out_of_lane_stops_the_horse() -> void:
	_mount.distance = _layout.lane_length - 1.0
	_rider.input.throttle = 1.0
	_run(60)
	assert_float(_mount.distance).is_equal_approx(_layout.lane_length, 0.0001)
	assert_float(_mount.speed).is_equal_approx(0.0, 0.0001)


func test_the_transform_follows_the_rails_state() -> void:
	_rider.input.strafe = 1.0
	_run(120)
	var expected := _mount.rails.position_at(_mount.side, _mount.distance, _mount.lateral)
	assert_vector(_mount.position).is_equal_approx(expected, Vector3.ONE * 0.0001)
	# Lean is the roll, and the heading is the one for the side being ridden.
	assert_float(_mount.rotation.y).is_equal_approx(_mount.rails.heading_yaw(_mount.side), 0.0001)
	assert_float(_mount.rotation.z).is_equal_approx(_mount.lean, 0.0001)
	# The primary sits in the saddle, which is the mount's own origin, so a lone
	# rider's volumes are exactly the ones M1 to M4 were tuned against.
	assert_vector(_rider.position).is_equal_approx(Vector3.ZERO, Vector3.ONE * 0.0001)


func test_the_charge_does_not_start_before_its_tick() -> void:
	# Riding is a pure function of the tick and the agreed timeline, so it
	# survives rollback: the same tick always decides the same way.
	var flow := RoundFlow.new()
	flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	_mount.flow = flow
	assert_bool(_mount.is_riding(99)).is_false()
	assert_bool(_mount.is_riding(100)).is_true()
	assert_bool(_mount.is_riding(500)).is_true()


func test_a_dead_rider_stops_riding_from_the_tick_it_died_on() -> void:
	# The round does not end on the kill tick itself - the phase change is
	# scheduled a little ahead - so the ticks in between still simulate, and the
	# body has to stay where it fell rather than finish the pass.
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	_mount.flow = flow
	_rider.die(200)
	assert_bool(_mount.is_riding(199)).is_true()
	assert_bool(_mount.is_riding(200)).is_false()


func test_simulation_is_deterministic_for_the_same_inputs() -> void:
	# Rollback resimulates the same tick more than once and must land in the
	# same place every time, or the host and client cannot agree.
	var pattern := [1.0, -1.0, 0.0, 1.0, -0.5]
	var first := _play(pattern)
	_mount.place_for_pass(500.0)
	_tick = 0
	var second := _play(pattern)
	assert_float(second.x).is_equal_approx(first.x, 0.0)
	assert_float(second.y).is_equal_approx(first.y, 0.0)
	assert_float(second.z).is_equal_approx(first.z, 0.0)


func _play(pattern: Array) -> Vector3:
	for i in range(240):
		var v: float = pattern[(i / 20) % pattern.size()]
		_rider.input.throttle = v
		_rider.input.strafe = -v
		_rider.input.lean = v
		_mount.advance(TICK, _tick)
		_rider.advance(TICK, _tick)
		_tick += 1
	return Vector3(_mount.distance, _mount.lateral, _mount.speed)


func test_holding_the_scope_counts_the_scope_in_and_releasing_resets_it() -> void:
	# The quickscope loop: the snap window is earned by a new scope-in, never by
	# holding one, so letting go has to put the clock back to zero.
	assert_float(_rider.scope_time).is_equal(0.0)
	_rider.input.scope = true
	_run(30)
	assert_float(_rider.scope_time).is_equal_approx(0.5, 0.001)
	_rider.input.scope = false
	_run(1)
	assert_float(_rider.scope_time).is_equal(0.0)


func test_the_scope_clock_is_bounded() -> void:
	_rider.input.scope = true
	_run(3000)
	assert_float(_rider.scope_time).is_equal_approx(Rider.SCOPE_TIME_MAX, 0.001)


# --- The bolt is worked with the rifle down ---

func test_the_scope_cannot_come_back_up_while_the_bolt_cycles() -> void:
	# The loop the game is named for: a shot leaves a spent chamber, the bolt is
	# worked with the rifle down, and the scope will not come up until it is
	# home. Stepped through a real seat, so this exercises the gate rather than
	# the predicate it reads.
	_rider.input.scope = true
	_run(30)
	assert_float(_rider.scope_time).is_greater(0.0)

	_mount.rifle.note_shot(_tick)
	# Spent and still scoped: the cycle has not begun and will not until the
	# player lets go, however long they hold it.
	_run(10)
	assert_bool(_rider.spent_and_scoped()).is_true()
	assert_int(_rider.bolt_remaining_at(_tick)).is_equal(0)
	assert_bool(_rider.bolt_clear_at(_tick)).is_false()
	assert_float(_rider.scope_time).is_greater(0.0)

	# Down it comes for a single tick, which commits the cycle.
	_rider.input.scope = false
	_run(1)
	var released_at := _tick
	assert_int(_rider.bolt_remaining_at(_tick)).is_greater(0)

	# Now lean on the button for the rest of the cycle: it is ignored.
	_rider.input.scope = true
	var cycle := _mount.rifle.bolt_ticks()
	_run(cycle - 1)
	assert_float(_rider.scope_time) \
		.override_failure_message("the scope came up %d ticks into a %d-tick cycle"
			% [_tick - released_at, cycle]).is_equal(0.0)

	# And up it comes the tick the bolt is home, on a fresh snap window.
	_run(1)
	assert_float(_rider.scope_time).is_greater(0.0)
	assert_bool(_rider.bolt_clear_at(_tick)).is_true()


func test_a_one_tick_tap_release_still_owes_the_whole_cycle() -> void:
	# Nothing is shortcut by tapping the button. This is the invariant the
	# derivation rests on: if a tap could lift the gate early, a scope that came
	# up after the shot would stop being proof that the cycle finished, and
	# Rifle.cycle_start would be wrong rather than merely generous.
	_rider.input.scope = true
	_run(20)
	_mount.rifle.note_shot(_tick)
	_rider.input.scope = false
	_run(1)
	var released_at := _tick
	_rider.input.scope = true
	var cycle := _mount.rifle.bolt_ticks()
	for _i in range(cycle - 1):
		_run(1)
		assert_float(_rider.scope_time) \
			.override_failure_message("the scope came up %d ticks into a %d-tick cycle"
				% [_tick - released_at, cycle]).is_equal(0.0)
	_run(1)
	assert_float(_rider.scope_time).is_greater(0.0)


func test_the_scope_pair_and_the_scope_clock_always_agree() -> void:
	# One writer, two representations of the same fact: the accuracy curve reads
	# the clock and the bolt reads the pair, so a drift between them would be
	# two different accounts of where the scope is.
	for held: bool in [true, true, false, true, false, false, true, false]:
		_rider.input.scope = held
		for _i in range(7):
			_run(1)
			var up := _rider.scope_up_tick > _rider.scope_down_tick
			assert_bool(up).override_failure_message(
				"pair says scoped=%s and the clock says %f, at tick %d"
				% [up, _rider.scope_time, _tick]
			).is_equal(_rider.scope_time > 0.0)


func test_a_rider_stopped_while_scoped_has_the_rifle_taken_down() -> void:
	# step() force-zeroes the scope when the horse is not riding or the rider is
	# dead. Recorded as a release, so a rider who died holding a spent chamber
	# has the bolt worked through the aftermath instead of carrying the chamber
	# into the next pass.
	_rider.input.scope = true
	_run(20)
	_mount.rifle.note_shot(_tick)
	assert_bool(_rider.spent_and_scoped()).is_true()

	_rider.death_tick = _tick
	_rider.step(TICK, _tick)
	assert_float(_rider.scope_time).is_equal(0.0)
	assert_bool(_rider.spent_and_scoped()).is_false()
	assert_int(_rider.bolt_remaining_at(_tick + 1)).is_greater(0)


func test_a_round_start_clears_a_spent_and_scoped_rifle() -> void:
	_rider.input.scope = true
	_run(20)
	_mount.rifle.note_shot(_tick)
	assert_bool(_rider.spent_and_scoped()).is_true()
	# place_for_pass resets the rifle and puts every seat back on the line.
	_mount.place_for_pass(500.0)
	assert_bool(_rider.spent_and_scoped()).is_false()
	assert_bool(_rider.bolt_clear_at(_tick)).is_true()
	assert_int(_rider.scope_up_tick).is_equal(Rider.SCOPE_NEVER_UP)
	assert_int(_rider.scope_down_tick).is_equal(Rider.SCOPE_DOWN_SINCE)


func test_aim_is_clamped_the_same_way_whoever_asks() -> void:
	# The host clamps a shooter's reported aim with clamped_aim and the sim
	# clamps the rider's own input with it, so the two cannot disagree.
	_rider.input.aim_yaw = deg_to_rad(400.0)
	_rider.input.aim_pitch = deg_to_rad(90.0)
	_run(1)
	var clamped := _rider.clamped_aim(deg_to_rad(400.0), deg_to_rad(90.0))
	assert_float(_rider.aim_yaw).is_equal_approx(clamped.x, 1e-9)
	assert_float(_rider.aim_pitch).is_equal_approx(clamped.y, 1e-9)
	assert_float(rad_to_deg(clamped.x)).is_equal_approx(_tuning.aim_yaw_limit_deg, 0.0001)
	assert_float(rad_to_deg(clamped.y)).is_equal_approx(_tuning.aim_pitch_max_deg, 0.0001)
