extends RefCounted
class_name Profile
## One knight on this machine (M16, docs/UI_FLOW.md §4.5): a name, an honorific, a title, the
## paint and the record.
##
## [b]Addressed by a minted id, never by its place in the list.[/b] Profiles are created and
## deleted from M16, and each local seat remembers which profile it rode as last; an index
## would point a seat at somebody else the moment a profile above it was deleted. Ids are
## never reused for the same reason ([member LocalProgressionStore] keeps the counter).

## The honorifics on offer, "" for none. A profile starts with none (settled at Start M16): the
## game assumes nothing about anybody.
const HONORIFICS := ["", "Sir", "Dame", "Ser"]

var id := ""
var name := ""
var honorific := ""
var title: StringName = TitleBook.STARTER
var loadout: Loadout = Loadout.starter()
var stats := StatSheet.new()
## Camos this profile was wearing when unlocks came in at M16, and so may keep wearing until it
## takes them off (settled at Start M16: grandfathered). Taking one off drops it from here.
var kept: Array[StringName] = []
## Camos and titles this profile has been shown as earned. One that is earned and not in here
## is new, and the Armory marks it until it is looked at.
var seen: Array[StringName] = []
## This profile's record against the field (M19): knight id -> {"met", "beaten", "lost", "with"},
## counts of finished matches. Sparse: a knight never ridden with or against is not in it.
##
## [b]Met is ridden against, and it is what reveals a knight on THE ROLL[/b] (decided at Start M19:
## "hidden until met"), along with riding beside one. Lost is "knocked out by" on the page.
var knights := {}

const KNIGHT_FIELDS := ["met", "beaten", "lost", "with"]


static func make(profile_id: String, profile_name: String) -> Profile:
	var out := Profile.new()
	out.id = profile_id
	out.name = profile_name
	return out


## "Sir Aldric", or "Aldric" with no honorific.
func display_name() -> String:
	return "%s %s" % [honorific, name] if honorific != "" else name


## Whether this profile has ridden with or against knight [param id], which is what shows it on
## THE ROLL.
func has_met(id: String) -> bool:
	var r: Variant = knights.get(id, null)
	return r is Dictionary and (int((r as Dictionary).get("met", 0)) > 0
		or int((r as Dictionary).get("with", 0)) > 0)


## The count [param field] against knight [param id].
func record_of(id: String, field: String) -> int:
	var r: Variant = knights.get(id, null)
	return int((r as Dictionary).get(field, 0)) if r is Dictionary else 0


## Add one to [param field] against knight [param id].
func note_knight(id: String, field: String) -> void:
	if not KNIGHT_FIELDS.has(field) or not (Roster.is_id(id) or Roster.is_folk_id(id)):
		return
	var r: Dictionary = knights.get(id, {})
	r[field] = int(r.get(field, 0)) + 1
	knights[id] = r


## How many of the field this profile has met: the 128 only, never the road folk (M21), who are
## kept in the same record and counted by [method folk_met].
func knights_met() -> int:
	var n := 0
	for id: String in knights:
		if Roster.is_id(id) and has_met(id):
			n += 1
	return n


## How many of the road folk this profile has met (M21).
func folk_met() -> int:
	var n := 0
	for id: String in knights:
		if Roster.is_folk_id(id) and has_met(id):
			n += 1
	return n


## The title as it reads, from lines.json.
func title_text() -> String:
	return TitleBook.text(title)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"honorific": honorific,
		"title": String(title),
		"loadout": loadout.to_dict(),
		"stats": stats.to_dict(),
		"kept": kept.map(func(k: StringName) -> String: return String(k)),
		"seen": seen.map(func(k: StringName) -> String: return String(k)),
		"knights": knights.duplicate(true),
	}


## [b]Type-checked, never converted[/b], for the reason [method Loadout.from_dict] gives: this
## parses a file a person may have edited, and String() raises on a container. A field that is
## missing or of the wrong type keeps its default.
static func from_dict(data: Dictionary, fallback_id: String) -> Profile:
	var out := Profile.new()
	out.id = _string(data.get("id"), fallback_id)
	out.name = _string(data.get("name"), "")
	var h := _string(data.get("honorific"), "")
	out.honorific = h if HONORIFICS.has(h) else ""
	out.title = StringName(_string(data.get("title"), String(TitleBook.STARTER)))
	if not TitleBook.has(out.title):
		out.title = TitleBook.STARTER
	var worn: Variant = data.get("loadout", {})
	if worn is Dictionary:
		out.loadout = Loadout.from_dict(worn as Dictionary).resolved()
	var sheet: Variant = data.get("stats", {})
	if sheet is Dictionary:
		out.stats = StatSheet.from_dict(sheet as Dictionary)
	out.kept = _ids(data.get("kept"))
	out.seen = _ids(data.get("seen"))
	out.knights = _record(data.get("knights"))
	return out


## The record against the field, every entry checked: a person may have edited the file.
static func _record(value: Variant) -> Dictionary:
	var out := {}
	if not (value is Dictionary):
		return out
	for id: Variant in value:
		var entry: Variant = (value as Dictionary)[id]
		if not (id is String or id is StringName) \
				or not (Roster.is_id(String(id)) or Roster.is_folk_id(String(id))) \
				or not (entry is Dictionary):
			continue
		var kept := {}
		for field: String in KNIGHT_FIELDS:
			var n: Variant = (entry as Dictionary).get(field, 0)
			if (n is int or n is float) and int(n) > 0:
				kept[field] = int(n)
		if not kept.is_empty():
			out[String(id)] = kept
	return out


static func _string(value: Variant, fallback: String) -> String:
	if value is String or value is StringName:
		var text := String(value).strip_edges()
		if text != "":
			return text
	return fallback


static func _ids(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		for entry: Variant in value:
			if (entry is String or entry is StringName) and not out.has(StringName(entry)):
				out.append(StringName(entry))
	return out
