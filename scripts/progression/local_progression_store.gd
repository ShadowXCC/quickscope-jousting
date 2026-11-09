extends ProgressionStore
class_name LocalProgressionStore
## The record and the paint, in a JSON file under [code]user://[/code].
##
## [b]JSON, and readable on purpose.[/b] A binary [Resource] would be smaller and
## would also make "are the stats persisting" a question nobody can answer
## without the game running. This file is the done-when for M8, so it is a thing
## a person - or a harness - can open, read and diff. It costs a few hundred
## bytes.
##
## [b]Written through a temporary file, never over the live one.[/b] A save is
## one of the few places this game can lose something a player cannot get back,
## and the failure is not hypothetical: the obvious implementation truncates the
## real file, then writes, so a crash or a full disk between those two leaves a
## zero-byte record. So the new content goes to a temporary path, is parsed back
## to prove it is readable, the previous file is kept as a backup, and only then
## does the temporary one take its place. [method open] falls back to the backup
## if the main file is gone or unreadable.
##
## [b]A file that will not parse is moved aside, not deleted and not reused.[/b]
## Refusing to save over it would mean a player whose file got corrupted can
## never save again; deleting it would throw away something a person might want
## to repair by hand. It is renamed and the session starts fresh.

const FILE := "user://progression.json"
const VERSION := 1

var path := FILE
var unlocks := UnlockRules.new()

var _sheets: Array[StatSheet] = []
var _loadouts: Array[Loadout] = []
var _names: Array[String] = []
## Whether anything has changed since the last successful write. Keeps a round
## boundary from rewriting an identical file.
var _dirty := false
var _opened := false


func _init(save_path: String = FILE) -> void:
	path = save_path
	_reset()


func _reset() -> void:
	_sheets.clear()
	_loadouts.clear()
	_names.clear()
	for slot in range(SLOTS):
		_sheets.append(StatSheet.new())
		_loadouts.append(Loadout.starter())
		_names.append("Player %d" % (slot + 1))


func open() -> Error:
	_opened = true
	var text := _read(path)
	if text == "":
		text = _read(_backup_path())
		if text != "":
			print("[progression] main save unreadable; recovered the backup")
	if text == "":
		# Nothing saved yet. Not an error: this is what a first run looks like,
		# and the defaults above are already the right answer.
		return OK
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		_set_aside()
		return ERR_FILE_CORRUPT
	_apply(parsed as Dictionary)
	return OK


func _apply(data: Dictionary) -> void:
	# The version is recorded and checked but nothing is migrated yet, there
	# being one version. A newer file is read on a best-effort basis rather than
	# refused: every field is defaulted, so a build that understands less of the
	# file than wrote it loses the fields it does not know and keeps the rest.
	var version := int(data.get("version", 0))
	if version > VERSION:
		push_warning("[progression] save is version %d, this build writes %d" % [version, VERSION])
	var profiles: Variant = data.get("profiles", [])
	if not (profiles is Array):
		return
	for slot in range(mini((profiles as Array).size(), SLOTS)):
		var entry: Variant = (profiles as Array)[slot]
		if not (entry is Dictionary):
			continue
		var profile := entry as Dictionary
		# Type-checked rather than converted, for the reason
		# [method Loadout.from_dict] gives: this file may have been edited by
		# hand, and String() raises on a container.
		var name_value: Variant = profile.get("name", null)
		if (name_value is String or name_value is StringName) \
				and String(name_value).strip_edges() != "":
			_names[slot] = String(name_value).strip_edges()
		var stats_value: Variant = profile.get("stats", {})
		if stats_value is Dictionary:
			_sheets[slot] = StatSheet.from_dict(stats_value as Dictionary)
		var loadout_value: Variant = profile.get("loadout", {})
		if loadout_value is Dictionary:
			# Resolved on the way in, so an id from an older build - or one
			# somebody typed - becomes the default instead of a missing camo.
			_loadouts[slot] = Loadout.from_dict(loadout_value as Dictionary).resolved()


func stats(slot: int) -> StatSheet:
	return _sheets[_clamp_slot(slot)]


