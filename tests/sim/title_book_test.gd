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
