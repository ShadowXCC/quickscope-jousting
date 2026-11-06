extends GdUnitTestSuite
## The turnaround, and the claim it exists to keep true.
##
## docs/DESIGN.md locks two things that argue with each other on the way back:
## riders pass [b]left shoulder to left shoulder[/b], and there is a [b]tilt
## barrier down the middle[/b]. Ride back down your own side and the barrier is
## on your right. So riders swap sides at every turnaround, wheeling around the
## end of a tilt that is deliberately shorter than the arena.
##
## That buys the invariant everything else is written in terms of - a side is
## only ever ridden one way, so the barrier is always on the rider's left and
## local +X always points away from it - at the cost of a change of coordinates
## mid-turn. This suite is about that change being free: the rider must not move
## when it happens.

const RIDER_SCENE := preload("res://scenes/rider/rider.tscn")
const TICK := 1.0 / 60.0

## The turn is scheduled here, well clear of tick 0 so that "the tick before the
## turn" is a real tick.
const TURN_TICK := 600

var _layout: ArenaLayout
var _rails: RailsPath
var _round: RoundTuning
var _flow: RoundFlow
var _rider: Rider


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_round = RoundTuning.new()
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	_flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	_flow.schedule(TURN_TICK + _round.turn_ticks(), RoundFlow.PHASE_CHARGE, 1, 1)

	_rider = auto_free(RIDER_SCENE.instantiate()) as Rider
	_rider.configure(RailsPath.LANE_A, _rails, RiderTuning.new(), RifleTuning.new(),
		_round, _flow)
	add_child(_rider)
	_rider.place_for_pass(500.0)


## Ride from [param from] to [param to] inclusive of the first and exclusive of
## the last, as netfox's rollback hands out ticks.
func _ride(from: int, to: int) -> void:
	for tick in range(from, to):
		_rider.advance(TICK, tick)


# --- Sides ---

func test_a_rider_starts_on_its_own_side() -> void:
	assert_int(RailsPath.side_for(RailsPath.LANE_A, 0)).is_equal(RailsPath.LANE_A)
	assert_int(RailsPath.side_for(RailsPath.LANE_B, 0)).is_equal(RailsPath.LANE_B)
	assert_int(_rider.side).is_equal(RailsPath.LANE_A)


func test_the_pair_are_always_on_opposite_sides() -> void:
	# Both riders swap at once, so the two of them occupy the same two strips of
	# ground whichever pass it is - which is what lets one set of geometry
	# describe every pass.
	for pass_index in range(12):
		assert_int(RailsPath.side_for(RailsPath.LANE_A, pass_index)) \
			.override_failure_message("both riders on one side at pass %d" % pass_index) \
			.is_not_equal(RailsPath.side_for(RailsPath.LANE_B, pass_index))


func test_sides_alternate_and_come_back() -> void:
	assert_int(RailsPath.side_for(RailsPath.LANE_A, 1)).is_equal(RailsPath.LANE_B)
	assert_int(RailsPath.side_for(RailsPath.LANE_A, 2)).is_equal(RailsPath.LANE_A)
	assert_int(RailsPath.side_for(RailsPath.LANE_A, 3)).is_equal(RailsPath.LANE_B)


func test_the_tilt_is_always_on_the_riders_left() -> void:
	# The invariant the whole swap is for. Local +X must point away from the
	# barrier on every side, because the hitboxes, the sight offset and the lean
	# sign are all written in those terms.
	for side: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var basis := Basis.from_euler(Vector3(0.0, _rails.heading_yaw(side), 0.0))
		var away: Vector3 = basis * Vector3.RIGHT
		var position := _rails.position_at(side, 100.0, 3.0)
		# Stepping along local +X from the rider must increase the distance from
		# the tilt plane at x = 0.
		assert_float(absf((position + away).x)).override_failure_message(
			"local +X points toward the tilt on side %d" % side).is_greater(absf(position.x))


# --- The swap costs nothing ---

