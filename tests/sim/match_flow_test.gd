extends GdUnitTestSuite
## The match: first to 3 round wins, best of 5.
##
## M4's done-when is "a first-to-3 match playable start to finish", and the half
## of that claim which is arithmetic is settled here rather than in two
## processes: when a match is decided, who decided it, that it cannot be drawn,
## and that the terminal phase really is terminal. tools/match_check.sh plays the
## other half, where the question is whether both peers agree.
##
## [b]Why this is a unit test at all.[/b] The score is the one piece of state in
## the game that is never re-derived: a rider's position, phase, side and
## ammunition are all functions of the tick and can be recomputed by anyone, but
## a round win is a decision that happened once and is only ever accumulated. So
## the rule that reads it has to be exactly right, because nothing downstream
## will catch it being wrong.

var _rules: MatchRules
var _flow: RoundFlow
var _layout: ArenaLayout
var _tuning: RoundTuning


func before_test() -> void:
	_rules = MatchRules.new()
	_flow = RoundFlow.new()
	_layout = ArenaLayout.new()
	_tuning = RoundTuning.new()


func _score(a: int, b: int) -> Dictionary:
	return {RailsPath.LANE_A: a, RailsPath.LANE_B: b}


# --- The rule docs/DESIGN.md states ---

func test_the_default_match_is_first_to_three() -> void:
	# docs/DESIGN.md: "match is first to 3 round wins (best of 5)". Both halves
	# of that sentence, since the second follows from the first.
	assert_int(_rules.rounds_to_win).is_equal(3)
	assert_int(_rules.max_rounds()).is_equal(5)


func test_a_match_is_decided_only_at_the_third_win() -> void:
	for a in 3:
		for b in 3:
			assert_bool(_rules.is_decided(_score(a, b))) \
				.override_failure_message("%d:%d should still be being ridden" % [a, b]) \
				.is_false()
	assert_bool(_rules.is_decided(_score(3, 0))).is_true()
	assert_bool(_rules.is_decided(_score(3, 2))).is_true()
	assert_bool(_rules.is_decided(_score(2, 3))).is_true()


func test_the_winner_is_the_lane_that_reached_the_target() -> void:
	assert_int(_rules.winner_of(_score(3, 1))).is_equal(RailsPath.LANE_A)
	assert_int(_rules.winner_of(_score(1, 3))).is_equal(RailsPath.LANE_B)
	# Still being ridden: nobody, and -1 rather than a lane that happens to be
	# ahead. A match at 2:0 has no winner.
	assert_int(_rules.winner_of(_score(2, 0))).is_equal(-1)
	assert_int(_rules.winner_of(_score(0, 0))).is_equal(-1)


func test_a_shorter_match_can_be_asked_for() -> void:
	# What the lobby offers and what tools/match_check.sh turns down: a
	# first-to-1 match is over in one round, which is the same code path.
	var quick := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 1)
	assert_int(quick.max_rounds()).is_equal(1)
	assert_bool(quick.is_decided(_score(1, 0))).is_true()
	assert_bool(quick.is_decided(_score(0, 0))).is_false()


func test_a_match_to_nothing_is_refused() -> void:
	# Nought rounds to win would be decided at 0:0, so the host would declare
	# the match over before forming a round and the arena would never ride.
	assert_int(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 0).rounds_to_win).is_equal(1)
	assert_int(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, -4).rounds_to_win).is_equal(1)


# --- No draw, which is the property the whole ladder exists to protect ---

func test_the_score_can_never_reach_the_target_on_both_lanes() -> void:
	# Every round moves one lane's score by one - a round ends on a kill and
	# MatchSim credits the first one only - so walking every reachable score
	# from 0:0 is a complete proof for this rule rather than a sample. If a
	# decided score is ever reachable with both lanes at the target, the match
	# has a draw state in it.
	var reachable := [_score(0, 0)]
	var seen := {}
	while not reachable.is_empty():
		var at: Dictionary = reachable.pop_back()
		var key := "%d:%d" % [int(at[RailsPath.LANE_A]), int(at[RailsPath.LANE_B])]
		if seen.has(key):
			continue
		seen[key] = true
		var a := int(at[RailsPath.LANE_A])
		var b := int(at[RailsPath.LANE_B])
		if _rules.is_decided(at):
			# Decided, so no further round is formed: exactly one lane may be at
			# the target, and the other must be short of it.
			var at_target := int(a >= _rules.rounds_to_win) + int(b >= _rules.rounds_to_win)
			assert_int(at_target) \
				.override_failure_message("%s is a draw: both lanes reached the target" % key) \
				.is_equal(1)
			continue
		# Still being ridden, so the next round goes to one lane or the other.
		reachable.append(_score(a + 1, b))
		reachable.append(_score(a, b + 1))
	# Every score from 0:0 to the deciders, and no more: 0..3 by 0..3 minus the
	# four that cannot be reached because the match had already ended.
	assert_int(seen.size()).is_equal(15)


