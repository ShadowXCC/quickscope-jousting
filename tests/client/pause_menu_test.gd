extends GdUnitTestSuite
## The pause menu, stood up headless (v0.13.1).
##
## [b]Two of these assertions are about things only a running game would show
## you, which is why they are asserted instead.[/b]
##
## - [b]The process mode.[/b] Offline the pause is a real tree pause, so a menu
##   that was not [constant Node.PROCESS_MODE_ALWAYS] would freeze with the
##   match and could never be dismissed - the game would look hung, and the only
##   way out would be the window's close button. No harness that does not pause
##   the tree can see it, and nothing else in this project pauses the tree.
## - [b]The dim layer's mouse filter.[/b] A click that passes through the menu
##   reaches the arena's click-to-recapture branch and takes the cursor away
##   from the screen the player is using, which reads as the menu being broken
##   rather than as a click going somewhere.
##
## The rest is the wiring a picture would show: that the buttons say what they
## do, that a pad can walk the whole menu and wrap, and that a slider writes the
## clamped value through to the settings every window is already holding.

const MENU := "res://scenes/ui/pause_menu.tscn"

var _menu: PauseMenu
var _settings: GameSettings


func before_test() -> void:
	_settings = GameSettings.new()
	_menu = auto_free(load(MENU).instantiate()) as PauseMenu
	add_child(_menu)
	_menu.setup(_settings)


func _slider(title: String) -> HSlider:
	return _menu.get_node("Screen/Settings/Panel/Rows/%s/Value" % title) as HSlider


func _button(path: String) -> Button:
	return _menu.get_node("Screen/Main/Panel/%s" % path) as Button


# --- What only a paused game would have shown you ---

func test_it_runs_while_the_tree_it_covers_is_stopped() -> void:
	assert_int(_menu.process_mode).is_equal(Node.PROCESS_MODE_ALWAYS)
	# And so does everything under it: a button that cannot be pressed is the
	# same bug one step down.
	assert_int(_button("Resume").process_mode).is_equal(Node.PROCESS_MODE_INHERIT)
	assert_bool(_button("Resume").can_process()).is_true()


## [b]The other half of the same bug, and the half that would actually be
## reported.[/b] A menu that runs but never hears a key is a game that looks
## hung exactly as hard as a menu that does not run - and offline the arena's
## own handler is stopped, so this node is the only thing left that can hear the
## key that closes it.
func test_escape_still_reaches_it_while_the_tree_is_stopped() -> void:
	_menu.open(true)
	var heard := monitor_signals(_menu)
	get_tree().paused = true
	# Asserted while paused rather than afterwards: these are what decides
	# whether the event is delivered at all.
	assert_bool(_menu.can_process()).is_true()
	assert_bool(_menu.is_processing_unhandled_input()).is_true()

	var event := InputEventKey.new()
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().paused = false
	# Released, or Escape reads as held in whichever test runs next.
	var up := InputEventKey.new()
	up.physical_keycode = KEY_ESCAPE
	Input.parse_input_event(up)
	Input.flush_buffered_events()

	await assert_signal(heard).is_emitted("resumed")


func test_it_draws_over_the_hud_and_the_killcam_caption() -> void:
	# The HUD takes 2 and the killcam caption 3; this has to be above both, or
	# the screen is about something else while the menu is up.
	assert_int(_menu.layer).is_equal(PauseMenu.LAYER)
	assert_int(_menu.layer).is_greater(3)


func test_a_click_on_empty_space_cannot_reach_the_arena() -> void:
	var dim := _menu.get_node("Screen/Dim") as ColorRect
	assert_int(dim.mouse_filter).is_equal(Control.MOUSE_FILTER_STOP)
	# Full rect, or "empty space" means only the middle of the screen.
	assert_float(dim.anchor_right).is_equal(1.0)
	assert_float(dim.anchor_bottom).is_equal(1.0)


# --- Opening and closing ---

func test_it_starts_hidden() -> void:
	assert_bool(_menu.is_open()).is_false()
	assert_bool(_menu.visible).is_false()


