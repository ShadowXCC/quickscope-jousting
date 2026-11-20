extends CanvasLayer
class_name PauseMenu
## "Reined in" (v0.13.1; on the page kit from M14, docs/UI_FLOW.md §4.10): the menu over a
## match. Its behaviour is unchanged - offline it freezes the match, online it only covers it,
## and it says which - and so is its contract with the arena, which does the freezing: this
## collects a choice and emits it ([signal resumed], [signal leave_requested],
## [signal quit_requested], [signal settings_changed]) and nothing else.
##
## What changed at M14 is everything it is made of. The four-slider panel is gone: THE TINKERER
## opens the same Settings page the main menu does, in this menu's own [MenuStack], and RAGE
## QUIT asks first, as it does on the main menu.
##
## [b]It runs while the tree it covers is stopped[/b] (PROCESS_MODE_ALWAYS), or a frozen match
## would freeze its own menu.

signal resumed()
signal leave_requested()
signal quit_requested()
## A tourney match's two ways out (M20, decided at planning): YIELD forfeits the match and puts you
## out; WITHDRAW goes back to the menus and the match restarts at 0-0 on RESUME.
signal yield_requested()
## JOIN on a Steam invite that arrived during the match (M23). The arena asks before leaving.
signal join_invite_requested()
## LEAVE QUEUE, while a queue runs in the background (M26).
signal leave_queue_requested()
signal withdraw_requested()
## A setting moved. The arena hands the per-player numbers to its views.
signal settings_changed()

## Over the HUD and the killcam caption.
const LAYER := 10

var stack: MenuStack
var panel: PanelContainer

var _screen: Control
var _note: Label
var _buttons := {}
var _store: LocalSettingsStore
## The lobby room, when the match has one (M15): a room's online player can say something from
## here, never with the rifle up (decided at Start M15).
var room: Room
## Whether this match is a tourney's, which swaps Leave for YIELD and WITHDRAW.
var tourney := false
## Whether this match is a Long Road's (M21): YIELD, and SAVE & QUIT where WITHDRAW is.
var road := false
## The match's conditions, one small line under the note (M18): "Valley · Hills · Storm · Night".
var conditions := ""
var _conditions: Label
var _order: Array = []


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_screen = Control.new()
	_screen.name = "Screen"
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.theme = UiKit.theme()
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Stops a click on empty space reaching the arena underneath.
	_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_screen)
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.03, 0.03, 0.04, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_screen.add_child(dim)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(centre)
	panel = PanelContainer.new()
	panel.name = "Main"
	centre.add_child(panel)
	var column := VBoxContainer.new()
	column.name = "Panel"
	panel.add_child(column)
	var title := UiKit.label(Lines.title("pause"), &"Title")
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	_note = UiKit.label("", &"Heading")
	_note.name = "Note"
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_note)
	_conditions = UiKit.label("", &"Crumb")
	_conditions.name = "Conditions"
	_conditions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_conditions)
	var list: Array = []
	for spec: Array in [["join_invite", "JoinInvite", func() -> void: join_invite_requested.emit()],
			["resume", "Resume", _on_resume],
			["leave_queue", "LeaveQueue", func() -> void:
				leave_queue_requested.emit()
				(_buttons["leave_queue"] as Button).visible = false
				UiKit.chain_focus(_order.filter(func(b: Button) -> bool: return b.visible), false)], ["chat", "Chat", _on_chat],
			["tinkerer", "Settings", _on_settings],
			["leave", "Leave", func() -> void: leave_requested.emit()],
			["yield", "Yield", func() -> void: yield_requested.emit()],
			["withdraw", "Withdraw", func() -> void: withdraw_requested.emit()],
			["rage_quit", "Quit", _on_quit]]:
		var labels := Lines.label(String(spec[0]))
		var b := UiKit.button(labels[0], spec[2] as Callable, labels[1])
		b.name = String(spec[1])
		b.custom_minimum_size.x = UiKit.px(360)
		column.add_child(b)
		_buttons[spec[0]] = b
		list.append(b)
	_order = list
	# Only a room's online match has anyone to talk to; open() shows it there.
	(_buttons["chat"] as Button).visible = false
	(_buttons["join_invite"] as Button).visible = false
	(_buttons["leave_queue"] as Button).visible = false
	(_buttons["yield"] as Button).visible = false
	(_buttons["withdraw"] as Button).visible = false
	UiKit.chain_focus(list.filter(func(b: Button) -> bool: return b.visible), false)
	stack = MenuStack.new()
	stack.base = [centre]
	_screen.add_child(stack)
	for b: Button in list:
		b.pressed.connect(stack.sound.select)