func test_the_rider_does_not_move_when_it_changes_sides() -> void:
	# The one claim that makes the whole model legitimate. The swap mirrors the
	# distance and flips the side, which are both large changes to the numbers;
	# the position they describe has to be unchanged, or a turnaround would
	# teleport a rider across the arena.
	_ride(0, TURN_TICK)
	var swapped := -1
	var before := Vector3.ZERO
	var side_before := _rider.side
	for tick in range(TURN_TICK, TURN_TICK + _round.turn_ticks()):
		var was := _rider.position
		var side_was := _rider.side
		_rider.advance(TICK, tick)
		if _rider.side != side_was:
			swapped = tick
			before = was
			side_before = side_was
			break

	assert_int(swapped).override_failure_message(
		"the rider never changed sides during the turn").is_not_equal(-1)
	assert_int(_rider.side).is_not_equal(side_before)
	# Not "within a tolerance of a few centimetres": the swap is a change of
	# coordinates and the position is continuous by construction.
	assert_vector(_rider.position).is_equal_approx(before, Vector3.ONE * 1e-6)


func test_the_swap_happens_on_the_tilt_plane_and_standing_still() -> void:
	# Why the swap is free: by then the horse has been hauled up and walked onto
	# the barrier's line, so mirroring the coordinates moves nothing.
	_ride(0, TURN_TICK)
	for tick in range(TURN_TICK, TURN_TICK + _round.turn_ticks()):
		var side_was := _rider.side
		_rider.advance(TICK, tick)
		if _rider.side != side_was:
			assert_float(_rider.lateral).is_equal_approx(0.0, 1e-6)
			assert_float(_rider.position.x).is_equal_approx(0.0, 1e-6)
			assert_float(_rider.speed).is_equal_approx(0.0, 1e-6)
			return
	fail("the rider never changed sides during the turn")


func test_the_turn_ends_facing_down_the_new_side() -> void:
	_ride(0, TURN_TICK + _round.turn_ticks() + 1)
	assert_int(_rider.side).is_equal(RailsPath.side_for(RailsPath.LANE_A, 1))
	assert_float(_rider.heading).is_equal_approx(_rails.heading_yaw(_rider.side), 0.001)
	# And back out off the barrier, ready to ride.
	assert_float(_rider.lateral).is_equal_approx(_layout.start_lateral, 0.01)


func test_the_whole_turn_is_continuous() -> void:
	# A rider is a target throughout the turnaround, so there must be no frame
	# in which it jumps - not only at the swap. The bound is generous: it is
	# there to catch a teleport, not to measure the arc.
	_ride(0, TURN_TICK)
	var previous := _rider.position
	var worst := 0.0
	for tick in range(TURN_TICK, TURN_TICK + _round.turn_ticks() + 60):
		_rider.advance(TICK, tick)
		worst = maxf(worst, (_rider.position - previous).length())
		previous = _rider.position
	# A gallop covers 0.3 m a tick; the sidestep across the barrier is the
	# fastest thing here, at turn_cross_rate.
	assert_float(worst).is_less(_round.turn_cross_rate * TICK * 1.5)


func test_the_rider_keeps_its_lane_through_a_turnaround() -> void:
	# A lane is identity - it is handed out with a peer id, seeds the rifle and
	# keys the rewind history. Only the side changes.
	_ride(0, TURN_TICK + _round.turn_ticks() + 1)
	assert_int(_rider.lane).is_equal(RailsPath.LANE_A)


# --- Rollback ---

func test_resimulating_the_swap_tick_lands_in_the_same_place() -> void:
	# The swap is a state change made inside the tick function, so a
	# resimulation has to reproduce it rather than apply it twice.
	_ride(0, TURN_TICK)
	var swap_tick := -1
	for tick in range(TURN_TICK, TURN_TICK + _round.turn_ticks()):
		var side_was := _rider.side
		_rider.advance(TICK, tick)
		if _rider.side != side_was:
			swap_tick = tick
			break
	assert_int(swap_tick).is_not_equal(-1)

	var after_once := Vector3(_rider.distance, _rider.lateral, float(_rider.side))
	var position_once := _rider.position
	# Netfox restores the state it had before the tick and runs it again. Here
	# the interesting half is that running the *next* ticks repeatedly cannot
	# swap a second time.
	for _again in range(3):
		_rider.advance(TICK, swap_tick + 1)
	assert_int(_rider.side).is_equal(int(after_once.z))
	assert_float(_rider.distance).is_greater_equal(after_once.x)
	assert_vector(_rider.position).is_not_equal(Vector3.INF)
	assert_float((position_once - _rider.position).length()).is_less(2.0)


