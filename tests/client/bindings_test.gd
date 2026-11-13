extends GdUnitTestSuite
## Rebinding (M16, docs/UI_FLOW.md §4.6): one key and one pad input per riding or match action, a
## clash swaps, only overrides are saved, and the action map every [InputDevice] reads is the one
## that changed.
##
## Every test puts the InputMap back as it found it: the map is process-wide, and a binding
## leaked out of here would move a later suite's riders.

var _bindings: Bindings


func before_test() -> void:
	_bindings = Bindings.new()


func after_test() -> void:
	Bindings.new().apply()


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	return e


func _pad_button(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	e.device = 3
	return e


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e


func test_the_defaults_are_what_project_godot_ships() -> void:
	assert_str(Bindings.name_of(Bindings.default_of(&"ride_sprint", Bindings.Column.KEYS))).is_equal("W")
	assert_str(Bindings.name_of(Bindings.default_of(&"fire", Bindings.Column.KEYS))).is_equal("Left click")
	assert_str(Bindings.name_of(Bindings.default_of(&"fire", Bindings.Column.PAD))).is_equal("RT")
	assert_object(Bindings.default_of(&"aim_left", Bindings.Column.KEYS)).is_null()


func test_every_rebindable_action_exists_and_menu_actions_are_not_among_them() -> void:
	# Settled at Start M16: riding and match actions only.
	for action in Bindings.ACTIONS:
		assert_bool(InputMap.has_action(action)).override_failure_message(String(action)).is_true()
		assert_str(Lines.line("actions", String(action), "")).is_not_empty()
	for fixed: StringName in [&"ui_accept", &"ui_cancel", &"ui_tab_prev", &"ui_tab_next", &"menu_delete"]:
		assert_bool(Bindings.ACTIONS.has(fixed)).is_false()


func test_a_binding_replaces_the_old_one_in_its_column_only() -> void:
	assert_str(String(_bindings.bind(&"ride_sprint", _key(KEY_UP)))).is_empty()
	assert_str(Bindings.name_of(_bindings.event_of(&"ride_sprint", Bindings.Column.KEYS))).is_equal("Up")
	# The pad's is untouched.
	assert_bool(Bindings.same(_bindings.event_of(&"ride_sprint", Bindings.Column.PAD),
		Bindings.default_of(&"ride_sprint", Bindings.Column.PAD))).is_true()


func test_a_clash_swaps_the_two() -> void:
	# Settled at Start M16: S is Slow down's, so Speed up takes it and Slow down takes W.
	var gave := _bindings.bind(&"ride_sprint", _key(KEY_S))
	assert_str(String(gave)).is_equal("ride_brake")
	assert_str(Bindings.name_of(_bindings.event_of(&"ride_sprint", Bindings.Column.KEYS))).is_equal("S")
	assert_str(Bindings.name_of(_bindings.event_of(&"ride_brake", Bindings.Column.KEYS))).is_equal("W")
	# On the pad as well, a button by its index whatever pad pressed it.
	gave = _bindings.bind(&"fire", _pad_button(JOY_BUTTON_RIGHT_SHOULDER))
	assert_str(String(gave)).is_equal("ride_sprint")
	assert_str(Bindings.name_of(_bindings.event_of(&"ride_sprint", Bindings.Column.PAD))).is_equal("RT")


func test_a_stick_binds_by_axis_and_direction() -> void:
	_bindings.bind(&"aim_left", _axis(JOY_AXIS_LEFT_X, -0.8))
	var bound := _bindings.event_of(&"aim_left", Bindings.Column.PAD) as InputEventJoypadMotion
	assert_int(bound.axis).is_equal(JOY_AXIS_LEFT_X)
	assert_float(bound.axis_value).is_equal(-1.0)
	# Which was Steer left's, so Steer left took the right stick.
	assert_str(Bindings.name_of(_bindings.event_of(&"ride_left", Bindings.Column.PAD))).is_equal("Right stick left")


func test_binding_back_to_the_default_saves_nothing() -> void:
	_bindings.bind(&"ride_sprint", _key(KEY_UP))
	assert_bool(_bindings.is_default()).is_false()
	_bindings.bind(&"ride_sprint", _key(KEY_W))
	assert_bool(_bindings.is_default()).is_true()
	assert_bool(_bindings.to_dict().is_empty()).is_true()


func test_overrides_round_trip_through_the_file_format() -> void:
	_bindings.bind(&"ride_sprint", _key(KEY_UP))
	_bindings.bind(&"fire", _pad_button(JOY_BUTTON_RIGHT_SHOULDER))
	_bindings.bind(&"aim_up", _axis(JOY_AXIS_LEFT_Y, -1.0))
	_bindings.bind(&"scope", _key(KEY_SHIFT))
	var text := JSON.stringify(_bindings.to_dict())
	var back := Bindings.from_dict(JSON.parse_string(text))
	for action in Bindings.ACTIONS:
		for column: Bindings.Column in [Bindings.Column.KEYS, Bindings.Column.PAD]:
			assert_bool(Bindings.same(back.event_of(action, column), _bindings.event_of(action, column))) \
				.override_failure_message("%s/%d" % [action, column]).is_true()


func test_a_hand_edited_block_of_junk_loads_as_the_defaults() -> void:
	var back := Bindings.from_dict({"fire": {"keys": [], "pad": {"button": "x"}},
		"ride_sprint": {"keys": {"button": 4}}, "ui_accept": {"keys": {"key": KEY_Z}}, "nonsense": 4})
	assert_bool(back.is_default()).is_true()


func test_apply_puts_the_binding_in_the_action_map() -> void:
	_bindings.bind(&"ride_sprint", _key(KEY_UP))
	_bindings.apply()
	var keys := InputMap.action_get_events(&"ride_sprint").filter(func(e: InputEvent) -> bool:
		return e is InputEventKey)
	assert_int(keys.size()).is_equal(1)
	assert_int((keys[0] as InputEventKey).physical_keycode).is_equal(KEY_UP)
	# The pad's binding is still there.
	assert_int(InputMap.action_get_events(&"ride_sprint").size()).is_equal(2)
	# And an event of the new key matches the action, as the pause menu asks it.
	assert_bool(_key(KEY_UP).is_action_pressed(&"ride_sprint")).is_true()
	assert_bool(_key(KEY_W).is_action_pressed(&"ride_sprint")).is_false()


func test_a_device_reads_the_new_binding_once_it_is_applied() -> void:
	var device := auto_free(InputDevice.keyboard()) as InputDevice
	# Cached before the change, the way a rider's device has been all match.
	assert_int(device._bindings_for(&"ride_sprint").size()).is_equal(1)
	assert_int((device._bindings_for(&"ride_sprint")[0] as InputEventKey).physical_keycode).is_equal(KEY_W)
	_bindings.bind(&"ride_sprint", _key(KEY_UP))
	_bindings.apply()
	assert_int((device._bindings_for(&"ride_sprint")[0] as InputEventKey).physical_keycode).is_equal(KEY_UP)


func test_a_capture_takes_only_presses_of_its_own_kind() -> void:
	assert_bool(Bindings.takes(_key(KEY_K), Bindings.Column.KEYS)).is_true()
	assert_bool(Bindings.takes(_key(KEY_K), Bindings.Column.PAD)).is_false()
	assert_bool(Bindings.takes(_pad_button(JOY_BUTTON_A), Bindings.Column.PAD)).is_true()
	assert_bool(Bindings.takes(_axis(JOY_AXIS_RIGHT_X, 0.3), Bindings.Column.PAD)).is_false()
	assert_bool(Bindings.takes(_axis(JOY_AXIS_RIGHT_X, 0.9), Bindings.Column.PAD)).is_true()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	assert_bool(Bindings.takes(wheel, Bindings.Column.KEYS)).override_failure_message(
		"the wheel has no held, so it can never be a binding").is_false()
	var released := _key(KEY_K)
	released.pressed = false
	assert_bool(Bindings.takes(released, Bindings.Column.KEYS)).is_false()


func test_a_prompt_names_the_bound_key() -> void:
	assert_str(_bindings.prompt(&"match_ready")).is_equal("ENTER")
	_bindings.bind(&"match_ready", _key(KEY_K))
	assert_str(_bindings.prompt(&"match_ready")).is_equal("K")
	assert_str(_bindings.prompt(&"match_ready", true)).is_equal("A")
	assert_str(_bindings.prompt(&"match_ready", true, "playstation")).is_equal("CROSS")
