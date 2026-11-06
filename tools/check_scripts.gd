extends SceneTree
## Compiles every GDScript under res://scripts, res://tests and res://tools and
## reports what failed.
##
## Worth its own step because a parse error in a test harness or a rarely-taken
## branch otherwise surfaces minutes into the run that needs it, a long way from
## the cause.
##
##   tools/godot.sh --headless -s res://tools/check_scripts.gd

const ROOTS := ["res://scripts", "res://tests", "res://tools"]

var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return true
	# Deferred to the first frame so the autoloads exist and scripts that
	# reference them by name resolve.
	_done = true

	var failed := 0
	var count := 0
	for root: String in ROOTS:
		for path in _scripts(root):
			count += 1
			# CACHE_MODE_REUSE, not IGNORE. Reloading a script that declares a
			# global class name while another already-loaded script refers to
			# that name re-registers the name under a second GDScript and
			# leaves the first holding a stale native class - which crashes the
			# VM here rather than reporting anything. Reuse still parses every
			# file that is not already cached, and anything that is was parsed
			# to get there.
			var script := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE) as Script
			if script == null or not script.can_instantiate():
				failed += 1
				print("FAIL ", path)
	print("%d scripts, %d failed" % [count, failed])
	quit(1 if failed else 0)
	return false


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
