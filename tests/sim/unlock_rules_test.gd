extends GdUnitTestSuite
## The unlock criteria (M8), which are authored and enforced by nobody.
##
## docs/DESIGN.md: "everything is unlocked from the start for now, behind a
## single [code]unlock_rules.all_unlocked[/code] flag - so flipping unlocks on
## later (and restricting them to matchmade games) is a one-line change plus a
## backend, not a redesign".
##
## [b]So the thing worth testing is the off position.[/b] The flag is on and
## every test of the shipped behaviour is "everything is owned", which proves
## nothing about the day it is turned off. These tests drive it off and check the
## criteria actually work - including the part that will matter most and is
## easiest to get wrong, which is that practice does not earn unlocks.

var _rules: UnlockRules


func before_test() -> void:
	_rules = UnlockRules.new()


func _camo(stat: StringName, at: int) -> CamoDefinition:
	var camo := CamoDefinition.new()
	camo.id = &"test_camo"
	camo.unlock_stat = stat
	camo.unlock_at = at
	return camo


func test_the_flag_is_on_as_shipped() -> void:
	assert_bool(UnlockRules.new().all_unlocked).is_true()
	assert_bool(_rules.owns(_camo(&"kills", 1000), StatSheet.new())).is_true()


func test_a_starter_is_owned_even_with_the_flag_off() -> void:
	_rules.all_unlocked = false
	assert_bool(_rules.owns(_camo(&"", 0), StatSheet.new())).is_true()
	# Which is also true of every camo the game ships as a default.
	for slot: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		var starter := CamoLibrary.by_id(CamoLibrary.default_for(slot))
		assert_bool(_rules.owns(starter, StatSheet.new())).is_true()


func test_a_criterion_is_met_at_the_threshold_and_not_before() -> void:
	_rules.all_unlocked = false
	var camo := _camo(StatSheet.HEADSHOTS, 25)
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 24)
	assert_bool(_rules.owns(camo, sheet)).is_false()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 1)
	assert_bool(_rules.owns(camo, sheet)).is_true()


func test_a_criterion_adds_the_splits_together() -> void:
	_rules.all_unlocked = false
	var camo := _camo(StatSheet.HEADSHOTS, 10)
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 6)
	sheet.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.HEADSHOTS, 4)
	# A player who got half of them in a duel and half in a 2v2 has got them.
	assert_bool(_rules.owns(camo, sheet)).is_true()


func test_practice_does_not_earn_unlocks() -> void:
	_rules.all_unlocked = false
	var camo := _camo(StatSheet.HEADSHOTS, 10)
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.HEADSHOTS, 500)
	# docs/DESIGN.md is explicit that unlock progress has to come from validated
	# matches. A camo earned off a standing dummy is a camo earned off nothing -
	# and a dummy can be shot all afternoon.
	assert_bool(_rules.owns(camo, sheet)).is_false()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 10)
	assert_bool(_rules.owns(camo, sheet)).is_true()


func test_a_criterion_naming_a_counter_that_does_not_exist_is_owned() -> void:
	_rules.all_unlocked = false
	# A typo in a resource must not take something away from a player who has no
	# way to see why, so it fails open and is pushed as an error.
	assert_bool(_rules.owns(_camo(&"trickshots", 5), StatSheet.new())).is_true()


func test_a_locked_camo_can_say_what_it_wants() -> void:
	_rules.all_unlocked = false
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 7)
	var text := _rules.requirement_of(_camo(StatSheet.KILLS, 50), sheet)
	assert_str(text).contains("7")
	assert_str(text).contains("50")
	# And an owned one asks for nothing, which is what the armory tests for.
	assert_str(_rules.requirement_of(_camo(StatSheet.KILLS, 1), sheet)).is_empty()


func test_every_shipped_criterion_names_a_real_counter() -> void:
	# The criteria are authored now and read later. A typo that nobody notices
	# until unlocks are turned on is a camo that silently fails open.
	for camo in CamoLibrary.all():
		if camo.is_starter():
			continue
		assert_bool(StatSheet.KEYS.has(camo.unlock_stat)).override_failure_message(
			"%s wants %s, which is not a counter" % [camo.id, camo.unlock_stat]).is_true()
		assert_int(camo.unlock_at).is_greater(0)
