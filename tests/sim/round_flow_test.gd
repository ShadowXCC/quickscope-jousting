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
	# Nowhere near the next separation, and not short of rail: keep riding.
	assert_bool(RoundFlow.turn_due(50.0, 380.0, 400.0, margin)).is_false()
	# Still nowhere near it, but out of rail: turn regardless.
	assert_bool(RoundFlow.turn_due(50.0, 380.0, margin - 1.0, margin)).is_true()
	# The ordinary case: the gap has reopened far enough.
	assert_bool(RoundFlow.turn_due(380.0, 380.0, 400.0, margin)).is_true()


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

func test_the_spin_runs_once_through_the_middle_of_the_turn() -> void:
	# The halfway point of the spin is where riders change sides, and the
	# profile either side of it is what carries the horse across the tilt plane.
	# It has to be reached, exactly once, strictly inside the turn.
	var turn := _tuning.turn_ticks()
	assert_float(_tuning.spin_progress(0)).is_equal_approx(0.0, 0.0001)
	assert_float(_tuning.spin_progress(turn)).is_equal_approx(1.0, 0.0001)

	var crossings := 0
	for t in range(1, turn + 1):
		if _tuning.spin_progress(t) >= 0.5 and _tuning.spin_progress(t - 1) < 0.5:
			crossings += 1
			assert_int(t).is_greater(0)
			assert_int(t).is_less(turn)
	assert_int(crossings).is_equal(1)


func test_the_spin_is_monotonic() -> void:
	# A heading that went backwards mid-turn would put the swap tick in doubt.
	var turn := _tuning.turn_ticks()
	for t in range(1, turn + 1):
		assert_float(_tuning.spin_progress(t)).is_greater_equal(_tuning.spin_progress(t - 1))


func test_the_horse_is_hauled_up_before_it_is_spun() -> void:
	# Standing still is what makes the swap cost nothing: see
	# Rider._advance_side.
	assert_bool(_tuning.is_braking(0)).is_true()
	assert_bool(_tuning.is_braking(_tuning.turn_ticks())).is_false()
	var spin_start := roundi(_tuning.turn_spin_start_ms * 0.001 * NetworkTime.tickrate)
	assert_bool(_tuning.is_braking(spin_start - 1)).is_true()
	assert_bool(_tuning.is_braking(spin_start + 1)).is_false()


func test_the_crossing_rate_clears_the_lane_inside_half_a_spin() -> void:
	# The swap puts the lateral at exactly zero, so this decides how the
	# crossing looks rather than whether it is continuous - but a rate too slow
	# to bring a rider in from the outer rail would make it look like a skid.
	var half_spin_seconds := _tuning.turn_spin_ms * 0.0005
	assert_float(_tuning.turn_cross_rate * half_spin_seconds) \
		.is_greater_equal(_layout.lane_width)