func test_the_side_is_a_function_of_the_tick() -> void:
	# Derived from the timeline, not replicated, so a peer that never simulates
	# this rider still draws it on the right half of the arena.
	var before := _rider.side_at(TURN_TICK - 1)
	var after := _rider.side_at(TURN_TICK + _round.turn_ticks())
	assert_int(before).is_equal(RailsPath.LANE_A)
	assert_int(after).is_equal(RailsPath.LANE_B)
	# Asked again, in any order, the same answers.
	assert_int(_rider.side_at(TURN_TICK - 1)).is_equal(before)
	assert_int(_rider.side_at(TURN_TICK + _round.turn_ticks())).is_equal(after)


# --- The arena has to allow it ---

func test_the_tilt_ends_before_the_tightest_turn() -> void:
	# Riders cross over at the turn, so the barrier must not be in the way. The
	# tightest crossing is the shortest pass's: the turn is called when the gap
	# reopens to the next separation, which puts each rider half of it from the
	# centre.
	var shortest: float = _layout.separation_for_pass(99)
	var turn_z := shortest * 0.5
	assert_float(_layout.tilt_length * 0.5).override_failure_message(
		"the tilt reaches %.0f m but riders cross over at %.0f m"
			% [_layout.tilt_length * 0.5, turn_z]).is_less(turn_z)


func test_the_tilt_still_covers_the_crossing() -> void:
	# Shortening it must not cost it its job. The crossing is always at the
	# centre of the arena, which is where the barrier is.
	var world := StaticWorld.from_layout(_layout)
	var across := Vector3(-2.0, 1.0, 0.0)
	var other := Vector3(2.0, 1.0, 0.0)
	assert_bool(world.is_clear(across, other)).override_failure_message(
		"the tilt does not block a low shot at the crossing").is_false()
	# And a shot over the top still gets there.
	assert_bool(world.is_clear(Vector3(-2.0, 2.1, 0.0), Vector3(2.0, 2.1, 0.0))).is_true()


# --- The line ---

func test_a_rider_is_held_on_the_line_through_the_round_start() -> void:
	# The placement a round start performs has to be part of the tick function,
	# not a write between tick loops: distance, lateral and speed are netfox
	# rollback properties, and anything written to one outside the loop is
	# discarded as soon as a rollback spans that tick.
	#
	# This is the regression test for a second round that began its first pass
	# 229 m apart instead of 500, wherever the previous round had ended.
	var flow := RoundFlow.new()
	flow.schedule(100, RoundFlow.PHASE_ROUND_START, 0, 2)
	flow.schedule(400, RoundFlow.PHASE_CHARGE, 0, 2)
	_rider.flow = flow

	# Wherever the last round left it, including mid-arena and at speed.
	_rider.distance = 540.0
	_rider.lateral = 7.5
	_rider.speed = 18.0
	_rider.lateral_velocity = 3.0
	_rider.side = RailsPath.LANE_B

	var line := _rails.start_distance(_layout.separation_for_pass(0))
	# Through _rollback_tick, not advance: the phase branch is what decides
	# between riding and being held, and that is the function netfox calls.
	for tick in range(100, 160):
		_rider._rollback_tick(TICK, tick, true)
		assert_float(_rider.distance).override_failure_message(
			"the rider drifted off the line at tick %d" % tick).is_equal_approx(line, 0.0001)
	assert_float(_rider.speed).is_equal_approx(_rider.tuning.base_speed, 0.0001)
	assert_float(_rider.lateral).is_equal_approx(_layout.start_lateral, 0.0001)
	assert_float(_rider.lateral_velocity).is_equal_approx(0.0, 0.0001)
	assert_int(_rider.side).is_equal(RailsPath.side_for(RailsPath.LANE_A, 0))


func test_the_riders_leave_the_line_when_the_charge_arrives() -> void:
	var flow := RoundFlow.new()
	flow.schedule(100, RoundFlow.PHASE_ROUND_START, 0, 1)
	flow.schedule(400, RoundFlow.PHASE_CHARGE, 0, 1)
	_rider.flow = flow
	var line := _rails.start_distance(_layout.separation_for_pass(0))
	for tick in range(100, 460):
		_rider._rollback_tick(TICK, tick, true)
	assert_float(_rider.distance).is_greater(line + 10.0)


