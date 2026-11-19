extends CanvasLayer
class_name InviteToast
## A Steam invite arriving during a match (M23): one line at the top of the screen, "ShadowXCC
## invites you · Pause to answer", for a few seconds. Nothing to press on it - a pass is riding, and
## the pause menu is where the invite is answered (decided at Start M23: asked first, the pause menu
## before "Leave this match to join?").

## Under the pause menu (10), over the HUD.
const LAYER := 9
const SHOW_SEC := 8.0
const FADE_SEC := 0.6

var _panel: PanelContainer
var _label: Label
var _left := 0.0


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.name = "Toast"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(root)
	var top := CenterContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = UiKit.px(24)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	_panel = PanelContainer.new()
	_panel.theme_type_variation = &"Scroll"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_panel)
	_label = UiKit.label("", &"InkStrong")
	_label.name = "Line"
	_panel.add_child(_label)
	visible = false


func show_line(text: String) -> void:
	_label.text = text
	_panel.modulate.a = 1.0
	_left = SHOW_SEC
	visible = true


## What it says now, or empty when it is down. For the checks.
func line() -> String:
	return _label.text if visible else ""


func _process(delta: float) -> void:
	if not visible:
		return
	_left -= delta
	if _left <= 0.0:
		visible = false
	elif _left < FADE_SEC:
		_panel.modulate.a = _left / FADE_SEC
