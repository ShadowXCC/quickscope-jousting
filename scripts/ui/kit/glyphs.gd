extends RefCounted
class_name Glyphs
## Button glyphs for the prompt bar (M14, docs/UI_FLOW.md §2.4), out of the atlas
## tools/gen_ui_art.gd draws: three families, "keyboard", "xbox" and "playstation" - generic
## shapes and letters, no platform's logo.
##
## Ported from nOSS (game/ui/page/glyphs.gd), which read Kenney's prompts; these are generated,
## and the atlas comes with an index (glyphs.json) rather than a file per glyph.
##
## [b]The family is the last device anybody touched[/b] ([method note]), so a pad press turns the
## bar into pad glyphs and a key press turns it back. A PlayStation-style pad is told apart by
## its name, which is the only evidence the engine gives.

const ATLAS := "res://resources/ui/art/glyphs.png"
const INDEX := "res://resources/ui/art/glyphs.json"
const FAMILIES := ["keyboard", "xbox", "playstation"]

## What a prompt is for, and the inputs behind it, by family.
const WINDOW := {
	"keyboard": {"confirm": ["enter"], "cancel": ["escape"], "change": ["arrows"], "tabs": ["q", "e"],
		"type": ["enter"], "delete": ["backspace"], "favourite": ["y"], "skip": ["space"]},
	"xbox": {"confirm": ["a"], "cancel": ["b"], "change": ["dpad"], "tabs": ["lb", "rb"],
		"type": ["a"], "delete": ["x"], "favourite": ["y"], "skip": ["a"]},
	"playstation": {"confirm": ["cross"], "cancel": ["circle"], "change": ["dpad"], "tabs": ["l1", "r1"],
		"type": ["cross"], "delete": ["square"], "favourite": ["triangle"], "skip": ["cross"]},
}
## Names for a text chip when a glyph is missing, and for screen readers.
const NAMES := {
	"enter": "Enter", "escape": "Esc", "space": "Space", "backspace": "Backspace", "tab": "Tab",
	"arrows": "Arrows", "dpad": "D-pad", "cross": "Cross", "circle": "Circle", "square": "Square",
	"triangle": "Triangle", "left_stick": "Left stick", "right_stick": "Right stick",
}

## The family to show, from the last device touched.
static var last_family := "keyboard"
static var _index := {}
static var _atlas: Texture2D
static var _cache := {}


## Remember which family `event` came from. Called by MenuStack for every input it sees.
static func note(event: InputEvent) -> void:
	if event is InputEventKey or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed):
		last_family = "keyboard"
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion \
			and absf((event as InputEventJoypadMotion).axis_value) > 0.5):
		last_family = family_of_pad(event.device)


## "playstation" for a pad whose name says so, else "xbox".
static func family_of_pad(device: int) -> String:
	var name := Input.get_joy_name(device).to_lower()
	for word: String in ["ps3", "ps4", "ps5", "playstation", "dualshock", "dualsense", "sony"]:
		if name.contains(word):
			return "playstation"
	return "xbox"


## The glyph ids for a prompt, for `family`.
static func inputs(what: String, family: String) -> PackedStringArray:
	return PackedStringArray(WINDOW.get(family, WINDOW.keyboard).get(what, []))


static func name_of(id: String) -> String:
	if NAMES.has(id):
		return NAMES[id]
	return id.to_upper() if id.length() <= 2 else id.capitalize()


## The glyph, or null if this family has none by that id.
static func texture(family: String, id: String) -> Texture2D:
	var key := "%s/%s@%d" % [family, id, UiKit.frame_scale()]
	if _cache.has(key):
		return _cache[key]
	var region := _region(family, id)
	var tex: Texture2D = null
	if region.size != Vector2.ZERO:
		var atlas := AtlasTexture.new()
		atlas.atlas = UiKit.art("glyphs", 1)
		atlas.region = region
		tex = atlas
	_cache[key] = tex
	return tex


static func _region(family: String, id: String) -> Rect2:
	if _index.is_empty():
		var text := FileAccess.get_file_as_string(INDEX)
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		_index = parsed if parsed is Dictionary else {"_": {}}
	var r: Variant = (_index.get(family, {}) as Dictionary).get(id)
	if r is Array and (r as Array).size() == 4:
		return Rect2(r[0], r[1], r[2], r[3])
	return Rect2()


## An input shown at the frame scale: its glyph, or its name in a chip without one.
static func icon(family: String, id: String) -> Control:
	var tex := texture(family, id)
	var k := UiKit.frame_scale()
	if tex:
		var r := TextureRect.new()
		r.name = "Glyph"
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = tex.get_size() * k
		r.accessibility_name = name_of(id)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		return r
	var chip := UiKit.label(name_of(id), &"Strong")
	chip.name = "Chip"
	return chip


static func forget() -> void:
	_cache.clear()
	_index.clear()
	_atlas = null
