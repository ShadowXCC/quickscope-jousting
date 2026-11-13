extends SceneTree
## Writes the menus' two pixel faces (M14, docs/UI_FLOW.md §2.1) from the glyph tables in
## tools/fonts/: a PNG atlas and a text BMFont per face, which Godot imports as a FontFile.
##
##   tools/godot.sh --headless -s res://tools/gen_font.gd
##   GEN_UI_OUT=/tmp/regen tools/godot.sh --headless -s res://tools/gen_font.gd
##
## The second form is what tools/menu_check.sh runs: it regenerates into a temporary directory and
## compares the bytes with what is committed, the way tools/forge_check.sh does the models.
##
## [b]Every glyph is a cell the full line high[/b], so a .fnt's yoffset is always 0 and the
## baseline is the same row in every cell. That wastes a little atlas and buys a font file
## anybody can read: the BMFont [code]base[/code] is the only vertical number in it.
##
## [b]Imported for integer scaling only[/b] (the .fnt.import's scaling mode), so a face asked for
## at 3x its size draws every pixel as 3x3, and one asked for between two multiples snaps down
## rather than blurring. UiKit only ever asks for whole multiples.

const GlyphTable := preload("res://tools/fonts/glyph_table.gd")
const FACES := ["gamer", "blackletter"]
const OUT_DEFAULT := "res://resources/ui/fonts"
const ATLAS_WIDTH := 256
## Letter spacing, in pixels at scale 1.
const SPACING := 1
## Blank rows above the glyph and below the descender, inside the line.
const PAD_TOP := 1
const PAD_BOTTOM := 1


func _init() -> void:
	var out := OS.get_environment("GEN_UI_OUT")
	out = out.path_join("fonts") if out != "" else OUT_DEFAULT
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	var failed := false
	for face: String in FACES:
		var table = GlyphTable.read("res://tools/fonts/%s.txt" % face)
		if table.glyphs.is_empty():
			failed = true
			continue
		_write(table, face, out)
	quit(1 if failed else 0)


func _write(table, face: String, out: String) -> void:
	var line: int = PAD_TOP + table.rows + PAD_BOTTOM
	var codes: Array = table.glyphs.keys()
	codes.sort()
	# Shelf-pack: left to right, a new shelf when a glyph will not fit.
	var places := {}
	var x := 1
	var y := 1
	for cp: int in codes:
		var w: int = table.width_of(cp)
		if x + w + 1 > ATLAS_WIDTH:
			x = 1
			y += line + 1
		places[cp] = Vector2i(x, y)
		x += w + 1
	var height := 16
	while height < y + line + 1:
		height *= 2
	var image := Image.create(ATLAS_WIDTH, height, false, Image.FORMAT_RGBA8)
	for cp: int in codes:
		var at: Vector2i = places[cp]
		for gy: int in table.rows:
			for gx in table.width_of(cp):
				if table.lit(cp, gx, gy):
					image.set_pixel(at.x + gx, at.y + PAD_TOP + gy, Color.WHITE)
	var png := "%s/%s.png" % [out, face]
	var err := image.save_png(png)
	if err != OK:
		push_error("[font] could not write %s: %d" % [png, err])
		return

	var fnt := PackedStringArray()
	fnt.append('info face="%s" size=%d bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=1 padding=0,0,0,0 spacing=1,1 outline=0' % [table.face, line])
	fnt.append("common lineHeight=%d base=%d scaleW=%d scaleH=%d pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4" % [line, PAD_TOP + table.base, ATLAS_WIDTH, height])
	fnt.append('page id=0 file="%s.png"' % face)
	fnt.append("chars count=%d" % (codes.size() + 1))
	fnt.append("char id=32 x=0 y=0 width=0 height=0 xoffset=0 yoffset=0 xadvance=%d page=0 chnl=15" % (table.space + SPACING))
	for cp: int in codes:
		var at: Vector2i = places[cp]
		var w: int = table.width_of(cp)
		fnt.append("char id=%d x=%d y=%d width=%d height=%d xoffset=0 yoffset=0 xadvance=%d page=0 chnl=15" % [
			cp, at.x, at.y, w, line, w + SPACING])
	var path := "%s/%s.fnt" % [out, face]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[font] could not write %s" % path)
		return
	file.store_string("\n".join(fnt) + "\n")
	file.close()
	print("[font] %s: %d glyphs, line %d px, atlas %dx%d" % [face, codes.size(), line, ATLAS_WIDTH, height])
