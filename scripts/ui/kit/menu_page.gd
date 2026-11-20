extends Control
class_name MenuPage
## A full-screen page (M14, docs/UI_FLOW.md §1, §2.4): the breadcrumb, the title, a scrolling
## body, an optional right pane, an action bar and a PromptBar, over the attract joust blurred
## and dimmed. Cancel goes back from anywhere on it (`closed`), and a Back row does the same for
## the mouse.
##
## Ported from nOSS (game/ui/page/menu_page.gd). Kept: the body scrolls to the focused row
## itself, rows are chained top to bottom with wrapping, and the page's main action sits in an
## action bar that never scrolls away. New here: [member key], the name MenuMemory rebuilds a
## route from, and [member discord], the line Discord shows while this page is on top.
##
## Build it in _build(), or from outside with add_row() and then chain(). Pages go on a
## MenuStack, which shows one at a time.

signal closed

## Margins and the body's widest, at 1280x800 (UiKit.px scales them).
const MARGIN := 40.0
const BODY_MAX_WIDTH := 760.0
const PANE_MIN_WIDTH := 1000.0
const REVEAL_MARGIN := 12

var title := ""
## Every name on the way, this page's last: "Multiplayer", "Private", "Host".
var crumbs: PackedStringArray = []
## What MenuMemory calls this page, to come back to it after a match. Empty: not a stop on a
## route (a confirm, the keyboard).
var key: StringName = &""
## The Discord status while this page is on top (docs/UI_FLOW.md §6). Empty: the page under's.
var discord := ""
## How far the joust behind is dimmed, 0..1.
var dim := 0.68
var back_text := "Back"
var back_hint := ""
## Whether the on-screen Back button does what B does - [method back] - rather than only closing the
## page. A page whose way out has to ask first (the Pavilion, v0.26.1) sets it: its Leave button
## closed the page and left the player on the server, unready and with nothing over the arena.
var back_button_asks := false
## Prompt entries besides Select and Back: [what, label] (PromptBar).
var prompts: Array = []
var autofocus := true

var body: VBoxContainer
var back_button: Button
var prompt_bar: PromptBar
var note_label: Label

var _scroll: ScrollContainer
var _frame: MarginContainer
var _footer: MarginContainer
var _actions: HBoxContainer
var _action_list: Array[Control] = []
var _pane: VBoxContainer
var _margin: MarginContainer
var _head: VBoxContainer
var _title_label: Label
var _crumb_label: Label
var _rows: Array[Control] = []
var _reveal_id := 0
var _backdrop: ColorRect


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_backdrop = ColorRect.new()
	_backdrop.name = "Backdrop"
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/ui_backdrop.gdshader") as Shader
	mat.set_shader_parameter(&"dim", dim)
	_backdrop.material = mat
	add_child(_backdrop)
	_margin = MarginContainer.new()
	_margin.name = "Margin"
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_margin)
	var column := VBoxContainer.new()
	column.name = "Column"
	_margin.add_child(column)
	_head = VBoxContainer.new()
	_head.name = "Head"
	column.add_child(_head)
	_crumb_label = UiKit.label("", &"Crumb")
	_crumb_label.name = "Crumbs"
	_crumb_label.clip_text = true
	_head.add_child(_crumb_label)
	_title_label = UiKit.label("", &"Title")
	_title_label.name = "Title"
	_head.add_child(_title_label)
	var content := HBoxContainer.new()
	content.name = "Content"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(content)
	var main := VBoxContainer.new()
	main.name = "Main"
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_stretch_ratio = 55.0
	content.add_child(main)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_scroll)
	_footer = MarginContainer.new()
	_footer.name = "Footer"
	_footer.visible = false
	main.add_child(_footer)
	_actions = HBoxContainer.new()
	_actions.name = "Actions"
	_footer.add_child(_actions)
	_frame = MarginContainer.new()
	_frame.name = "Frame"
	_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_frame)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	_frame.add_child(rows)
	body = VBoxContainer.new()
	body.name = "Body"
	rows.add_child(body)
	note_label = UiKit.label("", &"Heading")
	note_label.name = "Note"
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.visible = false
	main.add_child(note_label)
	main.move_child(note_label, _footer.get_index())
	_pane = VBoxContainer.new()
	_pane.name = "Pane"
	_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pane.size_flags_stretch_ratio = 45.0
	_pane.visible = false
	content.add_child(_pane)
	prompt_bar = PromptBar.new()
	prompt_bar.extra = prompts
	column.add_child(prompt_bar)
	refresh_header()
	_build()
	if back_text:
		back_button = UiKit.button(back_text, func() -> void:
			if back_button_asks:
				back()
			else:
				closed.emit(), back_hint if back_hint else "Back one page")
		back_button.name = "Back"
		_wire(back_button)
		if _action_list.is_empty():
			rows.add_child(back_button)
		else:
			back_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_actions.add_child(back_button)
			_actions.move_child(back_button, 0)
			_footer.visible = true
	chain(autofocus)
	resized.connect(_fit)
	_scroll.resized.connect(_fit)
	UiKit.on_refit(_fit)
	_fit.call_deferred()


