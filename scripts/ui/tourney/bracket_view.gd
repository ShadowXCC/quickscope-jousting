extends Control
class_name BracketView
## The bracket as it stands (M20, docs/UI_FLOW.md §4.11, "The bracket page"): a mirrored tree on
## parchment, its two halves converging on the final at the centre.
##
## [b]The look:[/b] parchment and ink, with the menus' mashup on top - your path in neon, each score
## in the winner's box, UPSET stamped across a low tier's win, and the fallen struck through. Every
## entrant is a focusable box, so a pad can walk the tree and scout anyone on it.
##
## [b]What is shown is a set of results, not the tourney's[/b] ([member shown]): the page grows it
## a match at a time to animate a round in, and an unattended page shows everything.
##
## [b]A 32 opens zoomed on your quarter[/b], and the bumpers or the wheel zoom out to the whole.
##
## [b]The first shots of it found three things no check could[/b]: names cut to "Sir H1", scores
## drawn under the boxes, and a tree taller than its page. So the outer columns are wider than the
## inner ones (they hold every name; the inner ones hold the few left), a box shows a knight's given
## name, a score sits inside the box of the winner, and the stamps go on a layer above the boxes.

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
## How much wider an outer column is than an inner one, and the centre's.
const LEAF_WEIGHT := 1.55
const CENTRE_WEIGHT := 1.25
## A box's share of its column; the rest is the gap the joins run in.
const BOX_SHARE := 0.80

var tourney: Tourney
## Each local player's name, for their entrant's box.
var people: Array = []
## Whose bracket this is, by player: the zoom opens on their leaf (M27: a Grand Tourney's person).
var me := 0
## Match keys whose results are drawn.
var shown := {}
## 1 for the whole tree, 2 for a quarter.
var zoom := 1.0
## Leaves not yet drawn in, for the draw's reveal: their boxes stand empty.
var veiled := {}

var _canvas: Control
var _stamps: Control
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
	# Over the boxes, so a stamp is never under the box it is stamped on.
	_stamps = Control.new()
	_stamps.name = "Stamps"
	_stamps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(_stamps)
	_stamps.draw.connect(_draw_stamps)
	resized.connect(_layout)
	_layout.call_deferred()


## Open on a size's natural zoom: a quarter for a 32, the whole for anything smaller.
func start_zoom() -> void:
	zoom = 2.0 if tourney != null and tourney.config.size >= 32 else 1.0
	_focus_leaf = maxi(0, tourney.slots.find(tourney.entrant_of(me))) if tourney != null else 0
	_layout()


func toggle_zoom() -> void:
	zoom = 1.0 if zoom > 1.0 else 2.0
	_layout()


## Draw leaf [param q] in: the draw's names slamming into their slots.
func unveil(q: int) -> void:
	veiled.erase(q)
	_fill_boxes()
	_redraw()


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
	_redraw()
	var r: Variant = tourney.results.get(key, null)
	revealed.emit(key, r is Dictionary and bool((r as Dictionary).upset))


## Draw [member shown] as it now stands: for a page that set it directly.
func refresh() -> void:
	_fill_boxes()
	_redraw()


func show_all() -> void:
	for key: String in tourney.results:
		shown[key] = true
	_fill_boxes()
	_redraw()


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


func _redraw() -> void:
	if _canvas != null:
		_canvas.queue_redraw()
	if _stamps != null:
		_stamps.queue_redraw()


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
	if _has_third():
		_add_box("third/0", _rounds())
		_add_box("third/1", _rounds())
		_add_box("third/w", _rounds())
	_fill_boxes()


func _has_third() -> bool:
	return tourney.config.third_place and _rounds() >= 2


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
	row.add_theme_constant_override(&"separation", UiKit.px(3))
	b.add_child(row)
	var small := maxi(8, UiKit.gamer_size(-1))
	var name_label := UiKit.label("", &"Crumb")
	name_label.name = "Name"
	name_label.add_theme_color_override(&"font_color", INK)
	name_label.add_theme_font_size_override(&"font_size", small)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	row.add_child(name_label)
	var score := UiKit.label("", &"Crumb")
	score.name = "Score"
	score.add_theme_color_override(&"font_color", STRIKE)
	score.add_theme_font_size_override(&"font_size", small)
	score.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(score)
	b.focus_entered.connect(func() -> void:
		var e := int(b.get_meta(&"entrant", -1))
		if e >= 0:
			scouted.emit(e)
		_canvas.queue_redraw())
	b.focus_exited.connect(_canvas.queue_redraw)
	_canvas.add_child(b)
	_boxes[id] = b