## [b]The line is the whole of what a player is told[/b], and it is the one
## thing they most need: a match that is still riding behind the menu is a match
## they can be shot in.
func test_it_says_whether_the_match_actually_stopped() -> void:
	var note := _menu.get_node("Screen/Main/Panel/Note") as Label
	_menu.open(true)
	assert_str(note.text).contains("stopped")
	_menu.close()
	_menu.open(false)
	assert_str(note.text).is_not_equal("The match is stopped.")
	assert_str(note.text).is_not_empty()


func test_opening_it_puts_the_focus_somewhere_a_pad_can_use() -> void:
	_menu.open(true)
	assert_object(_menu.get_viewport().gui_get_focus_owner()).is_equal(_button("Resume"))


func test_the_settings_panel_is_a_step_rather_than_a_second_menu() -> void:
	var main := _menu.get_node("Screen/Main") as PanelContainer
	var panel := _menu.get_node("Screen/Settings") as PanelContainer
	_menu.open(true)
	assert_bool(main.visible).is_true()
	assert_bool(panel.visible).is_false()

	_button("Settings").pressed.emit()
	assert_bool(main.visible).is_false()
	assert_bool(panel.visible).is_true()
	assert_object(_menu.get_viewport().gui_get_focus_owner()).is_equal(_slider("Mouseaim"))

	(_menu.get_node("Screen/Settings/Panel/Back") as Button).pressed.emit()
	assert_bool(main.visible).is_true()
	assert_bool(panel.visible).is_false()
	# Back on the button that opened it, not back at the top: a pad walking a
	# menu should not lose its place every time it looks at something.
	assert_object(_menu.get_viewport().gui_get_focus_owner()).is_equal(_button("Settings"))


# --- The three decisions ---

func test_each_button_asks_for_exactly_one_thing() -> void:
	_menu.open(true)
	var heard := monitor_signals(_menu)

	_button("Resume").pressed.emit()
	await assert_signal(heard).is_emitted("resumed")

	_button("Leave").pressed.emit()
	await assert_signal(heard).is_emitted("leave_requested")

	_button("Quit").pressed.emit()
	await assert_signal(heard).is_emitted("quit_requested")


## [b]It decides nothing itself.[/b] The freeze, the mouse mode and the save are
## the arena's: a menu that quit the game from inside a button handler would
## leave no way to ask it not to.
func test_it_neither_pauses_nor_quits_by_itself() -> void:
	_menu.open(true)
	_button("Quit").pressed.emit()
	_button("Leave").pressed.emit()
	assert_bool(get_tree().paused).is_false()


# --- The sliders ---

func test_the_sliders_come_up_on_what_is_already_set() -> void:
	_settings.fov_hip = 92.0
	_settings.master_volume = 0.25
	_menu.setup(_settings)
	assert_float(_slider("Fieldofview").value).is_equal(92.0)
	assert_float(_slider("Volume").value).is_equal(0.25)


## [b]Written into the live object, not a copy.[/b] Every window is holding this
## same [GameSettings], which is what makes a field of view change visible
## behind the menu while the slider is still being dragged.
func test_moving_a_slider_writes_through_to_the_settings() -> void:
	var heard := monitor_signals(_menu)
	_slider("Fieldofview").value = 100.0
	assert_float(_settings.fov_hip).is_equal(100.0)
	await assert_signal(heard).is_emitted("settings_changed")

	_slider("Mouseaim").value = 20.0
	assert_float(_settings.mouse_sensitivity).is_equal(20.0)


## The slider's range and [GameSettings]' clamp are the same numbers, and the
## clamp is the one that is binding. A range widened here and not there would
## otherwise let the menu offer something the settings refuse, which looks like
## a slider that sticks.
func test_no_slider_can_ask_for_something_the_settings_refuse() -> void:
	var pairs := {
		"Mouseaim": [GameSettings.MOUSE_MIN, GameSettings.MOUSE_MAX],
		"Stickaim": [GameSettings.STICK_MIN, GameSettings.STICK_MAX],
		"Volume": [GameSettings.VOLUME_MIN, GameSettings.VOLUME_MAX],
		"Fieldofview": [GameSettings.FOV_MIN, GameSettings.FOV_MAX],
	}
	for title: String in pairs:
		var slider := _slider(title)
		var want: Array = pairs[title]
		assert_float(slider.min_value).is_equal(want[0])
		assert_float(slider.max_value).is_equal(want[1])


