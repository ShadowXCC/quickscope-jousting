extends GdUnitTestSuite
## The hour and the weather (M18), as arithmetic: the clock, the sun across the lane, the weather
## laid over the sky, the capped fog, the endless seam's blends, and the lightning schedule every
## peer and every killcam agrees on. The pictures are tools/weather_shots.sh and the 500 m read is
## tools/weather_check.sh; this is the numbers under both.

const RATE := 60


# --- The clock ---------------------------------------------------------------------

## Noon in clear weather is M17's noon, number for number: a match at noon looks as it did.
func test_noon_in_clear_weather_is_the_noon_m17_shipped() -> void:
	var noon := Atmosphere.at(12.0, &"clear")
	assert_float(noon.pitch).is_equal_approx(-48.0, 0.001)
	assert_float(noon.yaw).is_equal_approx(38.0, 0.001)
	assert_float(noon.energy).is_equal_approx(1.1, 0.001)
	assert_object(noon.top).is_equal(Atmosphere.NOON_TOP)
	assert_object(noon.horizon).is_equal(Atmosphere.NOON_HORIZON)
	assert_object(noon.below).is_equal(Atmosphere.NOON_BELOW)
	assert_object(noon.ambient).is_equal(Atmosphere.NOON_AMBIENT)
	assert_float(noon.fog_density).is_equal(Atmosphere.FOG_BASE)
	assert_float(noon.cloud_cover).is_equal_approx(0.38, 0.001)
	assert_float(noon.torches).is_equal(0.0)
	assert_float(noon.glow).is_equal(0.0)


## The low sun sits across the lane (decided at planning): the lane runs along z, so at dawn and
## dusk the sun is nearly due x - on opposite sides - and low.
func test_the_low_sun_sits_across_the_lane() -> void:
	var dawn := Atmosphere.at(WorldPick.HOURS[&"dawn"]).toward_light()
	var dusk := Atmosphere.at(WorldPick.HOURS[&"dusk"]).toward_light()
	for sun: Vector3 in [dawn, dusk]:
		var flat := Vector2(sun.x, sun.z)
		assert_float(absf(sun.x) / flat.length()).override_failure_message(
			"the low sun is %.0f° off the cross-lane line" % rad_to_deg(acos(absf(sun.x) / flat.length()))) \
			.is_greater(cos(deg_to_rad(15.0)))
		assert_float(rad_to_deg(asin(sun.y))).is_between(3.0, 12.0)
	assert_float(signf(dawn.x)).is_not_equal(signf(dusk.x))


func test_night_is_moonlit_with_its_torches_and_banners_lit() -> void:
	var night := Atmosphere.at(WorldPick.HOURS[&"night"])
	assert_float(night.moon).is_equal(1.0)
	assert_float(night.sun_disc).is_equal(0.0)
	assert_float(night.moon_disc).is_greater(0.9)
	assert_float(night.stars).is_greater(0.5)
	assert_float(night.glow).is_equal(1.0)
	assert_float(night.torches).is_equal(1.0)
	# Bright and moonlit, not dark: a real light, and a fill that shows the field.
	assert_float(night.energy).is_greater(0.3)
	assert_float(night.ambient_energy).is_greater(0.4)
	# The moon stands across the lane too.
	var moon := night.toward_light()
	assert_float(absf(moon.x)).is_greater(absf(moon.z))


## Torches burn at dawn, dusk, night and in storms (decided at planning), and not on a fair noon.
func test_the_torches_burn_when_they_should() -> void:
	for time: StringName in WorldPick.TIMES:
		for weather: StringName in WorldPick.WEATHERS:
			var atm := Atmosphere.at(WorldPick.HOURS[time], weather)
			var want := time != &"noon" or weather == &"storm"
			assert_bool(atm.torches > 0.5).override_failure_message(
				"%s at %s: torches %.2f" % [weather, time, atm.torches]).is_equal(want)


## A continuous clock (the endless seam): nothing jumps from one minute to the next, midnight
## included, and the sun hands over to the moon only while the light is nearly out.
func test_the_clock_is_continuous_and_hands_over_in_the_dark() -> void:
	var last := Atmosphere.at(0.0)
	var h := 0.05
	while h <= 24.0001:
		var atm := Atmosphere.at(h)
		assert_float(absf(atm.energy - last.energy)).override_failure_message(
			"the light jumps at %.2fh" % h).is_less(0.05)
		assert_float(absf(atm.ambient_energy - last.ambient_energy)).is_less(0.05)
		assert_float(_gap(atm.horizon, last.horizon)).override_failure_message(
			"the horizon jumps at %.2fh" % h).is_less(0.06)
		assert_float(_gap(atm.top, last.top)).is_less(0.06)
		if atm.moon > 0.05 and atm.moon < 0.95:
			assert_float(atm.energy).override_failure_message(
				"the sun becomes the moon at %.2fh with the light at %.2f" % [h, atm.energy]).is_less(0.35)
		last = atm
		h += 0.05


