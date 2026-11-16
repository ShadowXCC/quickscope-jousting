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
## 2 from M16: profiles beyond two, each with an id, an honorific, a title, the camos it may keep
## wearing and what it has been shown; and which profile each local seat rides as. A version 1
## file is migrated on [method open] - see [method _migrate_v1] - and a copy of it is kept beside
## the new one as [code]progression.json.v1[/code], once, because a migration is the one write
## that rewrites the whole record.
const VERSION := 5

var path := FILE
var unlocks := UnlockRules.new()
## The version the file on disk said it was, 0 for no file. 1 means it was migrated on open.
var loaded_version := 0

var _profiles: Array[Profile] = []
## The profile id each local seat rides as, or "" for a seat with no profile free (a second seat
## on a machine with one profile, until somebody sits in it). Never two seats on one profile.
var _seats: Array[String] = []
## The next profile id's number. Kept in the file so a deleted profile's id is never handed to a
## new one (see [Profile]).
var _next_id := 1
## Whether anything has changed since the last successful write. Keeps a round
## boundary from rewriting an identical file.
var _dirty := false


func _init(save_path: String = FILE) -> void:
	path = save_path
	_reset()


## What a first run looks like: two profiles, one per seat, as the game has always had.
func _reset() -> void:
	_profiles.clear()
	_seats.clear()
	_next_id = 1
	for slot in range(SLOTS):
		var made := _mint("Player %d" % (slot + 1))
		_profiles.append(made)
		_seats.append(made.id)


func open() -> Error:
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
	var data := parsed as Dictionary
	loaded_version = int(data.get("version", 0))
	if loaded_version > VERSION:
		# A newer file is read on a best-effort basis rather than refused: every
		# field is defaulted, so a build that understands less of the file than
		# wrote it loses the fields it does not know and keeps the rest.
		push_warning("[progression] save is version %d, this build writes %d" % [loaded_version, VERSION])
	if loaded_version < 2:
		_keep_v1(text)
		_migrate_v1(data)
		_dirty = true
		print("[progression] migrated %s from version %d to %d" % [path, loaded_version, VERSION])
	else:
		_apply(data)
		if loaded_version >= 2 and loaded_version < VERSION:
			# Version 3 (M19) only adds the record against the field, version 4 (M20) the tourney
			# record on the sheet, and version 5 (M21) the Long Road's record and the road folk met,
			# each of which an older profile reads as empty. The old file is kept beside it, as M16
			# kept version 1's.
			_keep_old(text, loaded_version)
			_dirty = true
			print("[progression] migrated %s from version %d to %d" % [path, loaded_version, VERSION])
	return OK


## Tourney Tryhard moved at version 4 (M20): whoever held it under the old rule keeps it (decided at
## planning). Marked before the profile is settled, so a title being worn is not taken off.
func _keep_tryhard(profile: Profile) -> void:
	if loaded_version < 4 and TitleBook.held_tryhard_before(profile.stats) \
			and TourneyRecord.feat(profile.stats, "tryhard_kept") == 0:
		TourneyRecord.note_feat(profile.stats, "tryhard_kept")


## Version 1: two profiles by position, each a name, a loadout and a record.
##
## [b]Whatever a profile was wearing is grandfathered[/b] (settled at Start M16): everything was
## unlocked until now, so a player may be wearing a camo they have not earned under the new
## rules, and the update must not take it off them. It goes in [member Profile.kept] - worn
## until they change it - and everything they own or keep counts as already seen, so the first
## visit to the Armory after the update is not a wall of "new".
func _migrate_v1(data: Dictionary) -> void:
	var profiles: Variant = data.get("profiles", [])
	if not (profiles is Array):
		return
	for slot in range(mini((profiles as Array).size(), SLOTS)):
		var entry: Variant = (profiles as Array)[slot]
		if not (entry is Dictionary):
			continue
		var old := entry as Dictionary
		var profile := _profiles[slot]
		var named: Variant = old.get("name", null)
		if (named is String or named is StringName) and String(named).strip_edges() != "":
			profile.name = String(named).strip_edges()
		var stats_value: Variant = old.get("stats", {})
		if stats_value is Dictionary:
			profile.stats = StatSheet.from_dict(stats_value as Dictionary)
		_keep_tryhard(profile)
		var loadout_value: Variant = old.get("loadout", {})
		if loadout_value is Dictionary:
			profile.loadout = Loadout.from_dict(loadout_value as Dictionary).resolved()
		for slot_kind: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
			var worn := profile.loadout.id_for(slot_kind)
			if worn != Loadout.BARE and not owns_camo(profile, worn) and not profile.kept.has(worn):
				profile.kept.append(worn)
		profile.seen = earned(profile)
		for id in profile.kept:
			if not profile.seen.has(id):
				profile.seen.append(id)