## Filling the sliders in is not a player moving four of them, or opening the
## menu would write the file every time.
func test_filling_the_sliders_in_is_not_a_change() -> void:
	_settings.fov_hip = 80.0
	var heard := monitor_signals(_menu)
	_menu.setup(_settings)
	await assert_signal(heard).is_not_emitted("settings_changed")


# --- The pad ---

## [b]A ring, so holding a direction cannot walk off the end of it.[/b] There is
## no focus handling anywhere else in this project, so nothing else would catch
## a neighbour pointing at nothing.
func test_the_focus_ring_wraps_both_ways() -> void:
	var chain: Array[Control] = [_button("Resume"), _button("Settings"),
		_button("Leave"), _button("Quit")]
	for i in chain.size():
		var here := chain[i]
		var below := chain[(i + 1) % chain.size()]
		var above := chain[(i - 1 + chain.size()) % chain.size()]
		assert_object(here.get_node(here.focus_neighbor_bottom)).is_equal(below)
		assert_object(here.get_node(here.focus_neighbor_top)).is_equal(above)
		assert_int(here.focus_mode).is_equal(Control.FOCUS_ALL)


func test_the_settings_panel_is_walkable_too() -> void:
	var chain: Array[Control] = [_slider("Mouseaim"), _slider("Stickaim"),
		_slider("Volume"), _slider("Fieldofview"),
		_menu.get_node("Screen/Settings/Panel/Back") as Button]
	for i in chain.size():
		var here := chain[i]
		assert_object(here.get_node(here.focus_neighbor_bottom)) \
			.is_equal(chain[(i + 1) % chain.size()])
		assert_int(here.focus_mode).is_equal(Control.FOCUS_ALL)


## [b]The menu makes a sound, and the sliders do not (v0.13.3).[/b] The four
## menu sounds were generated and pinned at M11 and nothing played any of them,
## so this is the assertion that the wiring exists at all: walking the ring
## clicks, pressing a button clicks differently, and dragging a slider - which
## fires about seventy-seven times a drag - stays out of it.
##
## The mixer is stood up dry, which is how every harness in this project reads
## back what would have been heard: AudioMixer.cues records the cue before it
## decides whether there is anybody to play it to.
func test_walking_the_menu_makes_a_sound_and_dragging_a_slider_does_not() -> void:
	var mixer := auto_free(AudioMixer.new()) as AudioMixer
	mixer.dry = true
	add_child(mixer)
	_menu.sound(mixer)

	var moves := func() -> int: return mixer.cues_for(SoundBank.UI_MOVE).size()
	var confirms := func() -> int: return mixer.cues_for(SoundBank.UI_CONFIRM).size()

	# A pad walking onto a control is the move sound.
	var before: int = moves.call()
	_button("Leave").grab_focus()
	assert_int(moves.call()).override_failure_message(
		"taking focus made no sound").is_greater(before)

	# Pressing one is the other sound, and not the same one.
	before = confirms.call()
	var walked: int = moves.call()
	_button("Resume").emit_signal("pressed")
	assert_int(confirms.call()).override_failure_message(
		"pressing a button made no sound").is_greater(before)
	assert_int(moves.call()).override_failure_message(
		"pressing a button also moved the selection").is_equal(walked)

	# [b]And the sliders are silent.[/b] value_changed fires per step, so a
	# single drag of the volume would otherwise be dozens of clicks - the same
	# count v0.13.2 measured when it was chasing a different fault through this
	# signal.
	walked = moves.call()
	var said: int = confirms.call()
	var volume := _slider("Volume")
	for step in 12:
		volume.value = volume.min_value + (volume.max_value - volume.min_value) \
			* (float(step) / 11.0)
	assert_int(moves.call()).override_failure_message(
		"dragging a slider clicked %d time(s)" % (moves.call() - walked)).is_equal(walked)
	assert_int(confirms.call()).is_equal(said)


## A screen with no mixer is silent rather than broken: every headless run in
## this project builds menus that nobody will ever hear.
func test_a_menu_with_no_mixer_still_works() -> void:
	_menu.sound(null)
	_menu.open(true)
	_button("Resume").emit_signal("pressed")
	assert_bool(_menu.visible).is_true()
