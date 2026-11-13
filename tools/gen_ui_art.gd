extends SceneTree
## Draws every picture the menus use (M14, docs/UI_FLOW.md §2.1): the 9-slice frames, the
## surfaces, the MLG overlays, the button glyphs and the wordmark - all pixel art, all from the
## numbers below, into resources/ui/art/.
##
##   tools/godot.sh --headless -s res://tools/gen_ui_art.gd
##   GEN_UI_OUT=/tmp/regen tools/godot.sh --headless -s res://tools/gen_ui_art.gd
##
## [b]Drawn at 1x and scaled whole at run time[/b] (UiKit, nearest filtering), so a frame at 3x
## is every pixel here as a 3x3 block - the same rule the fonts follow, and the reason nothing
## here is antialiased. The one exception is the emblem, which is the logo (tools/gen_logo.gd)
## and stays smooth on purpose: it is the one thing on the screen that is not a sprite.
##
## [b]No random numbers.[/b] Noise is a hash of the pixel's coordinates, so the bytes are the
## same on every machine and tools/menu_check.sh can regenerate and compare them.
##
## The palette is the house one (docs/UI_FLOW.md §2.2): brass, parchment, the dark panel, and the
## MLG accents - neon green, hitmarker white and the holo-foil rainbow.

const GlyphTable := preload("res://tools/fonts/glyph_table.gd")
const OUT_DEFAULT := "res://resources/ui/art"

const CLEAR := Color(0, 0, 0, 0)
const INK := Color(0.05, 0.04, 0.04)
const BRASS := Color(0.55, 0.47, 0.30)
const BRASS_HI := Color(0.83, 0.72, 0.46)
const BRASS_LO := Color(0.29, 0.23, 0.13)
const WOOD := Color(0.21, 0.135, 0.08)
const WOOD_HI := Color(0.29, 0.19, 0.11)
const WOOD_LO := Color(0.14, 0.09, 0.05)
const STONE := Color(0.15, 0.15, 0.17)
const STONE_HI := Color(0.21, 0.21, 0.235)
const MORTAR := Color(0.08, 0.08, 0.09)
const PARCHMENT := Color(0.87, 0.80, 0.62)
const PARCHMENT_LO := Color(0.74, 0.63, 0.43)
const BURNT := Color(0.36, 0.22, 0.10)
const NEON := Color(0.25, 1.0, 0.38)
const NEON_DIM := Color(0.10, 0.55, 0.20)
const STEEL := Color(0.62, 0.64, 0.68)
const STEEL_LO := Color(0.30, 0.31, 0.34)
const KEYCAP := Color(0.86, 0.85, 0.81)
const KEYCAP_LO := Color(0.55, 0.54, 0.51)
const PAD_BODY := Color(0.13, 0.13, 0.15)

var _out := OUT_DEFAULT
var _gamer: RefCounted
var _black: RefCounted
var _wrote := 0


func _initialize() -> void:
	var env := OS.get_environment("GEN_UI_OUT")
	_out = env.path_join("art") if env != "" else OUT_DEFAULT
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_gamer = GlyphTable.read("res://tools/fonts/gamer.txt")
	_black = GlyphTable.read("res://tools/fonts/blackletter.txt")

	_save("button", _button(WOOD, WOOD_HI, WOOD_LO, BRASS, BRASS_HI, BRASS_LO))
	_save("button_focus", _button_focus())
	_save("button_pressed", _button(WOOD_LO, WOOD, INK, BRASS_HI, Color(1, 0.92, 0.66), BRASS))
	_save("button_disabled", _button(STONE, STONE_HI, MORTAR, STEEL_LO, STEEL, MORTAR))
	_save("panel", _panel())
	_save("scroll", _scroll())
	_save("tile", _tile())
	_save("tile_locked", _tile_locked())
	_save("field", _field())
	_save("slider", _slider())
	_save("grabber", _grabber(false))
	_save("grabber_focus", _grabber(true))
	_save("check_on", _check(true))
	_save("check_off", _check(false))
	_save("chainmail", _chainmail())
	_save("holo", _holo())
	_save("flare", _flare())
	_save("sparkle", _sparkle())
	_save("hitmarker", _hitmarker())
	_save("wordmark", _wordmark())
	_glyphs()
	print("[ui art] %d files into %s" % [_wrote, _out])
	quit()


