extends CanvasLayer
class_name ChatFeed
## The room's chat while a match rides (M15, decided at Start M15): a few lines down the left edge
## that fade on their own. Read-only - a player sends from the room, the results or the pause menu,
## never with the rifle up.

## Over the views, under the herald's banner and every menu.
const LAYER := 3
const SHOW_SEC := 7.0
const FADE_SEC := 1.2
const KEEP := 5

var room: Room
## Whether the feed may show now. The room screen turns it off while a page covers the arena.
var live := false

var _box: VBoxContainer
var _ages: Array[float] = []


func _init(p_room: Room = null) -> void:
	room = p_room
	name = "ChatFeed"
	layer = LAYER


func _ready() -> void:
	var root := Control.new()
	root.name = "Screen"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(root)
	_box = VBoxContainer.new()
	_box.name = "Lines"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Lower left, growing upward from just above the condition readout: clear of the debug report
	# (F3) down the upper left and of the herald's line in the middle. Found by looking at a shot.
	_box.anchor_top = 0.88
	_box.anchor_bottom = 0.88
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_box.offset_left = UiKit.px(16)
	_box.offset_right = UiKit.px(440)
	root.add_child(_box)
	if room != null:
		room.chat_said.connect(_on_said)


func _on_said(entry: Dictionary) -> void:
	# Only while it shows: a line said in the room was read there, and should not come round again
	# on the feed when the match starts.
	if not live:
		return
	var l := UiKit.label(ChatLog.line_for(entry), &"Strong" if bool(entry.quick) else &"Note")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = UiKit.px(420)
	l.add_theme_constant_override(&"outline_size", 4)
	l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	_box.add_child(l)
	_ages.append(0.0)
	while _box.get_child_count() > KEEP:
		var old := _box.get_child(0)
		_box.remove_child(old)
		old.queue_free()
		_ages.pop_front()


func _process(delta: float) -> void:
	visible = live
	for i in range(_ages.size() - 1, -1, -1):
		_ages[i] += delta
		var l := _box.get_child(i) as Label
		if _ages[i] > SHOW_SEC + FADE_SEC:
			_box.remove_child(l)
			l.queue_free()
			_ages.remove_at(i)
		elif l != null:
			l.modulate.a = clampf(1.0 - (_ages[i] - SHOW_SEC) / FADE_SEC, 0.0, 1.0)


## Lines on screen now, for the checks.
func count() -> int:
	return _ages.size()


## Their text, for the checks.
func texts() -> PackedStringArray:
	var out := PackedStringArray()
	for l in _box.get_children():
		out.append((l as Label).text)
	return out
