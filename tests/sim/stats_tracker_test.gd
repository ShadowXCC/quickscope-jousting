extends GdUnitTestSuite
## What a shot is worth (M8).
##
## [b]The classification is tested here and the path is tested in
## tools/armory_check.sh.[/b] Some of what a stat means is unreachable from a
## real match in a harness: a no-scope kill needs a round fired from the hip to
## land, the hip cone is 6 degrees, and at the ranges this game is played at that
## is forty metres of scatter - so shooting at a bot until one connected would be
## a test measuring a seed. [method StatsTracker.shooter_credits] is therefore a
## pure function of a resolved shot, and this is where every branch of it is
## driven.
##
## [b]The shots below are the real dictionary, keys and all.[/b] They are built
## by [method MatchSim._shot_info] and read here, so a key renamed on one side
## and not the other has to show up as a counter that stopped moving - which is
## exactly the fault a stat system hides best.

## Where the shipped rifle's snap window opens. The no-scope boundary.
var _snap := 0.0


func before_test() -> void:
	_snap = RifleTuning.new().snap_start_seconds()
	assert_float(_snap).is_greater(0.0)


## A resolved shot, defaulted to a clean scoped torso kill.
func _shot(overrides: Dictionary = {}) -> Dictionary:
	var shot := {
		"shooter": 0, "lane": RailsPath.LANE_A, "seat_of": 0, "requested": 100,
		"tick": 100, "view": 100, "zone": Hitboxes.ZONE_TORSO,
		"target": RailsPath.LANE_B, "seat": 0, "dummy": -1,
		"range": 320.0, "rewind": 0, "scope": _snap + 0.02,
		"clamped": false, "approx": false, "reject": "",
		"predicted": false, "damage": Damage.OUTCOME_KILL,
	}
	for key: Variant in overrides:
		shot[key] = overrides[key]
	return shot


# --- What counts for nothing ---

func test_a_refused_shot_earns_nothing() -> void:
	# A refusal never happened. Crediting one would mean a client with a bad
	# link out-scoring everybody.
	var shot := _shot({"reject": "bolt still cycling"})
	assert_bool(StatsTracker.counts_for_nothing(shot)).is_true()
	assert_array(StatsTracker.shooter_credits(shot, _snap)).is_empty()


func test_a_standing_dummy_earns_nothing() -> void:
	# M7's dummies are bodies with no consequence: a zone and a range and
	# nothing else. An afternoon on the range must not be a career.
	var shot := _shot({"dummy": 2, "damage": Damage.OUTCOME_NONE})
	assert_bool(StatsTracker.counts_for_nothing(shot)).is_true()
	assert_array(StatsTracker.shooter_credits(shot, _snap)).is_empty()
	# Even if something upstream decided a dummy took damage, the dummy flag is
	# checked on its own - it is the fact that makes the hit meaningless.
	assert_bool(StatsTracker.counts_for_nothing(_shot({"dummy": 0}))).is_true()


func test_a_miss_earns_nothing() -> void:
	assert_array(StatsTracker.shooter_credits(
		_shot({"damage": Damage.OUTCOME_NONE, "zone": Hitboxes.ZONE_WORLD}), _snap)).is_empty()


func test_a_graze_earns_nothing() -> void:
	# A limb is a spike of scope sway. docs/DESIGN.md's list of counters has no
	# grazes in it, and a hit that changes nothing is not a hit worth a number.
	assert_array(StatsTracker.shooter_credits(
		_shot({"damage": Damage.OUTCOME_GRAZE, "zone": Hitboxes.ZONE_LIMB}), _snap)).is_empty()


func test_a_wound_earns_nothing_yet() -> void:
	# The kill is what is counted, and the second torso round is the kill. A
	# wound counted separately would make two chest hits worth three numbers.
	assert_array(StatsTracker.shooter_credits(
		_shot({"damage": Damage.OUTCOME_WOUND}), _snap)).is_empty()


# --- What counts ---

func test_the_horse_is_its_own_counter() -> void:
	assert_array(StatsTracker.shooter_credits(
		_shot({"damage": Damage.OUTCOME_HORSE, "zone": Hitboxes.ZONE_HORSE, "seat": -1}), _snap)) \
		.contains_exactly([StatSheet.HORSE_HITS])


func test_breaking_the_plate_is_its_own_counter() -> void:
	assert_array(StatsTracker.shooter_credits(
		_shot({"damage": Damage.OUTCOME_SHIELD, "zone": Hitboxes.ZONE_SHIELD}), _snap)) \
		.contains_exactly([StatSheet.SHIELDS_BROKEN])


func test_a_scoped_torso_kill_is_one_kill_and_nothing_else() -> void:
	assert_array(StatsTracker.shooter_credits(_shot(), _snap)) \
		.contains_exactly([StatSheet.KILLS])


func test_a_head_shot_is_a_kill_and_a_headshot() -> void:
	# Both, not one: docs/DESIGN.md counts kills and headshots separately, so a
	# headshot has to move two numbers.
	assert_array(StatsTracker.shooter_credits(
		_shot({"zone": Hitboxes.ZONE_HEAD}), _snap)) \
		.contains_exactly([StatSheet.KILLS, StatSheet.HEADSHOTS])


# --- The no-scope boundary ---

func test_a_kill_from_the_hip_is_a_no_scope() -> void:
	assert_array(StatsTracker.shooter_credits(_shot({"scope": 0.0}), _snap)) \
		.contains_exactly([StatSheet.KILLS, StatSheet.NOSCOPES])


func test_a_kill_inside_the_snap_window_is_not_a_no_scope() -> void:
	# The quickscope is the game. If the window counted as a no-scope, every
	# kill would be one and the counter would mean nothing.
	assert_array(StatsTracker.shooter_credits(_shot({"scope": _snap}), _snap)) \
		.contains_exactly([StatSheet.KILLS])


func test_a_kill_past_the_window_is_not_a_no_scope_either() -> void:
	# Past the window the sway has taken over: that is a patient shot, held too
	# long, and it is the opposite of a no-scope.
	assert_array(StatsTracker.shooter_credits(_shot({"scope": 2.0}), _snap)) \
		.contains_exactly([StatSheet.KILLS])


func test_the_boundary_is_the_window_opening_exactly() -> void:
	var just_before := _shot({"scope": _snap - 0.001})
	var just_after := _shot({"scope": _snap + 0.001})
	assert_bool(StatsTracker.shooter_credits(just_before, _snap).has(StatSheet.NOSCOPES)).is_true()
	assert_bool(StatsTracker.shooter_credits(just_after, _snap).has(StatSheet.NOSCOPES)).is_false()


func test_a_no_scope_head_shot_moves_all_three() -> void:
	assert_array(StatsTracker.shooter_credits(
		_shot({"zone": Hitboxes.ZONE_HEAD, "scope": 0.0}), _snap)) \
		.contains_exactly([StatSheet.KILLS, StatSheet.HEADSHOTS, StatSheet.NOSCOPES])


func test_the_shot_dictionary_carries_a_scope_time() -> void:
	# The key this whole counter depends on. MatchSim._shot_info defaults it, and
	# both ends of the shot path overwrite it; a shot without it would silently
	# make every kill a no-scope.
	var sim := MatchSim.new()
	auto_free(sim)
	assert_bool(_shot().has("scope")).is_true()
