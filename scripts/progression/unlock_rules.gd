extends Resource
class_name UnlockRules
## Whether a camo is owned, and how far a profile is from owning one.
##
## [b]On from M16[/b] (decided at Start M16, docs/UI_FLOW.md §4.5). M8 wrote the criteria on
## every camo and shipped with [member all_unlocked] on, so turning unlocks on was this flag
## and nothing else. [member all_unlocked] stays as the switch a harness can throw.
##
## [b]Each criterion names the column it counts in[/b] (settled at Start M16):
## [constant StatSheet.PEOPLE] or [constant StatSheet.PRACTICE]. M8 read only the people
## column, on the reasoning that a camo earned off a practice dummy is a camo earned off
## nothing. That stays the default and every camo shipped at M16 is earned against people; the
## practice column is there for camos added later. A standing dummy still earns nothing either
## way, because [method StatsTracker.counts_for_nothing] never credits a shot at one.
##
## Titles ([TitleBook]) use the same three numbers - bucket, stat, threshold - and the same
## functions here, so a camo and a title cannot disagree about what "earned" means.

## On means every camo is owned. Off - as shipped from M16 - means the criteria apply.
@export var all_unlocked := false


## Whether a sheet has met [param camo]'s criterion.
func owns(camo: CamoDefinition, sheet: StatSheet) -> bool:
	if camo == null:
		return false
	if all_unlocked or camo.is_starter():
		return true
	if camo.is_grand():
		# A Grand Tourney won (M27).
		return GrandRecord.won(sheet) > 0
	if camo.is_tourney():
		# Won, not counted toward (M20): a tourney of that grade, at any size.
		return TourneyRecord.won(sheet, 0, camo.unlock_tourney) > 0
	if camo.is_road():
		# Ridden to the capital on that grade (M22).
		return RoadRecord.capitals(sheet, camo.unlock_road) > 0
	return met(sheet, camo.unlock_bucket, camo.unlock_stat, camo.unlock_at, String(camo.id))


## What a locked camo asks for, for the Armory: "12/25 headshots vs people". Empty when owned.
func requirement_of(camo: CamoDefinition, sheet: StatSheet) -> String:
	if camo == null or owns(camo, sheet):
		return ""
	if camo.is_grand():
		return Lines.line("grand", "camo_needs", "Win a Grand Tourney")
	if camo.is_tourney():
		return "Win a %s" % TourneyConfig.grade_name(camo.unlock_tourney)
	if camo.is_road():
		return "Ride %s to the capital" % RoadConfig.grade_name(camo.unlock_road)
	return requirement(have(sheet, camo.unlock_bucket, camo.unlock_stat), camo.unlock_at,
		camo.unlock_stat, camo.unlock_bucket)


## Whether `sheet` has `at` of `stat` in `bucket` (both splits added together).
##
## [b]A criterion naming a counter or a column that does not exist is met[/b], and pushed as an
## error. It could never be met otherwise, which would take something away from a player who
## has no way to see why; a typo in a resource is the author's to find, not the player's.
static func met(sheet: StatSheet, bucket: StringName, stat: StringName, at: int, what := "") -> bool:
	if at <= 0 or stat == &"":
		return true
	if not StatSheet.KEYS.has(stat):
		push_error("[unlock] %s wants %s, which is not a counter" % [what, stat])
		return true
	if not StatSheet.BUCKETS.has(bucket):
		push_error("[unlock] %s counts in %s, which is not a column" % [what, bucket])
		return true
	return have(sheet, bucket, stat) >= at


## How many of `stat` the sheet has in `bucket`.
static func have(sheet: StatSheet, bucket: StringName, stat: StringName) -> int:
	if sheet == null or not StatSheet.KEYS.has(stat) or not StatSheet.BUCKETS.has(bucket):
		return 0
	return sheet.value(bucket, StatSheet.COMBINED, stat)


## "12/25 headshots vs people", "3/50 deaths in practice". Capped at the threshold, so a
## harness that seeds past it never reads "60/50".
static func requirement(count: int, at: int, stat: StringName, bucket: StringName) -> String:
	return "%d/%d %s %s" % [mini(count, at), at, StatSheet.label_of(stat).to_lower(),
		"in practice" if bucket == StatSheet.PRACTICE else "vs people"]
