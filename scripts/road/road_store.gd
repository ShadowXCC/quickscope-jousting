extends RefCounted
class_name RoadStore
## The Long Roads in progress on this machine (M21): one run per profile (decided at planning),
## saved after every stop, so RESUME carries on at the stop you were on - even after the process was
## killed (tools/road_check.sh kills one).
##
## [b]A file of its own beside the record[/b], as the tourney's draft is and for the same reasons:
## a run is rewritten at every stop and thrown away when it ends, while the record only grows.
## "progression.json" keeps "progression.road.json", so a harness pointing the record at a scratch
## path gets a scratch road with it. The last town's snapshot is inside the run.

const VERSION := 1

var path := ""
var _data := {}


static func beside(progression_path: String) -> RoadStore:
	var store := RoadStore.new()
	store.path = progression_path.get_basename() + ".road.json"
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


## The run profile [param profile_id] has in progress, or null.
func in_progress(profile_id: String) -> RoadRun:
	var d: Variant = _data.get(profile_id, null)
	if not (d is Dictionary):
		return null
	var run := RoadRun.from_dict(d as Dictionary)
	if run == null or run.ended:
		return null
	return run


func has(profile_id: String) -> bool:
	return in_progress(profile_id) != null


## The run in progress for whoever sits at this machine: keyed by the first profile it set off as,
## and found from either seat. [key, run], or an empty array.
func find(store: LocalProgressionStore) -> Array:
	var ids := [store.seat_id(0), store.seat_id(1)]
	for id: Variant in ids:
		var run := in_progress(str(id))
		if run != null:
			return [str(id), run]
	for key: Variant in _data:
		var run := in_progress(str(key))
		if run != null and (run.profiles.has(ids[0]) or run.profiles.has(ids[1])):
			return [str(key), run]
	return []


## Save [param run] as [param profile_id]'s and write the file. An ended run is dropped.
func put(profile_id: String, run: RoadRun) -> Error:
	if run == null or run.ended:
		_data.erase(profile_id)
	else:
		_data[profile_id] = run.to_dict()
	return flush()


func clear(profile_id: String) -> Error:
	_data.erase(profile_id)
	return flush()


## Written whole through a temporary file and a rename, as the tourney's is.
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
