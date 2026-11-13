extends Control
class_name UiFx
## The MLG layer over the menus (M14, docs/UI_FLOW.md §2.2-§2.3): a hitmarker where the focus
## lands, a white flash on a press, a sparkle now and then, and a shake on a denied tile.
##
## [b]Reduced flashing tames all of it[/b] (Settings › Gameplay & accessibility): no flash, no
## shake, no sparkle; the hitmarker stays, because it is where the focus is and that is
## information rather than decoration.
##
## Everything here is drawn by this one Control over the whole stack, so nothing it does can
## move a row, take the focus or eat a click.

## How long a hitmarker and a flash stay up, in seconds.
const MARKER_SEC := 0.22
const FLASH_SEC := 0.12
const SHAKE_SEC := 0.25

var _marks: Array[Dictionary] = []  # {pos, age}
var _flashes: Array[Dictionary] = []  # {rect, age}
var _sparks: Array[Dictionary] = []  # {pos, age, life}
var _shake := 0.0
var _shaken: Control


func _init() -> void:
	name = "Fx"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 10


## A hitmarker at the right end of `c`.
func marker(c: Control) -> void:
	var r := _rect_of(c)
	_marks.append({"pos": Vector2(r.end.x - 4.0 * UiKit.frame_scale(), r.get_center().y), "age": 0.0})


## A flash over `c`, and a burst of sparkles off its corner.
func flash(c: Control) -> void:
	if UiKit.reduced_flashing():
		return
	var r := _rect_of(c)
	_flashes.append({"rect": r, "age": 0.0})
	for i in 3:
		sparkle(r.position + Vector2(r.size.x * (0.7 + 0.15 * i), r.size.y * (0.1 + 0.3 * i)))


func sparkle(at: Vector2, life := 0.5) -> void:
	if UiKit.reduced_flashing():
		return
	_sparks.append({"pos": at, "age": 0.0, "life": life})


## Shake `c` (a denied tile) for a moment.
func shake(c: Control) -> void:
	if UiKit.reduced_flashing():
		return
	_reset_shake()
	_shaken = c
	_shake = SHAKE_SEC
	c.set_meta(&"fx_origin", c.position)


func _reset_shake() -> void:
	if is_instance_valid(_shaken) and _shaken.has_meta(&"fx_origin"):
		_shaken.position = _shaken.get_meta(&"fx_origin")
		_shaken.remove_meta(&"fx_origin")
	_shaken = null
	_shake = 0.0


func _rect_of(c: Control) -> Rect2:
	var xf := get_global_transform().affine_inverse() * c.get_global_transform()
	return Rect2(xf.origin, c.size * xf.get_scale())


func _process(delta: float) -> void:
	var busy := not (_marks.is_empty() and _flashes.is_empty() and _sparks.is_empty())
	for list: Array in [_marks, _flashes, _sparks]:
		for i in range(list.size() - 1, -1, -1):
			var e: Dictionary = list[i]
			e.age = float(e.age) + delta
			var life: float = e.get("life", MARKER_SEC if list == _marks else FLASH_SEC)
			if float(e.age) > life:
				list.remove_at(i)
	if _shake > 0.0:
		_shake -= delta
		if is_instance_valid(_shaken) and _shaken.has_meta(&"fx_origin"):
			var k := float(UiKit.frame_scale()) * 2.0 * maxf(0.0, _shake / SHAKE_SEC)
			_shaken.position = (_shaken.get_meta(&"fx_origin") as Vector2) \
				+ Vector2(sin(_shake * 90.0) * k, 0.0)
		if _shake <= 0.0:
			_reset_shake()
	if busy or not (_marks.is_empty() and _flashes.is_empty() and _sparks.is_empty()):
		queue_redraw()


func _draw() -> void:
	var k := float(UiKit.frame_scale())
	var hit := UiKit.art("hitmarker")
	var spark := UiKit.art("sparkle")
	for f: Dictionary in _flashes:
		var a := 1.0 - float(f.age) / FLASH_SEC
		draw_rect(f.rect as Rect2, Color(1, 1, 1, 0.22 * a))
	for m: Dictionary in _marks:
		var t := float(m.age) / MARKER_SEC
		if hit:
			var size := hit.get_size()
			var grow := 1.0 + 0.4 * t
			draw_texture_rect(hit, Rect2((m.pos as Vector2) - size * grow / 2.0, size * grow), false,
				Color(1, 1, 1, 1.0 - t * t))
	for s: Dictionary in _sparks:
		var t := float(s.age) / float(s.life)
		if spark:
			var size := spark.get_size() * (1.0 - absf(t - 0.5))
			draw_texture_rect(spark, Rect2((s.pos as Vector2) - size / 2.0, size), false,
				Color(1, 1, 1, 1.0 - t))
	if k <= 0.0:
		return
