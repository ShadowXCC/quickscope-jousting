extends MenuPage
class_name CrosshairPage
## The Cross (M29, docs/UI_FLOW.md §4.6): the hip crosshair's shape and colour, a sub-page of the
## Tinkerer's Controls tab, so it is reached from the pause menu too.
##
## [b]Presets at the top, then the rows[/b]: colour, length, thickness, gap, centre dot, outline,
## and dynamic or static. The presets have medieval names (decided at Start M29: Herald, Pinprick,
## Lancer, Banner) and only shape the cross; the colour is kept. The default is the dynamic cross
## M29 ships, in CS green.
##
## [b]A live preview[/b], drawn by the overlay's own shader so it is the crosshair the match draws:
## its gap opens and closes as the cone and the sway would, and every few seconds it dims, as it
## does while the bolt cycles, so the dim reads too. Sizes are thousandths of a view's height, so
## the preview draws them at a 800 px view's size.
##
## The scope's reticle is not edited here: the glass is the rifle's, not the player's.

const OVERLAY_SHADER := preload("res://shaders/scope_overlay.gdshader")
## The preview's size, authored at 1280, and the view height its crosshair is drawn for.
const PREVIEW := Vector2(420, 170)
const VIEW_HEIGHT := 800.0

## A setting moved. The Tinkerer passes it on, so a match behind the pause menu redraws at once.
signal changed()

var store: LocalSettingsStore

var _preview: ColorRect
var _material: ShaderMaterial
var _t := 0.0


func _init() -> void:
	prompts = [["delete", "Default"]]


func _settings() -> GameSettings:
	return store.settings if store != null else GameSettings.new()


func _build() -> void:
	_build_rows()


func _build_rows() -> void:
	# The preview, over a strip of sky and a strip of the lists, so the outline is seen to work on
	# both.
	var frame := PanelContainer.new()
	frame.name = "Preview"
	var back := ColorRect.new()
	back.custom_minimum_size = Vector2(UiKit.px(int(PREVIEW.x)), UiKit.px(int(PREVIEW.y)))
	back.color = Color(0.55, 0.66, 0.80)
	var ground := ColorRect.new()
	ground.color = Color(0.72, 0.64, 0.48)
	ground.anchor_top = 0.55
	ground.anchor_right = 1.0
	ground.anchor_bottom = 1.0
	back.add_child(ground)
	_preview = ColorRect.new()
	_preview.name = "Cross"
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = OVERLAY_SHADER
	_material.set_shader_parameter(&"rect_uv", true)
	_material.set_shader_parameter(&"blend", 0.0)
	_material.set_shader_parameter(&"aspect", PREVIEW.x / PREVIEW.y)
	_preview.material = _material
	back.add_child(_preview)
	frame.add_child(back)
	body.add_child(frame)

	for key: String in GameSettings.CROSSHAIR_PRESETS:
		var names := Lines.data().get("crosshair_presets", {}).get(key, [key.capitalize(), ""]) as Array
		var b := UiKit.button("%s — %s" % [String(names[0]), String(names[1])],
			func() -> void: _preset(key), "A preset: %s" % String(names[1]).to_lower())
		b.name = "Preset%s" % key.capitalize()
		add_row(b)

	var colours := []
	for i in GameSettings.CROSSHAIR_COLOURS.size():
		colours.append([i, String((GameSettings.CROSSHAIR_COLOURS[i] as Array)[0])])
	_spin("Colour", "crosshair_colour", colours, "The cross's colour")
	_slider("Length", "crosshair_length", GameSettings.CROSS_LENGTH_MIN,
		GameSettings.CROSS_LENGTH_MAX, "How long each line is")
	_slider("Thickness", "crosshair_thickness", GameSettings.CROSS_THICKNESS_MIN,
		GameSettings.CROSS_THICKNESS_MAX, "How thick each line is")
	_slider("Gap", "crosshair_gap", GameSettings.CROSS_GAP_MIN, GameSettings.CROSS_GAP_MAX,
		"The space in the middle, at its tightest")
	_check("Centre dot", "crosshair_dot", "A dot at the centre")
	_check("Outline", "crosshair_outline", "A dark edge, so it reads on sky and sand")
	_spin("Style", "crosshair_dynamic", [[true, "Dynamic"], [false, "Static"]],
		"Dynamic opens with the cone and the sway. Static never moves")
	_show()


func _process(delta: float) -> void:
	if _material == null:
		return
	_t += delta
	var s := _settings()
	var scale := VIEW_HEIGHT / PREVIEW.y * 0.001
	_material.set_shader_parameter(&"xhair_colour", s.crosshair_rgb())
	_material.set_shader_parameter(&"xhair_length", float(s.crosshair_length) * scale)
	_material.set_shader_parameter(&"xhair_thickness", float(s.crosshair_thickness) * scale)
	_material.set_shader_parameter(&"xhair_gap", float(s.crosshair_gap) * scale)
	_material.set_shader_parameter(&"xhair_dot", 1.0 if s.crosshair_dot else 0.0)
	_material.set_shader_parameter(&"xhair_outline", 1.0 if s.crosshair_outline else 0.0)
	_material.set_shader_parameter(&"xhair_lines", 1.0)
	# The cone opening after a shot and closing again, as dynamic shows it; and the dim for
	# the bolt, every other cycle.
	var cycle := fmod(_t, 3.0) / 3.0
	var open := (0.035 * (1.0 - cycle)) * VIEW_HEIGHT / PREVIEW.y if s.crosshair_dynamic else 0.0
	_material.set_shader_parameter(&"xhair_open", open)
	_material.set_shader_parameter(&"xhair_dim", 1.0 if fmod(_t, 6.0) < 1.2 else 0.0)


func _preset(key: String) -> void:
	_settings().apply_crosshair_preset(key)
	_touched()
	# The rows again, to show the preset's numbers; deferred, because this is a button's own
	# callback.
	_refresh.call_deferred("Preset%s" % key.capitalize())


func _refresh(focus := "") -> void:
	rebuild_rows(_build_rows, func() -> Control: return row_named(focus) if focus != "" else null)


func _slider(label: String, field: String, low: int, high: int, help_text: String) -> void:
	add_row(UiKit.slider(label, float(_settings().get(field)), float(low), float(high), 1.0, "%.0f",
		func(v: float) -> void: _change(field, int(v)), help_text))


func _check(label: String, field: String, help_text: String) -> void:
	add_row(UiKit.check(label, bool(_settings().get(field)), func(on: bool) -> void: _change(field, on),
		help_text))


func _spin(label: String, field: String, items: Array, help_text: String) -> void:
	add_row(UiKit.spinner(label, items, _settings().get(field), func(v: Variant) -> void: _change(field, v),
		help_text))


func _change(field: String, value: Variant) -> void:
	_settings().set(field, value)
	_touched()
	_show()


func _touched() -> void:
	SettingsApply.apply(_settings())
	if store != null:
		store.touch()
	changed.emit()


## Name the preset the cross now matches, or say it is the player's own.
func _show() -> void:
	var key := _settings().crosshair_preset()
	var names := Lines.data().get("crosshair_presets", {}).get(key, []) as Array
	say("Preset: %s" % String(names[0]) if not names.is_empty() else "Your own cross")


## Backspace, or a pad's X: the cross back to how it shipped.
func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"menu_delete"):
		get_viewport().set_input_as_handled()
		_settings().reset("Crosshair")
		_touched()
		_refresh.call_deferred()
		return
	super._unhandled_input(event)
