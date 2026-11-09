extends Resource
class_name UnlockRules
## Whether a camo is owned.
##
## [b]Everything is unlocked, and that is the point of this file existing
## anyway.[/b] Per the direction recorded in docs/DESIGN.md, M8 ships with
## [member all_unlocked] on - so nothing here gates anything today. What it buys
## is that the criteria are already written on each [CamoDefinition] and already
## read by one function, so turning unlocks on later is this flag plus a
## [code]ServerProgressionStore[/code], not a redesign of the armory.
##
## [b]And when it is turned on, it will be turned on for matchmade games
## only.[/b] docs/DESIGN.md is explicit that unlock progress has to come from
## validated matches, which is why [method owns] takes a [StatSheet] and asks it
## for the [constant StatSheet.PEOPLE] bucket rather than the lifetime total: a
## camo earned off a practice dummy is a camo earned off nothing.

## Off means the criteria on each camo apply. On means every camo is owned.
@export var all_unlocked := true


## Whether a sheet has met [param camo]'s criterion.
func owns(camo: CamoDefinition, sheet: StatSheet) -> bool:
	if camo == null:
		return false
	if all_unlocked or camo.is_starter():
		return true
	if sheet == null:
		return false
	if not StatSheet.KEYS.has(camo.unlock_stat):
		# A criterion naming a counter that does not exist can never be met,
		# which would make the camo permanently unobtainable. Named, and treated
		# as owned, because a typo in a resource should not take something away
		# from a player who has no way to see why.
		push_error("[unlock] %s wants %s, which is not a counter" % [camo.id, camo.unlock_stat])
		return true
	return sheet.value(StatSheet.PEOPLE, StatSheet.COMBINED, camo.unlock_stat) >= camo.unlock_at


## What a locked camo asks for, for the armory to show. Empty when it is owned.
func requirement_of(camo: CamoDefinition, sheet: StatSheet) -> String:
	if owns(camo, sheet):
		return ""
	var have := 0
	if sheet != null:
		have = sheet.value(StatSheet.PEOPLE, StatSheet.COMBINED, camo.unlock_stat)
	return "%s %d / %d" % [StatSheet.label_of(camo.unlock_stat), have, camo.unlock_at]
