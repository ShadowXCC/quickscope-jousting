extends RefCounted
## A pixel face, read from one of the tables beside this file (M14, docs/UI_FLOW.md §2.1).
##
## Shared by tools/gen_font.gd, which turns a table into a BMFont, and tools/gen_ui_art.gd, which
## stamps the same letters onto key caps and draws the wordmark with them - so a letter on a glyph
## and a letter in a label are one drawing, not two.
##
## No class_name: tools/ is not part of the game, and a global class here would be one more name
## the game's scripts could reach by accident.

var face := ""
## Rows in a glyph, and how many of them sit above the baseline.
var rows := 0
var base := 0
## The advance of a space, before the letter spacing.
var space := 3
## Codepoint -> PackedStringArray, `rows` rows each padded to the glyph's width.
var glyphs := {}


static func read(path: String) -> RefCounted:
	var table: RefCounted = load("res://tools/fonts/glyph_table.gd").new()
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("[font] %s is empty or missing" % path)
		return table
	var current := -1
	var start := 0
	var block := PackedStringArray()
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("= "):
			table._close(current, start, block)
			current = _codepoint(line.substr(2).split(" @")[0])
			start = int(line.split(" @")[1]) if line.contains(" @") else 0
			block = PackedStringArray()
		elif not line.is_empty() and _is_row(line) and current >= 0:
			block.append(line)
		elif line.begins_with("face "):
			table.face = line.substr(5)
		elif line.begins_with("rows "):
			table.rows = int(line.substr(5))
		elif line.begins_with("base "):
			table.base = int(line.substr(5))
		elif line.begins_with("space "):
			table.space = int(line.substr(6))
	table._close(current, start, block)
	return table


static func _is_row(line: String) -> bool:
	for c in line:
		if c != "#" and c != ".":
			return false
	return true


static func _codepoint(token: String) -> int:
	token = token.strip_edges()
	if token.begins_with("U+") and token.length() > 2:
		return token.substr(2).hex_to_int()
	return token.unicode_at(0)


func _close(codepoint: int, start: int, block: PackedStringArray) -> void:
	if codepoint < 0:
		return
	var width := 0
	for row in block:
		width = maxi(width, row.length())
	var out := PackedStringArray()
	for r in rows:
		var i := r - start
		var row := block[i] if i >= 0 and i < block.size() else ""
		out.append(row.rpad(width, "."))
	if start + block.size() > rows:
		push_error("[font] %s: U+%04X runs %d rows past the bottom" % [
			face, codepoint, start + block.size() - rows])
	glyphs[codepoint] = out


func has(codepoint: int) -> bool:
	return glyphs.has(codepoint)


func width_of(codepoint: int) -> int:
	if codepoint == 32:
		return space
	var g: PackedStringArray = glyphs.get(codepoint, PackedStringArray())
	return g[0].length() if not g.is_empty() else 0


func lit(codepoint: int, x: int, y: int) -> bool:
	var g: PackedStringArray = glyphs.get(codepoint, PackedStringArray())
	if g.is_empty() or y < 0 or y >= g.size() or x < 0 or x >= g[y].length():
		return false
	return g[y][x] == "#"


## Width of `text` in pixels at scale 1, with `spacing` between letters.
func text_width(text: String, spacing := 1) -> int:
	var w := 0
	for i in text.length():
		w += width_of(text.unicode_at(i)) + spacing
	return maxi(0, w - spacing)


## Stamp `text` into `image` with its top-left at (x, y), each pixel `scale` square. Letters this
## face lacks are skipped (advancing by a space), never guessed at.
func stamp(image: Image, text: String, x: int, y: int, colour: Color, scale := 1, spacing := 1) -> void:
	var pen := x
	for i in text.length():
		var cp := text.unicode_at(i)
		var w := width_of(cp) if has(cp) or cp == 32 else space
		if has(cp):
			for gy in rows:
				for gx in w:
					if lit(cp, gx, gy):
						image.fill_rect(Rect2i(pen + gx * scale, y + gy * scale, scale, scale), colour)
		pen += (w + spacing) * scale
