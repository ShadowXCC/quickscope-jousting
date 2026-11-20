extends GdUnitTestSuite
## The unlock criteria: written at M8, enforced from M16.
##
## M8 shipped "everything is unlocked from the start for now, behind a single
## [code]unlock_rules.all_unlocked[/code] flag" (docs/DESIGN.md), and tested the off position
## because the shipped one proved nothing. M16 turned it off (settled at Start M16), so the off
## position is now what ships - and each criterion names the column of the record it counts in:
## people for every camo shipped at M16, practice for camos added later.

var _rules: UnlockRules


func before_test() -> void:
	_rules = UnlockRules.new()


func _camo(stat: StringName, at: int, bucket := StatSheet.PEOPLE) -> CamoDefinition:
	var camo := CamoDefinition.new()
	camo.id = &"test_camo"
	camo.unlock_stat = stat
	camo.unlock_at = at
	camo.unlock_bucket = bucket
	return camo


func test_unlocks_are_on_as_shipped() -> void:
	assert_bool(UnlockRules.new().all_unlocked).is_false()
	assert_bool(_rules.owns(_camo(&"kills", 1000), StatSheet.new())).is_false()
	# The flag still works, for a harness that wants everything.
	_rules.all_unlocked = true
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


func test_practice_does_not_earn_a_camo_that_counts_against_people() -> void:
	_rules.all_unlocked = false
	var camo := _camo(StatSheet.HEADSHOTS, 10)
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.HEADSHOTS, 500)
	# A camo earned off a bot is a camo earned off something a player can farm all afternoon,
	# so the people column is the default and every camo shipped at M16 uses it.
	assert_bool(_rules.owns(camo, sheet)).is_false()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 10)
	assert_bool(_rules.owns(camo, sheet)).is_true()


func test_a_practice_camo_counts_practice_and_not_people() -> void:
	# Settled at Start M16: the practice column is there for camos added later.
	var camo := _camo(StatSheet.KILLS, 20, StatSheet.PRACTICE)
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 500)
	assert_bool(_rules.owns(camo, sheet)).is_false()
	sheet.add(StatSheet.PRACTICE, StatSheet.TEAM, StatSheet.KILLS, 20)
	assert_bool(_rules.owns(camo, sheet)).is_true()


func test_a_criterion_naming_a_column_that_does_not_exist_is_owned() -> void:
	assert_bool(_rules.owns(_camo(StatSheet.KILLS, 5, &"ranked"), StatSheet.new())).is_true()


func test_every_camo_shipped_at_m16_counts_against_people_at_its_m8_threshold() -> void:
	# Settled at Start M16: "all of the current ones be for people at the current planned
	# requirements".
	var wanted := {&"horse_woodland": [&"headshots", 25], &"horse_ash": [&"rounds_won", 50],
		&"horse_oxide": [&"horse_hits", 100], &"rifle_walnut": [&"kills", 50],
		&"rifle_tundra": [&"noscopes", 10], &"rifle_brass": [&"matches_won", 25]}
	for camo in CamoLibrary.all():
		if camo.is_starter() or camo.is_tourney() or camo.is_road() or camo.is_grand():
			continue
		assert_bool(wanted.has(camo.id)).override_failure_message("%s is new" % camo.id).is_true()
		assert_str(String(camo.unlock_bucket)).is_equal(String(StatSheet.PEOPLE))
		assert_str(String(camo.unlock_stat)).is_equal(String(wanted[camo.id][0]))
		assert_int(camo.unlock_at).is_equal(int(wanted[camo.id][1]))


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
	# docs/UI_FLOW.md §4.5's form: "Woodland · 12/25 headshots".
	assert_str(text).is_equal("7/50 kills vs people")
	assert_str(_rules.requirement_of(_camo(StatSheet.DEATHS, 3, StatSheet.PRACTICE), StatSheet.new())) \
		.is_equal("0/3 deaths in practice")
	# And an owned one asks for nothing, which is what the armory tests for.
	assert_str(_rules.requirement_of(_camo(StatSheet.KILLS, 1), sheet)).is_empty()


func test_every_shipped_criterion_names_a_real_counter() -> void:
	# The criteria are authored now and read later. A typo that nobody notices
	# until unlocks are turned on is a camo that silently fails open.
	for camo in CamoLibrary.all():
		if camo.is_starter():
			continue
		if camo.is_tourney():
			# Won in a grade (M20), not counted: the grade is what has to be real.
			assert_bool(TourneyConfig.GRADES.has(camo.unlock_tourney)).is_true()
			continue
		if camo.is_road():
			# Ridden to the capital on a grade (M22).
			assert_bool(RoadConfig.GRADES.has(camo.unlock_road)).is_true()
			continue
		if camo.is_grand():
			# A Grand Tourney won (M27): owned once its record has a win, and not before.
			var won := StatSheet.new()
			GrandRecord.note_entered(won, "m-0000000001")
			GrandRecord.note_finish(won, "m-0000000001", 1)
			assert_bool(_rules.owns(camo, StatSheet.new())).is_false()
			assert_bool(_rules.owns(camo, won)).is_true()
			continue
		assert_bool(StatSheet.KEYS.has(camo.unlock_stat)).override_failure_message(
			"%s wants %s, which is not a counter" % [camo.id, camo.unlock_stat]).is_true()
		assert_int(camo.unlock_at).is_greater(0)


func test_a_tourney_camo_is_won_in_its_grade_and_counts_in_practice() -> void:
	# M20 (decided at Start M20): a horse and a rifle for winning each grade, at any size.
	_rules.all_unlocked = false
	var grades := {}
	for camo in CamoLibrary.all():
		if not camo.is_tourney():
			continue
		assert_str(String(camo.unlock_bucket)).is_equal(String(StatSheet.PRACTICE))
		assert_bool(camo.is_starter()).is_false()
		var slots: Array = grades.get(camo.unlock_tourney, [])
		slots.append(camo.slot)
		grades[camo.unlock_tourney] = slots
		var sheet := StatSheet.new()
		assert_bool(_rules.owns(camo, sheet)).is_false()
		assert_str(_rules.requirement_of(camo, sheet)).starts_with("Win a ")
		TourneyRecord.note_finish(sheet, 4, camo.unlock_tourney, 2)
		assert_bool(_rules.owns(camo, sheet)).is_false()
		TourneyRecord.note_finish(sheet, 32, camo.unlock_tourney, 1)
		assert_bool(_rules.owns(camo, sheet)).is_true()
	assert_int(grades.size()).is_equal(TourneyConfig.GRADES.size())
	for grade: StringName in grades:
		assert_array(grades[grade]).contains_exactly_in_any_order(
			[CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE])
