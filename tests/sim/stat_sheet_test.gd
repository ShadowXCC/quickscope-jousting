extends GdUnitTestSuite
## The record's arithmetic (M8).
##
## [b]The claim worth defending is that a number can only be counted once.[/b]
## Every other property of a stat sheet is cosmetic: a mislabelled column is a
## typo, but a counter that can be double-added, or a combined total that drifts
## from its parts, is a lifetime record that is quietly wrong - and nobody can
## ever tell, because there is nothing to compare it against. So the tests here
## are about the shape: combined is derived rather than stored, the two buckets
## never leak into each other, and a file that has been edited by hand cannot
## inject a counter the game does not have.

func test_a_new_sheet_is_dense_and_empty() -> void:
	var sheet := StatSheet.new()
	assert_bool(sheet.is_empty()).is_true()
	for bucket: StringName in StatSheet.BUCKETS:
		for split: StringName in StatSheet.SPLITS:
			for key: StringName in StatSheet.KEYS:
				assert_int(sheet.value(bucket, split, key)).is_equal(0)


func test_combined_is_the_sum_of_the_splits_and_is_not_stored() -> void:
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 4)
	sheet.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.KILLS, 3)
	assert_int(sheet.value(StatSheet.PEOPLE, StatSheet.COMBINED, StatSheet.KILLS)).is_equal(7)
	# And the file holds the two parts only, so it cannot disagree with itself.
	var stored: Dictionary = sheet.to_dict()[String(StatSheet.PEOPLE)]
	assert_bool(stored.has(String(StatSheet.COMBINED))).is_false()


func test_the_buckets_do_not_leak() -> void:
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.KILLS, 9)
	assert_int(sheet.value(StatSheet.PEOPLE, StatSheet.COMBINED, StatSheet.KILLS)).is_equal(0)
	assert_int(sheet.value(StatSheet.PRACTICE, StatSheet.COMBINED, StatSheet.KILLS)).is_equal(9)
	# What a player means by "ever": both buckets.
	assert_int(sheet.lifetime(StatSheet.KILLS)).is_equal(9)


func test_a_match_is_split_by_how_many_ride_a_horse() -> void:
	assert_str(String(StatSheet.split_for(1))).is_equal(String(StatSheet.DUEL))
	assert_str(String(StatSheet.split_for(2))).is_equal(String(StatSheet.TEAM))


func test_merge_adds_rather_than_replaces() -> void:
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 2)
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 3)
	ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.DEATHS, 1)
	sheet.merge(ledger)
	assert_int(sheet.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS)).is_equal(5)
	assert_int(sheet.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.DEATHS)).is_equal(1)
	# Merging the same ledger twice is what double-counting looks like, which is
	# why StatsTracker clears a ledger the moment it commits it. This pins the
	# behaviour merge() actually has, so that rule stays necessary and visible.
	sheet.merge(ledger)
	assert_int(sheet.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS)).is_equal(8)


func test_a_round_trip_through_json_keeps_every_counter() -> void:
	var sheet := StatSheet.new()
	var n := 1
	for bucket: StringName in StatSheet.BUCKETS:
		for split: StringName in StatSheet.SPLITS:
			for key: StringName in StatSheet.KEYS:
				sheet.add(bucket, split, key, n)
				n += 1
	# Through actual JSON text, not just the dictionary: the file is what has to
	# survive, and JSON turns every key into a String and every int into a float
	# on the way back.
	var text := JSON.stringify(sheet.to_dict())
	var back := StatSheet.from_dict(JSON.parse_string(text) as Dictionary)
	for bucket: StringName in StatSheet.BUCKETS:
		for split: StringName in StatSheet.SPLITS:
			for key: StringName in StatSheet.KEYS:
				assert_int(back.value(bucket, split, key)) \
					.is_equal(sheet.value(bucket, split, key))


func test_a_hand_edited_file_cannot_inject_a_counter() -> void:
	var back := StatSheet.from_dict({
		"people": {"1v1": {"kills": 5, "trickshots": 99}, "4v4": {"kills": 1000}},
		"cheating": {"1v1": {"kills": 1000}},
	})
	assert_int(back.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS)).is_equal(5)
	# The invented counter, the invented split and the invented bucket all go
	# nowhere - including out of the lifetime total, which is what anybody adding
	# a column by hand would be hoping to move.
	assert_int(back.lifetime(StatSheet.KILLS)).is_equal(5)


func test_a_negative_count_is_clamped_away() -> void:
	var back := StatSheet.from_dict({"people": {"1v1": {"deaths": -50, "kills": 3}}})
	assert_int(back.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.DEATHS)).is_equal(0)
	assert_int(back.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS)).is_equal(3)


func test_every_counter_has_a_label() -> void:
	# The armory builds its table from KEYS and looks the text up here, so a
	# counter added without a label would show as its own identifier.
	for key: StringName in StatSheet.KEYS:
		assert_str(StatSheet.label_of(key)).is_not_equal(String(key))
		assert_str(StatSheet.label_of(key)).is_not_empty()


func test_docs_designs_nine_counters_are_all_present() -> void:
	# docs/DESIGN.md's Progression section names exactly these. Pinned, because
	# the armory's table and every unlock criterion are written against them.
	for key: StringName in [&"kills", &"deaths", &"headshots", &"noscopes",
			&"shields_broken", &"horse_hits", &"rounds_won", &"matches_won",
			&"matches_played"]:
		assert_bool(StatSheet.KEYS.has(key)).is_true()
	assert_int(StatSheet.KEYS.size()).is_equal(9)
