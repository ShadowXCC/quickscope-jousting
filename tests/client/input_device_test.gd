extends GdUnitTestSuite
## The device filter (M6): which bindings belong to which pair of hands.
##
## [b]What can be tested without a window, and what cannot.[/b] Whether a key is
## physically down is the operating system's business and no test here can press
## one. What this suite pins is the part that was actually at risk: the
## [i]filter[/i] - that a pad player's actions resolve to pad events of one pad
## id and a keyboard player's to keys and mouse buttons, that the two never see
## each other's bindings, and that the deadzone and the spec come from where they
## are supposed to. Everything above that is [Input], which is not ours to test.
##
## The actions are built here rather than taken from project.godot, so this stays
## a test of the filter and does not fail the day a binding is retuned.

const ACTION := &"__test_mixed"
const DEADZONE := 0.42


func before_test() -> void:
	if InputMap.has_action(ACTION):
		InputMap.erase_action(ACTION)
	InputMap.add_action(ACTION, DEADZONE)

	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	InputMap.action_add_event(ACTION, key)

	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event(ACTION, click)

	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	InputMap.action_add_event(ACTION, button)

	var motion := InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_LEFT_X
	motion.axis_value = 1.0
	InputMap.action_add_event(ACTION, motion)


func after_test() -> void:
	if InputMap.has_action(ACTION):
		InputMap.erase_action(ACTION)


func _device(device: InputDevice) -> InputDevice:
	return auto_free(device)


## The keyboard-and-mouse player sees the key and the click, and neither of the
## pad's two events.
func test_the_keyboard_takes_keys_and_clicks() -> void:
	var device := _device(InputDevice.keyboard())
	var mine := device._bindings_for(ACTION)
	assert_int(mine.size()).is_equal(2)
	for event: InputEvent in mine:
		assert_bool(event is InputEventKey or event is InputEventMouseButton).is_true()
	assert_bool(device.is_keyboard()).is_true()


## A pad player sees the button and the stick, and never a key - which is the
## whole point: a keyboard pressed by the player on the other half of the sofa
## must not move this rider.
func test_a_pad_takes_buttons_and_sticks() -> void:
	var device := _device(InputDevice.for_pad(0))
	var mine := device._bindings_for(ACTION)
	assert_int(mine.size()).is_equal(2)
	for event: InputEvent in mine:
		assert_bool(event is InputEventJoypadButton or event is InputEventJoypadMotion).is_true()
	assert_bool(device.is_keyboard()).is_false()


## An action nobody bound for this device reads as nothing rather than erroring,
## and so does an action that does not exist at all. Both happen: the rifle
## actions have no pad binding for a stick that is not there, and a HUD may ask
## about an action a build has not got.
func test_an_unbound_action_is_silent() -> void:
	var device := _device(InputDevice.for_pad(3))
	assert_float(device.strength(&"__not_an_action")).is_equal(0.0)
	assert_float(device.raw_strength(&"__not_an_action")).is_equal(0.0)
	assert_bool(device.pressed(&"__not_an_action")).is_false()
	assert_float(device.axis(&"__not_an_action", &"__also_not")).is_equal(0.0)
	assert_vector(device.vector(&"__a", &"__b", &"__c", &"__d")).is_equal(Vector2.ZERO)


## Nothing is held, so nothing reads as held. Worth stating: it is what makes a
## rider sit still when the player holding the other pad is riding.
func test_an_untouched_device_reads_zero() -> void:
	var device := _device(InputDevice.for_pad(0))
	assert_float(device.strength(ACTION)).is_equal(0.0)
	assert_bool(device.pressed(ACTION)).is_false()
	# And the first question about an edge is always false: a device with no
	# previous frame to compare against must not fire whatever happened to be
	# down when a menu appeared.
	assert_bool(device.just_pressed(ACTION)).is_false()


## The deadzone comes from the action, not from the device, so retuning a
## binding retunes it for both players at once.
func test_the_deadzone_comes_from_the_action() -> void:
	var device := _device(InputDevice.for_pad(0))
	assert_float(device._deadzone(ACTION)).is_equal_approx(DEADZONE, 0.001)
	assert_float(device._deadzone(&"__not_an_action")).is_equal(0.0)


