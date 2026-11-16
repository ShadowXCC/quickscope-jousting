extends GdUnitTestSuite
## The herald: precedence, and what a kill is called.
##
## [b]The precedence is the part with a bug in its past.[/b] Until M11 every
## announcement was a [method Hud.say] beside whatever signal had fired, so two
## landing on the same tick meant the second one won - and the second one is
## usually the quiet one. A round chambering is scheduled by distance and a kill
## happens when it happens; they collide often.

var _lines: Array[String] = []
var _stings: Array[String] = []
var _herald: Herald


func before_test() -> void:
	_lines = []
	_stings = []
	_herald = auto_free(Herald.new())
	_herald.announced.connect(func(line: String, sting: StringName, _w: int) -> void:
		_lines.append(line)
		_stings.append(String(sting)))


# --- Precedence ---

func test_a_chambered_round_does_not_wipe_out_a_kill() -> void:
	_herald.say("A KILL", SoundBank.STING_KILL, Herald.Weight.KILL)
	_herald.say("CHAMBERED", &"", Herald.Weight.CHATTER)
	assert_array(_lines).is_equal(["A KILL"])


func test_the_match_being_decided_outranks_everything() -> void:
	_herald.say("A KILL", SoundBank.STING_KILL, Herald.Weight.KILL)
	_herald.say("THE MATCH IS YOURS", SoundBank.FANFARE, Herald.Weight.MATCH)
	assert_array(_lines).is_equal(["A KILL", "THE MATCH IS YOURS"])


func test_equal_weight_lets_the_newer_line_through() -> void:
	# Two wounds in a pass are two things worth saying, and the second is the
	# one that is still true.
	_herald.say("A GRAZE", &"", Herald.Weight.STRIKE)
	_herald.say("A WOUND ON THEM", &"", Herald.Weight.STRIKE)
	assert_array(_lines).is_equal(["A GRAZE", "A WOUND ON THEM"])


func test_a_quiet_line_gets_through_once_the_loud_one_has_had_its_moment() -> void:
	_herald.say("A KILL", SoundBank.STING_KILL, Herald.Weight.KILL)
	# Past the hold, which is what the HUD is fading over anyway.
	_herald._process(Herald.HOLD + 0.1)
	_herald.say("CHAMBERED", &"", Herald.Weight.CHATTER)
	assert_array(_lines).is_equal(["A KILL", "CHAMBERED"])


func test_the_horn_goes_with_the_line_and_not_without_it() -> void:
	_herald.say("ROUND TO YOU", SoundBank.HORN_DOUBLE, Herald.Weight.ROUND)
	_herald.say("CHAMBERED", &"", Herald.Weight.CHATTER)
	assert_array(_stings).is_equal([String(SoundBank.HORN_DOUBLE)])


# --- What a kill is called ---

func _shot(scope: float, zone: int, metres: float) -> Dictionary:
	return {"scope": scope, "zone": zone, "range": metres}


func test_a_shot_from_the_hip_is_a_no_scope() -> void:
	var tuning := RifleTuning.new()
	assert_str(Herald.kill_line(_shot(0.0, Hitboxes.ZONE_HEAD, 220.0), tuning, false, false)) \
		.is_equal("NO-SCOPE · 220 m")


func test_a_shot_inside_the_snap_window_is_a_quickscope() -> void:
	# The window docs/DESIGN.md sets: 180 to 280 ms into the scope-in. This is
	# the thing the whole game is named after, so the herald says so even over
	# a headshot.
	var tuning := RifleTuning.new()
	var middle := (tuning.snap_start_seconds() + tuning.snap_end_seconds()) * 0.5
	assert_str(Herald.kill_line(_shot(middle, Hitboxes.ZONE_HEAD, 311.0), tuning, false, false)) \
		.is_equal("QUICKSCOPE · 311 m")


func test_a_held_scope_to_the_head_is_a_headshot() -> void:
	var tuning := RifleTuning.new()
	var late := tuning.snap_end_seconds() + 1.0
	assert_str(Herald.kill_line(_shot(late, Hitboxes.ZONE_HEAD, 480.0), tuning, false, false)) \
		.is_equal("HEADSHOT · 480 m")


func test_anything_else_is_just_a_kill() -> void:
	var tuning := RifleTuning.new()
	var late := tuning.snap_end_seconds() + 1.0
	assert_str(Herald.kill_line(_shot(late, Hitboxes.ZONE_TORSO, 96.0), tuning, false, false)) \
		.is_equal("A KILL · 96 m")


func test_first_blood_is_called_once_and_a_double_after_that() -> void:
	var tuning := RifleTuning.new()
	assert_str(Herald.kill_line(_shot(0.0, Hitboxes.ZONE_HEAD, 100.0), tuning, true, false)) \
		.ends_with("FIRST BLOOD")
	assert_str(Herald.kill_line(_shot(0.0, Hitboxes.ZONE_HEAD, 100.0), tuning, false, true)) \
		.ends_with("DOUBLE")
	# Never both: the first kill of a match cannot also be the second of a pass.
	assert_str(Herald.kill_line(_shot(0.0, Hitboxes.ZONE_HEAD, 100.0), tuning, true, true)) \
		.not_contains("DOUBLE")


func test_the_range_is_always_named() -> void:
	var tuning := RifleTuning.new()
	for metres: float in [0.0, 96.0, 311.4, 500.0]:
		assert_str(Herald.kill_line(_shot(0.0, Hitboxes.ZONE_TORSO, metres), tuning,
			false, false)).contains("%.0f m" % metres)


func test_a_long_road_stop_is_called_for_what_it_is() -> void:
	# M21 (docs/UI_FLOW.md §4.12): the stop's call, then the knight call follows.
	assert_str(Herald.road_line("road_block", "SER N0SC0PE", "")).is_equal("SER N0SC0PE BLOCKS THE ROAD")
	assert_str(Herald.road_line("road_offer", "SER N0SC0PE", "")).is_equal("SER N0SC0PE ACCEPTS")
	assert_str(Herald.road_line("road_gate", "SER N0SC0PE", "Ashvale")) \
		.is_equal("THE GATE OF ASHVALE — SER N0SC0PE")
	assert_str(Herald.road_line("road_capital", "SER N0SC0PE", "")) \
		.is_equal("THE KING'S CHAMPION — SER N0SC0PE")
	assert_str(Herald.road_line("road_rival", "SER N0SC0PE", "")).is_equal("SER N0SC0PE AGAIN")
	# A call the rules carry from a tourney is not a road's.
	assert_bool(MatchRules.ROAD_CALLS.has("sf")).is_false()
