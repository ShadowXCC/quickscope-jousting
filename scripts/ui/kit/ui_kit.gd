extends RefCounted
class_name UiKit
## The menus' look in one place (M14, docs/UI_FLOW.md §2): the palette, the fonts, the generated
## frames, one theme built from them, and the rows every page is made of.
##
## Ported from nOSS (game/ui/ui_kit.gd) and restyled. What changed on the way, and why:
##
## [b]One theme, rescaled in place.[/b] Pixel fonts and pixel frames only stay crisp at whole
## multiples, so the size of everything is a whole number - [method body_scale] - picked from the
## window and the Menu text size setting. When either changes, [method refit] rewrites the one
## [Theme] every menu shares, and Godot redraws every control that uses it. Nothing holds a
## size of its own.
##
## [b]1280x800 is the reference[/b], the Deck's screen (the HUD's [code]AUTHORED_WIDTH[/code]).
## At that size the body text is the gamer face at 2x and a button's text at 3x.
##
## [b]Generated, not downloaded.[/b] The faces are tools/gen_font.gd's and the frames are
## tools/gen_ui_art.gd's; this only scales them. The one smooth picture is the emblem.

# --- The palette (docs/UI_FLOW.md §2.2) ---

const PANEL := Color(0.07, 0.07, 0.09)
const BRASS := Color(0.55, 0.47, 0.3)
const PARCHMENT := Color(0.95, 0.89, 0.72)
const NOTE := Color(0.78, 0.76, 0.7)
const MUTED := Color(0.58, 0.56, 0.52)
const INK := Color(0.08, 0.06, 0.05)
const LANE_A := Color(0.78, 0.22, 0.24)
const LANE_B := Color(0.20, 0.38, 0.76)
## The MLG accents.
const NEON := Color(0.25, 1.0, 0.38)
const HITMARKER := Color(1, 1, 1)
const SPLASH := Color(1.0, 0.9, 0.18)
const HOLO_SHADOW := Color(0.85, 0.2, 0.95, 0.85)

## The screen everything is laid out for.
const AUTHORED := Vector2(1280.0, 800.0)
## Line height of each face at 1x, as tools/gen_font.gd writes it.
const GAMER_LINE := 11
const BLACK_LINE := 15

const FONT_DIR := "res://resources/ui/fonts/"
const ART_DIR := "res://resources/ui/art/"

## Text size steps (Settings › Gameplay & accessibility). Added to the window's own scale.
const TEXT_STEPS := [-1, 0, 1]

## The settings this machine is using, for the text size, the plain font and reduced flashing.
## Set by whoever opened the settings file (Boot, the arena); null reads as the defaults.
static var settings: GameSettings = null

static var _theme: Theme
static var _body := 0
static var _frame := 0
static var _plain := false
static var _unit := 1.0
static var _fonts := {}
static var _images := {}
static var _textures := {}
## Fires after the theme is rewritten, for the few things that size themselves by hand.
static var _listeners: Array[Callable] = []


# --- Scale ---

## Recompute the scale for a window of `size` and the current settings, and rewrite the theme
## if anything moved. Cheap when nothing did.
static func refit(size: Vector2) -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var s := minf(size.x / AUTHORED.x, size.y / AUTHORED.y)
	_unit = s
	var step: int = TEXT_STEPS[clampi(settings.text_size if settings else 1, 0, TEXT_STEPS.size() - 1)]
	var body := maxi(1, roundi(2.0 * s) + step)
	var frame := maxi(1, roundi(2.0 * s))
	var plain := settings != null and settings.plain_font
	if body == _body and frame == _frame and plain == _plain and _theme != null:
		return
	_body = body
	_frame = frame
	_plain = plain
	_build(theme())
	for listener in _listeners.duplicate():
		if listener.is_valid():
			listener.call()
		else:
			_listeners.erase(listener)


## Call `listener` whenever the theme is rewritten. Bound to an object, so it goes with it.
static func on_refit(listener: Callable) -> void:
	if not _listeners.has(listener):
		_listeners.append(listener)


## The whole multiple the body text is drawn at. Buttons and titles are one step up.
static func body_scale() -> int:
	return maxi(1, _body if _body > 0 else 2)