func _save(name: String, image: Image) -> void:
	var path := "%s/%s.png" % [_out, name]
	var err := image.save_png(path)
	if err != OK:
		push_error("[ui art] could not write %s: %d" % [path, err])
		return
	_wrote += 1


# --- Noise without random numbers ---

## 0..1 from a pixel's coordinates and a salt. The same three integers give the same number on
## every machine.
static func _hash(x: int, y: int, salt: int) -> float:
	var h := (x * 374761393 + y * 668265263 + salt * 2246822519) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


static func _shade(c: Color, amount: float) -> Color:
	return Color(clampf(c.r + amount, 0, 1), clampf(c.g + amount, 0, 1), clampf(c.b + amount, 0, 1), c.a)


static func _blank(w: int, h: int) -> Image:
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	image.fill(CLEAR)
	return image


## A rectangle's edge, `width` thick, light on the top and left and dark on the bottom and right:
## the one bevel every frame here shares.
static func _bevel(image: Image, r: Rect2i, light: Color, dark: Color, width := 1) -> void:
	for i in width:
		var rr := r.grow(-i)
		for x in range(rr.position.x, rr.end.x):
			image.set_pixel(x, rr.position.y, light)
			image.set_pixel(x, rr.end.y - 1, dark)
		for y in range(rr.position.y, rr.end.y):
			image.set_pixel(rr.position.x, y, light)
			image.set_pixel(rr.end.x - 1, y, dark)


static func _outline(image: Image, r: Rect2i, colour: Color) -> void:
	_bevel(image, r, colour, colour, 1)


# --- Surfaces ---

## Planks running along the button, a grain line every few rows, knots by hash.
static func _wood(image: Image, r: Rect2i, base: Color, hi: Color, lo: Color) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var lx := x - r.position.x
			var ly := y - r.position.y
			var c := base
			if ly % 6 == 0:
				c = lo
			elif (ly + (lx / 7)) % 3 == 0 and _hash(lx / 3, ly, 11) > 0.55:
				c = hi
			elif _hash(lx, ly, 3) > 0.92:
				c = lo
			image.set_pixel(x, y, c)


## Blocks in courses, half a block offset each course, with a lit top edge.
static func _stone(image: Image, r: Rect2i, block := Vector2i(12, 6)) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var lx := x - r.position.x
			var ly := y - r.position.y
			var course := ly / block.y
			var bx := lx + (block.x / 2 if course % 2 == 1 else 0)
			var c := STONE
			if ly % block.y == 0 or bx % block.x == 0:
				c = MORTAR
			elif ly % block.y == 1:
				c = STONE_HI
			else:
				c = _shade(STONE, (_hash(bx / block.x, course, 5) - 0.5) * 0.05 + (_hash(lx, ly, 7) - 0.5) * 0.03)
			image.set_pixel(x, y, c)


