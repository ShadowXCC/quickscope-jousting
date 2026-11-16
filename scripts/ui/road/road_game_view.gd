extends Control
class_name RoadGameView
## The den's table (M22, docs/UI_FLOW.md §4.12 "The games"): "dice tumble, the wheel spins, the cups
## shuffle, the reliquary cracks open", and the coin flips. Drawn from numbers, like every other
## picture in the game; [RoadGames] has already decided what it shows, and this only gets there.
##
## [b]Client-only and skippable[/b]: [signal finished] fires when the animation lands, at once for an
## unattended run or a page with no window.

signal finished()

## Harness only: no animation at all.
static var instant := false

var game: StringName = RoadGames.CROWN_SCOPE
var outcome := {}
var _t := 0.0
var _length := 0.0
var _playing := false
## Thimblerig between the shuffle and the pick: the cups down and waiting.
var waiting_pick := false
var revealed := false
var _flash := 0.0

const INK := Color(0.16, 0.11, 0.07)
const PAPER := Color(0.93, 0.86, 0.70)
const GOLD := Color(0.95, 0.74, 0.22)
const BLOOD := Color(0.78, 0.12, 0.10)
const BLESSED := Color(0.62, 0.82, 1.0)
const FELT := Color(0.12, 0.26, 0.17)


func _init() -> void:
	# Tall enough for the wheel's words, and clipped, so the headshot's ring stays on the felt (both
	# found in a purse shot).
	custom_minimum_size = Vector2(0.0, float(UiKit.px(280)))
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Play [param p_outcome] for [param p_game].
func play(p_game: StringName, p_outcome: Dictionary) -> void:
	game = p_game
	outcome = p_outcome
	revealed = false
	waiting_pick = false
	_t = 0.0
	_flash = 0.0
	match game:
		RoadGames.CROWN_SCOPE:
			_length = 1.4
		RoadGames.ROTA:
			_length = 3.2
		RoadGames.THIMBLERIG:
			if outcome.has("cup"):
				_length = 0.9
				revealed = true
			else:
				var shuffled: Dictionary = outcome.get("shuffle", {})
				_length = 1.0 + float((shuffled.get("swaps", []) as Array).size()) * float(shuffled.get("swap_sec", 0.3))
		RoadGames.RELIQUARY:
			_length = 1.8
		RoadGames.HEADS:
			_length = 1.6
	if instant or not is_inside_tree() or DisplayServer.get_name() == "headless":
		_length = 0.0
	_playing = true
	set_process(true)
	if _length <= 0.0:
		_land()
	queue_redraw()


func _process(delta: float) -> void:
	if not _playing:
		if _flash > 0.0:
			_flash = maxf(0.0, _flash - delta)
			queue_redraw()
		return
	_t += delta
	if _t >= _length:
		_land()
	queue_redraw()


func _land() -> void:
	_playing = false
	_t = _length
	_flash = 0.6
	if game == RoadGames.THIMBLERIG and not revealed:
		waiting_pick = true
	finished.emit()
	queue_redraw()


func skip() -> void:
	if _playing:
		_land()


func is_playing() -> bool:
	return _playing


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, FELT)
	draw_rect(r, INK, false, float(UiKit.px(2)))
	if outcome.is_empty() and game != RoadGames.THIMBLERIG:
		_draw_idle()
		return
	match game:
		RoadGames.CROWN_SCOPE:
			_draw_dice()
		RoadGames.ROTA:
			_draw_wheel()
		RoadGames.THIMBLERIG:
			_draw_cups()
		RoadGames.RELIQUARY:
			_draw_box()
		RoadGames.HEADS:
			_draw_coin()
	if _flash > 0.0 and not UiKit.reduced_flashing():
		draw_rect(r, Color(1, 1, 1, _flash * 0.25))


func _u() -> float:
	return minf(size.x, size.y)