## The whole multiple the frames and glyphs are drawn at.
static func frame_scale() -> int:
	return maxi(1, _frame if _frame > 0 else 2)


## Drop every cached theme, font and texture. Called as the process exits (MenuMemory), so
## nothing held in a static is reported as a leak; the next use rebuilds them.
static func forget() -> void:
	_theme = null
	_fonts.clear()
	_images.clear()
	_textures.clear()
	_listeners.clear()
	_body = 0
	_frame = 0


## `authored` pixels (at 1280x800) on this screen, for gaps and margins that need no crispness.
static func px(authored: float) -> int:
	return roundi(authored * _unit)


static func reduced_flashing() -> bool:
	return settings != null and settings.reduced_flashing


# --- Fonts ---

## The gamer face (buttons, body), or Godot's own font with Plain font on.
static func gamer() -> Font:
	if _plain:
		return ThemeDB.fallback_font
	return _font(&"gamer")


## The blackletter (titles, always - Plain font leaves the titles alone).
static func blackletter() -> Font:
	return _font(&"blackletter")


static func _font(id: StringName) -> Font:
	if _fonts.has(id):
		return _fonts[id]
	var path := "%s%s.fnt" % [FONT_DIR, id]
	var font: Font = load(path) as Font if ResourceLoader.exists(path) else null
	if font == null:
		push_warning("[ui] no font at %s" % path)
		font = ThemeDB.fallback_font
	elif font is FontFile:
		# Anything the tables lack - accents, typed chat - falls back rather than vanishing: the
		# blackletter to the gamer face, and both to Godot's own (docs/UI_FLOW.md §2.1).
		var fallbacks: Array[Font] = []
		if id == &"blackletter":
			fallbacks.append(_font(&"gamer"))
		fallbacks.append(ThemeDB.fallback_font)
		(font as FontFile).fallbacks = fallbacks
	_fonts[id] = font
	return font


## Pixel size of the gamer face at `step` multiples above the body.
static func gamer_size(step := 0) -> int:
	return GAMER_LINE * (body_scale() + step)


static func title_size(step := 0) -> int:
	return BLACK_LINE * maxi(1, body_scale() + step)


# --- Art ---

## A generated picture at `scale` (the frame scale by default), nearest-neighbour, cached.
static func art(name: String, scale := 0) -> Texture2D:
	scale = scale if scale > 0 else frame_scale()
	var key := "%s@%d" % [name, scale]
	if _textures.has(key):
		return _textures[key]
	var image := _image(name)
	var tex: Texture2D
	if image == null:
		tex = load("%s%s.png" % [ART_DIR, name]) as Texture2D
	else:
		var big := image.duplicate() as Image
		if scale > 1:
			big.resize(image.get_width() * scale, image.get_height() * scale, Image.INTERPOLATE_NEAREST)
		tex = ImageTexture.create_from_image(big)
	_textures[key] = tex
	return tex


## The 1x picture, or null where there is no image to read (a headless run draws nothing).
static func _image(name: String) -> Image:
	if _images.has(name):
		return _images[name]
	var path := "%s%s.png" % [ART_DIR, name]
	var tex := load(path) as Texture2D if ResourceLoader.exists(path) else null
	var image: Image = tex.get_image() if tex != null else null
	if image != null and image.is_compressed():
		image.decompress()
	if image != null:
		image.convert(Image.FORMAT_RGBA8)
	_images[name] = image
	return image


## A 9-slice frame from a generated picture, `margin` pixels in at 1x, its content `pad` in.
static func frame(name: String, margin: int, pad := -1, tint := Color.WHITE) -> StyleBoxTexture:
	var k := frame_scale()
	var box := StyleBoxTexture.new()
	box.texture = art(name, k)
	box.modulate_color = tint
	box.set_texture_margin_all(margin * k)
	box.set_content_margin_all((pad if pad >= 0 else margin) * k)
	box.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	box.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	return box


# --- The theme ---

## The one theme every menu shares. Rewritten in place by [method refit].
static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		_build(_theme)
	return _theme


