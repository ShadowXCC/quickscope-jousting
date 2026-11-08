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

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const TICK := 1.0 / 60.0

## The turn is scheduled here: late enough that the riders have crossed and
## withdrawn, which is the only situation a turnaround ever happens in. A turn
## scheduled mid-charge is not a case the game can produce - CROSS always comes
## first - and the turnaround reads where the rider is rather than the clock, so
## giving it a rider still on its way in would be testing a fiction.
const TURN_TICK := 1430

var _layout: ArenaLayout
var _rails: RailsPath
var _round: RoundTuning
var _flow: RoundFlow
var _mount: Mount

## How long the turnaround lasts here, in ticks.
##
## A turn is no longer a fixed length: the host sizes each one to the haul it
## has to cover, and puts both ticks on the timeline so every peer reads the
## same duration off the same two entries. These tests schedule their own turn,
## so they size it the same way the host would.
var _turn_span := 0


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_round = RoundTuning.new()
	_turn_span = _round.turn_ticks_for(110.0)
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	_flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	_flow.schedule(TURN_TICK + _turn_span, RoundFlow.PHASE_CHARGE, 1, 1)

	_mount = auto_free(MOUNT_SCENE.instantiate()) as Mount
	_mount.configure(RailsPath.LANE_A, _rails, RiderTuning.new(), RifleTuning.new(),
		_round, _flow)
	add_child(_mount)
	# Somebody in the saddle: an empty chair has no driver, so an unoccupied
	# mount holds still. See Mount.driver_seat_at.
	(_mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).peer_id = 1
	_mount.place_for_pass(500.0)


## Ride from [param from] to [param to] inclusive of the first and exclusive of
## the last, as netfox's rollback hands out ticks.
func _ride(from: int, to: int) -> void:
	for tick in range(from, to):
		_mount.advance(TICK, tick)


# --- Sides ---

func test_a_rider_starts_on_its_own_side() -> void:
	assert_int(RailsPath.side_for(RailsPath.LANE_A, 0)).is_equal(RailsPath.LANE_A)
	assert_int(RailsPath.side_for(RailsPath.LANE_B, 0)).is_equal(RailsPath.LANE_B)
	assert_int(_mount.side).is_equal(RailsPath.LANE_A)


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
	var side_before := _mount.side
	for tick in range(TURN_TICK, TURN_TICK + _turn_span):
		var was := _mount.position
		var side_was := _mount.side
		_mount.advance(TICK, tick)
		if _mount.side != side_was:
			swapped = tick
			before = was
			side_before = side_was
			break

	assert_int(swapped).override_failure_message(
		"the rider never changed sides during the turn").is_not_equal(-1)
	assert_int(_mount.side).is_not_equal(side_before)
	# Not "within a tolerance of a few centimetres": the swap is a change of
	# coordinates and the position is continuous by construction.
	assert_vector(_mount.position).is_equal_approx(before, Vector3.ONE * 1e-6)


func test_the_swap_happens_on_the_tilt_plane_and_standing_still() -> void:
	# Why the swap is free: by then the horse has been hauled up and walked onto
	# the barrier's line, so mirroring the coordinates moves nothing.
	_ride(0, TURN_TICK)
	for tick in range(TURN_TICK, TURN_TICK + _turn_span):
		var side_was := _mount.side
		_mount.advance(TICK, tick)
		if _mount.side != side_was:
			assert_float(_mount.lateral).is_equal_approx(0.0, 1e-6)
			assert_float(_mount.position.x).is_equal_approx(0.0, 1e-6)
			assert_float(_mount.speed).is_equal_approx(0.0, 1e-6)
			return
	fail("the rider never changed sides during the turn")


func test_the_turn_ends_facing_down_the_new_side() -> void:
	_ride(0, TURN_TICK + _turn_span + 1)
	assert_int(_mount.side).is_equal(RailsPath.side_for(RailsPath.LANE_A, 1))
	assert_float(_mount.heading).is_equal_approx(_rails.heading_yaw(_mount.side), 0.001)
	# And back out off the barrier, ready to ride.
	assert_float(_mount.lateral).is_equal_approx(_layout.start_lateral, 0.01)


