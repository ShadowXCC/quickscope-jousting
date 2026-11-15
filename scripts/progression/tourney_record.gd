extends RefCounted
class_name TourneyRecord
## A profile's tourney record (M20, docs/DESIGN.md "It counts in the practice column"): entered,
## won and best placing, by size and grade, and the feats a title is earned for. Held on the
## [StatSheet] as [member StatSheet.tourney]; this is the arithmetic on it.
##
## [b]The trophy shelf is read off it[/b]: a cup for each size and grade won (decided at planning),
## so 16 cups, wood to gold by grade and taller with size (decided at Start M20).

const FIELDS := ["entered", "won", "best"]
## Feats, each a count: out in your first match, a Champion knight knocked out, and Tourney Tryhard
## held under its old rule when tourneys came in (whoever held it keeps it, decided at planning).
const FEATS := ["first_out", "giant", "tryhard_kept"]


static func key_of(size: int, grade: StringName) -> String:
	return "%d/%s" % [size, grade]


## Every size and grade's key, in shelf order: grade rows weakest first, sizes left to right.
static func shelf_keys() -> PackedStringArray:
	var out := PackedStringArray()
	for grade: StringName in TourneyConfig.GRADES:
		for size: int in TourneyConfig.SIZES:
			out.append(key_of(size, grade))
	return out


## How many tourneys were entered, over every size and grade that matches (0 or &"" for any).
static func entered(sheet: StatSheet, size := 0, grade: StringName = &"") -> int:
	return _sum(sheet, "entered", size, grade)


static func won(sheet: StatSheet, size := 0, grade: StringName = &"") -> int:
	return _sum(sheet, "won", size, grade)


## The best placing at one size and grade (1 champion, 2 runner-up, 3, 4, 8 ...), or 0 for none.
static func best(sheet: StatSheet, size: int, grade: StringName) -> int:
	var entry: Variant = sheet.tourney.get(key_of(size, grade), null) if sheet != null else null
	return int((entry as Dictionary).get("best", 0)) if entry is Dictionary else 0


static func feat(sheet: StatSheet, name: String) -> int:
	if sheet == null:
		return 0
	var feats: Variant = sheet.tourney.get("feats", {})
	return int((feats as Dictionary).get(name, 0)) if feats is Dictionary else 0


## The cups won: the keys of every size and grade won at least once, in shelf order.
static func cups(sheet: StatSheet) -> PackedStringArray:
	var out := PackedStringArray()
	for key in shelf_keys():
		var entry: Variant = sheet.tourney.get(key, null)
		if entry is Dictionary and int((entry as Dictionary).get("won", 0)) > 0:
			out.append(key)
	return out


static func note_entered(sheet: StatSheet, size: int, grade: StringName) -> void:
	var entry := _entry(sheet, key_of(size, grade))
	entry["entered"] = int(entry.get("entered", 0)) + 1


## A tourney over for one person, at [param placing].
static func note_finish(sheet: StatSheet, size: int, grade: StringName, placing: int) -> void:
	var entry := _entry(sheet, key_of(size, grade))
	if placing == 1:
		entry["won"] = int(entry.get("won", 0)) + 1
	var was := int(entry.get("best", 0))
	if placing > 0 and (was == 0 or placing < was):
		entry["best"] = placing


static func note_feat(sheet: StatSheet, name: String, amount := 1) -> void:
	if not FEATS.has(name):
		return
	var feats: Dictionary = sheet.tourney.get("feats", {})
	feats[name] = int(feats.get(name, 0)) + amount
	sheet.tourney["feats"] = feats


static func _entry(sheet: StatSheet, key: String) -> Dictionary:
	var entry: Dictionary = sheet.tourney.get(key, {})
	sheet.tourney[key] = entry
	return entry


static func _sum(sheet: StatSheet, field: String, size: int, grade: StringName) -> int:
	if sheet == null:
		return 0
	var total := 0
	for key: String in sheet.tourney:
		if key == "feats":
			continue
		var entry: Variant = sheet.tourney[key]
		if not (entry is Dictionary):
			continue
		if size > 0 and key.get_slice("/", 0).to_int() != size:
			continue
		if grade != &"" and StringName(key.get_slice("/", 1)) != grade:
			continue
		total += int((entry as Dictionary).get(field, 0))
	return total


## The record off a file a person may have edited: known keys, known fields, whole positive counts.
static func cleaned(data: Dictionary) -> Dictionary:
	var out := {}
	var keys := shelf_keys()
	for key: Variant in data:
		var entry: Variant = data[key]
		if not (entry is Dictionary):
			continue
		var kept := {}
		if str(key) == "feats":
			for f: String in FEATS:
				var n: Variant = (entry as Dictionary).get(f, 0)
				if (n is int or n is float) and int(n) > 0:
					kept[f] = int(n)
		elif keys.has(str(key)):
			for f: String in FIELDS:
				var n: Variant = (entry as Dictionary).get(f, 0)
				if (n is int or n is float) and int(n) > 0:
					kept[f] = int(n)
		else:
			continue
		if not kept.is_empty():
			out[str(key)] = kept
	return out


## "County Tourney of 16".
static func cup_name(key: String) -> String:
	return "%s of %s" % [TourneyConfig.grade_name(StringName(key.get_slice("/", 1))),
		key.get_slice("/", 0)]