static func _build(t: Theme) -> void:
	var g := gamer()
	var body := gamer_size()
	t.default_font = g
	t.default_font_size = body
	var k := frame_scale()

	# Buttons: a brass-rimmed wooden plaque; focused, a neon rim and a sparkle in the corners.
	var normal := frame("button", 8, 5)
	t.set_stylebox(&"normal", &"Button", normal)
	# Hover keeps the brass and brightens the text: the neon is the focus's alone. Since v0.16.1
	# the mouse moves the focus (MenuStack._hover), so what is under a moving cursor shows the neon
	# anyway, and there is still only ever one highlight.
	t.set_stylebox(&"hover", &"Button", frame("button", 8, 5))
	t.set_stylebox(&"pressed", &"Button", frame("button_pressed", 8, 5))
	t.set_stylebox(&"hover_pressed", &"Button", frame("button_pressed", 8, 5))
	t.set_stylebox(&"disabled", &"Button", frame("button_disabled", 8, 5))
	t.set_stylebox(&"focus", &"Button", frame("button_focus", 8, 5))
	t.set_font(&"font", &"Button", g)
	t.set_font_size(&"font_size", &"Button", gamer_size(1))
	t.set_color(&"font_color", &"Button", PARCHMENT)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_color(&"font_focus_color", &"Button", NEON.lerp(Color.WHITE, 0.55))
	t.set_color(&"font_pressed_color", &"Button", Color.WHITE)
	t.set_color(&"font_hover_pressed_color", &"Button", Color.WHITE)
	t.set_color(&"font_disabled_color", &"Button", MUTED)
	t.set_constant(&"h_separation", &"Button", 4 * k)

	# The main menu's big buttons: the same plaque, a size up, the name a label of its own.
	t.set_type_variation(&"BigButton", &"Button")
	t.set_font_size(&"font_size", &"BigButton", gamer_size(2))
	for pair: Array in [[&"normal", "button"], [&"hover", "button"], [&"focus", "button_focus"],
			[&"pressed", "button_pressed"]]:
		var box := frame(String(pair[1]), 8, 3)
		# Room either side for the text to sit inside the brass rather than on it.
		box.content_margin_left = 8 * k
		box.content_margin_right = 8 * k
		t.set_stylebox(pair[0], &"BigButton", box)
	_variation(t, &"BigName", g, gamer_size(1), PARCHMENT)

	# Tiles: cloth on a brass edge (tinted per tile), and the locked one in chain mail.
	t.set_type_variation(&"Tile", &"Button")
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		t.set_stylebox(state, &"Tile", frame("tile", 12, 9))
	t.set_stylebox(&"focus", &"Tile", _focus_ring())
	t.set_type_variation(&"TileLocked", &"Button")
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		t.set_stylebox(state, &"TileLocked", frame("tile_locked", 12, 9))
	t.set_stylebox(&"focus", &"TileLocked", _focus_ring())
	t.set_color(&"font_color", &"TileLocked", MUTED)
	t.set_color(&"font_focus_color", &"TileLocked", NOTE)
	t.set_color(&"font_hover_color", &"TileLocked", NOTE)

	# Checks and toggles: a little shield, crossed when on.
	for cls: StringName in [&"CheckButton", &"CheckBox"]:
		t.set_icon(&"checked", cls, art("check_on", k + 1))
		t.set_icon(&"unchecked", cls, art("check_off", k + 1))
		t.set_icon(&"checked_disabled", cls, art("check_on", k + 1))
		t.set_icon(&"unchecked_disabled", cls, art("check_off", k + 1))
		for state: StringName in [&"normal", &"pressed", &"hover", &"hover_pressed", &"disabled"]:
			t.set_stylebox(state, cls, frame("button", 8, 5))
		t.set_stylebox(&"focus", cls, frame("button_focus", 8, 5))
		t.set_font_size(&"font_size", cls, gamer_size(1))
		t.set_color(&"font_color", cls, PARCHMENT)
		t.set_color(&"font_focus_color", cls, NEON.lerp(Color.WHITE, 0.55))
		t.set_color(&"font_hover_color", cls, Color.WHITE)
		t.set_color(&"font_pressed_color", cls, PARCHMENT)
		t.set_color(&"font_hover_pressed_color", cls, Color.WHITE)

	# Sliders: a rope with a shield on it.
	var rope := frame("slider", 4, 0)
	rope.set_content_margin_all(0)
	rope.content_margin_top = 4 * k
	rope.content_margin_bottom = 4 * k
	t.set_stylebox(&"slider", &"HSlider", rope)
	t.set_stylebox(&"grabber_area", &"HSlider", rope)
	t.set_stylebox(&"grabber_area_highlight", &"HSlider", rope)
	t.set_icon(&"grabber", &"HSlider", art("grabber", k + 1))
	t.set_icon(&"grabber_highlight", &"HSlider", art("grabber_focus", k + 1))
	t.set_icon(&"grabber_disabled", &"HSlider", art("grabber", k + 1))
	t.set_stylebox(&"focus", &"HSlider", StyleBoxEmpty.new())

	# Text fields: parchment, inked.
	var field := frame("field", 6, 4)
	t.set_stylebox(&"normal", &"LineEdit", field)
	t.set_stylebox(&"read_only", &"LineEdit", field)
	t.set_stylebox(&"focus", &"LineEdit", _focus_ring())
	t.set_color(&"font_color", &"LineEdit", INK)
	t.set_color(&"font_placeholder_color", &"LineEdit", Color(INK, 0.5))
	t.set_color(&"caret_color", &"LineEdit", INK)
	t.set_color(&"selection_color", &"LineEdit", Color(NEON, 0.45))
	t.set_font_size(&"font_size", &"LineEdit", gamer_size(1))
	t.set_constant(&"caret_width", &"LineEdit", k)

	# Panels: a stone slab with a brass edge; the scroll is parchment.
	t.set_stylebox(&"panel", &"PanelContainer", frame("panel", 12, 10))
	t.set_type_variation(&"Scroll", &"PanelContainer")
	t.set_stylebox(&"panel", &"Scroll", frame("scroll", 6, 12))
	t.set_type_variation(&"Plain", &"PanelContainer")
	t.set_stylebox(&"panel", &"Plain", StyleBoxEmpty.new())

	# Labels.
	t.set_color(&"font_color", &"Label", NOTE)
	t.set_font_size(&"font_size", &"Label", body)
	_variation(t, &"Crumb", g, body, MUTED)
	_variation(t, &"Note", g, body, NOTE)
	_variation(t, &"Strong", g, gamer_size(1), PARCHMENT)
	_variation(t, &"Ink", g, body, INK)
	_variation(t, &"InkStrong", g, gamer_size(1), INK)
	_variation(t, &"Heading", g, body, SPLASH.lerp(PARCHMENT, 0.4))
	_variation(t, &"Title", blackletter(), title_size(1), PARCHMENT)
	t.set_color(&"font_shadow_color", &"Title", HOLO_SHADOW)
	t.set_constant(&"shadow_offset_x", &"Title", k)
	t.set_constant(&"shadow_offset_y", &"Title", k)
	_variation(t, &"Splash", g, gamer_size(0), SPLASH)
	t.set_color(&"font_shadow_color", &"Splash", Color(0.25, 0.2, 0.0, 0.9))
	t.set_constant(&"shadow_offset_x", &"Splash", k)
	t.set_constant(&"shadow_offset_y", &"Splash", k)
	_variation(t, &"Subtitle", g, body, NOTE)

	# Containers.
	t.set_constant(&"separation", &"VBoxContainer", 3 * k)
	t.set_constant(&"separation", &"HBoxContainer", 4 * k)

	# Scrollbars: a thin brass rule.
	var grab := StyleBoxFlat.new()
	grab.bg_color = BRASS
	grab.set_content_margin_all(2 * k)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0, 0, 0, 0.35)
	track.set_content_margin_all(2 * k)
	for state: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
		t.set_stylebox(state, &"VScrollBar", grab)
	t.set_stylebox(&"scroll", &"VScrollBar", track)

	# Tooltips: parchment, inked.
	t.set_stylebox(&"panel", &"TooltipPanel", frame("scroll", 6, 8))
	t.set_color(&"font_color", &"TooltipLabel", INK)


