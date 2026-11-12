extends CanvasLayer
class_name PauseMenu
## The menu Escape opens mid-pass: resume, settings, leave, quit.
##
## [b]It replaces a two-press guard, not a menu.[/b] Escape used to hand the
## mouse back and Escape again quit the game outright - a stand-in the arena's
## own comment admitted to, because quitting straight out of a captured cursor
## loses sessions by accident. This is the screen that guard was standing in
## for.
##
## [b]It decides nothing and owns nothing.[/b] Like the [Lobby], it collects a
## choice and emits it: [signal resumed], [signal leave_requested],
## [signal quit_requested] and [signal settings_changed]. The freeze, the mouse
## mode, the input gate and the save file are all [TournamentGrounds]' - which
## is the only node that can see the session, the devices and the store at once.
##
## [b][constant Node.PROCESS_MODE_ALWAYS], because the thing it is on top of may
## be stopped.[/b] Offline the pause is a real tree pause
## ([method NetClock.freeze]), so every node under the arena stops processing;
## a menu that stopped with it could never be dismissed. Online nothing is
## paused and this makes no difference.
##
## [b]Its own event is swallowed, which is the armory's existing pattern.[/b]
## [method Viewport.set_input_as_handled] keeps the press that closed the menu
## from reaching the arena behind it - and it is the only thing it can do,
## because per-player input is polled rather than read off the queue. Taking the
## riders' hands off the controls is a separate job; see
## [member InputDevice.suspended].

## The player wants to carry on.
signal resumed()
## The player wants out of this match, back to the title screen.
signal leave_requested()
## The player wants out of the game.
signal quit_requested()
## A slider moved. The settings object itself has already changed - it is held
## live, not copied - so this is a nudge to apply and save rather than a value.
signal settings_changed()

## Above the killcam caption's 3 and the HUD's 2: for as long as this is up,
## it is what the screen is about.
const LAYER := 10

@onready var _dim: ColorRect = $Screen/Dim
@onready var _main: PanelContainer = $Screen/Main
@onready var _settings_panel: PanelContainer = $Screen/Settings
@onready var _note: Label = $Screen/Main/Panel/Note
@onready var _resume: Button = $Screen/Main/Panel/Resume
@onready var _settings_button: Button = $Screen/Main/Panel/Settings
@onready var _leave: Button = $Screen/Main/Panel/Leave
@onready var _quit: Button = $Screen/Main/Panel/Quit
@onready var _back: Button = $Screen/Settings/Panel/Back

## The live settings. Never a copy: the views are holding this same object.
var _settings: GameSettings

## slider -> the label showing its value, so a row is one thing to rebuild.
var _rows := {}
var _mouse: HSlider
var _stick: HSlider
var _volume: HSlider
var _fov: HSlider
## Set while the sliders are being filled in from the settings, so writing a
## value back does not read as a player moving it.
var _loading := false
## The menu's own voice (v0.13.3). Built with no mixer because this node is
## created before the arena hands one over, and silent until it is.
var _sound := UiSound.through(null)


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	# visible rather than hide(): a CanvasLayer is not a CanvasItem, so the
	# shorthand belongs to its Control children and not to it.
	visible = false
	# Stated here as well as in the scene, because it is load-bearing: a click
	# on empty space must not reach the arena's click-to-recapture branch and
	# grab the cursor back out of a menu the player is using.
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_build_settings()
	_resume.pressed.connect(_on_resume)
	_settings_button.pressed.connect(_on_settings)
	_leave.pressed.connect(func() -> void: leave_requested.emit())
	_quit.pressed.connect(func() -> void: quit_requested.emit())
	_back.pressed.connect(_on_back)
	_sound.press([_resume, _settings_button, _leave, _quit, _back])
	_wire_focus([_resume, _settings_button, _leave, _quit])
	_wire_focus([_mouse, _stick, _volume, _fov, _back])
	# setup() may well have run before this node was in the tree, in which case
	# the sliders did not exist to be filled in.
	_fill()


## The settings this menu edits. The same object the views hold, so moving a
## slider changes what is already on screen.
func setup(settings: GameSettings) -> void:
	_settings = settings
	_fill()


## The mixer this menu clicks through (v0.13.3). The arena's own, so a menu
## opened over a match is heard on the same buses the match is.
func sound(mixer: AudioMixer) -> void:
	_sound.use(mixer)


## Show the menu over a match that is [param frozen], or one that is still
## riding. The difference is a line of text and nothing else: freezing is the
## arena's decision, and it is the one thing a player most needs told.
func open(frozen: bool) -> void:
	_note.text = "The match is stopped." if frozen \
		else "Others are riding. You can still be shot."
	_show_main()
	visible = true
	# Focus before anything else can take it, so a pad can walk the menu with
	# no mouse at all. There is no focus handling anywhere else in this project;
	# see docs/DESIGN.md.
	_resume.grab_focus()


func close() -> void:
	visible = false


func is_open() -> bool:
	return visible


