extends GdUnitTestSuite
## The input edge (v0.11.1): that a press is reported once, and that every bound
## action has something reading it.
##
## [b]This is the test whose absence shipped a game nobody could start.[/b]
## [method InputDevice.just_pressed] could not return true under any
## circumstances: the poll in [method InputDevice._process] ran at priority -200
## and wrote this frame's reading into the slot the comparison treats as last
## frame's, so the comparison was always a value against itself. Every edge-read
## action was dead - the ENTER prompt, the trigger, the killcam skip, the seat
## keys - and the only way into a match was the round-reset key, which forms a
## round without anybody being ready.
##
## Eleven milestones of checks missed it because every one of them calls
## [method MatchSim.set_local_ready] or [method MatchSim.fire] directly, and
## tests/client/input_device_test.gd asserts only that the [i]first[/i] question
## about an edge is false - which is the one case the broken code got right.
##
## [b]So this suite presses things.[/b] [method Input.parse_input_event] plus
## [method Input.flush_buffered_events] moves the real
## [method Input.is_physical_key_pressed] state that [InputDevice] reads, with no
## window and no player, so the whole path from a synthetic event down to the
## edge is exercised rather than mocked. The device is kept out of the tree so
## that the poll is this suite's to place, which is the point: where the poll
## runs relative to the reader is exactly what was wrong.

## Bound to Enter in project.godot, and the action the prompt names.
const READY := &"match_ready"
## Bound to the left mouse button. The one the report was about.
const FIRE := &"fire"

var _device: InputDevice


func before_test() -> void:
	_device = auto_free(InputDevice.keyboard())


func after_test() -> void:
	# Nothing stays held between tests: Input is a singleton and a key left down
	# would read as held in whichever test ran next.
	_release_key(KEY_ENTER)
	_release_mouse(MOUSE_BUTTON_LEFT)
	_device = null


# --- Pressing things ---