## Fills the body (pages override it).
func _build() -> void:
	pass


func _enter_tree() -> void:
	get_viewport().gui_focus_changed.connect(_on_focus_changed)


func _exit_tree() -> void:
	get_viewport().gui_focus_changed.disconnect(_on_focus_changed)


func refresh_header() -> void:
	if _title_label == null:
		return
	_title_label.text = title
	_crumb_label.text = " › ".join(crumbs)
	_crumb_label.visible = not crumbs.is_empty()


## Adds a row to the body. Buttons click (the stack's voice) and flash (its fx) when pressed.
func add_row(c: Control) -> Control:
	body.add_child(c)
	_rows.append(c)
	_wire(c)
	return c


func _wire(c: Control) -> void:
	var target := UiKit.focus_target(c)
	if target is BaseButton and not (target as BaseButton).pressed.is_connected(_pressed):
		(target as BaseButton).pressed.connect(_pressed.bind(target))
	if target is LineEdit and not (target as LineEdit).gui_input.is_connected(_field_input):
		(target as LineEdit).gui_input.connect(_field_input.bind(target))


## A pad's A on a text field opens the on-screen keyboard (decided at Start M14), which hands
## the text back through the field's own signal - so the page sees a typed change either way.
func _field_input(event: InputEvent, field: LineEdit) -> void:
	var pad := event as InputEventJoypadButton
	if pad == null or not pad.pressed or pad.button_index != JOY_BUTTON_A:
		return
	field.accept_event()
	open_keyboard(String(field.accessibility_name), field.text,
		field.max_length if field.max_length > 0 else 64, String(field.get_meta(&"keys", "full")),
		func(t: String) -> void:
			if is_instance_valid(field):
				field.text = t
				field.text_changed.emit(t))


## An on-screen keyboard for [param text], handing the result to [param done].
##
## [b]Steam's on a Deck, else the game's own (decided at Start M23).[/b] Steam's is what a Deck
## player knows, and only Steam can say whether it will show one (Game Mode, Steam running) - so it
## is asked first, and the M14 [KeyboardPage] opens whenever it says no.
func open_keyboard(heading: String, text: String, max_length: int, keys: String, done: Callable) -> void:
	if SteamLink.deck_keyboard(heading, text, max_length, done):
		return
	var keyboard := KeyboardPage.new()
	keyboard.title = heading
	keyboard.text = text
	keyboard.max_length = max_length
	keyboard.keys = keys
	keyboard.done.connect(done)
	open_over(keyboard)


func _pressed(b: Control) -> void:
	if b.get_meta(&"locked", false):
		return
	var stack := stack()
	if stack == null:
		return
	if b.get_meta(&"big", false):
		stack.sound.big()
	else:
		stack.sound.select()
	if stack.fx and is_instance_valid(b) and b.is_inside_tree():
		stack.fx.flash(b)


## The MenuStack this page is on, if any.
func stack() -> MenuStack:
	var p := get_parent()
	while p != null and not (p is MenuStack):
		p = p.get_parent()
	return p as MenuStack


## The rows again (another tab): `build` adds them, the focus goes to what `pick` returns (null:
## the first row), and only then do the old ones go, so the focus never drops on the way.
func rebuild_rows(build: Callable, pick := Callable()) -> void:
	var old := body
	old.name = &"OldBody"
	body = VBoxContainer.new()
	body.name = &"Body"
	old.add_sibling(body)
	_rows.clear()
	build.call()
	chain(false)
	var target: Control = pick.call() if pick.is_valid() else null
	if target:
		target.grab_focus()
	else:
		focus_first()
	old.get_parent().remove_child(old)
	old.queue_free()


