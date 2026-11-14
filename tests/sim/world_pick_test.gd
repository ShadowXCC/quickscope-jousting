extends GdUnitTestSuite
## The world a match is ridden in (M17): the roll, the rules that ask for it, the landscapes it is
## built from and the plan that places it. The pictures are tools/world_shots.sh and the edges are
## tools/world_check.sh; this is the arithmetic.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")


func _rng(seed_value: int = 77) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


# --- The roll ----------------------------------------------------------------------

func test_a_pinned_row_is_what_rolls() -> void:
	var rng := _rng()
	for _i in 50:
		var pick := WorldPick.resolve(&"moor", &"bowl", &"snow", &"dusk", rng)
		assert_str(String(pick.landscape)).is_equal("moor")
		assert_str(String(pick.terrain)).is_equal("bowl")
		assert_str(String(pick.weather)).is_equal("snow")
		assert_str(String(pick.time_key())).is_equal("dusk")


func test_a_key_nobody_knows_rolls_as_random() -> void:
	var pick := WorldPick.resolve(&"atlantis", &"cliffs", &"hail", &"teatime", _rng())
	assert_bool(WorldPick.LANDSCAPES.has(pick.landscape)).is_true()
	assert_bool(WorldPick.TERRAINS.has(pick.terrain)).is_true()
	assert_bool(WorldPick.WEATHERS.has(pick.weather)).is_true()
	assert_bool(WorldPick.TIMES.has(pick.time_key())).is_true()


## The odds settled at planning: Clear 40, Rain 25, Snow 20, Storm 15; Noon 40, the others 20;
## landscapes and terrains equal.
func test_the_odds_are_the_ones_decided() -> void:
	var rng := _rng(4242)
	var weather := {}
	var times := {}
	var lands := {}
	var n := 20000
	for _i in n:
		var pick := WorldPick.resolve(WorldPick.RANDOM, WorldPick.RANDOM, WorldPick.RANDOM,
			WorldPick.RANDOM, rng)
		weather[pick.weather] = int(weather.get(pick.weather, 0)) + 1
		times[pick.time_key()] = int(times.get(pick.time_key(), 0)) + 1
		lands[pick.landscape] = int(lands.get(pick.landscape, 0)) + 1
	for key: StringName in WorldPick.WEATHER_ODDS:
		assert_float(float(weather.get(key, 0)) / n * 100.0) \
			.is_equal_approx(float(WorldPick.WEATHER_ODDS[key]), 2.0)
	for key: StringName in WorldPick.TIME_ODDS:
		assert_float(float(times.get(key, 0)) / n * 100.0) \
			.is_equal_approx(float(WorldPick.TIME_ODDS[key]), 2.0)
	for key: StringName in WorldPick.LANDSCAPES:
		assert_float(float(lands.get(key, 0)) / n * 100.0).is_equal_approx(25.0, 2.0)


func test_every_roll_gets_a_seed_of_its_own() -> void:
	var rng := _rng()
	var seen := {}
	for _i in 200:
		var pick := WorldPick.resolve(WorldPick.RANDOM, WorldPick.RANDOM, WorldPick.RANDOM,
			WorldPick.RANDOM, rng)
		assert_int(pick.seed).is_not_equal(0)
		seen[pick.seed] = true
	assert_int(seen.size()).is_greater(195)


func test_a_pick_survives_the_wire() -> void:
	var pick := WorldPick.resolve(&"forest", &"plain", &"rain", &"night", _rng(), 99)
	var back := WorldPick.from_dict(pick.to_dict())
	assert_bool(back.equals(pick)).is_true()
	assert_int(back.seed).is_equal(99)


## Checked rather than trusted, as the rules are: a key this build cannot draw falls back to the
## default world's.
func test_a_bad_pick_from_the_wire_draws_the_default() -> void:
	var back := WorldPick.from_dict({"seed": 5, "landscape": "lava", "terrain": 7, "weather": "",
		"hour": INF})
	var plain := WorldPick.default_pick()
	assert_str(String(back.landscape)).is_equal(String(plain.landscape))
	assert_str(String(back.terrain)).is_equal(String(plain.terrain))
	assert_str(String(back.weather)).is_equal(String(plain.weather))
	assert_float(back.hour).is_equal(12.0)


func test_the_clock_names_its_stops() -> void:
	var pick := WorldPick.new()
	for pair: Array in [[6.5, "dawn"], [12.0, "noon"], [18.5, "dusk"], [23.0, "night"], [1.0, "night"],
			[14.0, "noon"]]:
		pick.hour = pair[0] as float
		assert_str(String(pick.time_key())).is_equal(pair[1] as String)


func test_named_short_and_plain() -> void:
	var pick := WorldPick.resolve(&"valley", &"hills", &"storm", &"night", _rng())
	assert_str(pick.describe()).is_equal("Valley · Hills · Storm · Night")


func test_pinning_a_row_keeps_what_the_others_rolled() -> void:
	var rng := _rng()
	var rules := MatchRules.new()
	var first := WorldPick.satisfying(rules, null, rng)
	rules.landscape = "moor"
	var second := WorldPick.satisfying(rules, first, rng)
	assert_str(String(second.landscape)).is_equal("moor")
	assert_str(String(second.terrain)).is_equal(String(first.terrain))
	assert_int(second.seed).is_equal(first.seed)
	assert_bool(second.fits(rules)).is_true()
	rules.terrain = "bowl"
	assert_bool(second.fits(rules)).is_equal(first.terrain == &"bowl")