static func _parchment(image: Image, r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var lx := x - r.position.x
			var ly := y - r.position.y
			var blotch := _hash(lx / 5, ly / 5, 21)
			var c := PARCHMENT.lerp(PARCHMENT_LO, 0.35 if blotch > 0.8 else 0.0)
			if _hash(lx, ly, 22) > 0.9:
				c = _shade(c, -0.06)
			image.set_pixel(x, y, c)


## Cloth: a twill, grey so the tile can be tinted any colour.
static func _cloth(image: Image, r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var lx := x - r.position.x
			var ly := y - r.position.y
			var v := 0.62 if (lx + ly) % 4 < 2 else 0.54
			v += (_hash(lx, ly, 31) - 0.5) * 0.05
			image.set_pixel(x, y, Color(v, v, v))


# --- Frames (9-slice: the margin is the outer 8 or 12 pixels) ---

func _button(fill: Color, fill_hi: Color, fill_lo: Color, rim: Color, rim_hi: Color, rim_lo: Color) -> Image:
	var image := _blank(32, 32)
	var r := Rect2i(0, 0, 32, 32)
	_wood(image, r.grow(-3), fill, fill_hi, fill_lo)
	_outline(image, r, INK)
	_bevel(image, r.grow(-1), rim_hi, rim_lo, 1)
	_bevel(image, r.grow(-2), rim, rim_lo, 1)
	# Rivets in the corners.
	for p: Vector2i in [Vector2i(3, 3), Vector2i(28, 3), Vector2i(3, 28), Vector2i(28, 28)]:
		image.set_pixel(p.x, p.y, rim_hi)
		image.set_pixel(p.x + 1, p.y + 1, rim_lo)
	# The corners themselves are cut, so the shape reads as a plaque rather than a box.
	for p: Vector2i in [Vector2i(0, 0), Vector2i(31, 0), Vector2i(0, 31), Vector2i(31, 31)]:
		image.set_pixel(p.x, p.y, CLEAR)
	return image


## The focused button: the plaque, a neon rim outside the brass, and a sparkle in two corners.
func _button_focus() -> Image:
	var image := _button(WOOD_HI, _shade(WOOD_HI, 0.06), WOOD, BRASS_HI, Color(1, 0.94, 0.7), BRASS)
	var r := Rect2i(0, 0, 32, 32)
	_outline(image, r, NEON)
	for p: Vector2i in [Vector2i(0, 0), Vector2i(31, 0), Vector2i(0, 31), Vector2i(31, 31)]:
		image.set_pixel(p.x, p.y, CLEAR)
	for p: Vector2i in [Vector2i(2, 2), Vector2i(29, 29)]:
		image.set_pixel(p.x, p.y, Color.WHITE)
	return image


func _panel() -> Image:
	var image := _blank(48, 48)
	var r := Rect2i(0, 0, 48, 48)
	_stone(image, r.grow(-4))
	_outline(image, r, INK)
	_bevel(image, r.grow(-1), BRASS_HI, BRASS_LO, 1)
	_bevel(image, r.grow(-2), BRASS, BRASS_LO, 1)
	_outline(image, r.grow(-3), INK)
	for p: Vector2i in [Vector2i(5, 5), Vector2i(42, 5), Vector2i(5, 42), Vector2i(42, 42)]:
		image.fill_rect(Rect2i(p.x, p.y, 2, 2), BRASS)
		image.set_pixel(p.x, p.y, BRASS_HI)
	return image


## Parchment with a burnt, uneven edge: the Rage Quit page and the splash card.
func _scroll() -> Image:
	var image := _blank(48, 48)
	var r := Rect2i(0, 0, 48, 48)
	_parchment(image, r.grow(-2))
	for i in 48:
		# The burn eats in by 0-2 pixels, by hash, on every side.
		for side in 4:
			var depth := int(_hash(i, side, 41) * 3.0)
			for d in range(0, depth + 1):
				var p := Vector2i(i, d) if side == 0 else Vector2i(i, 47 - d) if side == 1 \
					else Vector2i(d, i) if side == 2 else Vector2i(47 - d, i)
				image.set_pixel(p.x, p.y, BURNT if d == depth else CLEAR)
	return image


## A tile: grey cloth (tinted at run time), a brass edge, and a pennant notch at the bottom.
func _tile() -> Image:
	var image := _blank(48, 48)
	var r := Rect2i(0, 0, 48, 48)
	_cloth(image, r.grow(-3))
	_outline(image, r, INK)
	_bevel(image, r.grow(-1), BRASS_HI, BRASS_LO, 1)
	_bevel(image, r.grow(-2), BRASS, BRASS_LO, 1)
	return image


## A locked tile: chain mail over cold stone, steel edge.
func _tile_locked() -> Image:
	var image := _blank(48, 48)
	var r := Rect2i(0, 0, 48, 48)
	_stone(image, r.grow(-3), Vector2i(10, 5))
	var mail := _chainmail()
	for y in range(3, 45):
		for x in range(3, 45):
			var c := mail.get_pixel(x % mail.get_width(), y % mail.get_height())
			if c.a > 0.0:
				image.set_pixel(x, y, c)
	_outline(image, r, INK)
	_bevel(image, r.grow(-1), STEEL, STEEL_LO, 1)
	_bevel(image, r.grow(-2), STEEL_LO, MORTAR, 1)
	return image


## A text field: a parchment inset, dark rim, sunk (dark on the top and left).
func _field() -> Image:
	var image := _blank(24, 24)
	var r := Rect2i(0, 0, 24, 24)
	_parchment(image, r.grow(-2))
	_outline(image, r, INK)
	_bevel(image, r.grow(-1), BRASS_LO, BRASS_HI, 1)
	return image


## A slider's track: a rope, horizontal, 9-sliced at 4 px either end.
func _slider() -> Image:
	var image := _blank(16, 8)
	for x in 16:
		for y in range(2, 6):
			var twist := (x + y) % 4 < 2
			image.set_pixel(x, y, BRASS_HI if twist else BRASS)
		image.set_pixel(x, 1, INK)
		image.set_pixel(x, 6, INK)
	return image


## A slider's grabber: a small heater shield; neon-rimmed when focused.
func _grabber(focused: bool) -> Image:
	var image := _blank(10, 12)
	var rows := ["##########", "#########.", "##########", "##########", "##########",
		"##########", ".########.", ".########.", "..######..", "...####...", "....##....", ".........."]
	for y in rows.size():
		for x in 10:
			if (rows[y] as String)[x] == "#":
				var edge := x == 0 or x == 9 or y == 0 or (rows[y] as String)[maxi(0, x - 1)] != "#" \
					or x == 9 or (x < 9 and (rows[y] as String)[x + 1] != "#") \
					or y + 1 >= rows.size() or (rows[y + 1] as String)[x] != "#"
				var half := x < 5
				var fill := _lane(0) if half else _lane(1)
				image.set_pixel(x, y, (NEON if focused else INK) if edge else fill)
	return image


func _check(on: bool) -> Image:
	var image := _blank(12, 12)
	var r := Rect2i(0, 0, 12, 12)
	image.fill_rect(r.grow(-1), PARCHMENT if on else STONE)
	_outline(image, r, INK)
	_bevel(image, r.grow(-1), BRASS_HI, BRASS_LO, 1)
	if on:
		# The tick is the hitmarker's X, because a setting turned on is a hit.
		for i in range(3, 9):
			image.set_pixel(i, i, INK)
			image.set_pixel(11 - i, i, INK)
	return image


## Rings in offset rows, steel with a dark inside. Tiles at 8x6.
func _chainmail() -> Image:
	var image := _blank(8, 6)
	var ring := [".##.", "#..#", ".##."]
	for row in 2:
		var ox := 0 if row == 0 else 4
		var oy := row * 3
		for y in 3:
			for x in 4:
				if (ring[y] as String)[x] == "#":
					var px := (ox + x) % 8
					image.set_pixel(px, oy + y, STEEL if y == 0 else STEEL_LO)
	return image


# --- MLG overlays ---

## The holo-foil: a rainbow across, with a white sheen band, for title edges and highlights.
func _holo() -> Image:
	var image := _blank(64, 4)
	for x in 64:
		var c := Color.from_hsv(float(x) / 64.0, 0.75, 1.0)
		if x % 16 == 7:
			c = c.lerp(Color.WHITE, 0.6)
		for y in 4:
			image.set_pixel(x, y, c)
	return image


## A lens flare in pixel steps: a cross of light, a ring, and two ghosts along the diagonal.
func _flare() -> Image:
	var image := _blank(48, 48)
	var c := Vector2(23.5, 23.5)
	for y in 48:
		for x in 48:
			var d := Vector2(x, y) - c
			var cross := maxf(0.0, 1.0 - absf(d.x) / 1.5) * maxf(0.0, 1.0 - absf(d.y) / 24.0) \
				+ maxf(0.0, 1.0 - absf(d.y) / 1.5) * maxf(0.0, 1.0 - absf(d.x) / 24.0)
			var core := maxf(0.0, 1.0 - d.length() / 6.0)
			var ring := 0.35 if absf(d.length() - 14.0) < 0.8 else 0.0
			var a := clampf(cross + core + ring, 0.0, 1.0)
			# Quantised to four steps, so it stays a sprite.
			a = floorf(a * 4.0) / 4.0
			if a > 0.0:
				image.set_pixel(x, y, Color(1.0, 0.96, 0.82, a))
	return image


## A four-point sparkle, 9 px.
func _sparkle() -> Image:
	var image := _blank(9, 9)
	var rows := ["....#....", "....#....", "...###...", "..#####..", "#########",
		"..#####..", "...###...", "....#....", "....#...."]
	for y in 9:
		for x in 9:
			if (rows[y] as String)[x] == "#":
				image.set_pixel(x, y, Color.WHITE if (x == 4 or y == 4) else Color(1, 0.95, 0.6))
	return image


## The hitmarker: four short white strokes round a gap, dark-edged so it reads on anything.
func _hitmarker() -> Image:
	var image := _blank(13, 13)
	for i in range(0, 4):
		for p: Vector2i in [Vector2i(i, i), Vector2i(12 - i, i), Vector2i(i, 12 - i), Vector2i(12 - i, 12 - i)]:
			image.set_pixel(p.x, p.y, Color.WHITE)
			for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := p + n
				if q.x >= 0 and q.y >= 0 and q.x < 13 and q.y < 13 and image.get_pixel(q.x, q.y).a == 0.0:
					image.set_pixel(q.x, q.y, Color(0, 0, 0, 0.8))
	return image


# --- The wordmark ---

## "Quickscope" over "Jousting" in the blackletter, parchment filled, an ink outline and a holo
## rainbow outside that, then a drop shadow. Drawn at 1x; the main menu shows it at a whole scale.
func _wordmark() -> Image:
	var lines := ["Quickscope", "Jousting"]
	var line_h: int = _black.rows + 1
	var widest := 0
	for line: String in lines:
		widest = maxi(widest, _black.text_width(line))
	var pad := 3
	var w := widest + pad * 2 + 1
	var h := line_h * lines.size() + pad * 2 + 1
	var fill := _blank(w, h)
	for i in lines.size():
		var lw: int = _black.text_width(lines[i])
		# The second line sits under the first's right half, the way a crest's motto would.
		var x := pad + (0 if i == 0 else widest - lw)
		_black.stamp(fill, lines[i], x, pad + i * (line_h - 1), PARCHMENT)
	var out := _blank(w, h)
	# Shadow, then the rainbow ring, then the ink ring, then the letters.
	for y in h:
		for x in w:
			if _near(fill, x - 1, y - 1, 0):
				out.set_pixel(x, y, Color(0, 0, 0, 0.55))
	for y in h:
		for x in w:
			if fill.get_pixel(x, y).a == 0.0 and _near(fill, x, y, 2):
				out.set_pixel(x, y, Color.from_hsv(fposmod(float(x + y) / 40.0, 1.0), 0.8, 1.0))
	for y in h:
		for x in w:
			if fill.get_pixel(x, y).a == 0.0 and _near(fill, x, y, 1):
				out.set_pixel(x, y, INK)
	for y in h:
		for x in w:
			var c := fill.get_pixel(x, y)
			if c.a > 0.0:
				# A sheen across the top third of each line.
				var row := (y - pad) % (line_h - 1)
				out.set_pixel(x, y, c.lerp(Color.WHITE, 0.35) if row < 3 else c)
	return out


## Whether any lit pixel of `image` is within `reach` (Chebyshev) of (x, y).
static func _near(image: Image, x: int, y: int, reach: int) -> bool:
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var px := x + dx
			var py := y + dy
			if px >= 0 and py >= 0 and px < image.get_width() and py < image.get_height() \
					and image.get_pixel(px, py).a > 0.0:
				return true
	return false


# --- Glyphs ---

## Every button prompt in one atlas, and a JSON index of where each one is. Generic shapes and
## letters only - no platform's logo is drawn here (docs/UI_FLOW.md §2.1).
func _glyphs() -> void:
	var cells: Array = []  # [family, id, width_cells, painter Callable]
	# Wide enough for the label in the gamer face at 1x: three cells for a word, two for a short
	# one, one for a letter.
	for key: Array in [["enter", "Enter", 3], ["space", "Space", 3], ["backspace", "Bksp", 3],
			["shift", "Shift", 3], ["escape", "Esc", 2], ["tab", "Tab", 2], ["arrows", "←→", 2],
			["updown", "↑↓", 2], ["f3", "F3", 2], ["q", "Q", 1], ["e", "E", 1], ["p", "P", 1],
			["r", "R", 1], ["b", "B", 1], ["x", "X", 1], ["y", "Y", 1]]:
		cells.append(["keyboard", key[0], key[2], _keycap.bind(String(key[1]))])
	for face: Array in [["a", "A", Color(0.30, 0.75, 0.30)], ["b", "B", Color(0.85, 0.25, 0.22)],
			["x", "X", Color(0.25, 0.45, 0.90)], ["y", "Y", Color(0.95, 0.78, 0.15)]]:
		cells.append(["xbox", face[0], 1, _face_letter.bind(String(face[1]), face[2] as Color)])
	for face: Array in [["cross", Color(0.45, 0.62, 0.95)], ["circle", Color(0.92, 0.33, 0.33)],
			["square", Color(0.88, 0.50, 0.80)], ["triangle", Color(0.30, 0.82, 0.62)]]:
		cells.append(["playstation", face[0], 1, _face_shape.bind(String(face[0]), face[1] as Color)])
	for family: String in ["xbox", "playstation"]:
		var ps := family == "playstation"
		cells.append([family, "l1" if ps else "lb", 2, _bumper.bind("L1" if ps else "LB")])
		cells.append([family, "r1" if ps else "rb", 2, _bumper.bind("R1" if ps else "RB")])
		cells.append([family, "l2" if ps else "lt", 2, _trigger.bind("L2" if ps else "LT")])
		cells.append([family, "r2" if ps else "rt", 2, _trigger.bind("R2" if ps else "RT")])
		cells.append([family, "dpad", 1, _dpad])
		cells.append([family, "left_stick", 1, _stick.bind("L")])
		cells.append([family, "right_stick", 1, _stick.bind("R")])
		cells.append([family, "share" if ps else "view", 1, _small_button.bind(0)])
		cells.append([family, "options" if ps else "menu", 1, _small_button.bind(1)])
	const CELL := 16
	const COLUMNS := 8
	var regions := {}
	var cx := 0
	var cy := 0
	var placed: Array = []
	for cell: Array in cells:
		var span := int(cell[2])
		if cx + span > COLUMNS:
			cx = 0
			cy += 1
		placed.append([cell, cx, cy])
		cx += span
	var image := _blank(COLUMNS * CELL, (cy + 1) * CELL)
	for p: Array in placed:
		var cell: Array = p[0]
		var rect := Rect2i(int(p[1]) * CELL, int(p[2]) * CELL, int(cell[2]) * CELL, CELL)
		(cell[3] as Callable).call(image, rect)
		var family := String(cell[0])
		if not regions.has(family):
			regions[family] = {}
		regions[family][String(cell[1])] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	_save("glyphs", image)
	var path := "%s/glyphs.json" % _out
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[ui art] could not write %s" % path)
		return
	file.store_string(JSON.stringify(regions, "\t", true) + "\n")
	file.close()
	_wrote += 1


## Text centred in `r`, in the gamer face at 1x.
func _label(image: Image, r: Rect2i, text: String, colour: Color, dy := 0) -> void:
	var w: int = _gamer.text_width(text)
	var x := r.position.x + (r.size.x - w) / 2
	var y: int = r.position.y + (r.size.y - _gamer.rows) / 2 + 1 + dy
	_gamer.stamp(image, text, x, y, colour)


func _keycap(image: Image, r: Rect2i, text: String) -> void:
	var cap := Rect2i(r.position.x + 1, r.position.y + 1, r.size.x - 2, r.size.y - 2)
	image.fill_rect(cap, KEYCAP)
	image.fill_rect(Rect2i(cap.position.x, cap.end.y - 3, cap.size.x, 3), KEYCAP_LO)
	_outline(image, cap, INK)
	for p: Vector2i in [cap.position, Vector2i(cap.end.x - 1, cap.position.y),
			Vector2i(cap.position.x, cap.end.y - 1), cap.end - Vector2i.ONE]:
		image.set_pixel(p.x, p.y, CLEAR)
	# Capitals centred in the face above the cap's lower band, not in the whole cell.
	_label(image, Rect2i(cap.position, Vector2i(cap.size.x, cap.size.y - 2)), text, INK, 1)


func _disc(image: Image, r: Rect2i, fill: Color, rim: Color) -> void:
	var c := Vector2(r.position) + Vector2(r.size) / 2.0 - Vector2(0.5, 0.5)
	var radius := minf(r.size.x, r.size.y) / 2.0 - 0.5
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var d := Vector2(x, y).distance_to(c)
			if d <= radius - 1.0:
				image.set_pixel(x, y, fill)
			elif d <= radius + 0.2:
				image.set_pixel(x, y, rim)


func _face_letter(image: Image, r: Rect2i, text: String, colour: Color) -> void:
	_disc(image, r, PAD_BODY, INK)
	_label(image, r, text, colour)


func _face_shape(image: Image, r: Rect2i, shape: String, colour: Color) -> void:
	_disc(image, r, PAD_BODY, INK)
	var o := r.position
	match shape:
		"cross":
			for i in range(4, 12):
				image.set_pixel(o.x + i, o.y + i, colour)
				image.set_pixel(o.x + 15 - i, o.y + i, colour)
		"circle":
			var c := Vector2(o) + Vector2(7.5, 7.5)
			for y in range(o.y + 3, o.y + 13):
				for x in range(o.x + 3, o.x + 13):
					if absf(Vector2(x, y).distance_to(c) - 3.6) < 0.7:
						image.set_pixel(x, y, colour)
		"square":
			_outline(image, Rect2i(o.x + 4, o.y + 4, 8, 8), colour)
		_:
			for y in range(5, 12):
				var half := (y - 5) / 2 + 1
				image.set_pixel(o.x + 8 - half, o.y + y, colour)
				image.set_pixel(o.x + 7 + half, o.y + y, colour)
			for x in range(4, 12):
				image.set_pixel(o.x + x, o.y + 11, colour)


func _bumper(image: Image, r: Rect2i, text: String) -> void:
	var b := Rect2i(r.position.x, r.position.y + 3, r.size.x, r.size.y - 6)
	image.fill_rect(b, PAD_BODY)
	_outline(image, b, STEEL_LO)
	_label(image, r, text, STEEL)


func _trigger(image: Image, r: Rect2i, text: String) -> void:
	var b := Rect2i(r.position.x + 2, r.position.y, r.size.x - 4, r.size.y - 1)
	image.fill_rect(b, PAD_BODY)
	_outline(image, b, STEEL_LO)
	image.set_pixel(b.position.x, b.end.y - 1, CLEAR)
	image.set_pixel(b.end.x - 1, b.end.y - 1, CLEAR)
	_label(image, r, text, STEEL, 1)


func _dpad(image: Image, r: Rect2i) -> void:
	var o := r.position
	var arm := Rect2i(o.x + 5, o.y + 1, 6, 14)
	var bar := Rect2i(o.x + 1, o.y + 5, 14, 6)
	image.fill_rect(arm, PAD_BODY)
	image.fill_rect(bar, PAD_BODY)
	_outline(image, arm, STEEL_LO)
	_outline(image, bar, STEEL_LO)
	image.fill_rect(Rect2i(o.x + 6, o.y + 6, 4, 4), PAD_BODY)
	image.fill_rect(Rect2i(o.x + 7, o.y + 7, 2, 2), STEEL)


func _stick(image: Image, r: Rect2i, text: String) -> void:
	_disc(image, r, PAD_BODY, STEEL_LO)
	_disc(image, r.grow(-3), STEEL_LO, INK)
	_label(image, r, text, Color.WHITE)


## The two small centre buttons: 0 is two squares (view/share), 1 is three lines (menu/options).
func _small_button(image: Image, r: Rect2i, which: int) -> void:
	_disc(image, r.grow(-1), PAD_BODY, STEEL_LO)
	var o := r.position
	if which == 0:
		_outline(image, Rect2i(o.x + 4, o.y + 5, 5, 4), STEEL)
		_outline(image, Rect2i(o.x + 7, o.y + 7, 5, 4), STEEL)
	else:
		for y in [5, 7, 9]:
			for x in range(5, 11):
				image.set_pixel(o.x + x, o.y + y, STEEL)


## A lane's colour, read from where the game keeps it rather than copied - the same thing
## tools/gen_logo.gd does for the shield. MountView reaches netfox's autoloads, which a -s script
## cannot name at compile time, so it is read through its constant map.
static func _lane(lane: int) -> Color:
	var colours: Dictionary = (load("res://scripts/client/mount_view.gd") as Script) \
		.get_script_constant_map()["LANE_COLOURS"]
	return colours[lane]
