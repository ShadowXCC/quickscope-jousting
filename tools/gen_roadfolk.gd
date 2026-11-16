extends SceneTree
## Writes the road folk (M21) to resources/knights/roadfolk.json.
##
##   tools/godot.sh --headless --script tools/gen_roadfolk.gd
##   GEN_ROADFOLK_OUT=/tmp/roadfolk.json tools/godot.sh --headless --script tools/gen_roadfolk.gd
##
## Everything it reads is in this repository: the seed in [RoadFolkMaker], the word tables in
## resources/ui/lines.json ("road_folk") and the starter camos. So the file is the same on every
## machine and every run, and tools/road_check.sh regenerates it and compares the bytes.
##
## Its classes are loaded in [method _initialize], not named, for the reason tools/gen_roster.gd
## gives: a --script main loop compiles before the autoloads exist.

const OUT_ENV := "GEN_ROADFOLK_OUT"
const DEFAULT_OUT := "res://resources/knights/roadfolk.json"


func _initialize() -> void:
	var out := OS.get_environment(OUT_ENV)
	if out == "":
		out = ProjectSettings.globalize_path(DEFAULT_OUT)
	var maker: GDScript = load("res://scripts/knights/road_folk_maker.gd")
	var lines: GDScript = load("res://scripts/ui/kit/lines.gd")
	var library: GDScript = load("res://scripts/progression/camo_library.gd")
	var words: Dictionary = (lines.call(&"data") as Dictionary).get("road_folk", {})
	# CamoDefinition.Slot: HORSE is 0, RIFLE is 1. The starter camos: road folk ride plain.
	var cast: Dictionary = maker.call(&"build", words, String(library.call(&"default_for", 0)),
		String(library.call(&"default_for", 1)))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f == null:
		printerr("[gen_roadfolk] cannot write %s" % out)
		quit(1)
		return
	f.store_string(String(maker.call(&"text", cast)))
	f.close()
	print("[gen_roadfolk] %d road folk -> %s" % [(cast.folk as Array).size(), out])
	quit(0)
