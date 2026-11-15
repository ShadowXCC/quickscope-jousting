extends RefCounted
class_name KnightCard
## A knight as the menus show one (M19): its device on a shield, its name, "Knight · Rusher", and
## this profile's record against it. One place, so THE ROLL, CHOOSE KNIGHT, the reveal and the
## room's chair pick say the same thing the same way.
##
## [b]Hidden until met[/b] (decided at Start M19): a knight this profile has never ridden with or
## against is a grey shield and "???", and CHOOSE KNIGHT does not list it.

const ICON_SHADER := preload("res://shaders/device_icon.gdshader")
const HIDDEN_NAME := "???"


## The device on a heater shield, [param size] authored pixels tall.
static func icon(device: int, size := 40, hidden := false) -> ColorRect:
	var r := ColorRect.new()
	r.name = "Device"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.custom_minimum_size = Vector2(UiKit.px(size * 0.86), UiKit.px(size))
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var m := ShaderMaterial.new()
	m.shader = ICON_SHADER
	m.set_shader_parameter(&"device", device)
	m.set_shader_parameter(&"lane", MountView.colour_of(RailsPath.LANE_A))
	m.set_shader_parameter(&"hidden", hidden)
	r.material = m
	return r


## A row for knight [param k]: press it to pick, focus it to show it. [param met] false draws the
## hidden row.
static func button(k: Knight, met: bool, on_pressed: Callable) -> Button:
	var b := Button.new()
	b.name = "Knight_%s" % k.id
	b.set_meta(&"knight", k.id)
	b.text = ""
	var title := k.full_name() if met else HIDDEN_NAME
	var sub := k.label() if met else Lines.line("misc", "unmet", "Not yet met")
	b.accessibility_name = "%s: %s" % [title, sub]
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", UiKit.px(10))
	b.add_child(row)
	row.add_child(icon(k.device, 40, not met))
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override(&"separation", 0)
	row.add_child(column)
	var name_label := UiKit.label(title, &"Strong")
	name_label.name = "Name"
	var sub_label := UiKit.label(sub, &"Crumb")
	sub_label.name = "Label"
	for l: Label in [name_label, sub_label]:
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		column.add_child(l)
	b.focus_entered.connect(func() -> void:
		name_label.add_theme_color_override(&"font_color", UiKit.NEON.lerp(Color.WHITE, 0.55)))
	b.focus_exited.connect(func() -> void:
		name_label.add_theme_color_override(&"font_color", UiKit.PARCHMENT))
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.theme_changed.connect(_fit.bind(b))
	_fit.call_deferred(b)
	return b


## As tall as its two lines or its shield, whichever is taller, plus the frame, with the row inside
## the frame rather than on it - the way UiKit fits a tile. A fixed height let the second line run
## under the next row (seen in a shot).
static func _fit(b: Button) -> void:
	if not is_instance_valid(b) or not b.is_inside_tree():
		return
	var row := b.get_node_or_null(^"Row") as Control
	if row == null:
		return
	var pad := b.get_theme_stylebox(&"normal")
	var inner := 0.0
	for child in row.get_children():
		inner = maxf(inner, (child as Control).get_combined_minimum_size().y)
	b.custom_minimum_size.y = inner + (pad.get_minimum_size().y if pad else 0.0) + UiKit.px(4)
	row.offset_left = (pad.get_margin(SIDE_LEFT) if pad else 0.0) + UiKit.px(2)
	row.offset_right = -(pad.get_margin(SIDE_RIGHT) if pad else 0.0)
	row.offset_top = pad.get_margin(SIDE_TOP) if pad else 0.0
	row.offset_bottom = -(pad.get_margin(SIDE_BOTTOM) if pad else 0.0)


## "Met 3 · Beaten 2 · Knocked out by 1 · Rode with 0", or "First meeting".
static func record_line(profile: Profile, id: String) -> String:
	if profile == null or not profile.knights.has(id):
		return "First meeting"
	return "Met %d · Beaten %d · Knocked out by %d · Rode with %d" % [
		profile.record_of(id, "met"), profile.record_of(id, "beaten"),
		profile.record_of(id, "lost"), profile.record_of(id, "with")]


## What a tier and a style mean, in a line: "Knight: a real duel. Rusher: sprints in, shoots close."
static func explain(k: Knight) -> String:
	var tier := Lines.label(k.tier_key())
	var style := Lines.label(k.style_key())
	return "%s: %s. %s: %s." % [Knight.tier_word(k.tier), tier[1].to_lower(),
		k.style_key().capitalize(), style[1].to_lower()]
