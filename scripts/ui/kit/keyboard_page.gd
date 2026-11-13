extends MenuPage
class_name KeyboardPage
## The on-screen keyboard (M14, decided at Start M14): a field reached with a pad opens this
## instead of waiting for keys a pad does not have - an address, a port, a favourite's name, a
## profile's name. A grid of keys walked by the d-pad; X deletes, Y shifts, and Done (or Start)
## hands the text back. A real keyboard types into it too.

signal done(text: String)

var text := ""
## "full", "address" (letters, digits, . : -), or "digits".
var keys := "full"
var max_length := 64

var _shown: Label
var _grid: GridContainer
var _shift := false
var _first: Button

const ROWS_FULL := ["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm.-_", ":/!?@#&()+"]
const ROWS_ADDRESS := ["1234567890", "qwertyuiop", "asdfghjkl-", "zxcvbnm.:_"]
const ROWS_DIGITS := ["123", "456", "789", ".0:"]


func _init() -> void:
	back_text = ""
	prompts = [["delete", "Delete"]]


func _build() -> void:
	if title == "":
		title = Lines.title("keyboard")
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Scroll"
	_shown = UiKit.label("", &"InkStrong")
	_shown.name = "Shown"
	panel.add_child(_shown)
	add_row(panel)
	_grid = GridContainer.new()
	_grid.name = "Keys"
	var rows: Array = ROWS_DIGITS if keys == "digits" else ROWS_ADDRESS if keys == "address" else ROWS_FULL
	_grid.columns = (rows[0] as String).length()
	for row: String in rows:
		for c in row:
			var b := Button.new()
			b.text = c
			b.name = "Key_%d" % c.unicode_at(0)
			b.custom_minimum_size = Vector2(UiKit.px(44), UiKit.px(44))
			b.pressed.connect(_type.bind(c))
			_grid.add_child(b)
			if _first == null:
				_first = b
	body.add_child(_grid)
	var bar := HBoxContainer.new()
	bar.name = "Bar"
	for spec: Array in [["Shift", _toggle_shift], ["Space", _type.bind(" ")], ["Delete", _delete],
			["Done", _finish], ["Cancel", func() -> void: closed.emit()]]:
		var b := UiKit.button(String(spec[0]), spec[1] as Callable)
		b.name = String(spec[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(b)
	body.add_child(bar)
	_refresh()


## The grid walks by geometry - Godot finds the nearest key in each direction - so nothing here
## is chained; only the first key takes the focus.
func chain(focus_now := true) -> void:
	if focus_now and _first != null:
		UiKit.focus_later(_first)


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func _type(c: String) -> void:
	if text.length() >= max_length:
		return
	text += c.to_upper() if _shift else c
	_refresh()


func _delete() -> void:
	text = text.left(maxi(0, text.length() - 1))
	_refresh()


func _toggle_shift() -> void:
	_shift = not _shift
	for b in _grid.get_children():
		var key := b as Button
		if key != null and key.text.length() == 1:
			key.text = key.text.to_upper() if _shift else key.text.to_lower()


func _finish() -> void:
	done.emit(text)
	closed.emit()


func _refresh() -> void:
	if _shown != null:
		_shown.text = text + "_"


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"menu_delete"):
		get_viewport().set_input_as_handled()
		_delete()
	elif event.is_action_pressed(&"menu_star"):
		get_viewport().set_input_as_handled()
		_toggle_shift()
	elif event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed \
			and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START:
		get_viewport().set_input_as_handled()
		_finish()
	elif event is InputEventKey and (event as InputEventKey).pressed:
		var key := event as InputEventKey
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			_finish()
		elif key.unicode >= 32 and key.unicode != 127:
			get_viewport().set_input_as_handled()
			text += char(key.unicode)
			_refresh()
		else:
			super._unhandled_input(event)
	else:
		super._unhandled_input(event)