func test_the_whole_turn_is_continuous() -> void:
	# A rider is a target throughout the turnaround, so there must be no frame
	# in which it jumps - not only at the swap. The bound is generous: it is
	# there to catch a teleport, not to measure the arc.
	_ride(0, TURN_TICK)

	# The fastest the turn is entitled to move this rider. The sidestep across
	# the barrier runs at turn_cross_rate; the haul runs at turn_haul_speed
	# unless the turn was clamped shorter than the ground needs, in which case it
	# rises to cover it - arriving is not optional. Bounding by the rate actually
	# in force keeps this a test for a teleport rather than a claim about pace.
	var line := _rails.start_distance(_layout.separation_for_pass(1))
	var haul := absf(_rails.mirrored_distance(_mount.distance) - line)
	var haul_seconds := float(_round.run_ticks_left(0, _turn_span, false)) \
		/ NetworkTime.tickrate
	var fastest := maxf(_round.turn_cross_rate,
		maxf(_round.turn_haul_speed, haul / maxf(0.0001, haul_seconds)))

	var previous := _mount.position
	var worst := 0.0
	for tick in range(TURN_TICK, TURN_TICK + _turn_span + 60):
		_mount.advance(TICK, tick)
		worst = maxf(worst, (_mount.position - previous).length())
		previous = _mount.position
	assert_float(worst).override_failure_message(
		"worst step %.3f m against a ceiling of %.3f m" % [worst, fastest * TICK * 1.5]
	).is_less(fastest * TICK * 1.5)


func test_the_rider_keeps_its_lane_through_a_turnaround() -> void:
	# A lane is identity - it is handed out with a peer id, seeds the rifle and
	# keys the rewind history. Only the side changes.
	_ride(0, TURN_TICK + _turn_span + 1)
	assert_int(_mount.lane).is_equal(RailsPath.LANE_A)


# --- Rollback ---

func test_resimulating_the_swap_tick_lands_in_the_same_place() -> void:
	# The swap is a state change made inside the tick function, so a
	# resimulation has to reproduce it rather than apply it twice.
	_ride(0, TURN_TICK)
	var swap_tick := -1
	for tick in range(TURN_TICK, TURN_TICK + _turn_span):
		var side_was := _mount.side
		_mount.advance(TICK, tick)
		if _mount.side != side_was:
			swap_tick = tick
			break
	assert_int(swap_tick).is_not_equal(-1)

	# Kept as separate floats, not packed into a Vector3: those components are
	# 32-bit, and rounding a distance through one turns an exact comparison into
	# a near miss of a few microns.
	var side_once := _mount.side
	var distance_once := _mount.distance
	var position_once := _mount.position
	# netfox restores the state it had before the tick and runs it again. Here
	# the interesting half is that running the *next* ticks repeatedly cannot
	# swap a second time.
	for _again in range(3):
		_mount.advance(TICK, swap_tick + 1)
	assert_int(_mount.side).is_equal(side_once)
	assert_float(_mount.distance).is_greater_equal(distance_once - 0.0001)
	assert_float((position_once - _mount.position).length()).is_less(2.0)


func test_which_side_a_pass_belongs_to_is_a_function_of_the_pass() -> void:
	# The pass's own side is fixed arithmetic - it is what the turnaround
	# compares against to know whether it has crossed over yet. Where the rider
	# is [i]now[/i] is replicated state instead, because the crossing is a state
	# change that moves the distance with it.
	assert_int(_mount.side_for_pass(0)).is_equal(RailsPath.LANE_A)
	assert_int(_mount.side_for_pass(1)).is_equal(RailsPath.LANE_B)
	assert_int(_mount.side_for_pass(2)).is_equal(RailsPath.LANE_A)


func test_the_heading_rolls_back_too() -> void:
	# It was derived from the timeline at first, which only works while a
	# turnaround runs to a fixed schedule. It does not: a rider short of the next
	# line runs out to it before wheeling, and one that overshot wheels first, so
	# when it spins depends on where it is. The heading is therefore simulated,
	# and anything simulated has to roll back.
	assert_array(Mount.STATE_PROPERTIES).override_failure_message(
		"heading must be replicated rollback state: the turnaround decides when "
		+ "to spin from where the rider is, so it cannot be read off the clock"
	).contains(["heading"])


