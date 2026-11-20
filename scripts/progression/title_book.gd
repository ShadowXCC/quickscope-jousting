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
	{"id": &"tourney_tryhard", "tourney": "entered", "at": 10, "kept": "tryhard_kept"},
	{"id": &"noscope_paladin", "bucket": &"people", "stat": &"noscopes", "at": 25},
	{"id": &"lord_of_the_lobby", "bucket": &"people", "stat": &"kills", "at": 250},
	{"id": &"mlg_monarch", "bucket": &"people", "stat": &"matches_won", "at": 100},
	# The tourney's (M20, decided at Start M20), in the practice column like the tourney itself.
	{"id": &"participation_trophy", "tourney": "feat", "feat": "first_out", "at": 1},
	{"id": &"fair_favourite", "tourney": "won", "grade": &"fair", "at": 1},
	{"id": &"giant_slayer", "tourney": "feat", "feat": "giant", "at": 1},
	{"id": &"county_champion", "tourney": "won", "grade": &"county", "at": 1},
	{"id": &"royal_champion", "tourney": "won", "grade": &"royal", "at": 1},
	{"id": &"bracket_buster", "tourney": "won", "size": 32, "at": 1},
	{"id": &"kings_champion", "tourney": "won", "grade": &"kings", "at": 1},
	# The Long Road's (M22, decided at Start M22), off the road record's counts and bests.
	{"id": &"roadworn", "road": "towns", "at": 1},
	{"id": &"died", "road": "fallen", "at": 1},
	{"id": &"long_ridden", "road": "capital", "at": 1},
	{"id": &"gatecrasher", "road": "gates", "at": 10},
	{"id": &"wayfarer", "road": "folk", "at": 30},
	{"id": &"double_or_nothing", "road": "hoh", "at": 3},
	{"id": &"ride_till_you_died", "road": "renown", "at": 3000},
	# The Grand Tourney's (M27, settled at Start M27), off its own online record.
	{"id": &"bracket_tourist", "grand": "entered", "at": 10},
	{"id": &"so_close", "grand": "second", "at": 1},
	{"id": &"grand_champion", "grand": "won", "at": 1},
]

## [b]Tourney Tryhard moved at M20[/b] (decided at planning): it meant 10 match wins against people
## before there were tourneys, and now means 10 tourneys entered. Whoever held it under the old rule
## keeps it - the save migration marks them ([constant TourneyRecord.FEATS] "tryhard_kept").
const TRYHARD_BEFORE := {"bucket": &"people", "stat": &"matches_won", "at": 10}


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
	if entry.has("tourney"):
		if entry.has("kept") and TourneyRecord.feat(sheet, String(entry.kept)) > 0:
			return true
		return tourney_count(entry, sheet) >= int(entry.get("at", 1))
	if entry.has("road"):
		return RoadUnlocks.count(sheet, String(entry.road)) >= int(entry.get("at", 1))
	if entry.has("grand"):
		return grand_count(entry, sheet) >= int(entry.get("at", 1))
	return UnlockRules.met(sheet, entry.get("bucket", StatSheet.PEOPLE), entry.get("stat", &""),
		int(entry.get("at", 0)), "title %s" % id)


## How far [param sheet] is along a tourney title's criterion.
static func tourney_count(entry: Dictionary, sheet: StatSheet) -> int:
	match String(entry.get("tourney", "")):
		"entered":
			return TourneyRecord.entered(sheet)
		"won":
			return TourneyRecord.won(sheet, int(entry.get("size", 0)), entry.get("grade", &""))
		"feat":
			return TourneyRecord.feat(sheet, String(entry.get("feat", "")))
	return 0


## How far [param sheet] is along a Grand Tourney title's criterion (M27).
static func grand_count(entry: Dictionary, sheet: StatSheet) -> int:
	match String(entry.get("grand", "")):
		"entered":
			return GrandRecord.entered(sheet)
		"won":
			return GrandRecord.won(sheet)
		"second":
			return GrandRecord.second(sheet)
	return 0


## Whether the old Tourney Tryhard rule holds for [param sheet]: what the version 4 migration asks.
static func held_tryhard_before(sheet: StatSheet) -> bool:
	return UnlockRules.met(sheet, TRYHARD_BEFORE.bucket, TRYHARD_BEFORE.stat, int(TRYHARD_BEFORE.at))


## "3/10 kills vs people", or empty when owned.
static func requirement_of(id: StringName, sheet: StatSheet) -> String:
	var entry := entry_of(id)
	if entry.is_empty() or owns(id, sheet):
		return ""
	if entry.has("tourney"):
		return tourney_requirement(entry, sheet)
	if entry.has("road"):
		var at := int(entry.get("at", 1))
		return Lines.line("road_title_needs", String(entry.road), "%d/%d") % [
			mini(RoadUnlocks.count(sheet, String(entry.road)), at), at]
	if entry.has("grand"):
		var g_at := int(entry.get("at", 1))
		return Lines.line("grand_title_needs", String(entry.grand), "%d/%d") % [
			mini(grand_count(entry, sheet), g_at), g_at]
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


## "3/10 tourneys entered", "Win a Royal Tourney", "Win a tourney of 32".
static func tourney_requirement(entry: Dictionary, sheet: StatSheet) -> String:
	var at := int(entry.get("at", 1))
	match String(entry.get("tourney", "")):
		"entered":
			return "%d/%d tourneys entered" % [mini(tourney_count(entry, sheet), at), at]
		"won":
			if entry.has("grade"):
				return "Win a %s" % TourneyConfig.grade_name(entry.grade)
			return "Win a tourney of %d" % int(entry.get("size", 0))
		"feat":
			return Lines.line("tourney_feats", String(entry.get("feat", "")), String(entry.get("feat", "")))
	return ""