func commit(slot: int, ledger: StatSheet) -> void:
	if ledger == null or ledger.is_empty():
		return
	_sheets[_clamp_slot(slot)].merge(ledger)
	_dirty = true


func loadout(slot: int) -> Loadout:
	return _loadouts[_clamp_slot(slot)]


func set_loadout(slot: int, choice: Loadout) -> void:
	if choice == null:
		return
	var index := _clamp_slot(slot)
	var resolved := choice.resolved()
	if resolved.equals(_loadouts[index]):
		return
	_loadouts[index] = resolved
	_dirty = true


func profile_name(slot: int) -> String:
	return _names[_clamp_slot(slot)]


func set_profile_name(slot: int, value: String) -> void:
	var trimmed := value.strip_edges()
	if trimmed == "":
		return
	_names[_clamp_slot(slot)] = trimmed
	_dirty = true


func is_unlocked(slot: int, id: StringName) -> bool:
	if id == Loadout.BARE:
		return true
	return unlocks.owns(CamoLibrary.by_id(id), stats(slot))


func has_unsaved() -> bool:
	return _dirty


func flush() -> Error:
	if not _dirty:
		return OK
	var text := JSON.stringify(to_dict(), "  ")

	var tmp := _tmp_path()
	var out := FileAccess.open(tmp, FileAccess.WRITE)
	if out == null:
		var err := FileAccess.get_open_error()
		push_error("[progression] cannot write %s: error %d" % [tmp, err])
		return err
	out.store_string(text)
	out.close()

	# Read it back and parse it before it is allowed to replace anything. A
	# truncated write is the failure this whole dance exists for, and it is
	# cheap to detect: the file is small and it is already in the page cache.
	if not (JSON.parse_string(_read(tmp)) is Dictionary):
		push_error("[progression] wrote %s and could not parse it back; keeping the old save" % tmp)
		return ERR_FILE_CORRUPT

	var dir := DirAccess.open(path.get_base_dir())
	if dir == null:
		push_error("[progression] cannot open %s" % path.get_base_dir())
		return ERR_FILE_CANT_OPEN
	var file_name := path.get_file()
	var tmp_name := tmp.get_file()
	var bak_name := _backup_path().get_file()
	if dir.file_exists(file_name):
		# The previous save becomes the backup, which is also what clears the
		# way for the rename below: Windows will not rename onto an existing
		# file, so the target has to be out of the way either way.
		if dir.file_exists(bak_name):
			dir.remove(bak_name)
		dir.rename(file_name, bak_name)
	var err := dir.rename(tmp_name, file_name)
	if err != OK:
		push_error("[progression] cannot replace %s: error %d" % [path, err])
		# Put the backup back, so a failed save leaves the old record where the
		# next open() will look for it rather than only in the backup.
		if dir.file_exists(bak_name) and not dir.file_exists(file_name):
			dir.rename(bak_name, file_name)
		return err
	_dirty = false
	return OK


func to_dict() -> Dictionary:
	var profiles := []
	for slot in range(SLOTS):
		profiles.append({
			"name": _names[slot],
			"loadout": _loadouts[slot].to_dict(),
			"stats": _sheets[slot].to_dict(),
		})
	return {"version": VERSION, "profiles": profiles}


func describe() -> String:
	return "%s (%s)" % [path, "unsaved changes" if _dirty else "saved"]


## Where the file actually is, for a harness that wants to read it. [method
## ProjectSettings.globalize_path] resolves [code]user://[/code] to the real
## directory, which is what [code]--stats-path[/code] prints.
func absolute_path() -> String:
	return ProjectSettings.globalize_path(path)


func _clamp_slot(slot: int) -> int:
	return clampi(slot, 0, SLOTS - 1)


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


## Move an unparseable save out of the way and start fresh. See the class
## comment for why it is neither kept nor deleted.
func _set_aside() -> void:
	var dir := DirAccess.open(path.get_base_dir())
	if dir != null:
		var spoiled := path.get_file() + ".corrupt"
		if dir.file_exists(spoiled):
			dir.remove(spoiled)
		dir.rename(path.get_file(), spoiled)
	push_error("[progression] %s would not parse; moved aside as %s.corrupt" % [path, path])
	_reset()
	_dirty = false
