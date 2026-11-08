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
