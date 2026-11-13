extends Control
class_name MainMenu
## The main menu (M14, docs/UI_FLOW.md §4.1): the emblem and the wordmark top-left with the
## splash line tilted under them, the six buttons down the left, the joust behind on the right,
## the profile badge in one corner and the version in another. It is the MenuStack's base: shown
## while no page is up.
##
## Cancel here opens Rage Quit, never quits, so a stray Back press cannot end the game.
## Focus starts on the button last used this session (MenuMemory.main_focus).

## A button was pressed: the page to open, by key ("ride_alone", "rage_quit").
signal chosen(id: String)

const BUTTONS := ["ride_alone", "lists", "yard", "armory", "tinkerer", "rage_quit"]
## Seconds untouched before the splash heckles.
const AFK_SEC := 60.0
## The secret: up, up, down, down, left, right, left, right.
const SECRET := [&"ui_up", &"ui_up", &"ui_down", &"ui_down", &"ui_left", &"ui_right", &"ui_left", &"ui_right"]

var buttons := {}
var splash: Label
var emblem: TextureRect
var wordmark: TextureRect
var badge: Label
var badge_title: Label
var prompt_bar: PromptBar
## The profile name shown on the badge.
var profile_name := ""
## Seat 1's title, under the name on the badge (M16).
var profile_title := ""

var _column: VBoxContainer
var _splash_box: Control
var _idle := 0.0
var _heckled := false
var _secret: Array[StringName] = []
var _spin := -1.0
var _pulse := 0.0
var _margin: MarginContainer
var _header: HBoxContainer
var _footer: HBoxContainer


func _ready() -> void:
	name = "MainMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A shade down the left so the buttons read; the right is the joust's.
	var shade := TextureRect.new()
	shade.name = "Shade"
	var gradient := Gradient.new()
	gradient.set_color(0, Color(UiKit.PANEL, 0.88))
	gradient.set_color(1, Color(UiKit.PANEL, 0.0))
	gradient.set_offset(0, 0.35)
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 256
	tex.height = 4
	shade.texture = tex
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.anchor_right = 0.75
	shade.anchor_bottom = 1.0
	add_child(shade)

	_margin = MarginContainer.new()
	_margin.name = "Margin"
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)
	var whole := VBoxContainer.new()
	whole.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(whole)
	_header = HBoxContainer.new()
	_header.name = "Header"
	whole.add_child(_header)
	emblem = TextureRect.new()
	emblem.name = "Emblem"
	emblem.texture = load("res://resources/branding/logo.png") as Texture2D
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# The one smooth picture on the screen: the logo is antialiased, not a sprite.
	emblem.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_child(emblem)
	var titles := VBoxContainer.new()
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_child(titles)
	wordmark = TextureRect.new()
	wordmark.name = "Wordmark"
	wordmark.stretch_mode = TextureRect.STRETCH_KEEP
	wordmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_child(wordmark)
	_splash_box = Control.new()
	_splash_box.name = "SplashBox"
	_splash_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_child(_splash_box)
	splash = UiKit.label(Lines.deal("splash"), &"Splash")
	splash.name = "Splash"
	splash.rotation = deg_to_rad(-8.0)
	_splash_box.add_child(splash)

	_column = VBoxContainer.new()
	_column.name = "Buttons"
	_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	whole.add_child(_column)
	for id: String in BUTTONS:
		var labels := Lines.label(id)
		# Bound after it exists: a lambda captures by value, so one written before the button
		# was assigned would hand _press a null.
		var b := UiKit.plaque(labels[0], labels[1], Callable())
		b.pressed.connect(_press.bind(b))
		b.name = id.to_pascal_case()
		b.set_meta(&"id", id)
		_column.add_child(b)
		buttons[id] = b
	# The footer is pinned to the bottom on its own rather than stacked under the buttons, so a
	# bigger text size pushes the buttons together and never pushes the prompts off the screen.
	_footer = HBoxContainer.new()
	_footer.name = "Footer"
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer.anchor_top = 1.0
	_footer.anchor_right = 1.0
	_footer.anchor_bottom = 1.0
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_footer)
	var footer := _footer
	var version := UiKit.label("v%s" % ProjectSettings.get_setting("application/config/version", "?"), &"Crumb")
	version.name = "Version"
	footer.add_child(version)
	prompt_bar = PromptBar.new()
	prompt_bar.cancel_label = "Rage quit"
	prompt_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(prompt_bar)

	var badge_panel := PanelContainer.new()
	badge_panel.name = "Badge"
	badge_panel.theme_type_variation = &"Scroll"
	badge_panel.anchor_left = 1.0
	badge_panel.anchor_right = 1.0
	badge_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(badge_panel)
	var badge_lines := VBoxContainer.new()
	badge_lines.name = "Lines"
	badge_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_lines.add_theme_constant_override(&"separation", 0)
	badge_panel.add_child(badge_lines)
	badge = UiKit.label(profile_name, &"InkStrong")
	badge.name = "Name"
	badge_lines.add_child(badge)
	# The title under the name (M16): "Prestige Squire".
	badge_title = UiKit.label(profile_title, &"Ink")
	badge_title.name = "Title"
	badge_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	badge_title.visible = profile_title != ""
	badge_lines.add_child(badge_title)

	var list: Array = []
	for id: String in BUTTONS:
		list.append(buttons[id])
	UiKit.chain_focus(list, false)
	UiKit.on_refit(_fit)
	resized.connect(_fit)
	_fit.call_deferred()
	focus_last.call_deferred()


