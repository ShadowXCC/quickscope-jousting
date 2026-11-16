extends RefCounted
class_name RoadConfig
## What a Long Road was set up as (M21, docs/UI_FLOW.md §4.12): the setup page's rows.
##
## [b]Plain data, like everything under scripts/road/[/b]: no nodes and nothing drawn, so a test
## can roll a thousand roads in a second and the save is a dictionary.
##
## [b]Every row is a small list, so a code can carry them all[/b] ([RoadCode]), as the tourney's
## do. A row this build does not know reads as its default.

## The grades, gentlest first (docs/DESIGN.md "Settled at Start M21"). Drover's Road is the default.
const GRADES: Array[StringName] = [&"pilgrim", &"drover", &"knight", &"king"]
const AMMOS: Array[int] = [MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.AmmoMode.DRIP_CARRY,
	MatchRules.AmmoMode.DRIP_STRICT]
const ROUNDS_MIN := 1
const ROUNDS_MAX := MatchRules.ROUNDS_MAX
## The starting kits (M22, decided at Start M22). The setup page offers the ones a profile has
## unlocked ([RoadUnlocks]); the code does not carry the kit, but keeps M21's row for it, always Plain.
const KITS: Array[StringName] = [&"plain", &"marksman", &"pilgrim", &"pauper", &"gambler"]
const KIT_ROOM := 8

## The partner row in a 2v2: "rolled" (a knight drawn from the road's seed), a knight's id
## (CHOOSE KNIGHT), or "couch" (the second player rides as your second).
const PARTNER_ROLLED := "rolled"
const PARTNER_COUCH := "couch"

var teams := 1
var partner := PARTNER_ROLLED
var grade: StringName = &"drover"
var kit: StringName = &"plain"
var ammo: int = MatchRules.AmmoMode.FIXED_PER_PASS
var rounds := MatchRules.STANDARD_ROUNDS


func is_teams() -> bool:
	return teams > 1


## How many people at this machine ride it as it was set up: two when the couch is in.
func people() -> int:
	return 2 if is_teams() and partner == PARTNER_COUCH else 1


## Called by the setup page after every change: a row that only means something in a 2v2 is left
## as it was, and anything out of range goes back to its default.
func settle() -> void:
	teams = clampi(teams, 1, 2)
	rounds = clampi(rounds, ROUNDS_MIN, ROUNDS_MAX)
	if not GRADES.has(grade):
		grade = &"drover"
	if not KITS.has(kit):
		kit = &"plain"
	if not AMMOS.has(ammo):
		ammo = MatchRules.AmmoMode.FIXED_PER_PASS
	if not is_valid_partner(partner):
		partner = PARTNER_ROLLED


static func is_valid_partner(key: String) -> bool:
	return key == PARTNER_ROLLED or key == PARTNER_COUCH or Roster.is_id(key)


func copy() -> RoadConfig:
	return from_dict(to_dict())


func to_dict() -> Dictionary:
	return {"teams": teams, "partner": partner, "grade": String(grade), "kit": String(kit),
		"ammo": ammo, "rounds": rounds}


static func from_dict(d: Dictionary) -> RoadConfig:
	var c := RoadConfig.new()
	c.teams = clampi(int(d.get("teams", 1)), 1, 2)
	c.partner = str(d.get("partner", PARTNER_ROLLED))
	var g := StringName(str(d.get("grade", "drover")).strip_edges().to_lower())
	c.grade = g if GRADES.has(g) else &"drover"
	var k := StringName(str(d.get("kit", "plain")).strip_edges().to_lower())
	c.kit = k if KITS.has(k) else &"plain"
	c.ammo = int(d.get("ammo", MatchRules.AmmoMode.FIXED_PER_PASS))
	c.rounds = int(d.get("rounds", MatchRules.STANDARD_ROUNDS))
	c.settle()
	return c


## "1v1 · Drover's Road".
func describe() -> String:
	return "%dv%d · %s" % [teams, teams, grade_name(grade)]


static func grade_name(key: StringName) -> String:
	return Lines.line("road_grades", String(key), String(key).capitalize())


## The setup page's note under the grade: "Starts with Pages and Squires · Champions from stretch 4".
static func grade_help(key: StringName) -> String:
	return Lines.line("road_grade_help", String(key), "")
