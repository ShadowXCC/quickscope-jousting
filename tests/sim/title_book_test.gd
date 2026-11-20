extends GdUnitTestSuite
## The knights' titles (M16): picked from the earned ones, each counting in its own column, the
## words in lines.json.


func test_every_title_has_words_in_lines_json() -> void:
	for id in TitleBook.ids():
		var text := Lines.line("knight_titles", String(id), "")
		assert_str(text).override_failure_message("%s has no line in lines.json" % id).is_not_empty()
		assert_str(TitleBook.text(id)).is_equal(text)


func test_every_id_is_unique_and_every_criterion_is_real() -> void:
	var seen := {}
	for entry: Dictionary in TitleBook.TITLES:
		assert_bool(seen.has(entry.id)).is_false()
		seen[entry.id] = true
		if entry.id == TitleBook.STARTER:
			continue
		if entry.has("tourney"):
			# The tourney's (M20): a count off the tourney record, held by tourney_test.
			assert_array(["entered", "won", "feat"]).contains([String(entry.tourney)])
			assert_int(int(entry.at)).is_greater(0)
			continue
		if entry.has("grand"):
			# The Grand Tourney's (M27): a count off its own record, held by grand_test.
			assert_array(["entered", "won", "second"]).contains([String(entry.grand)])
			assert_int(int(entry.at)).is_greater(0)
			continue
		if entry.has("road"):
			# The Long Road's (M22): a count or a best off the road record, held by purse_test.
			assert_bool(RoadRecord.FEATS.has(String(entry.road)) or entry.road == "towns" \
				or entry.road == "capital").override_failure_message("%s" % entry.id).is_true()
			assert_int(int(entry.at)).is_greater(0)
			continue
		assert_bool(StatSheet.KEYS.has(entry.stat)).override_failure_message("%s" % entry.id).is_true()
		assert_bool(StatSheet.BUCKETS.has(entry.bucket)).override_failure_message("%s" % entry.id).is_true()
		assert_int(int(entry.at)).is_greater(0)


func test_everybody_owns_the_starter_and_nothing_else_on_a_first_run() -> void:
	# Settled at Start M16: a starter title, so the badge is never bare.
	assert_array(TitleBook.earned(StatSheet.new())).is_equal([TitleBook.STARTER])


func test_most_titles_count_against_people_and_some_in_practice() -> void:
	# Settled at Start M16: per title, like camos.
	var people := 0
	var practice := 0
	for entry: Dictionary in TitleBook.TITLES:
		if entry.has("bucket"):
			if entry.bucket == StatSheet.PEOPLE:
				people += 1
			else:
				practice += 1
	assert_int(practice).is_greater(0)
	assert_int(people).is_greater(practice)


func test_a_title_is_earned_at_its_threshold_in_its_own_column() -> void:
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.DEATHS, 500)
	sheet.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.DEATHS, 49)
	assert_bool(TitleBook.owns(&"bots_favourite", sheet)).is_false()
	assert_str(TitleBook.requirement_of(&"bots_favourite", sheet)).is_equal("49/50 deaths in practice")
	sheet.add(StatSheet.PRACTICE, StatSheet.TEAM, StatSheet.DEATHS, 1)
	assert_bool(TitleBook.owns(&"bots_favourite", sheet)).is_true()
	assert_str(TitleBook.requirement_of(&"bots_favourite", sheet)).is_empty()


func test_an_unknown_title_is_neither_owned_nor_listed() -> void:
	assert_bool(TitleBook.has(&"emperor")).is_false()
	assert_bool(TitleBook.owns(&"emperor", StatSheet.new())).is_false()


func test_tourney_titles_come_off_the_tourney_record() -> void:
	var sheet := StatSheet.new()
	assert_bool(TitleBook.owns(&"fair_favourite", sheet)).is_false()
	assert_str(TitleBook.requirement_of(&"fair_favourite", sheet)).is_equal("Win a Village Fair")
	TourneyRecord.note_entered(sheet, 8, &"fair")
	TourneyRecord.note_finish(sheet, 8, &"fair", 1)
	assert_bool(TitleBook.owns(&"fair_favourite", sheet)).is_true()
	assert_bool(TitleBook.owns(&"county_champion", sheet)).is_false()
	assert_str(TitleBook.requirement_of(&"tourney_tryhard", sheet)).is_equal("1/10 tourneys entered")
	for i in 9:
		TourneyRecord.note_entered(sheet, 4, &"kings")
	assert_bool(TitleBook.owns(&"tourney_tryhard", sheet)).is_true()
	# Whoever held Tryhard under the old rule keeps it.
	var old := StatSheet.new()
	old.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.MATCHES_WON, 10)
	assert_bool(TitleBook.held_tryhard_before(old)).is_true()
	assert_bool(TitleBook.owns(&"tourney_tryhard", old)).is_false()
	TourneyRecord.note_feat(old, "tryhard_kept")
	assert_bool(TitleBook.owns(&"tourney_tryhard", old)).is_true()
	# And the record survives the file.
	var back := StatSheet.from_dict(JSON.parse_string(JSON.stringify(sheet.to_dict())))
	assert_int(TourneyRecord.entered(back)).is_equal(10)
	assert_int(TourneyRecord.won(back, 0, &"fair")).is_equal(1)
	assert_int(TourneyRecord.best(back, 8, &"fair")).is_equal(1)
	assert_array(Array(TourneyRecord.cups(back))).is_equal(["8/fair"])