static func _variation(t: Theme, name: StringName, font: Font, size: int, colour: Color) -> void:
	t.set_type_variation(name, &"Label")
	t.set_font(&"font", name, font)
	t.set_font_size(&"font_size", name, size)
	t.set_color(&"font_color", name, colour)


## A neon ring for controls whose own look carries no focus state: tiles, text fields.
static func _focus_ring() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.border_color = NEON
	box.set_border_width_all(frame_scale())
	box.set_expand_margin_all(frame_scale())
	return box


# --- Rows ---

static func label(text: String, variation: StringName = &"Note") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, on_pressed: Callable, description := "") -> Button:
	var b := Button.new()
	b.text = text
	b.accessibility_name = text
	b.accessibility_description = description
	b.tooltip_text = description
	b.pressed.connect(on_pressed)
	return b


## A big tile: a flavour name over a plain subtitle (docs/UI_FLOW.md §4), on cloth tinted
## `tint`. A locked tile stays focusable, so it can be read, and says why in its description.
static func tile(title: String, subtitle: String, on_pressed: Callable, locked := false,
		tint := Color(0.55, 0.42, 0.28), description := "") -> Button:
	var b := Button.new()
	b.theme_type_variation = &"TileLocked" if locked else &"Tile"
	b.accessibility_name = "%s: %s" % [title, subtitle]
	b.accessibility_description = description
	b.tooltip_text = description
	b.set_meta(&"tile", true)
	b.set_meta(&"locked", locked)
	if not locked:
		b.add_child(TileTint.new(tint))
	var column := VBoxContainer.new()
	column.name = "Text"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(column)
	var name_label := label(title, &"Strong")
	name_label.name = "Name"
	var sub := label(subtitle, &"Note")
	sub.name = "Subtitle"
	for l: Label in [name_label, sub]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# One line each, never wrapped: a label that wraps measures itself against the width
		# it has, which before the first layout is none - and a tile measured then was a column
		# of single letters as tall as the screen.
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		column.add_child(l)
	if locked:
		name_label.add_theme_color_override(&"font_color", MUTED)
		sub.text = "%s · locked" % subtitle
	_glow_on_focus(b, name_label, MUTED if locked else PARCHMENT)
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.theme_changed.connect(_fit_text_button.bind(b))
	_fit_text_button.call_deferred(b)
	return b


