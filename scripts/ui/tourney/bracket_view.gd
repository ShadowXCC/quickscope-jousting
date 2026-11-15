extends Control
class_name BracketView
## The bracket as it stands (M20, docs/UI_FLOW.md §4.11, "The bracket page"): a mirrored tree on
## parchment, its two halves converging on the final at the centre.
##
## [b]The look:[/b] parchment and ink, with the menus' mashup on top - your path in neon, scores
## stamped on the joins, UPSET stamped across a low tier's win, and the fallen struck through.
## Every entrant is a focusable box, so a pad can walk the tree and scout anyone on it.
##
## [b]What is shown is a set of results, not the tourney's[/b] ([member shown]): the page grows it
## a match at a time to animate a round in, and an unattended page shows everything.
##
## [b]A 32 opens zoomed on your quarter[/b], and the bumpers or the wheel zoom out to the whole.

signal scouted(entrant: int)
## A match's result was drawn in for the first time: for the page's sound and stamp.
signal revealed(key: String, upset: bool)

const INK := Color(0.16, 0.11, 0.07)
const FADED := Color(0.42, 0.34, 0.25)
const PAPER := Color(0.86, 0.79, 0.62)
const PAPER_EDGE := Color(0.62, 0.52, 0.36)
const STRIKE := Color(0.55, 0.12, 0.10)
const STAMP := UiKit.SPLASH
const PATH := UiKit.NEON

var tourney: Tourney
## Each local player's name, for their entrant's box.
var people: Array = []
## Match keys whose results are drawn.
var shown := {}
## 1 for the whole tree, 2 for a quarter.
var zoom := 1.0
## Leaves not yet drawn in, for the draw's reveal: their boxes stand empty.
var veiled := {}

var _canvas: Control
var _boxes := {}
var _focus_leaf := 0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	_canvas = Control.new()
	_canvas.name = "Tree"
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.draw.connect(_draw_tree)
	_build_boxes()
	resized.connect(_layout)
	_layout.call_deferred()


## Open on a size's natural zoom: a quarter for a 32, the whole for anything smaller.
func start_zoom() -> void:
	zoom = 2.0 if tourney != null and tourney.config.size >= 32 else 1.0
	_focus_leaf = maxi(0, tourney.slots.find(tourney.entrant_of(0))) if tourney != null else 0
	_layout()


func toggle_zoom() -> void:
	zoom = 1.0 if zoom > 1.0 else 2.0
	_layout()


## Draw leaf [param q] in: the draw's names slamming into their slots.
func unveil(q: int) -> void:
	veiled.erase(q)
	_fill_boxes()
	_canvas.queue_redraw()


func veil_all() -> void:
	for q in tourney.config.size:
		veiled[q] = true
	_fill_boxes()


## Show [param key]'s result, and say so.
func reveal(key: String) -> void:
	if shown.has(key):
		return
	shown[key] = true
	_fill_boxes()
	_canvas.queue_redraw()
	var r: Variant = tourney.results.get(key, null)
	revealed.emit(key, r is Dictionary and bool((r as Dictionary).upset))


func show_all() -> void:
	for key: String in tourney.results:
		shown[key] = true
	_fill_boxes()
	_canvas.queue_redraw()


## The box an entrant reached furthest, for the page to focus.
func box_of(entrant: int) -> Button:
	var best: Button = null
	var best_round := -1
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		if int(b.get_meta(&"entrant", -1)) == entrant and int(b.get_meta(&"round", 0)) > best_round:
			best = b
			best_round = int(b.get_meta(&"round", 0))
	return best


func boxes() -> Array:
	return _boxes.values()


# --- The boxes ---

func _rounds() -> int:
	return tourney.round_count() if tourney != null else 0


## One box per place in the tree: each round's positions, the champion's, and the third-place pair.
func _build_boxes() -> void:
	if tourney == null:
		return
	var n := tourney.config.size
	for r in _rounds():
		for q in n >> r:
			_add_box("%d/%d" % [r, q], r)
	_add_box("champion", _rounds())
	if tourney.config.third_place and _rounds() >= 2:
		_add_box("third/0", _rounds())
		_add_box("third/1", _rounds())
		_add_box("third/w", _rounds())
	_fill_boxes()


