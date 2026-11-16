extends RefCounted
class_name RoadRecord
## A profile's Long Road record (M21, decided at Start M21: "best runs now"): by grade, the runs set
## off on, the furthest stretch reached, whether the capital was, and the best renown. Held on the
## [StatSheet] as [member StatSheet.road]; this is the arithmetic on it, as [TourneyRecord] is the
## tourney's. M22 earns its camos, titles and trophy from the same record.
##
## A run counts in the practice column, as anything with a bot in a chair does (decided at planning),
## so it needs no bucket of its own.

const FIELDS := ["runs", "furthest", "capital", "best"]


static func note_set_off(sheet: StatSheet, grade: StringName) -> void:
	var entry := _entry(sheet, grade)
	entry["runs"] = int(entry.get("runs", 0)) + 1


## A run over for one person: [param towns] towns reached (so stretch towns + 1 was the furthest),
## [param capital] whether the King's Champion fell, and the renown it came to.
static func note_finish(sheet: StatSheet, grade: StringName, towns: int, capital: bool,
		renown: int) -> void:
	var entry := _entry(sheet, grade)
	entry["furthest"] = maxi(int(entry.get("furthest", 0)), towns + 1)
	if capital:
		entry["capital"] = int(entry.get("capital", 0)) + 1
	entry["best"] = maxi(int(entry.get("best", 0)), renown)


static func runs(sheet: StatSheet, grade: StringName = &"") -> int:
	return _sum(sheet, "runs", grade)


static func capitals(sheet: StatSheet, grade: StringName = &"") -> int:
	return _sum(sheet, "capital", grade)


static func furthest(sheet: StatSheet, grade: StringName) -> int:
	var entry: Variant = sheet.road.get(String(grade), null) if sheet != null else null
	return int((entry as Dictionary).get("furthest", 0)) if entry is Dictionary else 0


static func best_renown(sheet: StatSheet, grade: StringName) -> int:
	var entry: Variant = sheet.road.get(String(grade), null) if sheet != null else null
	return int((entry as Dictionary).get("best", 0)) if entry is Dictionary else 0


static func _entry(sheet: StatSheet, grade: StringName) -> Dictionary:
	var entry: Dictionary = sheet.road.get(String(grade), {})
	sheet.road[String(grade)] = entry
	return entry


static func _sum(sheet: StatSheet, field: String, grade: StringName) -> int:
	if sheet == null:
		return 0
	var total := 0
	for key: String in sheet.road:
		if grade != &"" and StringName(key) != grade:
			continue
		var entry: Variant = sheet.road[key]
		if entry is Dictionary:
			total += int((entry as Dictionary).get(field, 0))
	return total


## The record off a file a person may have edited: known grades, known fields, whole positive counts.
static func cleaned(data: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in data:
		if not RoadConfig.GRADES.has(StringName(str(key))) or not (data[key] is Dictionary):
			continue
		var kept := {}
		for field: String in FIELDS:
			var n: Variant = (data[key] as Dictionary).get(field, 0)
			if (n is int or n is float) and int(n) > 0:
				kept[field] = int(n)
		if not kept.is_empty():
			out[str(key)] = kept
	return out
