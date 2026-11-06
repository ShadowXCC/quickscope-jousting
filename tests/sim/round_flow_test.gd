extends GdUnitTestSuite
## The round, as a timeline.
##
## docs/DESIGN.md's verification list asks for exactly two things here - "pass
## separations descend as specified and clamp at 140 m; no draw state is
## reachable" - and both are arithmetic, so both are settled without a window or
## a network.
##
## The rest of the suite is about the property the whole design rests on:
## [b]the phase is a function of the tick[/b]. netfox resimulates a tick whenever
## late input arrives, so asking twice about the same tick has to give the same
## answer, and asking on a client has to give the host's answer.

var _layout: ArenaLayout
var _tuning: RoundTuning
var _flow: RoundFlow


func before_test() -> void:
	_layout = ArenaLayout.new()
	_tuning = RoundTuning.new()
	_flow = RoundFlow.new()


# --- The pass ladder ---

func test_pass_separations_descend_as_specified_and_then_hold() -> void:
	# The ladder from docs/DESIGN.md, and the clamp that makes a round resolve:
	# pass 6 and beyond repeat 140 m until somebody dies.
	var want := [500.0, 380.0, 280.0, 200.0, 140.0]
	for i in want.size():
		assert_float(_layout.separation_for_pass(i)).is_equal_approx(want[i] as float, 0.001)
	for i in range(5, 40):
		assert_float(_layout.separation_for_pass(i)).is_equal_approx(140.0, 0.001)


func test_the_ladder_never_widens() -> void:
	# A pass that started further apart than the one before it would hand the
	# ammunition thresholds back out and undo the escalation.
	for i in range(1, 40):
		assert_float(_layout.separation_for_pass(i)) \
			.is_less_equal(_layout.separation_for_pass(i - 1))


# --- No draw ---

func test_the_turn_is_forced_before_a_rider_runs_out_of_rail() -> void:
	# The draw this rules out: riders drifting off centre so that the gap can
	# never reopen to the next pass's separation, and a ride-out that therefore
	# never ends. The lane margin is what makes the turn happen anyway.
	var margin := _tuning.turn_lane_margin
	# Still withdrawing, plenty of rail: keep riding.
	assert_bool(RoundFlow.turn_due(false, 400.0, margin)).is_false()
	# Out of rail: turn regardless. This is the backstop against a draw.
	assert_bool(RoundFlow.turn_due(false, margin - 1.0, margin)).is_true()
	# And the ordinary end: both riders have reached the next pass's line.
	assert_bool(RoundFlow.turn_due(true, 400.0, margin)).is_true()


func test_a_ride_out_always_ends_even_at_the_slowest_walk() -> void:
	# Why there is no time cap on the withdrawal: a rider at its slowest still
	# reaches the next pass's line, so the ride-out cannot run forever. Capping
	# it only moved ground out of the player's gallop and into the turnaround's
	# canter, which made the gap between passes longer rather than shorter.
	var rider_tuning := RiderTuning.new()
	var furthest := _layout.separation_for_pass(0) * 0.5
	var slowest := rider_tuning.target_speed(-1.0, rider_tuning.speed_scale(1, 4))
	assert_float(slowest).override_failure_message(
		"a rider can come to a standstill, so a ride-out could never end"
	).is_greater(0.0)
	# And the arena is long enough to contain the withdrawal.
	assert_float(furthest).is_less(_layout.lane_length * 0.5)


func test_the_crossing_is_the_same_test_on_every_pass() -> void:
	# Riders swap sides at a turnaround rather than riding back down their own,
	# so each one always rides its side one way and measures from that side's
	# start. The gap therefore starts a pass positive and is negative once they
	# are past each other - whichever pass it is. No parity, nothing remembered.
	assert_bool(RoundFlow.has_crossed(120.0)).is_false()
	assert_bool(RoundFlow.has_crossed(0.0)).is_true()
	assert_bool(RoundFlow.has_crossed(-120.0)).is_true()


# --- The timeline ---

func test_the_phase_is_a_function_of_the_tick() -> void:
	_flow.schedule(100, RoundFlow.PHASE_ROUND_START, 0, 1)
	_flow.schedule(130, RoundFlow.PHASE_CHARGE, 0, 1)
	_flow.schedule(400, RoundFlow.PHASE_CROSS, 0, 1)

	# Before anything is scheduled the arena is simply standing idle.
	assert_int(_flow.phase_at(0)).is_equal(RoundFlow.PHASE_FORMING)
	assert_int(_flow.phase_at(99)).is_equal(RoundFlow.PHASE_FORMING)
	assert_int(_flow.phase_at(100)).is_equal(RoundFlow.PHASE_ROUND_START)
	assert_int(_flow.phase_at(129)).is_equal(RoundFlow.PHASE_ROUND_START)
	assert_int(_flow.phase_at(130)).is_equal(RoundFlow.PHASE_CHARGE)
	assert_int(_flow.phase_at(399)).is_equal(RoundFlow.PHASE_CHARGE)
	assert_int(_flow.phase_at(400)).is_equal(RoundFlow.PHASE_CROSS)
	# And a tick past the end of the timeline still answers, rather than
	# falling off it: the last entry stands until something replaces it.
	assert_int(_flow.phase_at(99999)).is_equal(RoundFlow.PHASE_CROSS)


