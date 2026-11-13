extends GdUnitTestSuite
## The pause menu (v0.13.1; on the page kit from M14, docs/UI_FLOW.md §4.10).
##
## What it has to keep doing: run while the tree it covers is stopped, hear the key that closes
## it, say whether the match really stopped, and ask for one thing per button and nothing else.
## What M14 changed: THE TINKERER is the shared Settings page on this menu's own stack, and
## RAGE QUIT asks first.

const MENU := "res://scenes/ui/pause_menu.tscn"
const DIR := "user://tests"

var _menu: PauseMenu
var _store: LocalSettingsStore
var _path := ""


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_path = "%s/pause_settings_%d.json" % [DIR, Time.get_ticks_usec()]
	_store = LocalSettingsStore.new(_path)
	_menu = auto_free(load(MENU).instantiate()) as PauseMenu
	add_child(_menu)
	_menu.setup(_store)


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _press_key(keycode: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# --- What only a paused game would have shown you ---

func test_it_runs_while_the_tree_it_covers_is_stopped() -> void:
	assert_int(_menu.process_mode).is_equal(Node.PROCESS_MODE_ALWAYS)
	assert_bool(_menu.button("Resume").can_process()).is_true()


func test_escape_still_reaches_it_while_the_tree_is_stopped() -> void:
	_menu.open(true)
	var heard := monitor_signals(_menu)
	get_tree().paused = true
	assert_bool(_menu.is_processing_unhandled_input()).is_true()
	_press_key(KEY_ESCAPE, true)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().paused = false
	_press_key(KEY_ESCAPE, false)
	await assert_signal(heard).is_emitted("resumed")


func test_it_draws_over_the_hud_and_the_killcam_caption() -> void:
	assert_int(_menu.layer).is_equal(PauseMenu.LAYER)
	assert_int(_menu.layer).is_greater(3)


func test_a_click_on_empty_space_cannot_reach_the_arena() -> void:
	var dim := _menu.get_node("Screen/Dim") as ColorRect
	assert_int(dim.mouse_filter).is_equal(Control.MOUSE_FILTER_STOP)
	assert_float(dim.anchor_right).is_equal(1.0)
	assert_float(dim.anchor_bottom).is_equal(1.0)


# --- Opening and closing ---

func test_it_starts_hidden() -> void:
	assert_bool(_menu.is_open()).is_false()


func test_it_says_whether_the_match_actually_stopped() -> void:
	var note := _menu.get_node("Screen/Centre/Main/Panel/Note") as Label
	_menu.open(true)
	var frozen := note.text
	_menu.close()
	_menu.open(false)
	assert_str(note.text).is_not_equal(frozen)
	assert_str(frozen).is_equal(Lines.line("pause", "frozen"))


func test_opening_it_puts_the_focus_somewhere_a_pad_can_use() -> void:
	_menu.open(true)
	assert_object(get_viewport().gui_get_focus_owner()).is_same(_menu.button("Resume"))


func test_the_tinkerer_is_a_page_over_it_and_cancel_comes_back() -> void:
	_menu.open(true)
	_menu.button("Settings").pressed.emit()
	assert_int(_menu.stack.depth()).is_equal(1)
	assert_object(_menu.stack.top()).is_instanceof(TinkererPage)
	assert_bool(_menu.panel.is_visible_in_tree()).is_false()
	_menu.stack.pop()
	assert_int(_menu.stack.depth()).is_equal(0)
	assert_bool(_menu.panel.is_visible_in_tree()).is_true()


func test_each_button_asks_for_exactly_one_thing() -> void:
	_menu.open(true)
	var heard := monitor_signals(_menu)
	_menu.button("Resume").pressed.emit()
	await assert_signal(heard).is_emitted("resumed")
	_menu.button("Leave").pressed.emit()
	await assert_signal(heard).is_emitted("leave_requested")
	# Rage Quit asks first; only the second answer quits.
	_menu.button("Quit").pressed.emit()
	await assert_signal(heard).wait_until(50).is_not_emitted("quit_requested")
	var confirm := _menu.stack.top() as ConfirmPage
	assert_object(confirm).is_not_null()
	(confirm.row_named("Yes") as Button).pressed.emit()
	await assert_signal(heard).is_emitted("quit_requested")


func test_it_neither_pauses_nor_quits_by_itself() -> void:
	_menu.open(true)
	assert_bool(get_tree().paused).is_false()
	_menu.close()
	assert_bool(get_tree().paused).is_false()


func test_a_setting_moved_in_the_tinkerer_reaches_the_settings_and_says_so() -> void:
	_menu.open(true)
	_menu.button("Settings").pressed.emit()
	var page := _menu.stack.top() as TinkererPage
	var heard := monitor_signals(_menu)
	var row := page.row_named("Mouse aim") as HSlider
	assert_object(row).is_not_null()
	row.value = 20.0
	await assert_signal(heard).is_emitted("settings_changed")
	assert_float(_store.settings.mouse_sensitivity).is_equal(20.0)
	# Refused by the settings rather than by the slider: the clamp is the settings' own.
	_store.settings.mouse_sensitivity = 9000.0
	assert_float(_store.settings.mouse_sensitivity).is_equal(GameSettings.MOUSE_MAX)


func test_the_focus_ring_wraps_both_ways() -> void:
	var order := ["Resume", "Settings", "Leave", "Quit"]
	for i in order.size():
		var here := _menu.button(order[i])
		var below := _menu.button(order[(i + 1) % order.size()])
		var above := _menu.button(order[(i - 1 + order.size()) % order.size()])
		assert_object(here.get_node(here.focus_neighbor_bottom)).is_equal(below)
		assert_object(here.get_node(here.focus_neighbor_top)).is_equal(above)


func test_walking_the_menu_makes_a_sound_and_pressing_another() -> void:
	var mixer := auto_free(AudioMixer.new()) as AudioMixer
	mixer.dry = true
	add_child(mixer)
	_menu.sound(mixer)
	_menu.open(true)
	var moves := func() -> int: return mixer.cues_for(SoundBank.UI_MOVE).size()
	var ticks := func() -> int: return mixer.cues_for(SoundBank.UI_TICK).size()
	var before: int = moves.call()
	_menu.button("Leave").grab_focus()
	assert_int(moves.call()).override_failure_message("taking focus made no sound").is_greater(before)
	before = ticks.call()
	_menu.button("Resume").pressed.emit()
	assert_int(ticks.call()).override_failure_message("pressing made no sound").is_greater(before)


func test_a_menu_with_no_mixer_still_works() -> void:
	_menu.sound(null)
	_menu.open(true)
	_menu.button("Resume").pressed.emit()
	assert_bool(_menu.visible).is_true()