func _draw_idle() -> void:
	match game:
		RoadGames.CROWN_SCOPE:
			for i in 3:
				_die(Vector2(size.x * (0.3 + 0.2 * i), size.y * 0.5), _u() * 0.34, i * 2, 0.0)
		RoadGames.ROTA:
			_wheel_at(0.0)
		RoadGames.RELIQUARY:
			_reliquary(Vector2(size.x * 0.5, size.y * 0.55), 0.0, false)
		RoadGames.HEADS:
			_coin(Vector2(size.x * 0.5, size.y * 0.5), _u() * 0.3, 1.0, true)


# --- Crown & Scope ---

func _draw_dice() -> void:
	var dice: Array = outcome.get("dice", [0, 0, 0])
	var k := clampf(_t / maxf(0.001, _length), 0.0, 1.0)
	for i in 3:
		var settled := not _playing or k > 0.55 + 0.15 * i
		var face := int(dice[i]) if settled else int(floorf(_t * 14.0 + i * 3.0)) % RoadGames.FACES.size()
		var bounce := 0.0 if settled else absf(sin(_t * 9.0 + i)) * size.y * 0.18
		var spin := 0.0 if settled else _t * 7.0 + i
		var at := Vector2(size.x * (0.3 + 0.2 * i), size.y * 0.55 - bounce)
		_die(at, _u() * 0.34, face, spin)
		if settled and outcome.has("face") and face == int(outcome.face):
			draw_arc(at, _u() * 0.3, 0.0, TAU, 32, GOLD, float(UiKit.px(3)))


func _die(at: Vector2, side: float, face: int, spin: float) -> void:
	var half := side * 0.5
	var corners: PackedVector2Array = []
	for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		corners.append(at + (c * half).rotated(spin))
	draw_colored_polygon(corners, PAPER)
	corners.append(corners[0])
	draw_polyline(corners, INK, float(UiKit.px(2)))
	_face_glyph(at, half * 0.7, face, INK)


## The six faces as glyphs: a crown, a scope, a lance, a horseshoe, a skull, a chalice.
func _face_glyph(at: Vector2, s: float, face: int, ink: Color) -> void:
	var w := float(UiKit.px(2))
	match face:
		0:
			var pts := PackedVector2Array([at + Vector2(-s, s * 0.5), at + Vector2(-s, -s * 0.4),
				at + Vector2(-s * 0.5, s * 0.05), at + Vector2(0, -s * 0.6), at + Vector2(s * 0.5, s * 0.05),
				at + Vector2(s, -s * 0.4), at + Vector2(s, s * 0.5)])
			draw_colored_polygon(pts, GOLD)
			pts.append(pts[0])
			draw_polyline(pts, ink, w)
		1:
			draw_arc(at, s * 0.8, 0.0, TAU, 32, ink, w)
			draw_line(at + Vector2(-s, 0), at + Vector2(s, 0), ink, w)
			draw_line(at + Vector2(0, -s), at + Vector2(0, s), ink, w)
			draw_circle(at, s * 0.12, BLOOD)
		2:
			draw_line(at + Vector2(-s, s), at + Vector2(s * 0.6, -s * 0.6), ink, w * 1.5)
			draw_colored_polygon(PackedVector2Array([at + Vector2(s, -s), at + Vector2(s * 0.35, -s * 0.65),
				at + Vector2(s * 0.65, -s * 0.35)]), ink)
		3:
			# A horseshoe, open at the top (a C on its side read as a letter, found in a shot).
			draw_arc(at + Vector2(0, -s * 0.1), s * 0.7, PI * 1.5 + 0.55, PI * 3.5 - 0.55, 24, ink, w * 2.0)
		4:
			draw_circle(at + Vector2(0, -s * 0.15), s * 0.7, PAPER.darkened(0.1))
			draw_arc(at + Vector2(0, -s * 0.15), s * 0.7, 0.0, TAU, 24, ink, w)
			draw_circle(at + Vector2(-s * 0.28, -s * 0.2), s * 0.17, ink)
			draw_circle(at + Vector2(s * 0.28, -s * 0.2), s * 0.17, ink)
			draw_rect(Rect2(at + Vector2(-s * 0.35, s * 0.45), Vector2(s * 0.7, s * 0.35)), ink, false, w)
		5:
			var cup := PackedVector2Array([at + Vector2(-s * 0.7, -s), at + Vector2(s * 0.7, -s),
				at + Vector2(s * 0.35, -s * 0.1), at + Vector2(-s * 0.35, -s * 0.1)])
			draw_colored_polygon(cup, GOLD)
			draw_line(at + Vector2(0, -s * 0.1), at + Vector2(0, s * 0.6), ink, w)
			draw_line(at + Vector2(-s * 0.5, s * 0.75), at + Vector2(s * 0.5, s * 0.75), ink, w * 1.5)