func _apply(data: Dictionary) -> void:
	var profiles: Variant = data.get("profiles", [])
	if not (profiles is Array) or (profiles as Array).is_empty():
		return
	var read: Array[Profile] = []
	var ids := {}
	var biggest := 0
	for entry: Variant in profiles as Array:
		if not (entry is Dictionary) or read.size() >= MAX_PROFILES:
			continue
		var profile := Profile.from_dict(entry as Dictionary, "")
		if profile.id == "" or ids.has(profile.id):
			# Two profiles with one id would make a seat ambiguous; the second gets a new one.
			profile.id = ""
		if profile.name == "":
			profile.name = "Player %d" % (read.size() + 1)
		read.append(profile)
		if profile.id != "":
			ids[profile.id] = true
			biggest = maxi(biggest, _number_of(profile.id))
	if read.is_empty():
		return
	_profiles = read
	_next_id = maxi(int(data.get("next_id", 1)), biggest + 1)
	for profile in _profiles:
		if profile.id == "":
			profile.id = "p%d" % _next_id
			_next_id += 1
		_keep_tryhard(profile)
		_settle(profile)
	_seats.clear()
	var seats: Variant = data.get("seats", [])
	for slot in range(SLOTS):
		var wanted := ""
		if seats is Array and slot < (seats as Array).size() and (seats as Array)[slot] is String:
			wanted = String((seats as Array)[slot])
		_seats.append(wanted)
	_fix_seats()


## A loaded profile wearing something it neither owns nor keeps - a hand-edited file - takes the
## starter instead; a title it has not earned goes back to the starter title.
func _settle(profile: Profile) -> void:
	for slot_kind: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		var worn := profile.loadout.id_for(slot_kind)
		if not may_wear(profile, worn):
			push_warning("[progression] %s wears %s, which it has not earned; back to the starter" % [
				profile.id, worn])
			profile.loadout = profile.loadout.with(slot_kind, CamoLibrary.default_for(slot_kind))
	if not TitleBook.owns(profile.title, profile.stats):
		profile.title = TitleBook.STARTER


# --- Seats: the session's view of the store, by local slot ---

func stats(slot: int) -> StatSheet:
	return seated(slot).stats


func commit(slot: int, ledger: StatSheet) -> void:
	if ledger == null or ledger.is_empty():
		return
	seated(slot).stats.merge(ledger)
	_dirty = true


func loadout(slot: int) -> Loadout:
	return seated(slot).loadout


func set_loadout(slot: int, choice: Loadout) -> void:
	set_profile_loadout(seated(slot).id, choice)


func profile_name(slot: int) -> String:
	return seated(slot).name


func display_name(slot: int) -> String:
	return seated(slot).display_name()


func title_of(slot: int) -> StringName:
	return seated(slot).title


func set_profile_name(slot: int, value: String) -> void:
	rename(seated(slot).id, value)


func note_knight(slot: int, id: String, field: String) -> void:
	var p := seated(slot)
	if p == null:
		return
	p.note_knight(id, field)
	_dirty = true


func is_unlocked(slot: int, id: StringName) -> bool:
	return may_wear(seated(slot), id)


## What seat `slot` has earned that a sheet as it was at `before` had not (M16): the results
## page's "Woodland earned". The before is a copy of the record taken as the match started, so
## nothing is loaded until the match is over.
func earned_since(slot: int, before: StatSheet) -> Array[StringName]:
	var out: Array[StringName] = []
	var now := seated(slot).stats
	if before == null:
		return out
	for camo in CamoLibrary.all():
		if not camo.is_starter() and unlocks.owns(camo, now) and not unlocks.owns(camo, before):
			out.append(camo.id)
	for id in TitleBook.ids():
		if TitleBook.owns(id, now) and not TitleBook.owns(id, before):
			out.append(id)
	return out


## The profile local seat `slot` rides as. Never null: a seat with no profile free gets one made
## for it here, which is what a second player sitting down on a machine with one profile needs -
## and only here, so deleting down to one profile does not mint a new one behind the player's back.
func seated(slot: int) -> Profile:
	var index := _clamp_slot(slot)
	var found := profile(_seats[index])
	if found != null:
		return found
	_fix_seats(true)
	return profile(_seats[index])