func _add_box(id: String, r: int) -> void:
	var b := Button.new()
	b.name = "Box_" + id.replace("/", "_")
	b.flat = true
	b.focus_mode = Control.FOCUS_ALL
	b.set_meta(&"box", id)
	b.set_meta(&"round", r)
	b.clip_contents = true
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"separation", UiKit.px(4))
	b.add_child(row)
	var name_label := UiKit.label("", &"Crumb")
	name_label.name = "Name"
	name_label.add_theme_color_override(&"font_color", INK)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	row.add_child(name_label)
	b.focus_entered.connect(func() -> void:
		var e := int(b.get_meta(&"entrant", -1))
		if e >= 0:
			scouted.emit(e)
		_canvas.queue_redraw())
	b.focus_exited.connect(_canvas.queue_redraw)
	_canvas.add_child(b)
	_boxes[id] = b


## Who is in each box, as far as [member shown] goes.
func _fill_boxes() -> void:
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		var e := _entrant_at(String(id))
		var was := int(b.get_meta(&"entrant", -2))
		b.set_meta(&"entrant", e)
		var name_label := b.get_node(^"Row/Name") as Label
		name_label.text = tourney.name_of(e, people) if e >= 0 else "—"
		name_label.add_theme_color_override(&"font_color", INK if e >= 0 else FADED)
		var row := b.get_node(^"Row") as HBoxContainer
		var old := row.get_node_or_null(^"Device")
		if was != e:
			if old != null:
				row.remove_child(old)
				old.queue_free()
			var k := tourney.knight_of(e)
			if k != null:
				var icon := KnightCard.icon(k.device, 22)
				row.add_child(icon)
				row.move_child(icon, 0)
		b.focus_mode = Control.FOCUS_ALL if e >= 0 else Control.FOCUS_NONE
		b.accessibility_name = name_label.text


## The entrant in box [param id]: a leaf's from the draw, a later round's once the match feeding it
## is shown.
func _entrant_at(id: String) -> int:
	var parts := id.split("/")
	if parts[0] == "champion":
		var final_key := Tourney.key_of(_rounds() - 1, 0)
		return tourney.winner_of(final_key) if shown.has(final_key) else -1
	if parts[0] == "third":
		if parts[1] == "w":
			return tourney.winner_of(Tourney.THIRD) if shown.has(Tourney.THIRD) else -1
		var semi := _rounds() - 2
		var semi_key := Tourney.key_of(semi, int(parts[1]))
		return tourney.loser_of(semi_key) if shown.has(semi_key) else -1
	var r := int(parts[0])
	var q := int(parts[1])
	if r == 0:
		return -1 if veiled.has(q) else tourney.slots[q]
	var feeder := Tourney.key_of(r - 1, q)
	return tourney.winner_of(feeder) if shown.has(feeder) else -1


# --- Where everything goes ---

## Authored size of the tree at zoom 1 is the view's own; zoom scales it about the focus.
func _layout() -> void:
	if _canvas == null or tourney == null:
		return
	var whole := size * zoom
	_canvas.size = whole
	_canvas.position = Vector2.ZERO
	if zoom > 1.0:
		# Centred on the first person's quarter, clamped inside the tree.
		var leaf := _leaf_point(_focus_leaf, whole)
		var quarter_centre := _quarter_centre(_focus_leaf, whole)
		var target := Vector2(lerpf(leaf.x, quarter_centre.x, 0.6), quarter_centre.y)
		var offset := size * 0.5 - target
		offset.x = clampf(offset.x, size.x - whole.x, 0.0)
		offset.y = clampf(offset.y, size.y - whole.y, 0.0)
		_canvas.position = offset
	var box := box_size(whole)
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		b.size = box
		b.position = box_centre(String(id), whole) - box * 0.5
		var row := b.get_node(^"Row") as Control
		row.offset_left = UiKit.px(3)
		row.offset_right = -UiKit.px(2)
	_canvas.queue_redraw()


func box_size(whole: Vector2) -> Vector2:
	var cols := 2 * _rounds() + 1
	var leaves := maxi(1, tourney.config.size >> 1)
	var row_h := whole.y / float(leaves)
	return Vector2(whole.x / float(cols) * 0.86, clampf(row_h * 0.78, UiKit.px(14), UiKit.px(30)))


func _column_x(column: int, whole: Vector2) -> float:
	var cols := 2 * _rounds() + 1
	return (float(column) + 0.5) * whole.x / float(cols)