## A plaque with a name over a subtitle, left-aligned: the main menu's buttons.
static func plaque(title: String, subtitle: String, on_pressed: Callable, variation: StringName = &"BigButton") -> Button:
	var b := Button.new()
	b.theme_type_variation = variation
	b.accessibility_name = "%s: %s" % [title, subtitle]
	b.tooltip_text = subtitle
	var column := VBoxContainer.new()
	column.name = "Text"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 0)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(column)
	var name_label := label(title, &"BigName")
	name_label.name = "Name"
	var sub := label(subtitle, &"Subtitle")
	sub.name = "Subtitle"
	column.add_child(name_label)
	column.add_child(sub)
	_glow_on_focus(b, name_label, PARCHMENT)
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.theme_changed.connect(_fit_text_button.bind(b))
	_fit_text_button.call_deferred(b)
	return b


## The name lights up neon while its button has the focus, as a plain button's text does.
static func _glow_on_focus(b: Button, name_label: Label, rest: Color) -> void:
	b.focus_entered.connect(func() -> void: name_label.add_theme_color_override(&"font_color",
		NEON.lerp(Color.WHITE, 0.55) if rest == PARCHMENT else NOTE))
	b.focus_exited.connect(func() -> void: name_label.add_theme_color_override(&"font_color", rest))


## A button whose text is in labels of its own is as tall as those labels and its frame, and
## its labels sit inside the frame rather than on it.
static func _fit_text_button(b: Button) -> void:
	if not is_instance_valid(b) or not b.is_inside_tree():
		return
	var column := b.get_node_or_null(^"Text") as Control
	if column == null:
		return
	var pad := b.get_theme_stylebox(&"normal")
	var margin := pad.get_minimum_size() if pad else Vector2.ZERO
	var text := 0.0
	for child in column.get_children():
		if child is Label:
			text += (child as Label).get_combined_minimum_size().y
	b.custom_minimum_size.y = text + margin.y
	column.offset_left = pad.get_margin(SIDE_LEFT) if pad else 0.0
	column.offset_right = -pad.get_margin(SIDE_RIGHT) if pad else 0.0
	column.offset_top = pad.get_margin(SIDE_TOP) if pad else 0.0
	column.offset_bottom = -pad.get_margin(SIDE_BOTTOM) if pad else 0.0