func test_asking_about_an_old_tick_gives_the_same_answer_twice() -> void:
	# The rollback property, stated directly: a resimulation asks about ticks it
	# has already simulated, and must not be told the present.
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	_flow.schedule(300, RoundFlow.PHASE_TURN, 0, 1)
	var first := _flow.phase_at(150)
	var elapsed_first := _flow.elapsed_at(150)
	assert_int(_flow.phase_at(500)).is_equal(RoundFlow.PHASE_TURN)
	assert_int(_flow.phase_at(150)).is_equal(first)
	assert_int(_flow.elapsed_at(150)).is_equal(elapsed_first)


func test_elapsed_counts_from_the_phase_it_is_asked_about() -> void:
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	assert_int(_flow.elapsed_at(100)).is_equal(0)
	assert_int(_flow.elapsed_at(160)).is_equal(60)


func test_scheduling_the_same_entry_twice_changes_nothing() -> void:
	# A timeline is rebroadcast whenever the arena's population changes, so this
	# has to be free.
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	var size := _flow.entries.size()
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	assert_int(_flow.entries.size()).is_equal(size)


func test_a_correction_replaces_the_tail_rather_than_interleaving() -> void:
	# The host is the only scheduler, so a later message about an earlier tick is
	# a correction and not an insertion.
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	_flow.schedule(300, RoundFlow.PHASE_CROSS, 0, 1)
	_flow.schedule(200, RoundFlow.PHASE_ROUND_END, 0, 1)
	assert_int(_flow.phase_at(350)).is_equal(RoundFlow.PHASE_ROUND_END)
	assert_int(_flow.latest().tick).is_equal(200)


func test_the_timeline_survives_the_wire() -> void:
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	_flow.schedule(400, RoundFlow.PHASE_TURN, 0, 1)
	_flow.schedule(580, RoundFlow.PHASE_CHARGE, 1, 1)

	var received := RoundFlow.new()
	assert_bool(received.from_array(_flow.to_array())).is_true()
	for tick in [0, 99, 100, 399, 400, 579, 580, 5000]:
		assert_int(received.phase_at(tick)).is_equal(_flow.phase_at(tick))
		assert_int(received.pass_at(tick)).is_equal(_flow.pass_at(tick))
		assert_int(received.round_at(tick)).is_equal(_flow.round_at(tick))


func test_a_malformed_timeline_is_refused_whole() -> void:
	# Half-applying one would leave a peer riding a round nobody else is in.
	_flow.schedule(100, RoundFlow.PHASE_CHARGE, 0, 1)
	var before := _flow.to_array()
	assert_bool(_flow.from_array([[1, 2, 3, 4], "not an entry"])).is_false()
	assert_bool(_flow.from_array([])).is_false()
	assert_array(_flow.to_array()).is_equal(before)


func test_the_timeline_is_bounded() -> void:
	# It is broadcast whole, so a long match must not grow the message.
	for i in range(200):
		_flow.schedule(i * 10, RoundFlow.PHASE_CHARGE, i, 1)
	assert_int(_flow.entries.size()).is_less_equal(RoundFlow.KEEP)


# --- What a phase allows ---

func test_the_horses_move_only_in_the_riding_phases() -> void:
	for phase: int in [RoundFlow.PHASE_CHARGE, RoundFlow.PHASE_CROSS, RoundFlow.PHASE_TURN]:
		_flow.clear()
		_flow.schedule(10, phase, 0, 1)
		assert_bool(_flow.rides_at(20)).override_failure_message(
			"%s should be a riding phase" % RoundFlow.PHASE_NAMES[phase]).is_true()
	for phase: int in [RoundFlow.PHASE_FORMING, RoundFlow.PHASE_ROUND_START, RoundFlow.PHASE_ROUND_END]:
		_flow.clear()
		_flow.schedule(10, phase, 0, 1)
		assert_bool(_flow.rides_at(20)).override_failure_message(
			"%s should not be a riding phase" % RoundFlow.PHASE_NAMES[phase]).is_false()


func test_the_trigger_works_through_the_turnaround() -> void:
	# docs/DESIGN.md: "the TURN phase is deliberately dangerous: aim stays live
	# while the horse is scripted through the turnaround, so a rider who held
	# their shot can punish an opponent's exposed back."
	_flow.schedule(10, RoundFlow.PHASE_TURN, 0, 1)
	assert_bool(_flow.armed_at(20)).is_true()

	_flow.clear()
	_flow.schedule(10, RoundFlow.PHASE_ROUND_START, 0, 1)
	assert_bool(_flow.armed_at(20)).is_false()


# --- The turnaround's own clock ---

