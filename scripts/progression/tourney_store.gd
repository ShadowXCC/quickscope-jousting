extends RefCounted
class_name TourneyStore
## The tourneys in progress on this machine (M20): one per profile (decided at planning), saved
## after every match so RESUME carries on where the last one stopped - even after the process was
## killed (tools/tourney_check.sh kills one).
##
## [b]A file of its own beside the record, not a field in it.[/b] A tourney in progress is a draft:
## it is rewritten after every match and thrown away when the tourney ends, while the record only
## ever grows. Kept apart, a bad write to one cannot cost the other, and the record's version does
## not move every time the shape of a bracket does. What a finished tourney earns goes into the
## record ([member Profile.tourneys]); the draft goes.
##
## [b]Beside the progression file, wherever that is[/b]: "progression.json" keeps
## "progression.tourney.json", so a harness that points the record at a scratch path gets a scratch
## tourney with it, and needs no flag of its own.

const VERSION := 1

var path := ""
var _data := {}


static func beside(progression_path: String) -> TourneyStore:
	var store := TourneyStore.new()
	store.path = progression_path.get_basename() + ".tourney.json"
	store.open()
	return store


func open() -> void:
	_data = {}
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and int((parsed as Dictionary).get("version", 0)) == VERSION:
		var by: Variant = (parsed as Dictionary).get("profiles", {})
		if by is Dictionary:
			_data = by


## The tourney profile [param profile_id] has in progress, or null.
func in_progress(profile_id: String) -> Tourney:
	var d: Variant = _data.get(profile_id, null)
	if not (d is Dictionary):
		return null
	var t := Tourney.from_dict(d as Dictionary)
	if t == null or t.is_done():
		return null
	return t


func has(profile_id: String) -> bool:
	return in_progress(profile_id) != null


## The tourney in progress for whoever sits at this machine (M20): keyed by the first profile it was
## drawn for, and found from either seat, because a session killed mid-lineup can leave the seats
## the other way round. Returns [code][key, tourney][/code], or an empty array.
func find(store: LocalProgressionStore) -> Array:
	var ids := [store.seat_id(0), store.seat_id(1)]
	for id: Variant in ids:
		var t := in_progress(str(id))
		if t != null:
			return [str(id), t]
	for key: Variant in _data:
		var t := in_progress(str(key))
		if t != null and (t.profiles.has(ids[0]) or t.profiles.has(ids[1])):
			return [str(key), t]
	return []


## Save [param t] as [param profile_id]'s, and write the file. A finished tourney is dropped.
func put(profile_id: String, t: Tourney) -> Error:
	if t == null or t.is_done():
		_data.erase(profile_id)
	else:
		_data[profile_id] = t.to_dict()
	return flush()


func clear(profile_id: String) -> Error:
	_data.erase(profile_id)
	return flush()


## Written whole through a temporary file and a rename, so a process killed mid-write leaves the
## last good file rather than half of a new one.
func flush() -> Error:
	var text := JSON.stringify({"version": VERSION, "profiles": _data}, "\t")
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	var dir := DirAccess.open(path.get_base_dir())
	if dir == null:
		return ERR_CANT_OPEN
	return dir.rename(tmp.get_file(), path.get_file())