## Adds `c` to the action bar under the body (a page's "Ride"), after the rows in the focus order.
func add_action(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions.add_child(c)
	_action_list.append(c)
	_footer.visible = true
	_wire(c)
	return c


## A group's heading in the body.
func add_heading(text: String) -> Label:
	var l := UiKit.label(text, &"Heading")
	body.add_child(l)
	return l


## A line of text in the body.
func add_text(text: String, variation: StringName = &"Note") -> Label:
	var l := UiKit.label(text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(l)
	return l


## Puts `c` under the title, above the body (a TabRow).
func add_header(c: Control) -> void:
	_title_label.add_sibling(c)


## Puts `c` under the body, above the prompt bar (a help line).
func add_footer(c: Control) -> void:
	prompt_bar.add_sibling(c)
	prompt_bar.get_parent().move_child(c, prompt_bar.get_index())


## Say something over the action bar: a failed join's reason, a locked tile's joke.
func say(text: String) -> void:
	if note_label == null:
		return
	note_label.text = text
	note_label.visible = text != ""


## Opens `page` over this one, on the stack this one is on.
func open_over(page: Control, on_back := Callable()) -> void:
	var s := stack()
	if s == null:
		return
	if page is MenuPage and (page as MenuPage).crumbs.is_empty():
		(page as MenuPage).crumbs = crumbs + PackedStringArray([(page as MenuPage).title])
	s.push(page)
	if on_back.is_valid():
		page.connect(&"closed", on_back)


func set_pane(c: Control) -> void:
	for old in _pane.get_children():
		_pane.remove_child(old)
		old.queue_free()
	if c:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_pane.add_child(c)
	_fit()


func chain(focus_now := true) -> void:
	UiKit.chain_focus(_focus_list(), false)
	_link_actions()
	if focus_now:
		_focus_when_ready.call_deferred()


func _focus_when_ready() -> void:
	if is_inside_tree() and is_visible_in_tree():
		focus_first()


## The first row takes the focus; pages with a better idea override this.
func focus_first() -> void:
	for c: Control in _focus_list():
		var target := UiKit.focus_target(c)
		if target and target.is_visible_in_tree():
			target.grab_focus()
			return


## The row whose button reads `text` (or whose name is it), for MenuMemory's focus and the checks.
func row_named(text: String) -> Control:
	for c: Control in _focus_list():
		var t := UiKit.focus_target(c)
		if t == null:
			continue
		if String(t.accessibility_name).begins_with(text) or String(t.name) == text \
				or (t is Button and (t as Button).text == text):
			return t
	return null


## The rows, in focus order. A row that offers several controls of its own (a [DeviceRoster]'s
## profile pickers, M16) answers [code]focus_rows()[/code], and those take its place.
func _focus_list() -> Array:
	var list: Array = []
	for c: Control in _rows:
		if c.has_method(&"focus_rows"):
			list.append_array(c.call(&"focus_rows"))
		else:
			list.append(c)
	list.append_array(_action_list)
	if back_button:
		list.append(back_button)
	return list


func _link_actions() -> void:
	if _action_list.is_empty():
		return
	var bar := _actions.get_children().filter(func(c: Node) -> bool:
		return c is Control and UiKit.focus_target(c) != null)
	for i in bar.size():
		var c := UiKit.focus_target(bar[i])
		c.focus_neighbor_left = c.get_path_to(UiKit.focus_target(bar[maxi(i - 1, 0)]))
		c.focus_neighbor_right = c.get_path_to(UiKit.focus_target(bar[mini(i + 1, bar.size() - 1)]))


func scroll() -> ScrollContainer:
	return _scroll


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel"):
		var focus := UiKit.focus_owner(self)
		if focus is LineEdit and (focus as LineEdit).is_editing():
			return
		get_viewport().set_input_as_handled()
		back()


## Whether the mouse may move the focus on this page just now (MenuStack._hover, v0.16.1). The
## Reins say no while they wait for a key.
func holds_focus() -> bool:
	return false


## Cancel on this page. Pages that ask first override it.
func back() -> void:
	closed.emit()


func _fit() -> void:
	if _scroll == null or not is_inside_tree():
		return
	var m := UiKit.px(MARGIN)
	for side: String in ["left", "right", "top", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, m)
	_pane.visible = _pane.get_child_count() > 0 and size.x >= UiKit.px(PANE_MIN_WIDTH)
	var side := UiKit.frame_scale() * 3
	# From the page's own width, which nothing inside it can move (M26). The scroll's width is the
	# same while the content fits, but an action bar wider than the column widens the scroll, which
	# widened these margins, which widened the column: a headless Reckoning with three ways out looped
	# until "Message queue out of memory" and a segfault. TourneyPage found the same at M20.
	if not _pane.visible:
		side = maxi(side, floori((size.x - 2.0 * m - UiKit.px(BODY_MAX_WIDTH)) / 2.0))
	for frame: MarginContainer in [_frame, _footer]:
		frame.add_theme_constant_override(&"margin_left", side)
		frame.add_theme_constant_override(&"margin_right", side)
		frame.add_theme_constant_override(&"margin_top", UiKit.frame_scale() * 2)
		frame.add_theme_constant_override(&"margin_bottom", UiKit.frame_scale() * 2)
	var c := UiKit.focus_owner(self)
	if c and _scroll.is_ancestor_of(c):
		_queue_reveal(c)


func _on_focus_changed(c: Control) -> void:
	if c and _scroll and _scroll.is_ancestor_of(c):
		_queue_reveal(c)
	_focused(c)


## The focus moved. Pages that follow it override this.
func _focused(_c: Control) -> void:
	pass


func _queue_reveal(c: Control) -> void:
	_reveal_id = c.get_instance_id()
	var tree := get_tree()
	if tree and not tree.process_frame.is_connected(_reveal):
		tree.process_frame.connect(_reveal, CONNECT_ONE_SHOT)


func _reveal() -> void:
	var c := instance_from_id(_reveal_id) as Control
	if c == null or not c.is_inside_tree() or not _scroll.is_ancestor_of(c):
		return
	var xf := _scroll.get_global_transform().affine_inverse() * c.get_global_transform()
	var top := xf.origin.y
	var bottom := top + c.size.y * xf.get_scale().y
	var room := _scroll.size.y
	if top < REVEAL_MARGIN:
		_scroll.scroll_vertical += floori(top) - REVEAL_MARGIN
	elif bottom > room - REVEAL_MARGIN:
		_scroll.scroll_vertical += ceili(bottom - room) + REVEAL_MARGIN