func _press_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _press_mouse(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_mouse(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## One frame of the device's own polling, which in the game is
## [method InputDevice._process] at priority -200 - ahead of every reader.
func _poll() -> void:
	_device._process(0.0)


# --- The edge ---

## The regression, stated as plainly as it can be: hold a key down across a
## frame boundary and the device says so exactly once.
##
## The first question registers the action and is false by design - a device with
## no previous frame must not fire whatever happened to be down when a menu
## appeared - so the press comes after it, which is also the order a real player
## produces.
func test_a_press_is_reported_once() -> void:
	assert_bool(_device.just_pressed(READY)).is_false()
	assert_bool(_device.pressed(READY)).is_false()

	_press_key(KEY_ENTER)
	_poll()
	assert_bool(_device.pressed(READY)).is_true()
	# The whole bug, in one assertion. This returned false for eleven milestones.
	assert_bool(_device.just_pressed(READY)).is_true()


## Asking twice in the same frame gives the same answer. The edge is derived from
## the poll's two slots rather than consumed by the reader, so a second caller is
## not told a different story - which is what a latch on the call would do.
func test_the_answer_does_not_change_within_a_frame() -> void:
	assert_bool(_device.just_pressed(READY)).is_false()
	_press_key(KEY_ENTER)
	_poll()
	assert_bool(_device.just_pressed(READY)).is_true()
	assert_bool(_device.just_pressed(READY)).is_true()


## A key held down is not a key pressed again. Autofire on the ready prompt would
## be harmless; autofire on the trigger is a bolt-action rifle that is not one.
func test_a_held_key_does_not_repeat() -> void:
	assert_bool(_device.just_pressed(READY)).is_false()
	_press_key(KEY_ENTER)
	_poll()
	assert_bool(_device.just_pressed(READY)).is_true()

	for _frame in 5:
		_poll()
		assert_bool(_device.just_pressed(READY)).is_false()
		assert_bool(_device.pressed(READY)).is_true()


## Release and press again, and the second press is its own edge.
func test_pressing_again_is_a_second_edge() -> void:
	assert_bool(_device.just_pressed(READY)).is_false()
	_press_key(KEY_ENTER)
	_poll()
	assert_bool(_device.just_pressed(READY)).is_true()

	_release_key(KEY_ENTER)
	_poll()
	assert_bool(_device.just_pressed(READY)).is_false()
	assert_bool(_device.pressed(READY)).is_false()

	_press_key(KEY_ENTER)
	_poll()
	assert_bool(_device.just_pressed(READY)).is_true()


## The trigger, on the button the report was actually about.
func test_the_trigger_is_an_edge_on_the_left_button() -> void:
	assert_bool(_device.just_pressed(FIRE)).is_false()
	_press_mouse(MOUSE_BUTTON_LEFT)
	_poll()
	assert_bool(_device.just_pressed(FIRE)).is_true()
	_poll()
	assert_bool(_device.just_pressed(FIRE)).is_false()


## [b]A press nobody was listening for does not arrive late.[/b] The arena hands
## the cursor back on Escape and takes it again on a click, and
## [code]LocalPlayer._process[/code] refuses the trigger while the cursor is
## visible - so the click that recaptures deliberately is not a shot. That only
## holds because the poll is unconditional: it keeps shifting whether or not
## anything asks, so a button already down when the reader starts asking again
## reads as held rather than as new.
##
## This is the behaviour a latch-on-call implementation would have quietly
## broken, which is why it is pinned here.
func test_a_press_the_reader_missed_does_not_arrive_late() -> void:
	assert_bool(_device.just_pressed(FIRE)).is_false()

	# The button goes down while the reader is not asking - the cursor is
	# visible, and the click's job is to take it back.
	_press_mouse(MOUSE_BUTTON_LEFT)
	_poll()
	_poll()

	# Now the reader starts asking again. The button is still down, and it must
	# not be mistaken for a fresh trigger pull.
	assert_bool(_device.pressed(FIRE)).is_true()
	assert_bool(_device.just_pressed(FIRE)).is_false()


## [b]Where the poll runs costs a frame and never an edge.[/b] The old code made
## correctness depend on the device polling after its readers; this asserts the
## weaker and sturdier property - a reader that asks before the poll still gets
## the press, one frame later - so adding a reader at any priority cannot make a
## key stop working.
func test_asking_before_the_poll_only_costs_a_frame() -> void:
	assert_bool(_device.just_pressed(READY)).is_false()
	_press_key(KEY_ENTER)

	# A reader running ahead of the poll sees the frame it was given, which does
	# not have the press in it yet.
	assert_bool(_device.just_pressed(READY)).is_false()
	_poll()
	# And the edge is still there to be read, rather than having been consumed.
	assert_bool(_device.just_pressed(READY)).is_true()


# --- The audit ---

## [b]Every action bound in project.godot has something that reads it.[/b] Two
## of the three faults in v0.11.1 were input arriving somewhere nothing was
## listening, so a binding that reaches no handler should fail here rather than
## in a playtest.
##
## Names built with a format string count: the seat keys are polled as
## [code]StringName("seat_%d" % n)[/code], because a pad has no number row and
## the roster has to be reachable both ways. So an action is read if its own name
## appears, or if the name with its trailing digits replaced by
## [code]%d[/code] does.
## Bound here and read by the engine rather than by a script: M14 restated ui_accept to add the
## pad's A to it (the default has no pad button at all), and every Button reads it itself.
const ENGINE_READ := ["ui_accept"]


func test_every_bound_action_has_a_reader() -> void:
	var actions := _bound_actions()
	# Guard the guard: a parse that found nothing would pass silently.
	assert_int(actions.size()).is_greater(10)

	var source := _all_source()
	assert_int(source.length()).is_greater(10000)

	var unread: Array[String] = []
	for action: String in actions:
		if source.contains('"%s"' % action) or ENGINE_READ.has(action):
			continue
		var formatted := _digits_to_format(action)
		if formatted != action and source.contains('"%s"' % formatted):
			continue
		unread.append(action)
	assert_array(unread).is_empty()


## The actions project.godot declares. Engine defaults such as
## [code]ui_cancel[/code] are deliberately not here: this asks about the
## bindings this game wrote, which are the ones it can leave unread.
func _bound_actions() -> Array[String]:
	var file := FileAccess.open("res://project.godot", FileAccess.READ)
	assert_object(file).is_not_null()
	var actions: Array[String] = []
	var in_input := false
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.begins_with("["):
			in_input = line == "[input]"
			continue
		if not in_input or not line.contains("="):
			continue
		var name := line.split("=", true, 1)[0].strip_edges()
		if name != "" and not actions.has(name):
			actions.append(name)
	file.close()
	return actions


## Every line of GDScript under scripts/, as one string to search.
func _all_source() -> String:
	var chunks := PackedStringArray()
	_gather_source("res://scripts", chunks)
	return "\n".join(chunks)


func _gather_source(path: String, into: PackedStringArray) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := "%s/%s" % [path, entry]
		if dir.current_is_dir():
			if not entry.begins_with("."):
				_gather_source(full, into)
		elif entry.ends_with(".gd"):
			var file := FileAccess.open(full, FileAccess.READ)
			if file != null:
				into.append(file.get_as_text())
				file.close()
		entry = dir.get_next()
	dir.list_dir_end()


## [code]seat_1[/code] -> [code]seat_%d[/code]; anything without trailing digits
## comes back unchanged.
func _digits_to_format(action: String) -> String:
	var cut := action.length()
	while cut > 0 and action[cut - 1] >= "0" and action[cut - 1] <= "9":
		cut -= 1
	if cut == action.length():
		return action
	return "%s%%d" % action.substr(0, cut)