# --- Rota Fortunae ---

func _draw_wheel() -> void:
	var wedge := int(outcome.get("wedge", 0))
	var n := RoadGames.WHEEL.size()
	# The wheel turns so the result's centre comes under the pointer at the top, after several turns.
	var target := -(float(wedge) + 0.5) / float(n) * TAU + TAU * 5.0
	var k := clampf(_t / maxf(0.001, _length), 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - k, 3.0)
	_wheel_at(target * ease_out)


func _wheel_at(angle: float) -> void:
	var c := Vector2(size.x * 0.5, size.y * 0.53)
	var rad := _u() * 0.45
	var n := RoadGames.WHEEL.size()
	for i in n:
		var a0 := angle + float(i) / float(n) * TAU - PI * 0.5
		var a1 := a0 + TAU / float(n)
		var kind := RoadGames.wedge_kind(i)
		var col := PAPER if i % 2 == 0 else PAPER.darkened(0.18)
		match kind:
			RoadGames.LOSE_ALL:
				col = BLOOD
			RoadGames.CURSE:
				col = Color(0.35, 0.18, 0.40)
			RoadGames.ITEM:
				col = BLESSED
			&"x4", &"x3":
				col = GOLD
		var pts := PackedVector2Array([c])
		for j in 7:
			pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(j) / 6.0)) * rad)
		draw_colored_polygon(pts, col)
		draw_line(c, c + Vector2.from_angle(a0) * rad, INK, 1.0)
		var mid := (a0 + a1) * 0.5
		var label := _wedge_word(kind)
		var font := UiKit.gamer()
		var fs := maxi(8, UiKit.gamer_size(-2))
		var at := c + Vector2.from_angle(mid) * rad * 0.72
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		draw_string(font, at - Vector2(tw * 0.5, -fs * 0.35), label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs,
			PAPER if kind == RoadGames.LOSE_ALL or kind == RoadGames.CURSE else INK)
	draw_arc(c, rad, 0.0, TAU, 64, INK, float(UiKit.px(3)))
	draw_circle(c, rad * 0.1, INK)
	var tip := c + Vector2(0, -rad + float(UiKit.px(6)))
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-float(UiKit.px(9)), -float(UiKit.px(16))),
		tip + Vector2(float(UiKit.px(9)), -float(UiKit.px(16)))]), BLOOD)


func _wedge_word(kind: StringName) -> String:
	match kind:
		RoadGames.LOSE_ALL:
			return "ALL"
		RoadGames.NOTHING:
			return "—"
		RoadGames.CURSE:
			return "!"
		RoadGames.ITEM:
			return "+"
	return "×" + String(kind).substr(1)


# --- Thimblerig ---

func _cup_x(slot: int) -> float:
	return size.x * (0.3 + 0.2 * slot)