## The middle of box [param id] on a tree [param whole] big.
func box_centre(id: String, whole: Vector2) -> Vector2:
	var parts := id.split("/")
	var rounds := _rounds()
	if parts[0] == "champion":
		return Vector2(_column_x(rounds, whole), whole.y * 0.32)
	if parts[0] == "third":
		var x := _column_x(rounds, whole)
		match parts[1]:
			"0":
				return Vector2(x, whole.y * 0.70)
			"1":
				return Vector2(x, whole.y * 0.80)
			_:
				return Vector2(x, whole.y * 0.90)
	var r := int(parts[0])
	var q := int(parts[1])
	var per_half := (tourney.config.size >> r) >> 1
	var right := q >= per_half
	var local := q - per_half if right else q
	var column := (2 * rounds - r) if right else r
	if r == rounds - 1:
		# The finalists flank the champion, level with it.
		return Vector2(_column_x(column, whole), whole.y * 0.5)
	return Vector2(_column_x(column, whole), _row_y(r, local, whole))


func _row_y(r: int, local: int, whole: Vector2) -> float:
	var leaves := maxi(1, tourney.config.size >> 1)
	var span := 1 << r
	var first := local * span
	return (float(first) + float(span) * 0.5) / float(leaves) * whole.y


func _leaf_point(leaf: int, whole: Vector2) -> Vector2:
	return box_centre("0/%d" % leaf, whole)


func _quarter_centre(leaf: int, whole: Vector2) -> Vector2:
	var quarter := tourney.config.size >> 2
	@warning_ignore("integer_division")
	var q := leaf / maxi(1, quarter)
	var a := _leaf_point(q * quarter, whole)
	var b := _leaf_point(q * quarter + quarter - 1, whole)
	return (a + b) * 0.5


# --- Drawing ---

func _draw_tree() -> void:
	if tourney == null:
		return
	var whole := _canvas.size
	_canvas.draw_rect(Rect2(Vector2.ZERO, whole), PAPER)
	_canvas.draw_rect(Rect2(Vector2.ZERO, whole), PAPER_EDGE, false, float(UiKit.px(3)))
	var box := box_size(whole)
	var font := UiKit.gamer()
	# Never 0: a headless window is 64 px and its type scale rounds to nothing.
	var small := maxi(8, UiKit.gamer_size(-1))
	var rounds := _rounds()
	for r in rounds:
		for m in tourney.matches_in(r):
			_draw_match(r, m, whole, box, font, small)
	if tourney.config.third_place and rounds >= 2:
		var a := box_centre("third/0", whole)
		var b := box_centre("third/1", whole)
		var w := box_centre("third/w", whole)
		var join := Vector2(a.x + box.x * 0.62, (a.y + b.y) * 0.5)
		for p: Vector2 in [a, b]:
			_canvas.draw_polyline(PackedVector2Array([p + Vector2(box.x * 0.5, 0), Vector2(join.x, p.y),
				join]), INK, 2.0)
		_canvas.draw_line(join, w + Vector2(box.x * 0.5, 0), INK, 2.0)
		var title_pos := a - Vector2(box.x * 0.5, box.y * 0.9)
		_canvas.draw_string(font, title_pos, tourney.round_name(Tourney.THIRD), HORIZONTAL_ALIGNMENT_LEFT,
			-1, small, FADED)
		if shown.has(Tourney.THIRD):
			_stamp_score(Tourney.THIRD, join + Vector2(UiKit.px(4), 0), font, small)
	# Each box: a frame, the focus ring, and a strike through the fallen.
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		var rect := Rect2(b.position, b.size)
		var e := int(b.get_meta(&"entrant", -1))
		var mine := tourney.is_person(e)
		_canvas.draw_rect(rect, Color(1, 1, 1, 0.22) if e >= 0 else Color(1, 1, 1, 0.08))
		_canvas.draw_rect(rect, PATH if mine else PAPER_EDGE, false, 2.0 if mine else 1.0)
		if b.has_focus():
			_canvas.draw_rect(rect.grow(UiKit.px(2)), UiKit.SPLASH, false, float(UiKit.px(2)))
		if e >= 0 and _fell_here(String(id), e):
			var y := rect.get_center().y
			_canvas.draw_line(Vector2(rect.position.x + 2, y), Vector2(rect.end.x - 2, y), STRIKE, 2.0)
	var champ := box_centre("champion", whole)
	_canvas.draw_string(font, champ - Vector2(box.x * 0.5, box.y * 0.85),
		Lines.line("tourney", "champion_box", "CHAMPION"), HORIZONTAL_ALIGNMENT_LEFT, -1, small, FADED)