func test_no_match_runs_past_its_longest() -> void:
	# A best-of-5 that reached a sixth round would mean a round had ended
	# without the score moving, or a decided match forming another one.
	for wins in range(1, 6):
		var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, wins)
		var a := 0
		var b := 0
		var rounds := 0
		# The longest possible match: the lanes alternate, so neither reaches
		# the target until the last round.
		while not rules.is_decided(_score(a, b)):
			rounds += 1
			if rounds % 2 == 1:
				a += 1
			else:
				b += 1
			assert_int(rounds).is_less_equal(rules.max_rounds())
		assert_int(rounds).is_equal(rules.max_rounds())


# --- The terminal phase ---

func test_the_match_end_phase_stops_the_horses_and_the_rifles() -> void:
	# A match that is over must not leave a rider able to ride or to fire: the
	# arena is holding a scoreboard, and a round fired into it would resolve
	# against a match nobody is playing.
	_flow.schedule(100, RoundFlow.PHASE_MATCH_END, 2, 3)
	assert_bool(_flow.rides_at(100)).is_false()
	assert_bool(_flow.armed_at(100)).is_false()
	assert_bool(_flow.over_at(100)).is_true()
	# And it is still true a long time later, which is what terminal means.
	assert_bool(_flow.over_at(100_000)).is_true()
	assert_bool(_flow.rides_at(100_000)).is_false()


func test_the_match_is_not_over_before_its_tick() -> void:
	# Scheduled ahead, like every transition, so the tick before it is still the
	# round ending. A peer that read it early would stop riding while the other
	# was still being shot at.
	_flow.schedule(50, RoundFlow.PHASE_ROUND_END, 1, 3)
	_flow.schedule(100, RoundFlow.PHASE_MATCH_END, 1, 3)
	assert_bool(_flow.over_at(99)).is_false()
	assert_bool(_flow.over_at(100)).is_true()


func test_a_rematch_returns_the_timeline_to_forming() -> void:
	# What MatchSim.restart_match puts on the timeline. The arena has to come
	# out of its terminal phase, or _try_start would never form another round.
	_flow.schedule(100, RoundFlow.PHASE_MATCH_END, 4, 5)
	_flow.schedule(200, RoundFlow.PHASE_FORMING, 0, 1)
	assert_bool(_flow.over_at(199)).is_true()
	assert_bool(_flow.over_at(200)).is_false()
	assert_int(_flow.round_at(200)).is_equal(1)
	assert_int(_flow.pass_at(200)).is_equal(0)


func test_the_barrier_stands_at_its_pass_length_while_the_score_is_read() -> void:
	# Not a cosmetic question: barrier_length_at is what a shot is resolved
	# against, and an unknown phase falling through to a withdrawn barrier would
	# change the geometry of the arena at the moment the match ended.
	_flow.schedule(100, RoundFlow.PHASE_MATCH_END, 2, 3)
	assert_float(_flow.barrier_length_at(150, _layout, _tuning)) \
		.is_equal_approx(_layout.barrier_length_for_pass(2), 0.001)


# --- The wire ---

func test_the_match_length_survives_the_wire() -> void:
	# The host broadcasts its rules and a client plays whatever arrives, so a
	# field that fails to round-trip is two peers playing matches of different
	# lengths - and the client would ride on past an end the host had declared.
	var rules := MatchRules.of(MatchRules.AmmoMode.DRIP_CARRY, 2, 4)
	var there_and_back := MatchRules.from_dict(rules.to_dict())
	assert_int(there_and_back.rounds_to_win).is_equal(4)
	assert_int(there_and_back.rounds_per_pass).is_equal(2)
	assert_int(there_and_back.ammo_mode).is_equal(MatchRules.AmmoMode.DRIP_CARRY)


func test_rules_from_an_older_peer_still_play_the_designed_match() -> void:
	# A dictionary with no match length in it - which is what a build from
	# before M4 would send - plays first to 3 rather than first to nothing.
	assert_int(MatchRules.from_dict({"ammo": 0, "rounds": 3}).rounds_to_win).is_equal(3)


func test_the_rules_say_how_long_the_match_is() -> void:
	# The describe() line goes in the lobby, the debug overlay and both
	# harnesses' reports, so the match length has to be in it.
	assert_str(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3).describe()) \
		.contains("first to 3")
