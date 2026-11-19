extends MenuPage
class_name ChatPage
## The Heralds' Board (M15, docs/UI_FLOW.md §4.9): say something to the room. Reached from the room,
## the results and the pause menu - never mid-pass with the rifle up (decided at Start M15).
##
## [b]Keyboard first, pad welcome.[/b] The field types on a keyboard straight away and Enter sends;
## a pad's A on it opens an on-screen keyboard - Steam's on a Deck, else the M14 [KeyboardPage]
## (M23, [method MenuPage.open_keyboard]) - and SEND sends what came back. Below, every quick-chat
## line is one press.

var room: Room

var _field: LineEdit
var _draft := ""


func _init() -> void:
	back_text = "Back"


func _build() -> void:
	add_row(ChatLog.new(room, 8, false))
	# Between strangers, quick-chat only (docs/DESIGN.md, M26; a dedicated server refuses free text
	# from M24): no field to type a line nobody will read.
	if room != null and room.matchmade:
		_quick_rows()
		return
	var row := UiKit.text_field("Say", "", func(t: String) -> void: _draft = t, Room.CHAT_MAX,
		"A line to everyone in the room", _send_typed, "Huzzah…")
	_field = UiKit.field_of(row)
	add_row(row)
	var send := UiKit.button("SEND", func() -> void: _send_typed(_draft), "Send what is typed")
	send.name = "Send"
	add_row(send)
	_quick_rows()


func _quick_rows() -> void:
	add_heading(Lines.title("quick_chat"))
	var lines := Room.quick_lines()
	for i in lines.size():
		var b := UiKit.button(lines[i], _send_quick.bind(i), "Shout it")
		b.name = "Quick%d" % i
		add_row(b)


func _send_typed(text: String) -> void:
	if room == null or text.strip_edges() == "":
		return
	room.say(text)
	_draft = ""
	if _field != null:
		_field.text = ""


func _send_quick(index: int) -> void:
	if room != null:
		room.quick(index)


## The field, for the checks.
func field() -> LineEdit:
	return _field