## Focus the button last used this session.
func focus_last() -> void:
	var b: Button = buttons.get(MenuMemory.main_focus, buttons["ride_alone"])
	if is_visible_in_tree():
		b.grab_focus()


func _fit() -> void:
	if not is_inside_tree():
		return
	var k := UiKit.frame_scale()
	var m := UiKit.px(32)
	for side: String in ["left", "right", "top"]:
		_margin.add_theme_constant_override("margin_" + side, m)
	var foot := maxf(_footer.get_combined_minimum_size().y, float(UiKit.gamer_size()))
	_margin.add_theme_constant_override("margin_bottom", m + int(foot) + UiKit.px(8))
	_footer.offset_left = m
	_footer.offset_right = -m
	_footer.offset_bottom = -m
	_column.add_theme_constant_override(&"separation", 2 * k)
	var w := maxf(UiKit.px(380), 0.0)
	_column.custom_minimum_size.x = w
	for id: String in BUTTONS:
		var b: Button = buttons[id]
		b.custom_minimum_size.x = w
	_column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	emblem.custom_minimum_size = Vector2.ONE * float(UiKit.px(104))
	wordmark.texture = UiKit.art("wordmark", maxi(2, k + 1))
	_splash_box.custom_minimum_size = Vector2(0, UiKit.gamer_size() * 1.6)
	splash.position = Vector2(UiKit.px(60), UiKit.px(4))
	splash.pivot_offset = splash.get_combined_minimum_size() / 2.0
	var badge_panel := badge.get_parent().get_parent() as Control
	badge_panel.offset_top = m
	badge_panel.offset_right = -m
	if badge.text == "":
		badge.text = profile_name


func set_profile(name_text: String, title_text := "") -> void:
	profile_name = name_text
	profile_title = title_text
	if badge != null:
		badge.text = name_text
	if badge_title != null:
		badge_title.text = title_text
		badge_title.visible = title_text != ""


func _press(b: Button) -> void:
	var id := String(b.get_meta(&"id"))
	MenuMemory.main_focus = id
	var stack := get_parent().get_node_or_null(^"MenuStack") as MenuStack
	if stack != null:
		stack.sound.select()
		if stack.fx != null:
			stack.fx.flash(b)
	chosen.emit(id)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_idle += delta
	if _idle > AFK_SEC and not _heckled:
		_heckled = true
		splash.text = Lines.deal("afk")
		splash.pivot_offset = splash.get_combined_minimum_size() / 2.0
	# The splash pulses, as splash lines do.
	if not UiKit.reduced_flashing():
		_pulse += delta
		var s := 1.0 + 0.06 * absf(sin(_pulse * 3.2))
		splash.scale = Vector2(s, s)
	else:
		splash.scale = Vector2.ONE
	if _spin >= 0.0:
		_spin += delta
		emblem.pivot_offset = emblem.size / 2.0
		emblem.rotation = TAU * minf(1.0, _spin / 0.8)
		if _spin >= 0.8:
			_spin = -1.0
			emblem.rotation = 0.0


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) \
			and event.is_pressed():
		_idle = 0.0
		if _heckled:
			_heckled = false
			splash.text = Lines.deal("splash")
			splash.pivot_offset = splash.get_combined_minimum_size() / 2.0
	for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right"]:
		if event.is_action_pressed(action, false, true):
			_secret.append(action)
			while _secret.size() > SECRET.size():
				_secret.pop_front()
			if _secret == SECRET:
				_secret.clear()
				spin()
			return


## The emblem does a 360 (the secret).
func spin() -> void:
	_spin = 0.0
	var stack := get_parent().get_node_or_null(^"MenuStack") as MenuStack
	if stack != null:
		stack.sound.big()
		if stack.fx:
			stack.fx.marker(emblem)
			stack.fx.flash(emblem)
	print("[menu] 360")


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		chosen.emit("rage_quit")