## The id seat `slot` rides as, or "" if nobody has sat there since its profile went. Makes
## nothing: see [method seated] for the one that does.
func seat_id(slot: int) -> String:
	return _seats[_clamp_slot(slot)]


## Seat `slot` rides as profile `id`. If the other seat had it, the two swap: two seats on one
## profile would credit one record twice.
func set_seat(slot: int, id: String) -> void:
	var index := _clamp_slot(slot)
	if profile(id) == null or _seats[index] == id:
		return
	var other := _seats.find(id)
	if other >= 0:
		_seats[other] = _seats[index]
	_seats[index] = id
	_dirty = true
	if other >= 0 and _seats[other] == "":
		# Seat 1 took seat 2's profile from a seat that had none to give back.
		_fix_seats()


## Every seat on an existing profile, or on none, and no two on one. Seat 1 always has one,
## there being at least one profile; with `create`, a seat with none free gets one made.
func _fix_seats(create := false) -> void:
	var taken := {}
	for slot in range(SLOTS):
		var id := _seats[slot] if slot < _seats.size() else ""
		if profile(id) == null or taken.has(id):
			var was := id
			id = ""
			for candidate in _profiles:
				if not taken.has(candidate.id):
					id = candidate.id
					break
			if id == "" and (create or slot == 0):
				var made := _mint(_free_name())
				_profiles.append(made)
				id = made.id
			if id != was:
				_dirty = true
		if slot < _seats.size():
			_seats[slot] = id
		else:
			_seats.append(id)
		if id != "":
			taken[id] = true


# --- Profiles (M16) ---

func profiles() -> Array[Profile]:
	return _profiles.duplicate()


func profile(id: String) -> Profile:
	for one in _profiles:
		if one.id == id:
			return one
	return null


func count() -> int:
	return _profiles.size()


## A new profile, or null at [constant ProgressionStore.MAX_PROFILES].
func create(profile_name := "") -> Profile:
	if _profiles.size() >= MAX_PROFILES:
		return null
	var trimmed := profile_name.strip_edges()
	var made := _mint(trimmed if trimmed != "" else _free_name())
	_profiles.append(made)
	_dirty = true
	return made


func rename(id: String, value: String) -> void:
	var trimmed := value.strip_edges()
	var found := profile(id)
	if found == null or trimmed == "" or trimmed == found.name:
		return
	found.name = trimmed
	_dirty = true


## Delete profile `id` and its record. Refused for the last one (somebody has to ride); a seat
## that rode as it moves to another.
func remove(id: String) -> bool:
	var found := profile(id)
	if found == null or _profiles.size() <= 1:
		return false
	_profiles.erase(found)
	_fix_seats()
	_dirty = true
	return true


func set_honorific(id: String, value: String) -> void:
	var found := profile(id)
	if found == null or not Profile.HONORIFICS.has(value) or found.honorific == value:
		return
	found.honorific = value
	_dirty = true


## Wear title `title`, if earned. Returns whether it is worn.
func set_title(id: String, title: StringName) -> bool:
	var found := profile(id)
	if found == null or not TitleBook.owns(title, found.stats):
		return false
	if found.title != title:
		found.title = title
		_dirty = true
	return true


func set_profile_loadout(id: String, choice: Loadout) -> void:
	var found := profile(id)
	if found == null or choice == null:
		return
	var resolved := choice.resolved()
	if resolved.equals(found.loadout):
		return
	# A grandfathered camo taken off is gone: from then on it is locked like the rest until
	# earned (settled at Start M16).
	for slot_kind: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		var before := found.loadout.id_for(slot_kind)
		if before != resolved.id_for(slot_kind) and found.kept.has(before):
			found.kept.erase(before)
	found.loadout = resolved
	_dirty = true


## Whether `profile` owns camo `id` by its record.
func owns_camo(profile: Profile, id: StringName) -> bool:
	# A starter is answered without loading it, which is what most profiles are wearing - and
	# this is asked on every open, including the arena's (see [CamoLibrary]).
	if id == Loadout.BARE or CamoLibrary.STARTERS.values().has(id):
		return true
	return profile != null and unlocks.owns(CamoLibrary.by_id(id), profile.stats)