## Two devices are the same hands only if they are the same pad. A pad and the
## keyboard never are, which is what stops one player claiming both chairs.
func test_devices_are_told_apart_by_pad_id() -> void:
	var keyboard := _device(InputDevice.keyboard())
	var pad_one := _device(InputDevice.for_pad(0))
	var pad_two := _device(InputDevice.for_pad(1))

	assert_bool(pad_one.same_as(_device(InputDevice.for_pad(0)))).is_true()
	assert_bool(pad_one.same_as(pad_two)).is_false()
	assert_bool(pad_one.same_as(keyboard)).is_false()
	assert_bool(keyboard.same_as(_device(InputDevice.keyboard()))).is_true()
	assert_bool(keyboard.same_as(null)).is_false()


## The claim survives a scene change as two numbers, because the lobby node that
## made it does not survive at all.
func test_a_claim_survives_the_scene_change() -> void:
	var there := _device(InputDevice.from_spec(_device(InputDevice.for_pad(2)).to_spec()))
	assert_int(there.kind).is_equal(InputDevice.Kind.PAD)
	assert_int(there.pad).is_equal(2)

	var keyboard := _device(InputDevice.from_spec(_device(InputDevice.keyboard()).to_spec()))
	assert_bool(keyboard.is_keyboard()).is_true()
	# And a spec from nowhere is the keyboard, not a pad that does not exist:
	# a missing claim should leave somebody playing, not nobody.
	assert_bool(_device(InputDevice.from_spec({})).is_keyboard()).is_true()


## The mouse exists once and belongs to the player who claimed the keyboard. A
## pad player's aim comes from a stick, and asking it for mouse motion gets
## nothing rather than the other player's flick.
func test_only_the_keyboard_holds_the_mouse() -> void:
	var pad := _device(InputDevice.for_pad(0))
	assert_vector(pad.take_mouse_motion()).is_equal(Vector2.ZERO)

	var keyboard := _device(InputDevice.keyboard())
	keyboard._mouse_motion = Vector2(12.0, -4.0)
	assert_vector(keyboard.take_mouse_motion()).is_equal(Vector2(12.0, -4.0))
	# Taken, not read: aim is consumed at tick time, and a motion counted twice
	# would double the sensitivity at any frame rate above the tick rate.
	assert_vector(keyboard.take_mouse_motion()).is_equal(Vector2.ZERO)


## [b]The poll has to keep running while the tree is paused.[/b] The reason no
## edge fires when the menu closes is that [method InputDevice._process] records
## the hands right through the pause, so a key held across it reads as
## already-known rather than newly pressed - see [member InputDevice.suspended].
##
## An offline pause freezes the tree, and at the default process mode that
## stopped this poll. A trigger held under the menu was then an unheld-to-held
## edge on the first frame after the gate lifted, and fired a shot nobody asked
## for. Online never showed it, because an online pause freezes nothing
## (v0.13.2).
func test_the_poll_survives_a_paused_tree() -> void:
	var device := InputDevice.keyboard()
	add_child(auto_free(device))
	assert_int(device.process_mode).is_equal(Node.PROCESS_MODE_ALWAYS)


## The invariant the process mode above exists to protect, and the shape of the
## fault underneath it: [method just_pressed] is a two-frame comparison, so what
## decides whether the gate lifting is an edge is whether the poll was still
## recording while it was down.
func test_lifting_the_gate_on_a_held_action_is_not_an_edge() -> void:
	var device := _device(InputDevice.keyboard())

	# Polled throughout, which is what the game now does: held last frame and
	# held this frame is not a press.
	device._was[ACTION] = true
	device._now[ACTION] = true
	device.suspended = false
	assert_bool(device.just_pressed(ACTION)).is_false()

	# And the fault: a poll that stopped while the gate was down leaves the
	# previous frame reading unheld, which no reader can tell from a real press.
	device._was[ACTION] = false
	device._now[ACTION] = true
	assert_bool(device.just_pressed(ACTION)).is_true()


## Nothing is reported while the gate is down, however the hands are recorded -
## which is the other half of the pair above: a press made *during* the pause is
## refused rather than deferred.
func test_nothing_is_reported_while_the_gate_is_down() -> void:
	var device := _device(InputDevice.keyboard())
	device._was[ACTION] = false
	device._now[ACTION] = true
	device.suspended = true
	assert_bool(device.just_pressed(ACTION)).is_false()
	assert_float(device.strength(ACTION)).is_equal(0.0)