func _gap(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


# --- The weather over it --------------------------------------------------------------

## A little, and capped (decided at Start M18): every weather thickens the fog, none past the cap.
func test_the_fog_thickens_a_little_and_never_past_the_cap() -> void:
	for time: StringName in WorldPick.TIMES:
		for weather: StringName in WorldPick.WEATHERS:
			for intensity: float in [0.0, 0.35, 0.65, 1.0]:
				var atm := Atmosphere.at(WorldPick.HOURS[time], weather, intensity)
				assert_float(atm.fog_density).is_between(Atmosphere.FOG_BASE, Atmosphere.FOG_CAP)
				if weather != &"clear" and intensity > 0.0:
					assert_float(atm.fog_density).is_greater(Atmosphere.FOG_BASE)


func test_each_weather_does_what_it_says() -> void:
	var rain := Atmosphere.at(12.0, &"rain", 0.65)
	assert_float(rain.wet).is_equal(1.0)
	assert_float(rain.snow).is_equal(0.0)
	assert_bool(rain.snowing).is_false()
	assert_float(rain.precipitation).is_equal_approx(0.65, 0.001)
	assert_bool(rain.lightning).is_false()
	var snow := Atmosphere.at(12.0, &"snow", 1.0)
	assert_float(snow.snow).is_equal(1.0)
	assert_bool(snow.snowing).is_true()
	assert_float(snow.wet).is_equal(0.0)
	var storm := Atmosphere.at(12.0, &"storm", 0.35)
	assert_bool(storm.lightning).is_true()
	assert_float(storm.wind).is_greater(rain.wind)
	assert_float(storm.energy).is_less(rain.energy)
	var clear := Atmosphere.at(12.0, &"clear")
	assert_float(clear.precipitation).is_equal(0.0)
	assert_bool(clear.lightning).is_false()
	# Cloud closes the sky, and it is heaviest in a storm.
	assert_float(rain.cloud_cover).is_greater(clear.cloud_cover)
	assert_float(storm.cloud_cover).is_greater(rain.cloud_cover)
	assert_float(rain.sun_disc).is_less(clear.sun_disc)


func test_heavier_falls_harder() -> void:
	for weather: StringName in [&"rain", &"snow", &"storm"]:
		var light := Atmosphere.at(12.0, weather, 0.35)
		var heavy := Atmosphere.at(12.0, weather, 1.0)
		assert_float(heavy.precipitation).is_greater(light.precipitation)
		assert_float(heavy.fog_density).is_greater_equal(light.fog_density)


# --- The endless seam: transitions ------------------------------------------------------

func test_a_blend_runs_from_one_end_to_the_other() -> void:
	var a := Atmosphere.at(12.0, &"clear")
	var b := Atmosphere.at(18.5, &"storm", 1.0)
	var start := Atmosphere.blend(a, b, 0.0)
	var end := Atmosphere.blend(a, b, 1.0)
	assert_float(start.energy).is_equal_approx(a.energy, 0.0001)
	assert_float(end.energy).is_equal_approx(b.energy, 0.0001)
	assert_float(end.fog_density).is_equal_approx(b.fog_density, 0.000001)
	assert_bool(start.lightning).is_false()
	assert_bool(end.lightning).is_true()
	var mid := Atmosphere.blend(a, b, 0.5)
	assert_float(mid.cloud_cover).is_between(a.cloud_cover, b.cloud_cover)
	assert_float(mid.wind).is_between(a.wind, b.wind)


func test_a_day_rolling_past_midnight_goes_forward() -> void:
	var late := Atmosphere.at(23.0)
	var early := Atmosphere.at(1.0)
	var mid := Atmosphere.blend(late, early, 0.5)
	assert_float(mid.hour).is_equal_approx(0.0, 0.001)


# --- The roll -------------------------------------------------------------------------

func test_the_intensity_is_rolled_and_travels() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var seen := {}
	for _i in 200:
		var pick := WorldPick.resolve(WorldPick.RANDOM, WorldPick.RANDOM, &"rain", WorldPick.RANDOM, rng)
		assert_bool(WorldPick.INTENSITIES.has(pick.intensity)).is_true()
		seen[pick.intensity] = true
		var back := WorldPick.from_dict(pick.to_dict())
		assert_float(back.intensity).is_equal(pick.intensity)
		assert_bool(back.equals(pick)).is_true()
	assert_int(seen.size()).is_equal(WorldPick.INTENSITIES.size())
	assert_float(WorldPick.from_dict({"intensity": 9.0}).intensity).is_equal(1.0)
	assert_float(WorldPick.from_dict({"intensity": "rain"}).intensity).is_between(0.0, 1.0)
	assert_float(WorldPick.from_dict({}).intensity).is_equal(WorldPick.INTENSITY_DEFAULT)


## The intensity is rolled after everything M17 rolled, so the same seed gives the same world.
func test_the_intensity_rolls_last() -> void:
	var a := RandomNumberGenerator.new()
	a.seed = 5
	var pick := WorldPick.resolve(WorldPick.RANDOM, WorldPick.RANDOM, WorldPick.RANDOM, WorldPick.RANDOM, a)
	var b := RandomNumberGenerator.new()
	b.seed = 5
	var landscape := WorldPick._one_of(WorldPick.RANDOM, WorldPick.LANDSCAPES, {}, b)
	assert_str(String(pick.landscape)).is_equal(String(landscape))


func test_the_conditions_read_short_and_plain() -> void:
	var pick := WorldPick.new()
	pick.weather = &"storm"
	pick.hour = WorldPick.HOURS[&"night"]
	assert_str(pick.conditions()).is_equal("Storm, night")
	assert_str(Discord._mode_line("practice", 1, "Knight bots", pick.conditions())) \
		.is_equal("Practice 1v1 · Knight bots · Storm, night")
	assert_str(Discord._mode_line("online", 2, "", "Clear, noon")).is_equal("Online 2v2 · Clear, noon")


# --- Lightning ---------------------------------------------------------------------------

## Keyed to the seed and the tick and nothing else: the same seed is the same storm, twice.
func test_the_schedule_is_a_function_of_the_seed() -> void:
	assert_str(Lightning.digest(1234, 40, RATE)).is_equal(Lightning.digest(1234, 40, RATE))
	assert_str(Lightning.digest(1234, 40, RATE)).is_not_equal(Lightning.digest(1235, 40, RATE))
	for index in 20:
		var a := Lightning.strike(77, index, RATE)
		var b := Lightning.strike(77, index, RATE)
		assert_int(a.tick).is_equal(b.tick)
		assert_str(a.describe()).is_equal(b.describe())


## Every 20 to 40 seconds (decided at Start M18): never closer, never further apart.
func test_strikes_come_every_twenty_to_forty_seconds() -> void:
	for seed_value: int in [1, 42, 9001, 123456789]:
		var last := Lightning.strike(seed_value, 0, RATE)
		for index in range(1, 400):
			var s := Lightning.strike(seed_value, index, RATE)
			var gap := float(s.tick - last.tick) / float(RATE)
			assert_float(gap).override_failure_message("a gap of %.1f s" % gap).is_between(20.0, 40.0)
			last = s


func test_the_kinds_come_in_their_shares() -> void:
	var counts := {Lightning.Kind.SHEET: 0, Lightning.Kind.FAR: 0, Lightning.Kind.NEAR: 0}
	var n := 3000
	for index in n:
		counts[Lightning.strike(31337, index, RATE).kind] += 1
	assert_float(float(counts[Lightning.Kind.SHEET]) / n).is_between(Lightning.SHEET_SHARE - 0.04,
		Lightning.SHEET_SHARE + 0.04)
	assert_float(float(counts[Lightning.Kind.NEAR]) / n).is_between(Lightning.NEAR_SHARE - 0.04,
		Lightning.NEAR_SHARE + 0.04)


## Asking a window of ticks is the same as walking every slot: what a killcam replays is what was
## there live.
func test_a_window_finds_exactly_the_strikes_in_it() -> void:
	var seed_value := 2024
	var all: Array[int] = []
	for index in 60:
		all.append(Lightning.strike(seed_value, index, RATE).tick)
	for window: Array in [[0, 1800], [1234, 9876], [30000, 30500], [50000, 52000]]:
		var want := all.filter(func(t: int) -> bool: return t >= window[0] and t <= window[1])
		var got: Array = Lightning.between(seed_value, window[0], window[1], RATE).map(
			func(s: Lightning.Strike) -> int: return s.tick)
		assert_array(got).is_equal(want)
	for s in Lightning.between(seed_value, 0, 60000, RATE):
		assert_int(Lightning.latest(seed_value, s.tick, RATE).index).is_equal(s.index)
		assert_int(Lightning.latest(seed_value, s.tick + 60, RATE).index).is_equal(s.index)


## The flash: bright on the strike, a restrike, dark again within a second. Softened by reduced
## flashing into a swell that never passes a quarter and has no second peak.
func test_the_flash_and_its_softened_form() -> void:
	var s := Lightning.strike(555, 3, RATE)
	assert_float(Lightning.flash_at(555, s.tick, RATE)).is_greater(0.4)
	assert_float(Lightning.flash_at(555, s.tick - 1, RATE)).is_less(0.05)
	assert_float(Lightning.flash_at(555, s.tick + RATE, RATE)).is_equal(0.0)
	var restrike := roundi(Lightning.RESTRIKE_AT * RATE) + 1
	assert_float(Lightning.flash_at(555, s.tick + restrike, RATE)).is_greater(
		Lightning.flash_at(555, s.tick + restrike - 3, RATE))
	var peak := 0.0
	var rising := true
	var last := 0.0
	for k in RATE * 2:
		var soft := Lightning.flash_at(555, s.tick + k, RATE, true)
		assert_float(soft).is_less_equal(0.25)
		if not rising:
			assert_float(soft).override_failure_message("the soft glow flickers").is_less_equal(last + 0.0001)
		if soft < last - 0.0001:
			rising = false
		peak = maxf(peak, soft)
		last = soft
	assert_float(peak).is_greater(0.05)