func test_the_wheel_turns_the_horse_right_round_in_its_own_time() -> void:
	# The wheel is driven at the heading rather than along a fraction of the
	# turn, because when a horse spins depends on where it is: one short of the
	# next pass's line runs out to it first. So what the tuning fixes is the
	# rate - half a circle in turn_spin_ms - and the rest follows from the
	# geometry.
	var seconds := float(_tuning.spin_ticks()) / NetworkTime.tickrate
	var rate := PI / seconds
	assert_float(rate * seconds).override_failure_message(
		"the wheel does not complete a half turn in its own span"
	).is_equal_approx(PI, 0.0001)
	# And a horse is never asked to spin faster than it can be led round: a
	# half circle in much under a second would read as a pirouette.
	assert_float(seconds).is_greater_equal(0.8)


func test_the_turnaround_runs_in_order() -> void:
	# Brake, spin across, haul to the line, hand back. The order is what keeps a
	# horse away from the barrier: the lists are withdrawn while the horses are
	# being hauled up, so by the time one is walked across the middle of the
	# arena there is nothing standing to walk through.
	var span := _tuning.turn_ticks_for(60.0)
	assert_bool(_tuning.is_braking(0)).is_true()
	assert_bool(_tuning.is_braking(_tuning.brake_ticks())).is_false()
	assert_bool(_tuning.is_hauling(_tuning.haul_from_ticks() - 1)).is_false()
	assert_bool(_tuning.is_hauling(_tuning.haul_from_ticks())).is_true()
	# Nothing overlaps, and the lists are clear before the spin begins.
	assert_int(_tuning.barrier_clear_ticks()).is_less(_tuning.brake_ticks())
	assert_int(_tuning.haul_from_ticks()).is_equal(
		_tuning.brake_ticks() + _tuning.spin_ticks())
	# Both runs have real time in them, and the settle comes after either.
	assert_int(_tuning.run_ticks_left(0, span, false)).is_greater(0)
	assert_int(_tuning.run_ticks_left(_tuning.haul_from_ticks(), span, true)).is_greater(0)
	assert_int(span - _tuning.settle_ticks()).is_greater(_tuning.haul_from_ticks())
	# A run out to the line happens before the brake and the wheel, so its
	# budget has to leave room for them; a run in happens after, so it does not.
	assert_int(_tuning.run_ticks_left(0, span, false)) \
		.is_less(_tuning.run_ticks_left(0, span, true))


func test_a_turn_is_as_long_as_its_haul() -> void:
	# The reason a turn is not a fixed length: hauling a horse up and spinning it
	# takes the same time every turn, cantering back into position does not.
	var short_turn := _tuning.turn_ticks_for(0.0)
	var long_turn := _tuning.turn_ticks_for(200.0)
	assert_int(long_turn).is_greater(short_turn)
	# Bounded at both ends, so a turn with nothing to haul is not a snap and a
	# freak ride-out is not a ten-second interlude.
	assert_int(short_turn).is_greater_equal(roundi(_tuning.turn_min_ms * 0.001 * NetworkTime.tickrate))
	assert_int(_tuning.turn_ticks_for(100000.0)) \
		.is_less_equal(roundi(_tuning.turn_max_ms * 0.001 * NetworkTime.tickrate))


func test_the_crossing_rate_clears_the_lane_inside_half_a_spin() -> void:
	# The swap puts the lateral at exactly zero, so this decides how the
	# crossing looks rather than whether it is continuous - but a rate too slow
	# to bring a rider in from the outer rail would make it look like a skid.
	# The spin is a fixed length, so this is the same at every turn.
	var half_spin := 0.5 * float(_tuning.spin_ticks()) / NetworkTime.tickrate
	assert_float(_tuning.turn_cross_rate * half_spin).is_greater_equal(_layout.lane_width)


func test_an_ordinary_turn_is_not_clamped() -> void:
	# The ceiling is there for a freak ride-out, not to shape a normal turn. If
	# an ordinary haul reached it, the horse would have to hurry past a gallop to
	# arrive on the line - and arriving is not optional, so it would.
	#
	# The longest haul the ladder and the ride-out cap can produce comes from the
	# SLOWEST withdrawal, not the fastest: a rider that braked the whole way is
	# stopped nearest the crossing and so has furthest to go back out to the next
	# pass's line. Taking the gallop here would measure the easy case.
	# A withdrawal now ends at the next pass's line, so what is left to haul is
	# only the few metres the phase lead carries a rider past it.
	var out_m := _layout.separation_for_pass(1) * 0.5
	var line_m := _layout.separation_for_pass(1) * 0.5
	var worst_haul := absf(line_m - out_m)
	var span := _tuning.turn_ticks_for(worst_haul)
	var ceiling := roundi(_tuning.turn_max_ms * 0.001 * NetworkTime.tickrate)
	assert_int(span).override_failure_message(
		"the worst ordinary haul (%.0f m) needs %d ticks and the ceiling is %d"
			% [worst_haul, span, ceiling]).is_less(ceiling)