func _draw_cups() -> void:
	var shuffled: Dictionary = outcome.get("shuffle", {})
	var swaps: Array = shuffled.get("swaps", [])
	var swap_sec := float(shuffled.get("swap_sec", 0.3))
	var base_y := size.y * 0.7
	var cup_w := _u() * 0.22
	# Where each cup stands: cups are identities 0..2 moving between slots.
	var slot_of := [0, 1, 2]
	var lift := 0.0
	var moving := {}
	if revealed or outcome.has("cup"):
		lift = clampf(_t / 0.5, 0.0, 1.0) if _playing else 1.0
		for s0 in 3:
			slot_of[s0] = s0
	else:
		var t := _t - 0.8
		if t < 0.0:
			lift = clampf(1.0 - (_t - 0.3) / 0.5, 0.0, 1.0) if _t > 0.3 else 1.0
		for i in swaps.size():
			var a := int((swaps[i] as Array)[0])
			var b := int((swaps[i] as Array)[1])
			var start := float(i) * swap_sec
			if t < start:
				break
			var f := clampf((t - start) / swap_sec, 0.0, 1.0)
			var cup_a := slot_of.find(a)
			var cup_b := slot_of.find(b)
			if f >= 1.0:
				slot_of[cup_a] = b
				slot_of[cup_b] = a
			else:
				moving[cup_a] = [a, b, f, 1.0]
				moving[cup_b] = [b, a, f, -1.0]
				break
		if not _playing:
			lift = 0.0
	# The round: under the start cup before the shuffle; under the end slot at the reveal.
	var round_slot := -1
	if lift > 0.0:
		if revealed or outcome.has("cup"):
			round_slot = -1 if bool(shuffled.get("palmed", false)) else int(shuffled.get("end", 0))
		else:
			round_slot = int(shuffled.get("start", 0))
	if round_slot >= 0:
		_cartridge(Vector2(_cup_x(round_slot), base_y - _u() * 0.04))
	for cup in 3:
		var x := _cup_x(slot_of[cup])
		var y := base_y - lift * _u() * 0.3
		if moving.has(cup):
			var m: Array = moving[cup]
			x = lerpf(_cup_x(int(m[0])), _cup_x(int(m[1])), float(m[2]))
			y -= sin(float(m[2]) * PI) * _u() * 0.12 * float(m[3])
		_cup(Vector2(x, y), cup_w, outcome.has("cup") and slot_of[cup] == int(outcome.cup))
	if waiting_pick:
		var font := UiKit.gamer()
		var fs := UiKit.gamer_size(-1)
		for s in 3:
			var label := str(s + 1)
			draw_string(font, Vector2(_cup_x(s) - fs * 0.3, size.y * 0.95), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, PAPER)


func _cup(at: Vector2, w: float, picked: bool) -> void:
	var pts := PackedVector2Array([at + Vector2(-w * 0.5, 0), at + Vector2(w * 0.5, 0),
		at + Vector2(w * 0.32, -w * 0.9), at + Vector2(-w * 0.32, -w * 0.9)])
	draw_colored_polygon(pts, Color(0.55, 0.36, 0.20) if not picked else Color(0.72, 0.50, 0.26))
	pts.append(pts[0])
	draw_polyline(pts, INK, float(UiKit.px(2)))


## A chambered round: a brass case and a lead tip, lying on the felt.
func _cartridge(at: Vector2) -> void:
	var l := _u() * 0.12
	var h := _u() * 0.035
	draw_rect(Rect2(at + Vector2(-l * 0.5, -h * 0.5), Vector2(l * 0.7, h)), GOLD)
	draw_colored_polygon(PackedVector2Array([at + Vector2(l * 0.2, -h * 0.5), at + Vector2(l * 0.5, 0),
		at + Vector2(l * 0.2, h * 0.5)]), Color(0.5, 0.5, 0.52))


# --- The Reliquary ---

func _draw_box() -> void:
	var k := clampf(_t / maxf(0.001, _length), 0.0, 1.0)
	var shake := 0.0 if not _playing else sin(_t * 40.0) * _u() * 0.02 * (1.0 - k)
	var open := not _playing or k > 0.7
	_reliquary(Vector2(size.x * 0.5 + shake, size.y * 0.6), k, open)