# --- The arena has to allow it ---

func test_the_barrier_is_exactly_as_long_as_the_pass() -> void:
	# The lists define the pass rather than decorating its middle: riders begin
	# a pass level with the barrier's two ends and close alongside it the whole
	# way, and it closes in as the ladder descends.
	for pass_index in range(8):
		var separation := _layout.separation_for_pass(pass_index)
		assert_float(_layout.barrier_length_for_pass(pass_index)) \
			.override_failure_message("pass %d: barrier %.0f m, pass %.0f m" % [
				pass_index + 1, _layout.barrier_length_for_pass(pass_index), separation]) \
			.is_equal_approx(separation, 0.001)
		# And a rider starts the pass level with its end.
		var start := _rails.start_distance(separation)
		var from_crossing := absf(start - _rails.start_distance(0.0))
		assert_float(from_crossing).is_equal_approx(
			_layout.barrier_reach_for_pass(pass_index), 0.001)


func test_the_barrier_never_lengthens() -> void:
	for pass_index in range(1, 12):
		assert_float(_layout.barrier_length_for_pass(pass_index)) \
			.is_less_equal(_layout.barrier_length_for_pass(pass_index - 1))


func test_the_lists_are_withdrawn_while_the_riders_cross_over() -> void:
	# The barrier is as long as the pass, so the turn point is always inside
	# where it stood - and a rider stopped early by the ride-out cap can be well
	# inside where the next one will stand. So there has to be a stretch of the
	# turnaround with no barrier at all, and the crossing has to happen in it.
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	flow.schedule(TURN_TICK + _turn_span, RoundFlow.PHASE_CHARGE, 1, 1)

	# Full length while the pass is being ridden.
	assert_float(flow.barrier_length_at(TURN_TICK - 1, _layout, _round)) \
		.is_equal_approx(_layout.barrier_length_for_pass(0), 0.001)
	# Gone by the time the horses are being spun across.
	var clear_at := TURN_TICK + _round.barrier_clear_ticks() + 1
	var spin_from := TURN_TICK + _round.brake_ticks()
	assert_float(flow.barrier_length_at(clear_at, _layout, _round)).is_equal_approx(0.0, 0.001)
	assert_float(flow.barrier_length_at(spin_from, _layout, _round)).is_equal_approx(0.0, 0.001)
	# Re-laid at the next pass's length before the charge.
	assert_float(flow.barrier_length_at(TURN_TICK + _turn_span, _layout, _round)) \
		.is_equal_approx(_layout.barrier_length_for_pass(1), 0.001)


func test_no_barrier_stands_where_a_rider_crosses_over() -> void:
	# The claim the ordering exists for, asserted against the rider itself
	# rather than against the fractions: wherever the swap happens, there must be
	# nothing standing at that point of the arena.
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	flow.schedule(TURN_TICK + _turn_span, RoundFlow.PHASE_CHARGE, 1, 1)
	_mount.flow = flow

	for tick in range(0, TURN_TICK):
		_mount.advance(TICK, tick)
	for tick in range(TURN_TICK, TURN_TICK + _turn_span):
		var side_was := _mount.side
		_mount.advance(TICK, tick)
		if _mount.side != side_was:
			var length := flow.barrier_length_at(tick, _layout, _round)
			assert_float(length).override_failure_message(
				"the rider crossed over with %.0f m of barrier standing" % length
			).is_equal_approx(0.0, 0.001)
			return
	fail("the rider never changed sides during the turn")