## Whether `profile` may put camo `id` on: owned, or grandfathered.
func may_wear(profile: Profile, id: StringName) -> bool:
	return owns_camo(profile, id) or (profile != null and profile.kept.has(id))


## Every camo and title `profile` has earned (camos first, in the library's order; starters
## included).
func earned(profile: Profile) -> Array[StringName]:
	var out: Array[StringName] = []
	if profile == null:
		return out
	for camo in CamoLibrary.all():
		if unlocks.owns(camo, profile.stats):
			out.append(camo.id)
	out.append_array(TitleBook.earned(profile.stats))
	return out


## Whether `id` (a camo or a title) is earned and not yet looked at. Starters never are.
func is_new(profile: Profile, id: StringName) -> bool:
	if profile == null or profile.seen.has(id) or id == TitleBook.STARTER \
			or CamoLibrary.STARTERS.values().has(id):
		return false
	if TitleBook.has(id):
		return TitleBook.owns(id, profile.stats)
	return owns_camo(profile, id)


## `id` has been looked at.
func mark_seen(profile_id: String, id: StringName) -> void:
	var found := profile(profile_id)
	if found == null or found.seen.has(id):
		return
	found.seen.append(id)
	_dirty = true


func has_unsaved() -> bool:
	return _dirty


## Seat [param slot]'s tourney record (M20), to be written to: marks the save as needing it.
func tourney_sheet(slot: int) -> StatSheet:
	_dirty = true
	return seated(slot).stats


## Profile [param id]'s record, to be written to (M20): a tourney addresses its riders by profile,
## because a lineup moves them between the local seats.
func sheet_for(id: String) -> StatSheet:
	var found := profile(id)
	if found == null:
		return StatSheet.new()
	_dirty = true
	return found.stats


## What [param who] has earned that a sheet as it was at [param before] had not: [method
## earned_since], by profile rather than by seat.
func earned_by(who: Profile, before: StatSheet) -> Array[StringName]:
	var out: Array[StringName] = []
	if who == null or before == null:
		return out
	for camo in CamoLibrary.all():
		if not camo.is_starter() and unlocks.owns(camo, who.stats) and not unlocks.owns(camo, before):
			out.append(camo.id)
	for id in TitleBook.ids():
		if TitleBook.owns(id, who.stats) and not TitleBook.owns(id, before):
			out.append(id)
	return out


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
	for one in _profiles:
		profiles.append(one.to_dict())
	return {"version": VERSION, "next_id": _next_id, "seats": _seats.duplicate(), "profiles": profiles}


func describe() -> String:
	return "%s (%s)" % [path, "unsaved changes" if _dirty else "saved"]


## Where the file actually is, for a harness that wants to read it. [method
## ProjectSettings.globalize_path] resolves [code]user://[/code] to the real
## directory, which is what [code]--stats-path[/code] prints.
func absolute_path() -> String:
	return ProjectSettings.globalize_path(path)


func _clamp_slot(slot: int) -> int:
	return clampi(slot, 0, SLOTS - 1)


func _mint(profile_name: String) -> Profile:
	# Nothing is marked seen: a new profile has earned only the starters, which are never "new".
	# Asking what it has earned here would load every camo definition, and a store is opened
	# by the arena on its way to a match (see [CamoLibrary] for what that once cost).
	var made := Profile.make("p%d" % _next_id, profile_name)
	_next_id += 1
	return made


## "Player N" for the lowest N nobody is called.
func _free_name() -> String:
	var n := 1
	while _profiles.any(func(p: Profile) -> bool: return p.name == "Player %d" % n):
		n += 1
	return "Player %d" % n


static func _number_of(id: String) -> int:
	return int(id.substr(1)) if id.begins_with("p") and id.substr(1).is_valid_int() else 0


## The version 1 file, copied beside the new one before the migration rewrites it. Once: a
## later migration of a restored backup must not overwrite the first keepsake.
func _keep_v1(text: String) -> void:
	_keep_old(text, 1)


## The version [param version] file, kept as [code].v<version>[/code] before a migration rewrites
## it. Once, for the same reason as version 1's.
func _keep_old(text: String, version: int) -> void:
	var keep := path + ".v%d" % version
	if FileAccess.file_exists(keep):
		return
	var out := FileAccess.open(keep, FileAccess.WRITE)
	if out == null:
		push_warning("[progression] could not keep a copy of the version %d save at %s" % [version, keep])
		return
	out.store_string(text)
	out.close()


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
