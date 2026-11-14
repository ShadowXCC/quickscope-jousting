extends GdUnitTestSuite
## What a match sounds like in each weather and hour (M18): the beds under it, and the new sounds
## in the bank. The cue log of a real match is tools/weather_check.sh's; this is the table.


func _pick(weather: StringName, time: StringName, intensity := 0.65) -> WorldPick:
	var pick := WorldPick.new()
	pick.weather = weather
	pick.hour = WorldPick.HOURS[time]
	pick.intensity = intensity
	return pick


func _ids(pick: WorldPick) -> Array:
	return ArenaAudio.beds_for(pick).map(func(pair: Array) -> StringName: return pair[0])


func test_no_world_is_the_wind_and_the_gallery() -> void:
	assert_array(_ids(null)).contains_exactly([SoundBank.WIND, SoundBank.CROWD])


func test_each_weather_brings_its_bed() -> void:
	assert_array(_ids(_pick(&"rain", &"noon"))).contains([SoundBank.RAIN, SoundBank.WIND])
	assert_array(_ids(_pick(&"storm", &"noon"))).contains([SoundBank.STORM, SoundBank.WIND])
	# The snow's hush stands in for the wind, and the gallery is quieter.
	var snow := ArenaAudio.beds_for(_pick(&"snow", &"noon"))
	var ids := snow.map(func(pair: Array) -> StringName: return pair[0])
	assert_array(ids).contains([SoundBank.HUSH])
	assert_array(ids).not_contains([SoundBank.WIND])
	for pair: Array in snow:
		if pair[0] == SoundBank.CROWD:
			assert_float(pair[1] as float).is_less(ArenaAudio.CROWD_DB)


func test_the_hour_brings_its_creatures_and_the_torches() -> void:
	assert_array(_ids(_pick(&"clear", &"dawn"))).contains([SoundBank.BIRDS, SoundBank.TORCH])
	assert_array(_ids(_pick(&"clear", &"noon"))).contains([SoundBank.BIRDS])
	assert_array(_ids(_pick(&"clear", &"noon"))).not_contains([SoundBank.TORCH, SoundBank.CRICKETS])
	assert_array(_ids(_pick(&"clear", &"night"))).contains([SoundBank.CRICKETS, SoundBank.TORCH])
	assert_array(_ids(_pick(&"snow", &"night"))).not_contains([SoundBank.CRICKETS])
	assert_array(_ids(_pick(&"storm", &"noon"))).contains([SoundBank.TORCH])
	assert_array(_ids(_pick(&"rain", &"dawn"))).not_contains([SoundBank.BIRDS])


func test_every_bed_loops_and_is_in_the_build() -> void:
	for weather: StringName in WorldPick.WEATHERS:
		for time: StringName in WorldPick.TIMES:
			for pair: Array in ArenaAudio.beds_for(_pick(weather, time)):
				assert_bool(SoundBank.LOOPING.has(pair[0])).override_failure_message(
					"%s does not loop" % pair[0]).is_true()
				assert_bool(SoundBank.every().has(pair[0])).is_true()
	for id: StringName in [SoundBank.THUNDER_CLAP, SoundBank.THUNDER_ROLL, SoundBank.OWL]:
		assert_bool(SoundBank.every().has(id)).is_true()
		assert_bool(SoundBank.LOOPING.has(id)).is_false()


## Thunder five kilometres off is still heard, and late: the sound crosses the distance first.
func test_far_thunder_is_heard_and_late() -> void:
	var heard := SoundField.hear(Vector3(0.0, 0.0, 5000.0), Transform3D.IDENTITY,
		SoundBank.carry(SoundBank.THUNDER_ROLL))
	assert_bool(heard.audible).is_true()
	assert_float(heard.delay).is_equal_approx(5000.0 / SoundField.SPEED_OF_SOUND, 0.01)


func test_the_weather_settings_travel_and_are_clamped() -> void:
	var s := GameSettings.new()
	assert_int(s.weather_effects).is_equal(GameSettings.WeatherEffects.FULL)
	assert_bool(s.torch_shadows).is_true()
	s.weather_effects = GameSettings.WeatherEffects.REDUCED
	s.torch_shadows = false
	var back := GameSettings.from_dict(s.to_dict())
	assert_int(back.weather_effects).is_equal(GameSettings.WeatherEffects.REDUCED)
	assert_bool(back.torch_shadows).is_false()
	s.weather_effects = 40
	assert_int(s.weather_effects).is_equal(GameSettings.WeatherEffects.OFF)
	assert_bool((GameSettings.GROUPS["Display"] as Array).has("weather_effects")).is_true()
	assert_bool((GameSettings.GROUPS["Display"] as Array).has("torch_shadows")).is_true()
	# A file from before M18 loads with both at how they ship.
	var old := GameSettings.from_dict({"quality": GameSettings.Quality.LOW})
	assert_int(old.weather_effects).is_equal(GameSettings.WeatherEffects.FULL)


func test_the_scale_follows_the_setting() -> void:
	var s := GameSettings.new()
	for pair: Array in [[GameSettings.WeatherEffects.FULL, 1.0], [GameSettings.WeatherEffects.REDUCED, 0.5],
			[GameSettings.WeatherEffects.OFF, 0.0]]:
		s.weather_effects = pair[0]
		SettingsApply.weather_effects = s.weather_effects as GameSettings.WeatherEffects
		assert_float(SettingsApply.weather_scale()).is_equal(pair[1])
	SettingsApply.weather_effects = GameSettings.WeatherEffects.FULL
