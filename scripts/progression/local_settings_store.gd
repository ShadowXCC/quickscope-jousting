extends RefCounted
class_name LocalSettingsStore
## The settings, in a JSON file under [code]user://[/code].
##
## [b]Modelled on [LocalProgressionStore], down to the recovery.[/b] This is a
## second small file written from a screen, and inventing a second way to write
## one would mean two answers to "what happens if the power goes out during a
## save". So the dance is the same: the new content goes to a temporary path, is
## parsed back to prove it is readable, the previous file is kept as a backup,
## and only then does the temporary one take its place. [method open] falls back
## to the backup, and a file that will not parse is moved aside rather than
## deleted - a settings file a player hand-edited into nonsense is still
## something they might want to look at.
##
## It is smaller than the record in one way that matters: losing it costs four
## numbers a player can dial in again, not a season of statistics. That is an
## argument for the same care being cheap here, not for less of it.
##
## [b]A store per screen, opened where it is used.[/b] [Boot] opens one to apply
## the volume at startup and the arena opens one for the pause menu to write
## through; the two never exist at the same time, because changing scenes frees
## the first. Same reasoning as
## [method TournamentGrounds._open_store].

const FILE := "user://settings.json"
## 2 from M14: the settings grew (GameSettings) and the menus' memory joined them (MenuPrefs).
## A version 1 file has only the settings block, and loads as those four numbers with every new
## field at its default - which is the whole migration; it is written back as version 2 the next
## time anything is saved.
##
## 3 from M16: the key and pad bindings joined them (docs/UI_FLOW.md §4.6: "Bindings live in the
## same file"), as a block of overrides ([Bindings]). A version 1 or 2 file has none, which is
## every control as it shipped - that is the whole of that migration.
##
## 4 from M29: mouse aim moved onto Counter-Strike's scale, 0.022 degrees a count times the number,
## where it had been degrees per 1000 counts. A version 3 file's value is divided by 22 before it is
## read - before the new, narrower range clamps it - so a player's turn per inch of mouse is what
## it was: 12 becomes 0.55. The other new rows (DPI, scoped sensitivity, the crosshair, the
## viewmodel, the couch split) take their defaults.
const VERSION := 4
## The old mouse scale over the new: 1000 x 0.022.
const MOUSE_SCALE_V3 := 22.0

var path := FILE
## The live settings. Handed to the views and to the menu, and the same object
## throughout: a screen that changed a copy would be changing nothing.
var settings := GameSettings.new()
var menu := MenuPrefs.new()
## The controls a player has remapped (M16). Applied to the InputMap by whoever opens the file.
var bindings := Bindings.new()
## The version the file on disk said it was, or 0 for no file. 1 means it was migrated on load.
var loaded_version := 0

## Whether anything has changed since the last successful write.
var _dirty := false


func _init(save_path: String = FILE) -> void:
	path = save_path


func open() -> Error:
	var text := _read(path)
	if text == "":
		text = _read(_backup_path())
		if text != "":
			print("[settings] main file unreadable; recovered the backup")
	if text == "":
		# Nothing saved yet, which is what a first run looks like. The defaults
		# are already the right answer.
		return OK
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		_set_aside()
		return ERR_FILE_CORRUPT
	var data := parsed as Dictionary
	var version := int(data.get("version", 0))
	if version > VERSION:
		push_warning("[settings] file is version %d, this build writes %d" % [version, VERSION])
	loaded_version = version
	var block: Variant = data.get("settings", {})
	if block is Dictionary:
		var fields := (block as Dictionary).duplicate()
		if version < 4 and (fields.get("mouse_sensitivity") is float \
				or fields.get("mouse_sensitivity") is int):
			fields["mouse_sensitivity"] = float(fields["mouse_sensitivity"]) / MOUSE_SCALE_V3
		settings = GameSettings.from_dict(fields)
	var prefs: Variant = data.get("menu", {})
	if prefs is Dictionary:
		menu = MenuPrefs.from_dict(prefs as Dictionary)
	var bound: Variant = data.get("bindings", {})
	if bound is Dictionary:
		bindings = Bindings.from_dict(bound as Dictionary)
	if version < VERSION:
		print("[settings] migrated %s from version %d to %d" % [path, version, VERSION])
	return OK


## Note that something changed. The menu calls this rather than reaching for
## [member _dirty], so "changed" and "needs writing" stay one idea.
func touch() -> void:
	_dirty = true


func has_unsaved() -> bool:
	return _dirty


func flush() -> Error:
	if not _dirty:
		return OK
	var text := JSON.stringify(to_dict(), "  ")

	var tmp := _tmp_path()
	var out := FileAccess.open(tmp, FileAccess.WRITE)
	if out == null:
		var open_err := FileAccess.get_open_error()
		push_error("[settings] cannot write %s: error %d" % [tmp, open_err])
		return open_err
	out.store_string(text)
	out.close()

	# Read back and parsed before it is allowed to replace anything: a truncated
	# write is the failure the whole dance exists for.
	if not (JSON.parse_string(_read(tmp)) is Dictionary):
		push_error("[settings] wrote %s and could not parse it back; keeping the old file" % tmp)
		return ERR_FILE_CORRUPT

	var dir := DirAccess.open(path.get_base_dir())
	if dir == null:
		push_error("[settings] cannot open %s" % path.get_base_dir())
		return ERR_FILE_CANT_OPEN
	var file_name := path.get_file()
	var bak_name := _backup_path().get_file()
	if dir.file_exists(file_name):
		# The previous file becomes the backup, which is also what clears the
		# way for the rename: Windows will not rename onto an existing file.
		if dir.file_exists(bak_name):
			dir.remove(bak_name)
		dir.rename(file_name, bak_name)
	var err := dir.rename(tmp.get_file(), file_name)
	if err != OK:
		push_error("[settings] cannot replace %s: error %d" % [path, err])
		if dir.file_exists(bak_name) and not dir.file_exists(file_name):
			dir.rename(bak_name, file_name)
		return err
	_dirty = false
	return OK


func to_dict() -> Dictionary:
	return {"version": VERSION, "settings": settings.to_dict(), "menu": menu.to_dict(),
		"bindings": bindings.to_dict()}


func describe() -> String:
	return "%s (%s)" % [path, "unsaved changes" if _dirty else "saved"]


## Where the file actually is, for a harness that wants to read it.
func absolute_path() -> String:
	return ProjectSettings.globalize_path(path)


func _tmp_path() -> String:
	return path + ".tmp"


func _backup_path() -> String:
	return path + ".bak"


func _read(from: String) -> String:
	if not FileAccess.file_exists(from):
		return ""
	var file := FileAccess.open(from, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	return text


## Move an unparseable file out of the way and start on the defaults. Neither
## kept nor deleted, for the reason [LocalProgressionStore] gives.
func _set_aside() -> void:
	var dir := DirAccess.open(path.get_base_dir())
	if dir != null:
		var spoiled := path.get_file() + ".corrupt"
		if dir.file_exists(spoiled):
			dir.remove(spoiled)
		dir.rename(path.get_file(), spoiled)
	push_error("[settings] %s would not parse; moved aside as %s.corrupt" % [path, path])
	settings = GameSettings.new()
	menu = MenuPrefs.new()
	bindings = Bindings.new()
	_dirty = false