## A choice stepped with left and right, confirm stepping forward: works with directions,
## confirm and cancel alone. `items` are [value, label] pairs. Ported from nOSS as it was.
static func spinner(text: String, items: Array, value: Variant, on_changed: Callable, description := "") -> Button:
	var b := Button.new()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.set_meta(&"spinner", true)
	b.name = text.validate_node_name()
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6 * frame_scale()
	row.offset_right = -6 * frame_scale()
	b.add_child(row)
	var name_label := Label.new()
	name_label.text = text
	var value_label := Label.new()
	value_label.name = "Value"
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for l: Label in [name_label, value_label]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.theme_type_variation = &"Strong"
		row.add_child(l)
	value_label.add_theme_color_override(&"font_color", NEON.lerp(PARCHMENT, 0.35))
	b.text = " "
	var state := {"i": 0}
	for i in items.size():
		if items[i][0] == value:
			state.i = i
	var show := func() -> void:
		var shown := String(items[state.i][1]) if not items.is_empty() else "-"
		value_label.text = "‹ %s ›" % shown if items.size() > 1 else shown
		b.set_meta(&"shown_text", "%s   %s" % [text, value_label.text])
		b.set_meta(&"value", items[state.i][0] if not items.is_empty() else null)
		b.accessibility_name = "%s: %s" % [text, shown]
	var step := func(d: int) -> void:
		if items.size() < 2:
			return
		state.i = posmod(state.i + d, items.size())
		show.call()
		on_changed.call(items[state.i][0])
	b.set_meta(&"step", step)
	b.set_meta(&"items", items)
	# Show `v` without calling back: for a value another control changed (M16's seat swap).
	b.set_meta(&"set", func(v: Variant) -> void:
		for i in items.size():
			if items[i][0] == v:
				state.i = i
				show.call()
				return)
	b.pressed.connect(func() -> void: step.call(1))
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e.is_action_pressed(&"ui_left", true):
			step.call(-1)
			b.accept_event()
		elif e.is_action_pressed(&"ui_right", true):
			step.call(1)
			b.accept_event())
	b.accessibility_description = (description + ". " if description else "") + "Left and right to change"
	b.tooltip_text = description
	show.call()
	return b


## The value a spinner shows now.
static func spinner_value(b: Button) -> Variant:
	return b.get_meta(&"value", null)


## Show `value` on a spinner without calling its callback.
static func set_spinner_value(b: Button, value: Variant) -> void:
	var setter: Variant = b.get_meta(&"set", null)
	if setter is Callable:
		(setter as Callable).call(value)


static func check(text: String, value: bool, on_toggled: Callable, description := "") -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.name = text.validate_node_name()
	c.accessibility_name = text
	c.accessibility_description = description
	c.tooltip_text = description
	c.button_pressed = value
	c.toggled.connect(on_toggled)
	return c


## A slider over any range, its value shown as `format`. Left and right step it.
static func slider(text: String, value: float, min_value: float, max_value: float, step: float,
		format: String, on_changed: Callable, description := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = text.validate_node_name()
	var l := label(text, &"Strong")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var s := HSlider.new()
	s.name = "Slider"
	s.accessibility_name = text
	s.accessibility_description = (description + ". " if description else "") + "Left and right to change"
	s.tooltip_text = description
	s.min_value = min_value
	s.max_value = max_value
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.x = px(260)
	var shown := label(format % value, &"Strong")
	shown.name = "Shown"
	shown.custom_minimum_size.x = px(110)
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(v: float) -> void:
		shown.text = format % v
		on_changed.call(v))
	row.add_child(s)
	row.add_child(shown)
	# The row is outlined while the slider has the focus, as a button is.
	var ring := _focus_ring()
	row.draw.connect(func() -> void:
		if s.has_focus():
			row.draw_style_box(ring, Rect2(Vector2.ZERO, row.size)))
	s.focus_entered.connect(row.queue_redraw)
	s.focus_exited.connect(row.queue_redraw)
	return row


