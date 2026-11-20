extends CanvasLayer
class_name QueueBanner
## The queue's strip (M26, docs/UI_FLOW.md §4.13): "Ranked · 1:24 · CANCEL" at the top of every page
## and over a local match while a queue runs in the background, and what happens after a match is
## accepted ("Preparing the lists…", "Servers busy. Waiting…"). A child of [Online], so it lives
## through every scene change.
##
## Over the pause menu and Connecting, and processing always, so a frozen match still shows the
## clock. Nothing on it takes the focus - a pass may be riding - so CANCEL is for the mouse; by pad,
## the queue page's CANCEL and the pause menu's LEAVE QUEUE do the same.

const LAYER := 12

var online: Node
var _panel: PanelContainer
var _line: Label
var _cancel: Button
var _said: Label
var _said_left := 0.0


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.name = "Banner"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(root)
	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.offset_top = UiKit.px(6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	root.add_child(top)
	_panel = PanelContainer.new()
	_panel.name = "Strip"
	_panel.theme_type_variation = &"Scroll"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", UiKit.px(12))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(row)
	_line = UiKit.label("", &"InkStrong")
	_line.name = "Line"
	_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_line)
	_cancel = UiKit.button(Lines.line("online", "cancel", "CANCEL"), func() -> void:
		if online != null:
			online.cancel(), Lines.line("online", "cancel_help", "Leave the queue"))
	_cancel.name = "Cancel"
	_cancel.focus_mode = Control.FOCUS_NONE
	row.add_child(_cancel)
	_said = UiKit.label("", &"Strong")
	_said.name = "Said"
	_said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_said.add_theme_constant_override(&"outline_size", 6)
	_said.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
	_said.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_said.visible = false
	top.add_child(_said)
	visible = false


## A line for a few seconds under the strip: "Opponent didn't accept. Back in queue."
func say(text: String) -> void:
	if text == "":
		return
	_said.text = text
	_said.visible = true
	_said_left = 5.0


## What the strip reads now, or empty when it is down. For the checks.
func line() -> String:
	return _line.text if visible and _panel.visible else ""


func _process(delta: float) -> void:
	if online == null:
		return
	if _said_left > 0.0:
		_said_left -= delta
		if _said_left <= 0.0:
			_said.visible = false
	var text := ""
	var cancellable := false
	if not online.prompt.is_empty() and bool(online.prompt.get("you", false)):
		var p: Dictionary = online.prompt
		if bool(p.get("busy", false)):
			text = Lines.line("online", "servers_busy", "Servers busy. Waiting…")
		elif int(p.get("count", 0)) >= int(p.get("of", 2)):
			text = Lines.line("online", "preparing", "Preparing the lists…")
		else:
			text = Lines.line("online", "waiting_other", "Waiting for your opponent…")
	elif not online.queued.is_empty():
		text = "%s · %s" % [online.queues_label(online.queued), online.clock_text(online.waited())]
		cancellable = true
	# The queue page says all of this itself.
	var on_page := bool(get_meta(&"page_up", false))
	_panel.visible = text != "" and not on_page
	_cancel.visible = cancellable
	_line.text = text
	visible = _panel.visible or _said.visible