func _reliquary(at: Vector2, _k: float, open: bool) -> void:
	var w := _u() * 0.5
	var h := _u() * 0.3
	var box: Dictionary = outcome.get("box", {})
	var rarity := str(box.get("rarity", "common"))
	var glow := PAPER
	if rarity == "blessed":
		glow = BLESSED
	elif rarity == "legendary":
		glow = GOLD
	if open:
		for i in 12:
			var a := float(i) / 12.0 * TAU + _t
			draw_line(at + Vector2(0, -h * 0.5), at + Vector2(0, -h * 0.5) + Vector2.from_angle(a) * _u() * 0.45,
				Color(glow, 0.5), float(UiKit.px(3)))
	draw_rect(Rect2(at + Vector2(-w * 0.5, -h * 0.5), Vector2(w, h)), Color(0.42, 0.26, 0.12))
	draw_rect(Rect2(at + Vector2(-w * 0.5, -h * 0.5), Vector2(w, h)), INK, false, float(UiKit.px(2)))
	var lid_y := -h * 0.5 - (h * 0.6 if open else 0.0)
	draw_rect(Rect2(at + Vector2(-w * 0.55, lid_y - h * 0.18), Vector2(w * 1.1, h * 0.18)), GOLD)
	draw_line(at + Vector2(0, -h * 0.35), at + Vector2(0, h * 0.35), GOLD, float(UiKit.px(4)))
	draw_line(at + Vector2(-w * 0.18, -h * 0.1), at + Vector2(w * 0.18, -h * 0.1), GOLD, float(UiKit.px(4)))
	if open and not box.is_empty():
		var word := Lines.line("road_rarities", rarity, rarity.to_upper())
		var font := UiKit.gamer()
		var fs := UiKit.gamer_size(1 if rarity == "legendary" else 0)
		var tw := font.get_string_size(word, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		draw_string(font, Vector2(size.x * 0.5 - tw * 0.5, size.y * 0.18), word, HORIZONTAL_ALIGNMENT_LEFT,
			-1, fs, glow)


# --- Heads or Headshots ---

func _draw_coin() -> void:
	var k := clampf(_t / maxf(0.001, _length), 0.0, 1.0)
	var heads := bool(outcome.get("heads", true))
	var c := Vector2(size.x * 0.5, size.y * 0.5 - sin(k * PI) * size.y * 0.25)
	var squash := absf(cos(_t * 18.0)) if _playing else 1.0
	var face_up := heads if not _playing else int(_t * 6.0) % 2 == 0
	_coin(c, _u() * 0.28, squash, face_up)
	if not _playing and not bool(outcome.get("won", false)) and outcome.has("heads"):
		# The headshot: the scope's black ring closing in, the crosshair, the word.
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0, 0, 0, 0.55))
		var ring := _u() * 0.45
		draw_arc(size * 0.5, ring, 0.0, TAU, 64, Color.BLACK, _u() * 0.2)
		draw_line(size * 0.5 - Vector2(ring, 0), size * 0.5 + Vector2(ring, 0), BLOOD, float(UiKit.px(2)))
		draw_line(size * 0.5 - Vector2(0, ring), size * 0.5 + Vector2(0, ring), BLOOD, float(UiKit.px(2)))
		var font := UiKit.gamer()
		var fs := UiKit.gamer_size(2)
		var word := "HEADSHOT"
		var tw := font.get_string_size(word, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		draw_string(font, Vector2(size.x * 0.5 - tw * 0.5, size.y * 0.5 + fs * 0.35), word,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, BLOOD)


func _coin(at: Vector2, rad: float, squash: float, heads: bool) -> void:
	var pts := PackedVector2Array()
	for i in 33:
		var a := float(i) / 32.0 * TAU
		pts.append(at + Vector2(cos(a) * rad * maxf(0.08, squash), sin(a) * rad))
	draw_colored_polygon(pts, GOLD)
	draw_polyline(pts, INK, float(UiKit.px(2)))
	if squash > 0.5:
		# Heads is the King's crown; tails, the scope.
		_face_glyph(at, rad * 0.55 * squash, 0 if heads else 1, INK)