## A labelled text field. Reached with the keyboard or a pad it waits for confirm before taking
## typing, so up and down still move between rows; on a pad, confirm opens the on-screen
## keyboard instead (KeyboardPage), which the page wires with [method wants_keyboard].
static func text_field(text: String, value: String, on_changed: Callable, max_length := 64,
		description := "", on_submit := Callable(), placeholder := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = text.validate_node_name()
	var l := label(text, &"Strong")
	l.custom_minimum_size.x = px(200)
	row.add_child(l)
	var e := LineEdit.new()
	e.name = "Field"
	e.accessibility_name = text
	e.accessibility_description = (description + ". " if description else "") + "Confirm to type"
	e.tooltip_text = description
	e.text = value
	e.placeholder_text = placeholder
	e.max_length = max_length
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(func(t: String) -> void: on_changed.call(t))
	if on_submit.is_valid():
		e.text_submitted.connect(func(t: String) -> void: on_submit.call(t))
	e.focus_entered.connect(func() -> void:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			e.unedit.call_deferred())
	row.add_child(e)
	return row


## Put away any tooltip showing under [param root]. Hidden rather than freed: the viewport owns
## the popup and frees it itself. See [method MenuStack._input] for why.
## Returns how many tooltips there were, shown or already put away and not yet freed.
static func hide_tooltips(root: Node) -> int:
	var found := root.find_children("*", "PopupPanel", true, false)
	for popup in found:
		if (popup as Window).visible:
			(popup as Window).hide()
	return found.size()


## The LineEdit in a text_field row.
static func field_of(row: Control) -> LineEdit:
	return row.get_node_or_null(^"Field") as LineEdit


# --- Focus (ported from nOSS) ---

static func focus_owner(node: Node) -> Control:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_viewport().gui_get_focus_owner()


## Links the focusable controls in `controls` top to bottom, wrapping, and focuses the first
## (unless `focus_first` is off).
static func chain_focus(controls: Array, focus_first := true) -> void:
	var focusable: Array[Control] = []
	for c: Control in controls:
		var target := focus_target(c)
		if target:
			focusable.append(target)
	for i in focusable.size():
		var c := focusable[i]
		var prev := focusable[(i - 1 + focusable.size()) % focusable.size()]
		var next := focusable[(i + 1) % focusable.size()]
		c.focus_neighbor_top = c.get_path_to(prev)
		c.focus_neighbor_bottom = c.get_path_to(next)
		c.focus_previous = c.get_path_to(prev)
		c.focus_next = c.get_path_to(next)
	if focus_first and not focusable.is_empty():
		focus_later(focusable[0])


static func focus_later(c: Control) -> void:
	var id := c.get_instance_id()
	(func() -> void:
		var target := instance_from_id(id) as Control
		if target and target.is_inside_tree() and target.is_visible_in_tree():
			target.grab_focus()).call_deferred()


static func focus_target(c: Control) -> Control:
	if c == null:
		return null
	if c.focus_mode != Control.FOCUS_NONE and (c is BaseButton or c is Range or c is LineEdit):
		return c
	for child in c.get_children():
		if child is Control and (child as Control).focus_mode != Control.FOCUS_NONE \
				and (child is BaseButton or child is Range or child is LineEdit):
			return child
	return null


## The cloth's colour, multiplied over the grey weave inside a tile's brass edge - so one frame
## serves every tile and the edge stays brass whatever the tint. Redrawn at the current frame
## scale whenever the tile changes size or the theme is rewritten.
class TileTint extends Control:
	var colour := Color.WHITE

	func _init(c: Color) -> void:
		colour = c
		name = "Tint"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
		material = mat

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED or what == NOTIFICATION_THEME_CHANGED:
			queue_redraw()

	func _draw() -> void:
		var edge := 3.0 * UiKit.frame_scale()
		draw_rect(Rect2(Vector2(edge, edge), size - Vector2(edge, edge) * 2.0), colour)