## Who is in each box, as far as [member shown] goes, and the score of the match that put them
## there.
func _fill_boxes() -> void:
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		var e := _entrant_at(String(id))
		var was := int(b.get_meta(&"entrant", -2))
		b.set_meta(&"entrant", e)
		var name_label := b.get_node(^"Row/Name") as Label
		name_label.text = label_of(e) if e >= 0 else "—"
		name_label.add_theme_color_override(&"font_color", INK if e >= 0 else FADED)
		var key := _won_into(String(id))
		var score_label := b.get_node(^"Row/Score") as Label
		score_label.text = score_text(key) if key != "" and shown.has(key) else ""
		var row := b.get_node(^"Row") as HBoxContainer
		var old := row.get_node_or_null(^"Device")
		if was != e:
			if old != null:
				row.remove_child(old)
				old.queue_free()
			var k := tourney.knight_of(e)
			if k != null:
				var icon := KnightCard.icon(k.device, 18)
				row.add_child(icon)
				row.move_child(icon, 0)
		b.focus_mode = Control.FOCUS_ALL if e >= 0 else Control.FOCUS_NONE
		b.accessibility_name = tourney.name_of(e, people) if e >= 0 else "—"


## What a box calls an entrant: a knight by its given name ("N0sc0pe"), a person by theirs. The
## scouting card has the whole of it.
func label_of(e: int) -> String:
	var k := tourney.knight_of(e)
	if k != null:
		return k.given
	return tourney.name_of(e, people)


## The match whose winner sits in box [param id], or "".
func _won_into(id: String) -> String:
	var parts := id.split("/")
	if parts[0] == "champion":
		return Tourney.key_of(_rounds() - 1, 0)
	if parts[0] == "third":
		return Tourney.THIRD if parts[1] == "w" else ""
	var r := int(parts[0])
	return Tourney.key_of(r - 1, int(parts[1])) if r > 0 else ""


## "2-1", winner's first; "W/O" for a match given up.
func score_text(key: String) -> String:
	var r: Dictionary = tourney.results[key]
	if bool(r.get("yield", false)):
		return "W/O"
	var score: Array = r.score
	return "%d-%d" % [maxi(int(score[0]), int(score[1])), mini(int(score[0]), int(score[1]))]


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

## The tree is the view's own size at zoom 1; at zoom 2 it is twice that, panned to a quarter.
func _layout() -> void:
	if _canvas == null or tourney == null:
		return
	var whole := size * zoom
	_canvas.size = whole
	_canvas.position = Vector2.ZERO
	_stamps.size = whole
	if zoom > 1.0:
		# Centred on the first person's quarter, clamped inside the tree.
		var target := _quarter_centre(_focus_leaf, whole)
		var offset := size * 0.5 - target
		offset.x = clampf(offset.x, size.x - whole.x, 0.0)
		offset.y = clampf(offset.y, size.y - whole.y, 0.0)
		_canvas.position = offset
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		var rect := box_rect(String(id), whole)
		b.position = rect.position
		b.size = rect.size
		var row := b.get_node(^"Row") as Control
		row.offset_left = UiKit.px(3)
		row.offset_right = -UiKit.px(3)
	_redraw()


func _weights() -> Array[float]:
	var rounds := _rounds()
	var out: Array[float] = []
	for c in 2 * rounds + 1:
		if c == rounds:
			out.append(CENTRE_WEIGHT)
		elif c == 0 or c == 2 * rounds:
			out.append(LEAF_WEIGHT)
		else:
			out.append(1.0)
	return out


## The left edge and width of column [param column].
func _column(column: int, whole: Vector2) -> Vector2:
	var weights := _weights()
	var total := 0.0
	for w in weights:
		total += w
	var x := 0.0
	for c in column:
		x += weights[c]
	return Vector2(x / total * whole.x, weights[column] / total * whole.x)


