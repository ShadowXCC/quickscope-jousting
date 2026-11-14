extends MenuPage
class_name BindingsPage
## The Reins (M16, docs/UI_FLOW.md §4.6): every riding and match control, one key or mouse button
## and one pad input each, remapped by pressing the new one. Reached from the Tinkerer's Controls
## tab, so from the pause menu too.
##
## [b]Settled at Start M16[/b]: riding and match actions only ([constant Bindings.ACTIONS]) - the
## menus' own controls stay fixed, so nobody can lock themselves out; one key and one pad input
## each; a clash swaps the two, and the page says so.
##
## [b]A capture takes the next press of its column's kind[/b]: a key or a mouse button for
## keyboard and mouse, a pad button or a stick or trigger pushed past
## [constant Bindings.AXIS_TAKE] for the pad. While it waits it takes every input there is, so
## nothing else on the page moves. Esc cancels a capture - which is also why Esc can only come
## back to Pause by Default or Reset all - and a pad capture gives up after
## [constant CAPTURE_SEC], because every pad button is one a player may want, B included.
##
## [b]Applied and saved at once[/b], like every other setting: the action map is edited in place
## and every [InputDevice] reads it again, which is what lets this work from the pause menu with a
## match riding behind it.

const CAPTURE_SEC := 5.0
## A capture ignores what arrives this soon after it starts: the tail of the press that opened it.
const ARM_MSEC := 150
## Each column's width, authored at 1280.
const CELL := 230

var store: LocalSettingsStore

var _keys: Array[Button] = []
var _pads: Array[Button] = []
## {action, column, button, deadline, armed} while a capture is waiting, else empty.
var _capture := {}


func _init() -> void:
	prompts = [["delete", "Default"]]


func _build() -> void:
	var head := HBoxContainer.new()
	head.name = "Columns"
	head.add_theme_constant_override(&"separation", UiKit.px(6))
	for spec: Array in [["", 1.0], ["Keyboard + mouse", 0.0], ["Pad", 0.0]]:
		var l := UiKit.label(String(spec[0]), &"Heading")
		if float(spec[1]) > 0.0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			l.custom_minimum_size.x = UiKit.px(CELL)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(l)
	body.add_child(head)
	for action in Bindings.ACTIONS:
		add_row(_row(action))
	var labels := Lines.label("reset_bindings")
	var reset := UiKit.button(labels[0], _ask_reset, labels[1])
	reset.name = "ResetAll"
	add_action(reset)
	_refresh()


func _bindings() -> Bindings:
	return store.bindings if store != null else SettingsApply.bindings


func _row(action: StringName) -> ActionRow:
	var row := ActionRow.new()
	row.name = "Row_%s" % action
	row.add_theme_constant_override(&"separation", UiKit.px(6))
	var l := UiKit.label(Lines.line("actions", String(action)), &"Strong")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	for column: Bindings.Column in [Bindings.Column.KEYS, Bindings.Column.PAD]:
		var b := UiKit.button("", _begin.bind(action, column),
			"%s, %s. Press to rebind" % [Lines.line("actions", String(action)),
				"keyboard and mouse" if column == Bindings.Column.KEYS else "pad"])
		b.name = "%s_%s" % ["Keys" if column == Bindings.Column.KEYS else "Pad", action]
		b.custom_minimum_size.x = UiKit.px(CELL)
		# A fixed width, or one long name pushes its row's cells out of line with the rest.
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.set_meta(&"action", action)
		b.set_meta(&"column", column)
		row.add_child(b)
		if column == Bindings.Column.KEYS:
			_keys.append(b)
			row.key = b
		else:
			_pads.append(b)
	return row


## Up and down walk a column; left and right cross between them.
func chain(focus_now := true) -> void:
	super.chain(focus_now)
	for i in _keys.size():
		var k := _keys[i]
		var p := _pads[i]
		for pair: Array in [[k, p], [p, k]]:
			(pair[0] as Control).focus_neighbor_left = (pair[0] as Control).get_path_to(pair[1])
			(pair[0] as Control).focus_neighbor_right = (pair[0] as Control).get_path_to(pair[1])
		var above: Control = _pads[i - 1] if i > 0 else k.get_node_or_null(k.focus_neighbor_top) as Control
		var below: Control = _pads[i + 1] if i + 1 < _pads.size() else k.get_node_or_null(k.focus_neighbor_bottom) as Control
		if above != null:
			p.focus_neighbor_top = p.get_path_to(above)
		if below != null:
			p.focus_neighbor_bottom = p.get_path_to(below)


func _refresh() -> void:
	var b := _bindings()
	var family := Glyphs.last_family if Glyphs.last_family != "keyboard" else "xbox"
	for list: Array in [_keys, _pads]:
		for button: Button in list:
			var action: StringName = button.get_meta(&"action")
			var column: Bindings.Column = button.get_meta(&"column")
			var text := Bindings.name_of(b.event_of(action, column), family)
			if text == "":
				text = Lines.line("misc", "mouse_aims") if column == Bindings.Column.KEYS \
					and String(action).begins_with("aim_") else "—"
			button.text = text