# --- The rules ---------------------------------------------------------------------

func test_the_world_rows_start_random_and_stay_out_of_the_dictionary() -> void:
	var rules := MatchRules.new()
	for key: String in [rules.landscape, rules.terrain, rules.weather, rules.time_of_day]:
		assert_str(key).is_equal("random")
	var d := rules.to_dict()
	for key: String in ["landscape", "terrain", "weather", "time"]:
		assert_bool(d.has(key)).is_false()


func test_pinned_rows_travel_and_unknown_ones_ride_random() -> void:
	var rules := MatchRules.new()
	rules.landscape = "valley"
	rules.time_of_day = "dawn"
	var back := MatchRules.from_dict(rules.to_dict())
	assert_str(back.landscape).is_equal("valley")
	assert_str(back.time_of_day).is_equal("dawn")
	assert_str(back.terrain).is_equal("random")
	var bad := MatchRules.from_dict({"landscape": "moon", "weather": "hail"})
	assert_str(bad.landscape).is_equal("random")
	assert_str(bad.weather).is_equal("random")


func test_the_yard_rides_in_fair_weather() -> void:
	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 1, "dummy", true, true).in_fair_weather()
	assert_str(rules.weather).is_equal("clear")
	assert_str(rules.time_of_day).is_equal("noon")
	assert_str(rules.landscape).is_equal("random")
	assert_str(rules.describe()).contains("Clear · Noon")


func test_a_custom_page_saved_before_the_world_rides_in_fair_weather() -> void:
	var prefs := MenuPrefs.new()
	assert_str(prefs.custom().weather).is_equal("clear")
	prefs.custom_rules = MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 5, 1, "knight").to_dict()
	assert_str(prefs.custom().time_of_day).is_equal("noon")
	var night := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 5, 1, "knight")
	night.time_of_day = "night"
	prefs.custom_rules = night.to_dict()
	assert_str(prefs.custom().time_of_day).is_equal("night")


# --- The landscapes ------------------------------------------------------------------

func test_every_landscape_has_its_preset() -> void:
	for key: StringName in WorldPick.LANDSCAPES:
		var params := LandscapeParams.preset(key)
		assert_str(String(params.key)).is_equal(String(key))
		assert_bool(params.hero_weights.is_empty()).is_false()
		assert_bool(params.landmark_weights.is_empty()).is_false()


func test_a_blend_runs_from_one_landscape_to_the_other() -> void:
	var a := LandscapeParams.preset(&"countryside")
	var b := LandscapeParams.preset(&"valley")
	var start := LandscapeParams.blend(a, b, 0.0)
	var end := LandscapeParams.blend(a, b, 1.0)
	var mid := LandscapeParams.blend(a, b, 0.5)
	assert_bool(start.turf.is_equal_approx(a.turf)).is_true()
	assert_bool(end.turf.is_equal_approx(b.turf)).is_true()
	assert_float(mid.pine_share).is_equal_approx((a.pine_share + b.pine_share) * 0.5, 0.0001)
	assert_float(mid.hill_scale).is_equal_approx((a.hill_scale + b.hill_scale) * 0.5, 0.0001)
	# A landmark only one side has fades rather than vanishing at the midpoint.
	assert_float(float(mid.landmark_weights.get("windmill", 0.0))).is_greater(0.0)
	assert_float(float(mid.landmark_weights.get("windmill", 0.0))) \
		.is_less(float(a.landmark_weights.get("windmill", 0.0)))


# --- The plan --------------------------------------------------------------------------

func test_one_seed_builds_one_world_and_another_does_not() -> void:
	var pick := WorldPick.resolve(&"forest", &"hills", &"clear", &"noon", _rng(), 31337)
	var a := WorldPlan.of(pick, LAYOUT)
	var b := WorldPlan.of(pick.copy(), LAYOUT)
	assert_str(a.digest()).is_equal(b.digest())
	var other := pick.copy()
	other.seed = 31338
	assert_str(WorldPlan.of(other, LAYOUT).digest()).is_not_equal(a.digest())


func test_the_field_is_flat_and_is_the_solid_ground() -> void:
	for terrain: StringName in WorldPick.TERRAINS:
		var plan := WorldPlan.of(WorldPick.resolve(&"valley", terrain, &"clear", &"noon", _rng()), LAYOUT)
		var f := plan.field_half
		for x in [-f.x, 0.0, f.x]:
			for z in [-f.y, 0.0, f.y]:
				assert_float(plan.height_at(x, z)).is_equal(0.0)
	var ground := StaticWorld.build_boxes(LAYOUT)[0]
	assert_str(String(ground.id)).is_equal(String(StaticWorld.ID_GROUND))
	assert_vector(Vector2(ground.half.x, ground.half.z)).is_equal(WorldPlan.field_of(LAYOUT))


func test_a_match_has_no_road_and_the_endless_mode_does() -> void:
	var pick := WorldPick.resolve(&"countryside", &"hills", &"clear", &"noon", _rng(), 4242)
	assert_int(WorldPlan.of(pick, LAYOUT).road.size()).is_equal(0)
	var road := WorldPlan.of(pick, LAYOUT, true).road
	assert_int(road.size()).is_greater(10)
	assert_float(road[0].z).is_equal_approx(-WorldPlan.LAND_REACH, 1.0)
	assert_float(road[road.size() - 1].z).is_less_equal(WorldPlan.LAND_REACH)