func test_the_tilt_still_covers_the_crossing() -> void:
	# Shortening it must not cost it its job. The crossing is always at the
	# centre of the arena, which is where the barrier is.
	var world := StaticWorld.from_layout(_layout)
	var length := _layout.barrier_length_for_pass(0)
	var across := Vector3(-2.0, 1.0, 0.0)
	var other := Vector3(2.0, 1.0, 0.0)
	assert_bool(world.is_clear(across, other, length)).override_failure_message(
		"the tilt does not block a low shot at the crossing").is_false()
	# And a shot over the top still gets there.
	assert_bool(world.is_clear(Vector3(-2.0, 2.1, 0.0), Vector3(2.0, 2.1, 0.0), length)).is_true()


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
	_mount.flow = flow

	# Wherever the last round left it, including mid-arena and at speed.
	_mount.distance = 540.0
	_mount.lateral = 7.5
	_mount.speed = 18.0
	_mount.lateral_velocity = 3.0
	_mount.side = RailsPath.LANE_B

	var line := _rails.start_distance(_layout.separation_for_pass(0))
	# Through _rollback_tick, not advance: the phase branch is what decides
	# between riding and being held, and that is the function netfox calls.
	for tick in range(100, 160):
		_mount._rollback_tick(TICK, tick, true)
		assert_float(_mount.distance).override_failure_message(
			"the rider drifted off the line at tick %d" % tick).is_equal_approx(line, 0.0001)
	assert_float(_mount.speed).is_equal_approx(_mount.tuning.base_speed, 0.0001)
	assert_float(_mount.lateral).is_equal_approx(_layout.start_lateral, 0.0001)
	assert_float(_mount.lateral_velocity).is_equal_approx(0.0, 0.0001)
	assert_int(_mount.side).is_equal(RailsPath.side_for(RailsPath.LANE_A, 0))


func test_the_riders_leave_the_line_when_the_charge_arrives() -> void:
	var flow := RoundFlow.new()
	flow.schedule(100, RoundFlow.PHASE_ROUND_START, 0, 1)
	flow.schedule(400, RoundFlow.PHASE_CHARGE, 0, 1)
	_mount.flow = flow
	var line := _rails.start_distance(_layout.separation_for_pass(0))
	for tick in range(100, 460):
		_mount._rollback_tick(TICK, tick, true)
	assert_float(_mount.distance).is_greater(line + 10.0)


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
		var mount := auto_free(MOUNT_SCENE.instantiate()) as Mount
		mount.configure(lane, _rails, RiderTuning.new(), RifleTuning.new(), _round, flow)
		add_child(mount)
		# Somebody in the saddle: an empty chair has no driver, so an unoccupied
		# mount holds still. See Mount.driver_seat_at.
		(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).peer_id = 1
		mount.place_for_pass(500.0)
		out.append(mount)
	return out


## The input the horse is actually ridden on: the driver's, which is the primary
## seat. A seat that is not driving has its throttle ignored - see
## [method Mount.driver_seat_at].
func _reins(mount: Mount) -> RiderInput:
	return (mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).input


func test_the_gap_between_the_pair_survives_the_turnaround() -> void:
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	flow.schedule(TURN_TICK + _turn_span, RoundFlow.PHASE_CHARGE, 1, 1)
	var pair := _pair(flow)
	var a := pair[0] as Mount
	var b := pair[1] as Mount

	for tick in range(0, TURN_TICK):
		a.advance(TICK, tick)
		b.advance(TICK, tick)

	# Measured across the swap tick itself, not across the whole turn: the
	# riders legitimately brake into the turn and ride out of it, so the gap at
	# the start and the end of three seconds is not the same number. What has to
	# be identical is the gap either side of the change of coordinates.
	var gap_before := -1.0
	var gap_after := -1.0
	for tick in range(TURN_TICK, TURN_TICK + _turn_span):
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
	flow.schedule(TURN_TICK + _turn_span, RoundFlow.PHASE_CHARGE, 1, 1)
	var pair := _pair(flow)
	var a := pair[0] as Mount
	var b := pair[1] as Mount

	for tick in range(0, TURN_TICK + _turn_span + 60):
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
	assert_array(Mount.STATE_PROPERTIES).override_failure_message(
		"side must be replicated rollback state: it indexes distance, and anything "
		+ "that indexes rollback state has to roll back with it"
	).contains(["side"])
	assert_array(Mount.STATE_PROPERTIES).contains(["distance"])


# --- The even start ---