# --- Capture ---

func _begin(action: StringName, column: Bindings.Column) -> void:
	if not _capture.is_empty():
		return
	var button := (_keys if column == Bindings.Column.KEYS else _pads)[Bindings.ACTIONS.find(action)]
	_capture = {"action": action, "column": column, "button": button,
		"deadline": Time.get_ticks_msec() + int(CAPTURE_SEC * 1000.0),
		"armed": Time.get_ticks_msec() + ARM_MSEC}
	button.text = "…"
	_prompt()


func capturing() -> bool:
	return not _capture.is_empty()


## The mouse does not move the focus off the cell waiting for a key (v0.16.1).
func holds_focus() -> bool:
	return capturing()


func _prompt() -> void:
	var name := Lines.line("actions", String(_capture.action))
	if int(_capture.column) == Bindings.Column.KEYS:
		say(Lines.line("misc", "press_key") % name)
	else:
		var left := ceili(maxf(0.0, float(int(_capture.deadline) - Time.get_ticks_msec())) / 1000.0)
		say(Lines.line("misc", "press_pad") % [name, left])


func _process(_delta: float) -> void:
	if _capture.is_empty():
		return
	if Time.get_ticks_msec() >= int(_capture.deadline):
		_cancel()
	elif int(_capture.column) == Bindings.Column.PAD:
		_prompt()


func _input(event: InputEvent) -> void:
	if _capture.is_empty() or not is_visible_in_tree() or event is InputEventMouseMotion:
		return
	# Everything goes to the capture while it waits: nothing else on the page may move.
	get_viewport().set_input_as_handled()
	var key := event as InputEventKey
	if key != null and key.pressed and key.physical_keycode == KEY_ESCAPE:
		_cancel()
		return
	if Time.get_ticks_msec() < int(_capture.armed):
		return
	if Bindings.takes(event, int(_capture.column) as Bindings.Column):
		_take(event)


func _take(event: InputEvent) -> void:
	var action: StringName = _capture.action
	var button: Button = _capture.button
	_capture = {}
	var b := _bindings()
	var gave := b.bind(action, event)
	_store_and_apply()
	_refresh()
	var name := Lines.line("actions", String(action))
	if gave != &"":
		say(Lines.line("misc", "swapped") % [name, Lines.line("actions", String(gave))])
	else:
		say(Lines.line("misc", "bound") % [name, button.text])
	var s := stack()
	if s != null:
		s.sound.select()
		if s.fx != null:
			s.fx.flash(button)
	print("[bindings] %s · %s" % [name, b.describe()])
	button.grab_focus()


func _cancel() -> void:
	var button: Button = _capture.get("button", null)
	_capture = {}
	_refresh()
	say(Lines.line("misc", "cancelled"))
	if button != null:
		button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and _capture.is_empty() and event.is_action_pressed(&"menu_delete"):
		var focus := UiKit.focus_owner(self)
		if focus != null and focus.has_meta(&"action"):
			get_viewport().set_input_as_handled()
			_default(focus.get_meta(&"action"), focus.get_meta(&"column"))
			return
	super._unhandled_input(event)


## One cell back to how it shipped (Backspace, or a pad's X).
func _default(action: StringName, column: Bindings.Column) -> void:
	var shipped := Bindings.default_of(action, column)
	var b := _bindings()
	if shipped == null:
		return
	var gave := b.bind(action, shipped)
	_store_and_apply()
	_refresh()
	var name := Lines.line("actions", String(action))
	say(Lines.line("misc", "swapped") % [name, Lines.line("actions", String(gave))] if gave != &"" \
		else Lines.line("misc", "bound") % [name, Bindings.name_of(shipped)])


func _ask_reset() -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("reset_bindings")
	confirm.crumbs = crumbs + PackedStringArray(["Reset all"])
	confirm.no_text = "Keep them"
	confirm.yes_text = "Reset"
	confirm.confirmed.connect(func() -> void:
		_bindings().reset_all()
		_store_and_apply()
		_refresh()
		confirm.closed.emit())
	open_over(confirm)


func _store_and_apply() -> void:
	SettingsApply.apply_bindings(_bindings())
	if store != null:
		store.touch()
		var err := store.flush()
		if err != OK:
			say("Could not save the bindings: error %d" % err)


## Never leave with a capture waiting.
func back() -> void:
	if not _capture.is_empty():
		_cancel()
		return
	super.back()


## One action's row: its keyboard cell is what the page's focus chain walks, and its pad cell is
## reached across from it (see [method BindingsPage.chain]).
class ActionRow extends HBoxContainer:
	var key: Button

	func focus_rows() -> Array:
		return [key]
