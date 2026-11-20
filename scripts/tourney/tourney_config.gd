extends RefCounted
class_name TourneyConfig
## What a tourney was set up as (M20, docs/UI_FLOW.md §4.11): the three tabs of the setup page.
##
## [b]Plain data, like everything under scripts/tourney/[/b]: no nodes, nothing drawn, so a test
## can build a thousand tourneys in a second and a multiplayer host can later publish one whole.
##
## [b]Every row is a small list, and that is what lets a code carry them all[/b] ([TourneyCode]):
## each row is an index into its own list, packed in mixed radix beside the seed. A row this build
## does not know reads as its default rather than as something nobody asked for.

## Entrants. 16 by default (decided at planning).
const SIZES: Array[int] = [4, 8, 16, 32]
## The grades, weakest first. Each shifts the whole ramp (docs/DESIGN.md, "The tourney").
const GRADES: Array[StringName] = [&"fair", &"county", &"royal", &"kings"]
## Each grade's band, as ranks on [constant BotDifficulty.ORDER] (0 Page .. 5 Champion), inclusive.
const BANDS := {&"fair": [0, 2], &"county": [1, 4], &"royal": [2, 5], &"kings": [3, 5]}
const SEASONS: Array[StringName] = [&"random", &"summer", &"winter"]
const WEATHERS: Array[StringName] = [&"random", &"clear", &"rain", &"storm", &"snow"]
## "day" is Through the day, the default: the rounds spread from dawn to night.
const TIMES: Array[StringName] = [&"day", &"random", &"dawn", &"noon", &"dusk", &"night"]
const LANDSCAPES: Array[StringName] = [&"random", &"valley", &"countryside", &"moor", &"forest"]
const TERRAINS: Array[StringName] = [&"random", &"hills", &"bowl", &"plain"]
const AMMOS: Array[int] = [MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.AmmoMode.DRIP_CARRY,
	MatchRules.AmmoMode.DRIP_STRICT]
const ROUNDS_MIN := 1
## Up to the cap since v0.20.2 (it was 6). [TourneyCode] keeps codes written before reading the same.
const ROUNDS_MAX := MatchRules.ROUNDS_MAX

## The partner row in a 2v2: "rolled" (a tier from the grade's band), a tier key, a knight's id
## (CHOOSE KNIGHT), or "couch" (the second player rides as your second).
const PARTNER_ROLLED := "rolled"
const PARTNER_COUCH := "couch"

var teams := 1
var size := 16
var grade: StringName = &"county"
var partner := "knight"
## A second player on the couch entered on their own (decided at planning): in 1v1 a second
## entrant drawn at random, in 2v2 a separate entry with a knight partner. "As your second" is
## [member partner] = couch instead.
var couch := false
var final_bo5 := false
var third_place := false
var season: StringName = &"random"
var weather: StringName = &"random"
var time: StringName = &"day"
var landscape: StringName = &"random"
var terrain: StringName = &"random"
var ammo: int = MatchRules.AmmoMode.FIXED_PER_PASS
var rounds := MatchRules.STANDARD_ROUNDS
## The GRAND TOURNEY (M27): how many people ride in it, each on their own machine, 0 for a tourney
## of this machine's own. Eight entrants always, 1v1 until M28, and never a couch.
var online := 0

## The Grand Tourney's field (decided at planning: "8 entrants only").
const GRAND_SIZE := 8


## A public Grand Tourney's rules (decided at planning): best of 3, the final best of 5, no
## third-place match, everything rolled, the day going by, at [param p_grade].
static func grand_public(p_grade: StringName, people_count: int) -> TourneyConfig:
	var c := TourneyConfig.new()
	c.grade = p_grade if GRADES.has(p_grade) else &"county"
	c.final_bo5 = true
	c.online = people_count
	c.settle()
	return c


func is_grand() -> bool:
	return online > 0


## How many rounds the bracket has: two for a 4, five for a 32.
func round_count() -> int:
	return round_count_of(size)


static func round_count_of(entrants: int) -> int:
	var n := 0
	var left := entrants
	while left > 1:
		left >>= 1
		n += 1
	return n


func is_teams() -> bool:
	return teams > 1


## How many people at this machine ride in it: one, or two when the couch is in. A Grand Tourney's
## people are each at a machine of their own (M27): this is all of them.
func people() -> int:
	if is_grand():
		return online
	return 2 if couch or (is_teams() and partner == PARTNER_COUCH) else 1


## The people who are entrants of their own: two when the second player has their own entry, and
## everybody in a Grand Tourney.
func person_entrants() -> int:
	if is_grand():
		return online
	return 2 if couch else 1