## Two feeders and their join: the lines in, the line on, and the stamped score.
func _draw_match(r: int, m: int, whole: Vector2, box: Vector2, font: Font, small: int) -> void:
	var rounds := _rounds()
	var key := Tourney.key_of(r, m)
	var a_id := "%d/%d" % [r, 2 * m]
	var b_id := "%d/%d" % [r, 2 * m + 1]
	var a := box_centre(a_id, whole)
	var b := box_centre(b_id, whole)
	var done := shown.has(key)
	var winner := tourney.winner_of(key) if done else -1
	if r == rounds - 1:
		# The final: both finalists into the champion's box at the centre.
		var champ := box_centre("champion", whole)
		for pair: Array in [[a, a_id], [b, b_id]]:
			var p: Vector2 = pair[0]
			var e := _entrant_at(String(pair[1]))
			var lit := done and e == winner and tourney.is_person(e)
			var inward := signf(champ.x - p.x)
			var from := p + Vector2(box.x * 0.5 * inward, 0)
			var corner := Vector2(champ.x - box.x * 0.2 * inward, p.y)
			_canvas.draw_polyline(PackedVector2Array([from, corner, Vector2(corner.x, champ.y + box.y * 0.5)]),
				PATH if lit else INK, 3.0 if lit else 2.0)
		if done:
			_stamp_score(key, Vector2(champ.x - box.x * 0.3, whole.y * 0.5 + box.y * 0.9), font, small)
		return
	var parent := box_centre("%d/%d" % [r + 1, m], whole)
	var outward := signf(parent.x - a.x)
	var join_x := (a.x + box.x * 0.5 * outward + parent.x - box.x * 0.5 * outward) * 0.5
	for pair: Array in [[a, a_id], [b, b_id]]:
		var p: Vector2 = pair[0]
		var e := _entrant_at(String(pair[1]))
		var lit := done and e == winner and tourney.is_person(e)
		_canvas.draw_polyline(PackedVector2Array([p + Vector2(box.x * 0.5 * outward, 0),
			Vector2(join_x, p.y), Vector2(join_x, parent.y)]), PATH if lit else INK,
			3.0 if lit else 1.5)
	var on := done and tourney.is_person(winner)
	_canvas.draw_line(Vector2(join_x, parent.y), parent - Vector2(box.x * 0.5 * outward, 0),
		PATH if on else INK, 3.0 if on else 1.5)
	if done:
		_stamp_score(key, Vector2(join_x + UiKit.px(3) * outward - (UiKit.px(26) if outward < 0 else 0),
			parent.y - UiKit.px(4)), font, small)


## "2-1" by the join, and UPSET across it when the low tier won.
func _stamp_score(key: String, at: Vector2, font: Font, small: int) -> void:
	var r: Dictionary = tourney.results[key]
	var score: Array = r.score
	var text := "W/O" if bool(r.get("yield", false)) else "%d-%d" % [maxi(int(score[0]), int(score[1])),
		mini(int(score[0]), int(score[1]))]
	_canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, small, STRIKE)
	if bool(r.upset):
		_canvas.draw_set_transform(at + Vector2(0, -UiKit.px(10)), -0.25)
		_canvas.draw_string(font, Vector2.ZERO, Lines.line("tourney", "upset", "UPSET!"),
			HORIZONTAL_ALIGNMENT_LEFT, -1, small, STAMP)
		_canvas.draw_set_transform(Vector2.ZERO)


## Whether the entrant in box [param id] lost the match that box fed.
func _fell_here(id: String, e: int) -> bool:
	var parts := id.split("/")
	if parts[0] == "champion" or parts[0] == "third":
		return parts[0] == "third" and parts[1] != "w" and shown.has(Tourney.THIRD) \
			and tourney.winner_of(Tourney.THIRD) != e
	var r := int(parts[0])
	var q := int(parts[1])
	var key := Tourney.key_of(r, q >> 1)
	return shown.has(key) and tourney.winner_of(key) != e


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and zoom < 2.0:
			toggle_zoom()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and zoom > 1.0:
			toggle_zoom()
			accept_event()