func _box_height(whole: Vector2) -> float:
	var leaves := maxi(1, tourney.config.size >> 1)
	return clampf(whole.y / float(leaves) * 0.80, UiKit.px(13), UiKit.px(30))


## The rect of box [param id] on a tree [param whole] big.
func box_rect(id: String, whole: Vector2) -> Rect2:
	var parts := id.split("/")
	var rounds := _rounds()
	var column := rounds
	var y := 0.5
	if parts[0] == "champion":
		y = 0.30
	elif parts[0] == "third":
		y = {"0": 0.70, "1": 0.79, "w": 0.90}[parts[1]] as float
	else:
		var r := int(parts[0])
		var q := int(parts[1])
		var per_half := (tourney.config.size >> r) >> 1
		var right := q >= per_half
		var local := q - per_half if right else q
		column = (2 * rounds - r) if right else r
		# The finalists flank the champion, level with the middle of their halves.
		y = 0.5 if r == rounds - 1 else _row_y(r, local, whole) / whole.y
	var col := _column(column, whole)
	var w := col.y * BOX_SHARE
	var h := _box_height(whole)
	var x := col.x + (col.y - w) * 0.5
	return Rect2(Vector2(x, y * whole.y - h * 0.5), Vector2(w, h))


func _row_y(r: int, local: int, whole: Vector2) -> float:
	var leaves := maxi(1, tourney.config.size >> 1)
	var span := 1 << r
	return (float(local * span) + float(span) * 0.5) / float(leaves) * whole.y


func _quarter_centre(leaf: int, whole: Vector2) -> Vector2:
	var quarter := maxi(1, tourney.config.size >> 2)
	@warning_ignore("integer_division")
	var q := leaf / quarter
	var a := box_rect("0/%d" % (q * quarter), whole).get_center()
	var b := box_rect("0/%d" % (q * quarter + quarter - 1), whole).get_center()
	# Toward the centre a little, so the quarter's later rounds are in the picture too.
	var mid := (a + b) * 0.5
	return Vector2(lerpf(mid.x, whole.x * 0.5, 0.35), mid.y)


# --- Drawing ---

func _draw_tree() -> void:
	if tourney == null:
		return
	var whole := _canvas.size
	_canvas.draw_rect(Rect2(Vector2.ZERO, whole), PAPER)
	_canvas.draw_rect(Rect2(Vector2.ZERO, whole), PAPER_EDGE, false, float(UiKit.px(3)))
	var font := UiKit.gamer()
	var small := maxi(8, UiKit.gamer_size(-1))
	for r in _rounds():
		for m in tourney.matches_in(r):
			_draw_match(r, m, whole)
	if _has_third():
		var a := box_rect("third/0", whole)
		var b := box_rect("third/1", whole)
		var w := box_rect("third/w", whole)
		var join := a.end.x + UiKit.px(8)
		for rect: Rect2 in [a, b]:
			_canvas.draw_line(Vector2(rect.end.x, rect.get_center().y), Vector2(join, rect.get_center().y),
				INK, 1.5)
		_canvas.draw_line(Vector2(join, a.get_center().y), Vector2(join, w.get_center().y), INK, 1.5)
		_canvas.draw_line(Vector2(join, w.get_center().y), Vector2(w.end.x, w.get_center().y), INK, 1.5)
		_canvas.draw_string(font, a.position - Vector2(0, UiKit.px(4)),
			tourney.round_name(Tourney.THIRD), HORIZONTAL_ALIGNMENT_LEFT, -1, small, FADED)
	# Each box: a frame, and the focus ring.
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		var rect := Rect2(b.position, b.size)
		var e := int(b.get_meta(&"entrant", -1))
		var mine := tourney.is_person(e)
		_canvas.draw_rect(rect, Color(1, 1, 1, 0.25) if e >= 0 else Color(1, 1, 1, 0.08))
		_canvas.draw_rect(rect, PATH if mine else PAPER_EDGE, false, 2.0 if mine else 1.0)
		if b.has_focus():
			_canvas.draw_rect(rect.grow(UiKit.px(2)), UiKit.SPLASH, false, float(UiKit.px(2)))
	var champ := box_rect("champion", whole)
	_canvas.draw_string(font, champ.position - Vector2(0, UiKit.px(4)),
		Lines.line("tourney", "champion_box", "CHAMPION"), HORIZONTAL_ALIGNMENT_LEFT, -1, small, FADED)


