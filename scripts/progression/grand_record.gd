extends RefCounted
class_name GrandRecord
## A profile's GRAND TOURNEY record (M27, docs/DESIGN.md "Online play"): entries, wins, runner-ups
## and the best placing. Held on the [StatSheet] as [member StatSheet.grand]; this is the arithmetic.
##
## [b]Its own record, apart from the single-player tourney's[/b] (decided at planning: "its own
## online record on the Shelf"), and casual: it never moves a rating. The service keeps the verified
## copy from the server's placings; this one is what the titles, the camo and the Grand Crown are
## judged on, since unlocks are judged on the local save (M26).
##
## [b]A tourney is counted once[/b], however many times its server is rejoined: the last few match
## ids entered are kept beside the counts.

const FIELDS := ["entered", "won", "second", "best"]
## Match ids already counted as entered, and as finished: the newest few.
const KEEP := 12


static func entered(sheet: StatSheet) -> int:
	return _n(sheet, "entered")


static func won(sheet: StatSheet) -> int:
	return _n(sheet, "won")


## Times finished runner-up: So Close's count (settled at Start M27).
static func second(sheet: StatSheet) -> int:
	return _n(sheet, "second")


## The best placing (1 champion, 2 runner-up, 3, 4, 8), or 0 for none yet.
static func best(sheet: StatSheet) -> int:
	return _n(sheet, "best")


## Whether the Grand Crown is on the shelf: a Grand Tourney won.
static func crowned(sheet: StatSheet) -> bool:
	return won(sheet) > 0


## Entered tourney [param match_id]; false if it was counted already.
static func note_entered(sheet: StatSheet, match_id: String) -> bool:
	if not _first(sheet, "seen", match_id):
		return false
	sheet.grand["entered"] = entered(sheet) + 1
	return true


## Player finished tourney [param match_id] at [param placing]; false if it was counted already.
static func note_finish(sheet: StatSheet, match_id: String, placing: int) -> bool:
	if placing <= 0 or not _first(sheet, "done", match_id):
		return false
	if placing == 1:
		sheet.grand["won"] = won(sheet) + 1
	elif placing == 2:
		sheet.grand["second"] = second(sheet) + 1
	var was := best(sheet)
	if was == 0 or placing < was:
		sheet.grand["best"] = placing
	return true


static func _first(sheet: StatSheet, list: String, match_id: String) -> bool:
	if sheet == null or match_id == "":
		return false
	var ids: Array = sheet.grand.get(list, [])
	if ids.has(match_id):
		return false
	ids.append(match_id)
	while ids.size() > KEEP:
		ids.pop_front()
	sheet.grand[list] = ids
	return true


static func _n(sheet: StatSheet, field: String) -> int:
	return int(sheet.grand.get(field, 0)) if sheet != null else 0


## The record off a file a person may have edited: known fields, whole positive counts, and short
## lists of short ids.
static func cleaned(data: Dictionary) -> Dictionary:
	var out := {}
	for f: String in FIELDS:
		var n: Variant = data.get(f, 0)
		if (n is int or n is float) and int(n) > 0:
			out[f] = int(n)
	for list: String in ["seen", "done"]:
		var ids: Variant = data.get(list, [])
		if ids is Array:
			var kept: Array = []
			for id: Variant in (ids as Array).slice(-KEEP):
				if id is String and (id as String).length() <= 24:
					kept.append(id)
			if not kept.is_empty():
				out[list] = kept
	return out


## "Champion", "Runner-up", "Third", "Top 4", "Top 8": a placing as the Shelf says it.
static func placing_text(placing: int) -> String:
	match placing:
		0:
			return Lines.line("grand", "none_yet", "None yet")
		1:
			return Lines.line("tourney", "placed_1", "Champion")
		2:
			return Lines.line("tourney", "placed_2", "Runner-up")
		3:
			return Lines.line("tourney", "placed_3", "Third")
	return Lines.line("grand", "top", "Top %d") % placing