## The settings file the Tinkerer writes through. The arena's own store.
func setup(store: LocalSettingsStore) -> void:
	_store = store


## The mixer this menu clicks through (v0.13.3).
func sound(mixer: AudioMixer) -> void:
	if stack != null:
		stack.sound.use(mixer)


## Show it. `frozen` says whether the match really stopped, which is the one thing a player most
## needs told.
func open(frozen: bool) -> void:
	_note.text = Lines.line("pause", "frozen" if frozen else "online")
	_conditions.text = conditions
	_conditions.visible = conditions != ""
	stack.clear()
	var chat := _buttons["chat"] as Button
	chat.visible = room != null and room.active and not room.local
	# A Steam invite not yet answered (M23): JOIN, first in the list but not focused - Resume is.
	var invite := _buttons["join_invite"] as Button
	invite.visible = not SteamLink.pending_invite.is_empty()
	if invite.visible:
		var labels := Lines.label("join_invite")
		invite.text = labels[0] % SteamLink.name_of(int(SteamLink.pending_invite.from)).to_upper()
		invite.tooltip_text = labels[1]
	# A queue running in the background (M26): LEAVE QUEUE, under Resume.
	(_buttons["leave_queue"] as Button).visible = Online.is_queued()
	(_buttons["leave"] as Button).visible = not tourney and not road
	(_buttons["yield"] as Button).visible = tourney or road
	(_buttons["withdraw"] as Button).visible = tourney or road
	if road:
		var labels := Lines.label("road_yield")
		(_buttons["yield"] as Button).text = labels[0]
		(_buttons["yield"] as Button).tooltip_text = labels[1]
		var quit := Lines.label("save_quit")
		(_buttons["withdraw"] as Button).text = quit[0]
		(_buttons["withdraw"] as Button).tooltip_text = quit[1]
	UiKit.chain_focus(_order.filter(func(b: Button) -> bool: return b.visible), false)
	visible = true
	(_buttons["resume"] as Button).grab_focus()


func close() -> void:
	stack.clear()
	visible = false


func is_open() -> bool:
	return visible


## Escape and the pad's Start close it from anywhere in it; cancel goes back a page, and on the
## panel itself resumes. Pages handle their own cancel first, being deeper in the tree.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"pause_menu") and not event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_resume()
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause_menu"):
		get_viewport().set_input_as_handled()
		if stack.depth() > 0:
			stack.pop()
		else:
			_on_resume()


func _on_resume() -> void:
	resumed.emit()


## SAY SOMETHING: the room's chat page, on this menu's stack (M15).
func _on_chat() -> void:
	if room == null:
		return
	var page := ChatPage.new()
	page.room = room
	page.title = Lines.title("chat")
	page.crumbs = PackedStringArray(["Paused", "Chat"])
	stack.push(page)


## THE TINKERER: the shared Settings page, on this menu's stack.
func _on_settings() -> void:
	var page := MenuPages.make("tinkerer") as TinkererPage
	page.store = _store
	page.crumbs = PackedStringArray(["Paused", "Settings"])
	page.changed.connect(func() -> void: settings_changed.emit())
	stack.push(page)


func _on_quit() -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("rage_quit")
	confirm.crumbs = PackedStringArray(["Paused", "Exit to desktop"])
	var stays := Lines.list("rage_quit.stay")
	confirm.no_text = stays[mini(MenuMemory.rage_quit_backs, stays.size() - 1)] if not stays.is_empty() else "Stay"
	confirm.yes_text = Lines.line("rage_quit", "flee", "Quit")
	confirm.confirmed.connect(func() -> void: quit_requested.emit())
	confirm.closed.connect(func() -> void: MenuMemory.rage_quit_backs += 1)
	stack.push(confirm)


## A button by its name, for the checks: "Resume", "Chat", "Settings", "Leave", "Quit".
func button(which: String) -> Button:
	for key: String in _buttons:
		if (_buttons[key] as Button).name == which:
			return _buttons[key]
	return null