## Two feeders into the box their winner goes on to: a line out of each, a join, and a line on. The
## person's path is in neon.
func _draw_match(r: int, m: int, whole: Vector2) -> void:
	var rounds := _rounds()
	var key := Tourney.key_of(r, m)
	var a_id := "%d/%d" % [r, 2 * m]
	var b_id := "%d/%d" % [r, 2 * m + 1]
	var done := shown.has(key)
	var winner := tourney.winner_of(key) if done else -1
	var parent := box_rect("champion" if r == rounds - 1 else "%d/%d" % [r + 1, m], whole)
	var join_x := 0.0
	var in_x := 0.0
	for id: String in [a_id, b_id]:
		var rect := box_rect(id, whole)
		var e := _entrant_at(id)
		var lit := done and e == winner and tourney.is_person(e)
		var colour := PATH if lit else INK
		var width := 3.0 if lit else 1.5
		if r == rounds - 1:
			# A finalist: out of its inner edge and up into the champion's box.
			var inward := signf(parent.get_center().x - rect.get_center().x)
			var from := Vector2(rect.get_center().x + rect.size.x * 0.5 * inward, rect.get_center().y)
			var corner := Vector2(parent.get_center().x - parent.size.x * 0.25 * inward, from.y)
			_canvas.draw_polyline(PackedVector2Array([from, corner, Vector2(corner.x, parent.end.y)]),
				colour, width)
			continue
		var outward := signf(parent.get_center().x - rect.get_center().x)
		var out_x := rect.get_center().x + rect.size.x * 0.5 * outward
		in_x = parent.get_center().x - parent.size.x * 0.5 * outward
		join_x = (out_x + in_x) * 0.5
		_canvas.draw_polyline(PackedVector2Array([Vector2(out_x, rect.get_center().y),
			Vector2(join_x, rect.get_center().y), Vector2(join_x, parent.get_center().y)]), colour, width)
	if r < rounds - 1:
		var on := done and tourney.is_person(winner)
		_canvas.draw_line(Vector2(join_x, parent.get_center().y), Vector2(in_x, parent.get_center().y),
			PATH if on else INK, 3.0 if on else 1.5)


## Over the boxes: a strike through each of the fallen, and UPSET stamped on a low tier's win.
func _draw_stamps() -> void:
	if tourney == null:
		return
	var font := UiKit.gamer()
	var size_px := maxi(10, UiKit.gamer_size(0))
	for id: Variant in _boxes:
		var b: Button = _boxes[id]
		var e := int(b.get_meta(&"entrant", -1))
		var rect := Rect2(b.position, b.size)
		if e >= 0 and _fell_here(String(id), e):
			var y := rect.get_center().y
			_stamps.draw_line(Vector2(rect.position.x + 2, y), Vector2(rect.end.x - 2, y), STRIKE, 2.0)
		var key := _won_into(String(id))
		if key == "" or not shown.has(key) or not bool((tourney.results[key] as Dictionary).upset):
			continue
		var text := Lines.line("tourney", "upset", "UPSET!")
		var at := rect.position + Vector2(rect.size.x * 0.45, -UiKit.px(2))
		_stamps.draw_set_transform(at, -0.22)
		_stamps.draw_string_outline(font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px,
			UiKit.px(3), INK)
		_stamps.draw_string(font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, STAMP)
		_stamps.draw_set_transform(Vector2.ZERO)


## Whether the entrant in box [param id] lost the match that box fed.
func _fell_here(id: String, e: int) -> bool:
	var parts := id.split("/")
	if parts[0] == "champion":
		return false
	if parts[0] == "third":
		return parts[1] != "w" and shown.has(Tourney.THIRD) and tourney.winner_of(Tourney.THIRD) != e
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
