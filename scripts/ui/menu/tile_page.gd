extends MenuPage
class_name TilePage
## A page of big tiles (M14, docs/UI_FLOW.md §4.2-§4.4): flavour name over a plain subtitle, on
## tinted cloth. A locked tile stays focusable so it can be read, and pressing it buzzes, shakes
## and says a joke from lines.json instead of going anywhere.

## {"id", "go": Callable, "locked": bool, "tint": Color, "big": bool}
var tiles: Array = []


func _build() -> void:
	for spec: Dictionary in tiles:
		var id := String(spec.id)
		var labels := Lines.label(id)
		var locked := bool(spec.get("locked", false))
		var tile := UiKit.tile(labels[0], labels[1], Callable(), locked,
			spec.get("tint", Color(0.55, 0.42, 0.28)), labels[1])
		tile.pressed.connect(_pressed_tile.bind(tile, spec))
		tile.name = id.to_pascal_case()
		tile.set_meta(&"id", id)
		tile.set_meta(&"big", bool(spec.get("big", false)))
		add_row(tile)


func _pressed_tile(tile: Button, spec: Dictionary) -> void:
	if bool(spec.get("locked", false)):
		var s := stack()
		if s != null:
			s.sound.denied()
			if s.fx:
				s.fx.shake(tile)
		say(Lines.deal("locked.%s" % spec.id))
		return
	var go: Callable = spec.get("go", Callable())
	if go.is_valid():
		go.call()


## The tile for `id`, for the checks and MenuMemory's focus.
func tile(id: String) -> Button:
	for c in body.get_children():
		if c is Button and String(c.get_meta(&"id", "")) == id:
			return c
	return null


func focus_first() -> void:
	var wanted := tile(String(get_meta(&"focus", "")))
	if wanted != null and wanted.is_visible_in_tree():
		wanted.grab_focus()
		return
	super.focus_first()