func band() -> Array:
	return BANDS.get(grade, BANDS[&"county"])


## Round wins that take a match in round [param round_index]: best of 3 everywhere, and best of 5
## in the final when the row says so.
func wins_for(round_index: int, is_third := false) -> int:
	if final_bo5 and round_index == round_count() - 1 and not is_third:
		return 3
	return 2


## The season a pinned weather belongs to: snow is winter's, rain and storm are summer's.
func season_for_weather() -> StringName:
	match weather:
		&"snow":
			return &"winter"
		&"rain", &"storm":
			return &"summer"
	return season


## A pinned weather pins its season (docs/UI_FLOW.md §4.11), and the partner row only means
## anything in a 2v2. Called by the setup page after every change.
func settle() -> void:
	season = season_for_weather()
	size = size if SIZES.has(size) else 16
	teams = clampi(teams, 1, 2)
	rounds = clampi(rounds, ROUNDS_MIN, ROUNDS_MAX)
	if not is_valid_partner(partner):
		partner = "knight"
	# The second player rides as your second or on their own, never both.
	if is_teams() and partner == PARTNER_COUCH:
		couch = false
	# A Grand Tourney (M27): eight entrants, 1v1, a person to a machine.
	# A 2v2 Grand Tourney's (M28) eight entrants are teams, so up to sixteen people.
	online = clampi(online, 0, GRAND_SIZE * teams)
	if is_grand():
		size = GRAND_SIZE
		couch = false
		partner = "knight"


static func is_valid_partner(key: String) -> bool:
	return key == PARTNER_ROLLED or key == PARTNER_COUCH or MatchRules.is_duel_tier(key) \
		or Roster.has(key)


func copy() -> TourneyConfig:
	return from_dict(to_dict())


func to_dict() -> Dictionary:
	var out := {"teams": teams, "size": size, "grade": String(grade), "partner": partner,
		"couch": couch, "final_bo5": final_bo5, "third": third_place, "season": String(season),
		"weather": String(weather), "time": String(time), "landscape": String(landscape),
		"terrain": String(terrain), "ammo": ammo, "rounds": rounds}
	# Only a Grand Tourney says so (M27): a tourney of this machine's own reads as it always did, and
	# so keeps its digest.
	if online > 0:
		out["online"] = online
	return out


## Every row checked against its own list, as [method MatchRules.from_dict] checks its own.
static func from_dict(d: Dictionary) -> TourneyConfig:
	var c := TourneyConfig.new()
	c.teams = clampi(int(d.get("teams", 1)), 1, 2)
	c.size = int(d.get("size", 16)) if SIZES.has(int(d.get("size", 16))) else 16
	c.grade = _one(d.get("grade", "county"), GRADES, &"county")
	c.partner = str(d.get("partner", "knight"))
	if not is_valid_partner(c.partner):
		c.partner = "knight"
	c.couch = bool(d.get("couch", false))
	c.final_bo5 = bool(d.get("final_bo5", false))
	c.third_place = bool(d.get("third", false))
	c.season = _one(d.get("season", "random"), SEASONS, &"random")
	c.weather = _one(d.get("weather", "random"), WEATHERS, &"random")
	c.time = _one(d.get("time", "day"), TIMES, &"day")
	c.landscape = _one(d.get("landscape", "random"), LANDSCAPES, &"random")
	c.terrain = _one(d.get("terrain", "random"), TERRAINS, &"random")
	c.ammo = int(d.get("ammo", MatchRules.AmmoMode.FIXED_PER_PASS))
	if not AMMOS.has(c.ammo):
		c.ammo = MatchRules.AmmoMode.FIXED_PER_PASS
	c.rounds = clampi(int(d.get("rounds", MatchRules.STANDARD_ROUNDS)), ROUNDS_MIN, ROUNDS_MAX)
	c.online = clampi(int(d.get("online", 0)), 0, GRAND_SIZE * c.teams)
	if c.is_grand():
		c.size = GRAND_SIZE
		c.couch = false
	return c


static func _one(value: Variant, keys: Array[StringName], fallback: StringName) -> StringName:
	var key := StringName(str(value).strip_edges().to_lower())
	return key if keys.has(key) else fallback


## "1v1 · 16 · County Tourney".
func describe() -> String:
	return "%dv%d · %d · %s" % [teams, teams, size, grade_name(grade)]


static func grade_name(key: StringName) -> String:
	return Lines.line("tourney_grades", String(key), String(key).capitalize())