func test_the_turnaround_evens_up_however_unevenly_the_pass_was_ridden() -> void:
	# The heart of the design: throttle decides the shooting and when the
	# crossing happens, and never where the next pass begins. One rider sprints
	# the whole pass, the other brakes the whole pass, and the turnaround has to
	# hand back a start neither of them can complain about.
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	# Sized generously, as the host would for a lopsided pair.
	var span := _round.turn_ticks_for(110.0)
	flow.schedule(TURN_TICK + span, RoundFlow.PHASE_CHARGE, 1, 1)
	var pair := _pair(flow)
	var a := pair[0] as Mount
	var b := pair[1] as Mount

	# One sprints the pass and the other cruises it. Both have to have crossed
	# by the time the turn comes - CROSS always precedes TURN - so the asymmetry
	# is in how far each withdrew, which is the asymmetry a turnaround exists to
	# erase. A rider that had not crossed would be a situation the game cannot
	# produce.
	for tick in range(0, TURN_TICK):
		_reins(a).throttle = 1.0
		_reins(b).throttle = 0.0
		a.advance(TICK, tick)
		b.advance(TICK, tick)
	# They really did ride the pass differently, and both are past the crossing.
	assert_float(absf(a.distance - b.distance)).override_failure_message(
		"the two riders were not driven differently enough to test this"
	).is_greater(50.0)
	for rider: Mount in [a, b]:
		assert_float(rider.distance).override_failure_message(
			"lane %s had not crossed by the turn, which a pass guarantees"
				% RailsPath.lane_name(rider.lane)
		).is_greater(_rails.start_distance(0.0))

	for tick in range(TURN_TICK, TURN_TICK + span + 1):
		_reins(a).throttle = 1.0
		_reins(b).throttle = 0.0
		a.advance(TICK, tick)
		b.advance(TICK, tick)

	# Dead level, on the next pass's line, facing down their new sides.
	var line := _rails.start_distance(_layout.separation_for_pass(1))
	for rider: Mount in [a, b]:
		assert_float(rider.distance).override_failure_message(
			"lane %s finished the turn at %.2f m, not the line at %.2f m"
				% [RailsPath.lane_name(rider.lane), rider.distance, line]
		).is_equal_approx(line, 0.5)
		assert_float(rider.lateral).is_equal_approx(_layout.start_lateral, 0.1)
		assert_float(rider.heading).is_equal_approx(_rails.heading_yaw(rider.side), 0.001)

	# And the gap is the one the ladder asks for, not the one their riding
	# happened to produce.
	assert_float(_rails.gap_between(a.distance, b.distance)).override_failure_message(
		"the pass ladder asked for %.0f m and the turn produced %.1f m"
			% [_layout.separation_for_pass(1), _rails.gap_between(a.distance, b.distance)]
	).is_equal_approx(_layout.separation_for_pass(1), 1.0)


func test_a_rider_that_reaches_the_line_early_holds_there() -> void:
	# The hold is what makes two riders level: whoever arrives first waits
	# rather than drifting on, and the arrival is a pure function of the line so
	# resimulating it changes nothing.
	var flow := RoundFlow.new()
	flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	flow.schedule(TURN_TICK, RoundFlow.PHASE_TURN, 0, 1)
	var span := _round.turn_ticks_for(110.0)
	flow.schedule(TURN_TICK + span, RoundFlow.PHASE_CHARGE, 1, 1)
	_mount.flow = flow

	var line := _rails.start_distance(_layout.separation_for_pass(1))
	var arrived := -1
	for tick in range(0, TURN_TICK + span):
		_mount.advance(TICK, tick)
		if arrived < 0 and absf(_mount.distance - line) < 0.01:
			arrived = tick
		elif arrived >= 0:
			# Every later tick of the turn has to leave it exactly there. Ticks
			# past the turn are the next charge and are supposed to move it, so
			# the hold is only asserted inside the phase.
			assert_float(_mount.distance).override_failure_message(
				"left the line at tick %d, %d ticks after arriving"
					% [tick, tick - arrived]
			).is_equal_approx(line, 0.01)

	assert_int(arrived).override_failure_message(
		"the rider never reached the line in %d ticks of turning" % span
	).is_not_equal(-1)
	# And it got there with time to spare, before the lists went back down.
	assert_int(arrived - TURN_TICK).is_less(span - _round.settle_ticks() + 1)