# --- The pair ---

## Both riders, sharing one timeline, as a round has them.
##
## The single-rider tests above cannot see the claim that matters most about a
## turnaround: the two riders mirror onto each other's sides, and the gap between
## them has to come out of it unchanged. Mirroring one and not the other leaves a
## pair that has apparently teleported into each other's laps.
func _pair(flow: RoundFlow) -> Array:
	var out: Array = []
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		var rider := auto_free(RIDER_SCENE.instantiate()) as Rider
		rider.configure(lane, _rails, RiderTuning.new(), RifleTuning.new(), _round, flow)
		add_child(rider)
		rider.place_for_pass(500.0)
		out.append(rider)
	return out


func test_the_gap_between_the_pair_survives_the_turnaround() -> void:
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	flow.schedule(TURN_TICK + _round.turn_ticks(), RoundFlow.PHASE_CHARGE, 1, 1)
	var pair := _pair(flow)
	var a := pair[0] as Rider
	var b := pair[1] as Rider

	for tick in range(0, TURN_TICK):
		a.advance(TICK, tick)
		b.advance(TICK, tick)

	# Measured across the swap tick itself, not across the whole turn: the
	# riders legitimately brake into the turn and ride out of it, so the gap at
	# the start and the end of three seconds is not the same number. What has to
	# be identical is the gap either side of the change of coordinates.
	var gap_before := -1.0
	var gap_after := -1.0
	for tick in range(TURN_TICK, TURN_TICK + _round.turn_ticks()):
		var was := _rails.gap_between(a.distance, b.distance)
		var side_was := a.side
		a.advance(TICK, tick)
		b.advance(TICK, tick)
		if a.side != side_was:
			gap_before = was
			gap_after = _rails.gap_between(a.distance, b.distance)
	assert_float(gap_before).override_failure_message(
		"the pair never changed sides during the turn").is_greater(0.0)

	# Both riders swapped, so they are on each other's old sides.
	assert_int(a.side).is_not_equal(b.side)
	assert_int(a.side).is_equal(RailsPath.side_for(RailsPath.LANE_A, 1))
	assert_int(b.side).is_equal(RailsPath.side_for(RailsPath.LANE_B, 1))

	# And the ground between them is the ground that was between them. The swap
	# moves nobody: it only changes the coordinates they are described in.
	assert_float(gap_after).override_failure_message(
		"the pair were %.1f m apart before the turn and %.1f m after"
			% [gap_before, gap_after]).is_equal_approx(gap_before, 0.001)


func test_the_pair_stay_on_opposite_sides_for_the_whole_turn() -> void:
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	flow.schedule(TURN_TICK + _round.turn_ticks(), RoundFlow.PHASE_CHARGE, 1, 1)
	var pair := _pair(flow)
	var a := pair[0] as Rider
	var b := pair[1] as Rider

	for tick in range(0, TURN_TICK + _round.turn_ticks() + 60):
		a.advance(TICK, tick)
		b.advance(TICK, tick)
		# They cross the barrier at the same instant, so there is no tick on
		# which both are on the same half of the arena - which would be two
		# horses in the same place.
		assert_int(a.side).override_failure_message(
			"both riders were on side %d at tick %d" % [a.side, tick]).is_not_equal(b.side)


func test_the_side_rolls_back_with_the_distance_it_indexes() -> void:
	# The guard against the worst bug of M3, and it is a guard about a list
	# rather than about behaviour, because the list is what netfox reads.
	#
	# A turnaround mirrors the distance onto the far side's rail and flips the
	# side in the same instant: the two numbers only mean anything together. With
	# the side outside netfox's managed state, a rollback restored the distance
	# and not the side, and the resimulation found the side already swapped,
	# concluded there was nothing to do, and left the rider with an unmirrored
	# distance on a mirrored rail.
	#
	# It struck only the rider whose input crossed the network - the only input
	# late enough to force a resimulation - so one rider mirrored and the other
	# did not, and a pass that should have begun 412 m apart began 9 m apart.
	assert_array(Rider.STATE_PROPERTIES).override_failure_message(
		"side must be replicated rollback state: it indexes distance, and anything "
		+ "that indexes rollback state has to roll back with it"
	).contains(["side"])
	assert_array(Rider.STATE_PROPERTIES).contains(["distance"])
