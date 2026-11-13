extends RefCounted
class_name TitleBook
## The joke titles a knight earns from their record (M16, docs/UI_FLOW.md §4.5):
## "Sir xX_Name_Xx, Noscope Paladin".
##
## [b]Picked, not automatic[/b] (settled at Start M16): a title unlocks on a threshold the way a
## camo does, and the player chooses which earned one to wear in the Armory. A new one is
## announced on the results page and marked in the Armory, but never put on for them.
##
## [b]Each title names its column, like a camo[/b] (settled at Start M16): most count against
## people, and a few joke ones count in practice, so a player with nobody to play still earns
## something. Everybody owns [constant STARTER] from the first run, so the badge is never
## bare.
##
## [b]The criteria are here and the words are in [code]lines.json[/code][/b]
## ([code]knight_titles[/code]), which is the M14 rule: the jokes can be reworded without
## touching code, and code only knows the keys. A unit test checks every id here has a line.

const STARTER := &"prestige_squire"

## In the order the Armory lists them, which is roughly how hard they are to earn.
const TITLES := [
	{"id": &"prestige_squire"},
	{"id": &"lucky_peasant", "bucket": &"people", "stat": &"noscopes", "at": 1},
	{"id": &"bots_favourite", "bucket": &"practice", "stat": &"deaths", "at": 50},
	{"id": &"killfeed_knight", "bucket": &"people", "stat": &"kills", "at": 10},
	{"id": &"helm_splitter", "bucket": &"people", "stat": &"headshots", "at": 10},
	{"id": &"bot_bully", "bucket": &"practice", "stat": &"kills", "at": 100},
	{"id": &"glue_baron", "bucket": &"people", "stat": &"horse_hits", "at": 25},
	{"id": &"plate_popper", "bucket": &"people", "stat": &"shields_broken", "at": 25},
	{"id": &"tin_can_tamer", "bucket": &"practice", "stat": &"matches_won", "at": 25},
	{"id": &"dirt_connoisseur", "bucket": &"people", "stat": &"deaths", "at": 50},
	{"id": &"tourney_tryhard", "bucket": &"people", "stat": &"matches_won", "at": 10},
	{"id": &"noscope_paladin", "bucket": &"people", "stat": &"noscopes", "at": 25},
	{"id": &"lord_of_the_lobby", "bucket": &"people", "stat": &"kills", "at": 250},
	{"id": &"mlg_monarch", "bucket": &"people", "stat": &"matches_won", "at": 100},
]


static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Dictionary in TITLES:
		out.append(entry.id)
	return out


static func has(id: StringName) -> bool:
	return entry_of(id).size() > 0


static func entry_of(id: StringName) -> Dictionary:
	for entry: Dictionary in TITLES:
		if entry.id == id:
			return entry
	return {}


## What the title reads as, from lines.json.
static func text(id: StringName) -> String:
	if id == &"":
		return ""
	return Lines.line("knight_titles", String(id), String(id).capitalize())


static func owns(id: StringName, sheet: StatSheet) -> bool:
	var entry := entry_of(id)
	if entry.is_empty():
		return false
	return UnlockRules.met(sheet, entry.get("bucket", StatSheet.PEOPLE), entry.get("stat", &""),
		int(entry.get("at", 0)), "title %s" % id)


## "3/10 kills vs people", or empty when owned.
static func requirement_of(id: StringName, sheet: StatSheet) -> String:
	var entry := entry_of(id)
	if entry.is_empty() or owns(id, sheet):
		return ""
	var bucket: StringName = entry.get("bucket", StatSheet.PEOPLE)
	var stat: StringName = entry.get("stat", &"")
	return UnlockRules.requirement(UnlockRules.have(sheet, bucket, stat), int(entry.get("at", 0)), stat, bucket)


## Every title `sheet` has earned, in the book's order.
static func earned(sheet: StatSheet) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in ids():
		if owns(id, sheet):
			out.append(id)
	return out
