extends GdUnitTestSuite
## What the command line holds over the settings, for a run (v0.18.1).
##
## [b]The pacing hold is the part with a bug in its past.[/b] The profiler turned vsync off, and
## then the arena applied the settings again and turned it back on - so from M14 every match
## [code]--profile[/code] measured read the monitor's refresh rather than the frame. Nothing
## failed; the numbers were just the wrong numbers.

var _settings: GameSettings


func before_test() -> void:
	_settings = GameSettings.new()
	_reset()


func after_test() -> void:
	_reset()
	SettingsApply.take_presets(GameSettings.new())


func _reset() -> void:
	SettingsApply.quality_override = -1
	SettingsApply.weather_override = -1
	SettingsApply.torch_override = -1
	SettingsApply.pacing_hold = false
	SettingsApply.held_vsync = DisplayServer.VSYNC_DISABLED


# --- The pacing hold ---

func test_the_settings_say_vsync_and_a_cap_when_nothing_holds_them() -> void:
	_settings.vsync = true
	_settings.fps_cap = 60
	assert_int(SettingsApply.vsync_mode(_settings)).is_equal(DisplayServer.VSYNC_ENABLED)
	assert_int(SettingsApply.frame_cap(_settings)).is_equal(60)


func test_the_hold_keeps_vsync_off_and_the_cap_open_whatever_the_settings_say() -> void:
	_settings.vsync = true
	_settings.fps_cap = 60
	SettingsApply.pacing_hold = true
	assert_int(SettingsApply.vsync_mode(_settings)).is_equal(DisplayServer.VSYNC_DISABLED)
	assert_int(SettingsApply.frame_cap(_settings)).is_equal(0)


func test_the_hold_survives_the_settings_being_applied_again() -> void:
	# The arena's own apply, which is what used to undo it.
	_settings.vsync = true
	SettingsApply.pacing_hold = true
	SettingsApply.apply(_settings)
	SettingsApply.apply(_settings)
	assert_bool(SettingsApply.pacing_hold).is_true()
	assert_int(SettingsApply.vsync_mode(_settings)).is_equal(DisplayServer.VSYNC_DISABLED)


func test_the_hold_carries_mailbox_where_no_vsync_off_is_offered() -> void:
	# A Deck in Game Mode: the profiler asked for off, got on, and asked for mailbox instead. The
	# arena's apply must not ask for off again and fall back to on.
	_settings.vsync = true
	SettingsApply.pacing_hold = true
	SettingsApply.held_vsync = DisplayServer.VSYNC_MAILBOX
	SettingsApply.apply(_settings)
	assert_int(SettingsApply.vsync_mode(_settings)).is_equal(DisplayServer.VSYNC_MAILBOX)


# --- The presets ---

func test_with_no_override_the_settings_are_in_force() -> void:
	_settings.quality = GameSettings.Quality.MEDIUM
	_settings.weather_effects = GameSettings.WeatherEffects.OFF
	_settings.torch_shadows = true
	SettingsApply.take_presets(_settings)
	assert_int(SettingsApply.quality).is_equal(GameSettings.Quality.MEDIUM)
	assert_int(SettingsApply.weather_effects).is_equal(GameSettings.WeatherEffects.OFF)
	assert_bool(SettingsApply.torch_shadows).is_true()


func test_the_quality_override_wins_and_is_not_saved() -> void:
	_settings.quality = GameSettings.Quality.HIGH
	SettingsApply.quality_override = GameSettings.Quality.MEDIUM
	SettingsApply.take_presets(_settings)
	assert_int(SettingsApply.quality).is_equal(GameSettings.Quality.MEDIUM)
	assert_int(_settings.quality).is_equal(GameSettings.Quality.HIGH)


func test_low_picks_what_choosing_it_in_the_tinkerer_picks() -> void:
	_settings.quality = GameSettings.Quality.HIGH
	_settings.weather_effects = GameSettings.WeatherEffects.FULL
	_settings.torch_shadows = true
	SettingsApply.quality_override = GameSettings.Quality.LOW
	SettingsApply.take_presets(_settings)
	assert_int(SettingsApply.quality).is_equal(GameSettings.Quality.LOW)
	assert_int(SettingsApply.weather_effects).is_equal(GameSettings.WeatherEffects.REDUCED)
	assert_bool(SettingsApply.torch_shadows).is_false()
	assert_int(_settings.weather_effects).is_equal(GameSettings.WeatherEffects.FULL)
	assert_bool(_settings.torch_shadows).is_true()


func test_the_weather_and_torch_overrides_win_over_low() -> void:
	# So an arm can measure one of them on its own.
	SettingsApply.quality_override = GameSettings.Quality.LOW
	SettingsApply.weather_override = GameSettings.WeatherEffects.FULL
	SettingsApply.torch_override = 1
	SettingsApply.take_presets(_settings)
	assert_int(SettingsApply.quality).is_equal(GameSettings.Quality.LOW)
	assert_int(SettingsApply.weather_effects).is_equal(GameSettings.WeatherEffects.FULL)
	assert_bool(SettingsApply.torch_shadows).is_true()


func test_torch_shadows_off_alone_leaves_the_rest_as_set() -> void:
	_settings.quality = GameSettings.Quality.HIGH
	SettingsApply.torch_override = 0
	SettingsApply.take_presets(_settings)
	assert_int(SettingsApply.quality).is_equal(GameSettings.Quality.HIGH)
	assert_int(SettingsApply.weather_effects).is_equal(GameSettings.WeatherEffects.FULL)
	assert_bool(SettingsApply.torch_shadows).is_false()
