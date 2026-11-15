extends SceneTree
## Writes the 128 knights (M19) to resources/knights/roster.json.
##
##   tools/godot.sh --headless --script tools/gen_roster.gd
##   GEN_ROSTER_OUT=/tmp/roster.json tools/godot.sh --headless --script tools/gen_roster.gd
##
## Everything it reads is in this repository: the seed in [RosterMaker], the word tables in
## resources/ui/lines.json ("knights") and the camo ids in [CamoLibrary]. So the file is the same
## on every machine and every run, and tools/field_check.sh regenerates it and compares the bytes.
##
## [b]Its classes are loaded in [method _initialize], not named.[/b] A [code]--script[/code] main
## loop is compiled before the autoloads exist, and the knights reach [BotDifficulty], which names
## netfox's [code]NetworkTime[/code] - so naming them here failed to compile on the first pass.

const OUT_ENV := "GEN_ROSTER_OUT"
const DEFAULT_OUT := "res://resources/knights/roster.json"


func _initialize() -> void:
	var out := OS.get_environment(OUT_ENV)
	if out == "":
		out = ProjectSettings.globalize_path(DEFAULT_OUT)
	var maker: GDScript = load("res://scripts/knights/roster_maker.gd")
	var lines: GDScript = load("res://scripts/ui/kit/lines.gd")
	var words: Dictionary = (lines.call(&"data") as Dictionary).get("knights", {})
	# CamoDefinition.Slot: HORSE is 0, RIFLE is 1.
	var roster: Dictionary = maker.call(&"build", words, maker.call(&"camo_ids", 0),
		maker.call(&"camo_ids", 1), maker.call(&"tourney_camo_ids", 0), maker.call(&"tourney_camo_ids", 1))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		printerr("[gen_roster] cannot write %s" % out)
		quit(1)
		return
	f.store_string(String(maker.call(&"text", roster)))
	f.close()
	print("[gen_roster] %d knights -> %s" % [(roster.knights as Array).size(), out])
	quit(0)
