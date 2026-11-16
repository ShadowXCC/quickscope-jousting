extends RefCounted
class_name RoadUnlocks
## The Long Road's roguelite side (M22, docs/DESIGN.md "Roguelite unlocks" and "Settled at Start
## M22"): starting kits, and the riskier gear that milestones and feats put into the pool.
##
## [b]Read off the record, never stored[/b]: a profile has unlocked what its road record says it has
## done (furthest town, the capital, bosses beaten, feats), as titles and camos are earned off the
## sheet. So an unlock cannot drift from the deed, and a fresh process reads the same set.
##
## [b]A run keeps the pool it set off with[/b] ([member RoadRun.pool]), so a shop's stock is the same
## on resume, and an unlock earned mid-run joins the pool on the next road (decided here: "the code
## rides the road; the pool is the rider's").

const PLAIN := &"plain"
const MARKSMAN := &"marksman"
const PILGRIM := &"pilgrim"
const PAUPER := &"pauper"
const GAMBLER := &"gambler"

## The kits (decided at Start M22). What each sets off with or changes:
## "gear" ids on the primary's seat; "lives" added to the start (and to the cap, if "cap" is true);
## "crowns" a multiplier on every crown earned; "purse" the crowns it sets off with; "trinkets";
## "no_gear" bars buying gear.
const KITS := {
	PLAIN: {},
	MARKSMAN: {"gear": [Gear.STEADY]},
	PILGRIM: {"lives": 1, "cap": true, "crowns": 0.75},
	PAUPER: {"no_gear": true, "crowns": 1.5},
	GAMBLER: {"purse": 150, "trinkets": [RoadGoods.LOADED_DIE], "lives": -1},
}

## What unlocks what, in the order the spoils announce them. "need" is a [RoadRecord] count and "at"
## how many it takes: towns reached (best over every grade), the capital, gate bosses beaten, rivals
## beaten, clean wins, long kills (450 m and further), ambushes survived, games won.
const TABLE := [
	{"id": &"kit_marksman", "kit": MARKSMAN, "need": "towns", "at": 1},
	{"id": &"remount", "need": "towns", "at": 2},
	{"id": &"great_helm", "need": "gates", "at": 1},
	{"id": &"glass_cannon", "need": "clean", "at": 3},
	{"id": &"kit_pilgrim", "kit": PILGRIM, "need": "towns", "at": 3},
	{"id": &"heavy_plate", "need": "rivals", "at": 1},
	{"id": &"courser", "need": "towns", "at": 4},
	{"id": &"long_glass", "need": "long", "at": 1},
	{"id": &"blood_money", "need": "ambushes", "at": 1},
	{"id": &"kit_gambler", "kit": GAMBLER, "need": "games", "at": 5},
	{"id": &"legendary", "need": "towns", "at": 5},
	{"id": &"kit_pauper", "kit": PAUPER, "need": "capital", "at": 1},
]

## A long kill, for the record's feat (and Long glass's unlock).
const LONG_KILL_M := 450.0


static func kit(id: StringName) -> Dictionary:
	return KITS.get(id, {})


static func kit_name(id: StringName) -> String:
	return Lines.line("road_kits", String(id), String(id).capitalize())


static func kit_help(id: StringName) -> String:
	return Lines.line("road_kits_help", String(id), "")


## Every unlock [param sheet] has earned, by id.
static func unlocked(sheet: StatSheet) -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in TABLE:
		if count(sheet, String(e.need)) >= int(e.at):
			out.append(e.id)
	return out


static func has(sheet: StatSheet, id: StringName) -> bool:
	return unlocked(sheet).has(id)


## The kits [param sheet] may set off with: Plain, and each unlocked.
static func kits_for(sheet: StatSheet) -> Array[StringName]:
	var out: Array[StringName] = [PLAIN]
	var have := unlocked(sheet)
	for e: Dictionary in TABLE:
		if e.has("kit") and have.has(e.id):
			out.append(e.kit)
	return out


## How far [param sheet] is along a need.
static func count(sheet: StatSheet, need: String) -> int:
	if sheet == null:
		return 0
	match need:
		"towns":
			return maxi(0, RoadRecord.best_furthest(sheet) - 1)
		"capital":
			return RoadRecord.capitals(sheet)
	return RoadRecord.feat(sheet, need)


## "Reach the third town", for the setup page's locked kits and the spoils.
static func requirement(id: StringName) -> String:
	for e: Dictionary in TABLE:
		if e.id == id:
			return Lines.line("road_unlock_needs", String(e.need), "%d") % int(e.at)
	return ""


## What the spoils say an unlock was: "the Marksman kit", "Glass cannon", "LEGENDARY relics".
static func describe(id: StringName) -> String:
	for e: Dictionary in TABLE:
		if e.id == id:
			if e.has("kit"):
				return Lines.line("road", "kit_unlock", "the %s kit") % kit_name(e.kit)
			if RoadGoods.has(id):
				return RoadGoods.name_of(id)
	return Lines.line("road_unlocks", String(id), String(id).capitalize())


## Whether [param id] is in [param pool] (the unlock ids a run set off with): a piece with no lock
## always is.
static func in_pool(id: StringName, pool: Array) -> bool:
	var lock := RoadGoods.lock_of(id)
	return lock == &"" or pool.has(String(lock)) or pool.has(lock)
