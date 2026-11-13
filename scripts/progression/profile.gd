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


static func make(profile_id: String, profile_name: String) -> Profile:
	var out := Profile.new()
	out.id = profile_id
	out.name = profile_name
	return out


## "Sir Aldric", or "Aldric" with no honorific.
func display_name() -> String:
	return "%s %s" % [honorific, name] if honorific != "" else name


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
