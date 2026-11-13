extends ScrollContainer
class_name TabRow
## A row of tabs on a page (M14, docs/UI_FLOW.md §2.4): the current one underlined in neon.
## ui_tab_prev and ui_tab_next (Q/E, the bumpers) switch from anywhere on the page while it
## shows, wrapping, but not while a text field is being typed in; left and right on the row
## switch too. Ported from nOSS (game/ui/page/tab_row.gd).

## The tab is now `index`: picked on the row itself when `on_row`, by a bumper when not.
signal changed(index: int, on_row: bool)

var tabs: PackedStringArray = []
var current := 0

var _buttons: Array[Button] = []
var _group := ButtonGroup.new()


func _init(names := PackedStringArray()) -> void:
	name = "Tabs"
	tabs = names
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	for i in tabs.size():
		var b := Button.new()
		b.name = tabs[i].validate_node_name()
		b.text = tabs[i]
		b.accessibility_name = tabs[i]
		b.toggle_mode = true
		b.button_group = _group
		b.button_pressed = i == current
		_style(b)
		b.toggled.connect(func(on: bool) -> void:
			if on and i != current:
				_pick(i, true))
		b.gui_input.connect(_on_button_input.bind(b))
		row.add_child(b)
		_buttons.append(b)
	custom_minimum_size.y = row.get_combined_minimum_size().y
	UiKit.on_refit(_restyle)


func _restyle() -> void:
	for b in _buttons:
		_style(b)


func button(i := -1) -> Button:
	i = current if i < 0 else i
	return _buttons[i] if i >= 0 and i < _buttons.size() else null


## Makes tab `i` current, without `changed`.
func select(i: int) -> void:
	current = clampi(i, 0, maxi(tabs.size() - 1, 0))
	for j in _buttons.size():
		_buttons[j].set_pressed_no_signal(j == current)
	var b := button()
	if b:
		_show.call_deferred(b)


## The other tabs lead up and down where the current one does.
func link() -> void:
	var b := button()
	if b == null:
		return
	for other in _buttons:
		if other != b:
			other.focus_neighbor_top = b.focus_neighbor_top
			other.focus_neighbor_bottom = b.focus_neighbor_bottom
			other.focus_previous = b.focus_previous
			other.focus_next = b.focus_next


func _pick(i: int, on_row: bool) -> void:
	select(i)
	changed.emit(current, on_row)


func _unhandled_input(event: InputEvent) -> void:
	if tabs.size() < 2 or not is_visible_in_tree():
		return
	var d := -1 if event.is_action_pressed(&"ui_tab_prev") else 1 if event.is_action_pressed(&"ui_tab_next") else 0
	if d == 0:
		return
	var focus := UiKit.focus_owner(self)
	if focus is LineEdit and (focus as LineEdit).is_editing():
		return
	get_viewport().set_input_as_handled()
	_pick(posmod(current + d, tabs.size()), focus != null and is_ancestor_of(focus))


func _on_button_input(event: InputEvent, b: Button) -> void:
	var d := -1 if event.is_action_pressed(&"ui_left", true) else 1 if event.is_action_pressed(&"ui_right", true) else 0
	if d == 0:
		return
	b.accept_event()
	if tabs.size() > 1:
		_pick(posmod(current + d, tabs.size()), true)


func _show(b: Button) -> void:
	if is_instance_valid(b) and b.is_inside_tree():
		ensure_control_visible(b)


## Flat tabs: the current one parchment and underlined in neon, the others muted.
static func _style(b: Button) -> void:
	var k := UiKit.frame_scale()
	var flat := StyleBoxFlat.new()
	flat.bg_color = Color(0, 0, 0, 0.35)
	flat.set_content_margin_all(4 * k)
	flat.content_margin_left = 8 * k
	flat.content_margin_right = 8 * k
	var under := flat.duplicate() as StyleBoxFlat
	under.border_color = UiKit.NEON
	under.border_width_bottom = 2 * k
	var hover := flat.duplicate() as StyleBoxFlat
	hover.bg_color = Color(UiKit.BRASS, 0.35)
	var focus := flat.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = UiKit.NEON
	focus.set_border_width_all(k)
	b.add_theme_stylebox_override(&"normal", flat)
	b.add_theme_stylebox_override(&"hover", hover)
	b.add_theme_stylebox_override(&"pressed", under)
	b.add_theme_stylebox_override(&"hover_pressed", under)
	b.add_theme_stylebox_override(&"focus", focus)
	b.add_theme_font_size_override(&"font_size", UiKit.gamer_size(0))
	b.add_theme_color_override(&"font_color", UiKit.MUTED)
	b.add_theme_color_override(&"font_hover_color", Color.WHITE)
	b.add_theme_color_override(&"font_pressed_color", UiKit.PARCHMENT)
	b.add_theme_color_override(&"font_hover_pressed_color", UiKit.PARCHMENT)
	b.add_theme_color_override(&"font_focus_color", Color.WHITE)