## Escape and the pad's Start close it; Escape out of the settings panel goes
## back one step rather than closing the lot.
##
## [b][method Node._unhandled_input] rather than
## [method Node._unhandled_key_input][/b], because Start is a joypad button and
## the key-only handler never sees one. This node is a child of the arena, and
## unhandled input runs children first, so the arena's own handler is next in
## line and gets nothing this swallows.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"pause_menu"):
		get_viewport().set_input_as_handled()
		if _settings_panel.visible:
			_on_back()
		else:
			_on_resume()
		return
	if event.is_action_pressed(&"ui_cancel"):
		# The pad's B, and Escape again where the action above did not match.
		get_viewport().set_input_as_handled()
		if _settings_panel.visible:
			_on_back()
		else:
			_on_resume()


func _on_resume() -> void:
	resumed.emit()


func _on_settings() -> void:
	_main.hide()
	_settings_panel.show()
	_mouse.grab_focus()


func _on_back() -> void:
	_show_main()
	_settings_button.grab_focus()


func _show_main() -> void:
	_settings_panel.hide()
	_main.show()


# --- The settings panel ---

## Four rows, built in code because they are four of the same thing: a label, a
## slider and a readout. Writing them out four times in the scene file would be
## four places to edit a range that is already stated once, in [GameSettings].
func _build_settings() -> void:
	var rows: VBoxContainer = $Screen/Settings/Panel/Rows
	_mouse = _add_row(rows, "Mouse aim", GameSettings.MOUSE_MIN, GameSettings.MOUSE_MAX, 0.5)
	_stick = _add_row(rows, "Stick aim", GameSettings.STICK_MIN, GameSettings.STICK_MAX, 5.0)
	_volume = _add_row(rows, "Volume", GameSettings.VOLUME_MIN, GameSettings.VOLUME_MAX, 0.05)
	_fov = _add_row(rows, "Field of view", GameSettings.FOV_MIN, GameSettings.FOV_MAX, 1.0)


func _add_row(into: VBoxContainer, title: String, low: float, high: float,
		step: float) -> HSlider:
	var row := HBoxContainer.new()
	row.name = title.replace(" ", "")
	row.add_theme_constant_override(&"separation", 12)
	into.add_child(row)

	var label := Label.new()
	label.name = "Label"
	label.text = title
	label.custom_minimum_size.x = 150.0
	row.add_child(label)

	var slider := HSlider.new()
	slider.name = "Value"
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.custom_minimum_size.x = 210.0
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)

	var readout := Label.new()
	readout.name = "Readout"
	readout.custom_minimum_size.x = 64.0
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(readout)

	_rows[slider] = readout
	slider.value_changed.connect(_on_slider_changed.bind(slider))
	return slider


## Put the settings on the sliders. [member _loading] is what keeps this from
## reading as four players' worth of changes.
func _fill() -> void:
	if _settings == null or _mouse == null:
		return
	_loading = true
	_mouse.value = _settings.mouse_sensitivity
	_stick.value = _settings.stick_sensitivity
	_volume.value = _settings.master_volume
	_fov.value = _settings.fov_hip
	_loading = false
	_refresh_readouts()


func _on_slider_changed(value: float, slider: HSlider) -> void:
	if _loading or _settings == null:
		return
	# Written through the settings object's own setters, which clamp: the
	# slider's range and the clamp agree, and this is the one that is binding.
	if slider == _mouse:
		_settings.mouse_sensitivity = value
	elif slider == _stick:
		_settings.stick_sensitivity = value
	elif slider == _volume:
		_settings.master_volume = value
	elif slider == _fov:
		_settings.fov_hip = value
	_refresh_readouts()
	settings_changed.emit()


func _refresh_readouts() -> void:
	if _settings == null:
		return
	_set_readout(_mouse, "%.1f" % _settings.mouse_sensitivity)
	_set_readout(_stick, "%d°/s" % roundi(_settings.stick_sensitivity))
	_set_readout(_volume, "%d%%" % roundi(_settings.master_volume * 100.0))
	_set_readout(_fov, "%d°" % roundi(_settings.fov_hip))


func _set_readout(slider: HSlider, text: String) -> void:
	var label: Label = _rows.get(slider, null)
	if label != null:
		label.text = text


## A focus ring, wired by hand.
##
## [b]Explicit rather than left to the geometric default, because the default
## is a guess about layout.[/b] Godot resolves an unset neighbour by looking for
## the nearest control in that direction, which works until a row gains a
## second slider or a panel is laid out some other way - and the failure mode is
## a pad that walks into a dead end on a screen nobody tested with a pad. The
## ring also wraps, so holding down past the last button comes back to the
## first.
func _wire_focus(chain: Array) -> void:
	# Each ring is walked out loud. Deliberately here rather than beside the
	# other connections: a control is in a ring exactly when a pad can move
	# onto it, which is exactly when moving onto it should be audible. The
	# sliders are in the second ring and so click as they are stepped onto -
	# but not as they are dragged, which is a different signal and fires about
	# seventy-seven times a drag.
	_sound.walk(chain)
	for i in chain.size():
		var here := chain[i] as Control
		if here == null:
			continue
		var above := chain[(i - 1 + chain.size()) % chain.size()] as Control
		var below := chain[(i + 1) % chain.size()] as Control
		here.focus_mode = Control.FOCUS_ALL
		here.focus_neighbor_top = above.get_path()
		here.focus_previous = above.get_path()
		here.focus_neighbor_bottom = below.get_path()
		here.focus_next = below.get_path()
