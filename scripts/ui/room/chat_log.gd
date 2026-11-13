extends VBoxContainer
class_name ChatLog
## The room's chat as it stands (M15, docs/UI_FLOW.md §4.9): the newest lines, a name and what
## they said, quick-chat in the herald's colour. Read-only: speaking is the [ChatPage]'s job, so a
## pad never has to walk past this to reach anything.
##
## Typed chat may hold characters the pixel faces lack; the theme's fallback chain hands those to
## Godot's default font (docs/UI_FLOW.md §2.1), so nothing here has to care.

var room: Room
## How many of the newest lines to show.
var lines := 10
## Whether to head the log with its name. Off on the chat page, whose title already says it.
var heading := true

var _rows: VBoxContainer
var _empty: Label


func _init(p_room: Room = null, p_lines := 10, p_heading := true) -> void:
	room = p_room
	lines = p_lines
	heading = p_heading
	name = "ChatLog"
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	if heading:
		add_child(UiKit.label(Lines.title("chat"), &"Heading"))
	_rows = VBoxContainer.new()
	_rows.name = "Lines"
	add_child(_rows)
	_empty = UiKit.label(Lines.line("room", "chat_empty"), &"Crumb")
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_empty)
	if room != null:
		room.chat_said.connect(func(_e: Dictionary) -> void: refresh())
	refresh()


func refresh() -> void:
	if _rows == null:
		return
	for old in _rows.get_children():
		_rows.remove_child(old)
		old.queue_free()
	var shown: Array = room.chat.slice(maxi(0, room.chat.size() - lines)) if room != null else []
	for entry: Dictionary in shown:
		# One size for every line: a quick line in the bigger face read as shouting over everybody
		# else (seen in a shot). The herald's colour says which it is instead.
		var l := UiKit.label(line_for(entry), &"Note")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if bool(entry.quick):
			l.add_theme_color_override(&"font_color", UiKit.PARCHMENT)
		_rows.add_child(l)
	_empty.visible = shown.is_empty()


static func line_for(entry: Dictionary) -> String:
	var who := String(entry.get("name", ""))
	return "%s: %s" % [who, entry.text] if who != "" else "— %s —" % entry.text
