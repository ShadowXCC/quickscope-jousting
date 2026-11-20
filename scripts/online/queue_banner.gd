extends CanvasLayer
class_name QueueBanner
## The queue's strip (M26, docs/UI_FLOW.md §4.13): "Ranked · 1:24 · CANCEL" at the top right of every page
## and over a local match while a queue runs in the background, and what happens after a match is
## accepted ("Preparing the lists…", "Servers busy. Waiting…"). A child of [Online], so it lives
## through every scene change.
##
## Over the pause menu and Connecting, and processing always, so a frozen match still shows the
## clock. Nothing on it takes the focus - a pass may be riding - so CANCEL is for the mouse; by pad,
## the queue page's CANCEL and the pause menu's LEAVE QUEUE do the same.

const LAYER := 12

var online: Node
var _top: VBoxContainer
var _over_match := false
var _panel: PanelContainer
var _line: Label
var _cancel: Button
var _said_text := ""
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
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	root.add_child(top)
	_top = top
	_place(false)
	_panel = PanelContainer.new()
	_panel.name = "Strip"
	_panel.theme_type_variation = &"Scroll"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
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
	visible = false


## Where the strip sits (pictures settled both): top right over the menus, where no page puts
## anything and the top middle crowded a page's crumbs; bottom left over a match, the one corner the
## HUD leaves empty - the top right is the herald's ("THE LISTS ARE SET"), the top middle the round.
func _place(over_match: bool) -> void:
	_over_match = over_match
	if over_match:
		_top.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		_top.grow_horizontal = Control.GROW_DIRECTION_END
		_top.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_top.offset_left = UiKit.px(12)
		_top.offset_bottom = -UiKit.px(12)
	else:
		_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_top.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_top.grow_vertical = Control.GROW_DIRECTION_END
		_top.offset_top = UiKit.px(6)
		_top.offset_right = -UiKit.px(12)
	if _panel != null:
		_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if over_match else Control.SIZE_SHRINK_END


## A line for a few seconds in the strip, in place of the clock: "Opponent didn't accept. Back in
## queue." Inside the strip rather than under it, where it hung over a page's tabs (a picture).
func say(text: String) -> void:
	if text == "":
		return
	_said_text = text
	_said_left = 5.0


## What the strip reads now, or empty when it is down. For the checks.
func line() -> String:
	return _line.text if visible and _panel.visible else ""


## The one-off line, while it shows. For the checks.
func said_line() -> String:
	return _said_text if _said_left > 0.0 else ""


func _process(delta: float) -> void:
	if online == null:
		return
	var over_match := get_tree().current_scene is TournamentGrounds
	if over_match != _over_match:
		_place(over_match)
	if _said_left > 0.0:
		_said_left -= delta
	var text := ""
	var cancellable := false
	if not online.prompt.is_empty() and bool(online.prompt.get("you", false)):
		var p: Dictionary = online.prompt
		if bool(p.get("busy", false)):
			text = Lines.line("online", "servers_busy", "Servers busy. Waiting…")
		elif int(p.get("count", 0)) >= int(p.get("of", 2)):
			text = Lines.line("online", "preparing", "Preparing the lists…")
		elif int(p.get("of", 2)) > 2:
			# A 2v2's (M28): three or four people to accept, as the prompt says.
			text = Lines.line("online", "waiting_others", "Waiting for the others…")
		else:
			text = Lines.line("online", "waiting_other", "Waiting for your opponent…")
	elif not online.queued.is_empty():
		text = "%s · %s" % [online.queues_label(online.queued), online.clock_text(online.waited())]
		cancellable = true
	# The queue page says all of this itself.
	var on_page := false
	var scene := get_tree().current_scene
	if scene is Boot and (scene as Boot).stack() != null:
		on_page = (scene as Boot).stack().top() is QueuePage
	if _said_left > 0.0:
		text = _said_text
		cancellable = false
		on_page = false
	_panel.visible = text != "" and not on_page
	_cancel.visible = cancellable
	_line.text = text
	visible = _panel.visible
