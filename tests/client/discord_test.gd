extends GdUnitTestSuite
## Discord Rich Presence (v0.13.6): the strings it publishes. They go to the player's friends
## list, so what is in them - and what is deliberately kept out - is worth pinning down. The
## native side is tools/discord_check.sh's; these are the pure parts that decide what gets sent.
## Mirrors nOSS's tests/game/ui/discord_test.gd.


func test_the_mode_line_names_the_kind_and_the_team_size() -> void:
	assert_str(Discord._mode_line("online", 2, "")).is_equal("Online 2v2")
	assert_str(Discord._mode_line("splitscreen", 1, "")).is_equal("Splitscreen 1v1")
	assert_str(Discord._mode_line("practice", 1, "Knight bots")).is_equal("Practice 1v1 · Knight bots")
	# A knight is named (M19): one shipped with the game, never a person.
	assert_str(Discord._mode_line("duel", 1, Discord.versus(PackedStringArray(["Ser N0sc0pe"])),
		"Storm, night")).is_equal("Duel 1v1 vs Ser N0sc0pe · Storm, night")
	assert_str(Discord.versus(PackedStringArray(["A", "B"]))).is_equal("vs 2 knights")


## Every bot the lobby and --bot offer reads as a name, not as a key or a fallback.
func test_every_bot_has_a_name() -> void:
	for key: String in BotDifficulty.KEYS:
		assert_bool(Discord.BOT_NAMES.has(key)).override_failure_message(
			"no status name for bot '%s'" % key).is_true()


func test_a_round_shows_the_score_with_this_side_first() -> void:
	assert_str(Discord._score_line(RoundFlow.PHASE_CHARGE, 3, 2, 1, false, true, false)) \
		.is_equal("Round 3 · 2–1")
	assert_str(Discord._score_line(RoundFlow.PHASE_TURN, 2, 0, 1, false, true, false)) \
		.is_equal("Round 2 · 0–1")


func test_forming_up_has_no_score_yet() -> void:
	assert_str(Discord._score_line(RoundFlow.PHASE_FORMING, 1, 0, 0, false, true, false)) \
		.is_equal("Forming up")


func test_the_end_says_who_took_it() -> void:
	assert_str(Discord._score_line(RoundFlow.PHASE_MATCH_END, 5, 3, 1, true, true, true)) \
		.is_equal("Won 3–1")
	assert_str(Discord._score_line(RoundFlow.PHASE_MATCH_END, 4, 1, 3, true, true, false)) \
		.is_equal("Lost 1–3")
	# Decided a moment before the timeline says match end: still over.
	assert_str(Discord._score_line(RoundFlow.PHASE_ROUND_END, 5, 3, 2, true, true, true)) \
		.is_equal("Won 3–2")


## Nobody seated at this machine claims neither a win nor a loss.
func test_a_spectator_sees_the_result_without_a_side() -> void:
	assert_str(Discord._score_line(RoundFlow.PHASE_MATCH_END, 4, 3, 0, true, false, false)) \
		.is_equal("Match over · 3–0")


## One player alone is not a party: Discord would render a pointless "1 of 2".
func test_one_player_is_not_a_party() -> void:
	assert_dict(Discord._party(false, 1, 2)).is_empty()
	assert_dict(Discord._party(true, 1, 4)).is_empty()
	assert_dict(Discord._party(true, 0, 4)).is_empty()


func test_a_shared_screen_and_an_online_match_are_told_apart() -> void:
	var local := Discord._party(false, 2, 2)
	assert_str(String(local.get("party_id", ""))).is_equal("qsj-local")
	assert_int(int(local.get("party_size", 0))).is_equal(2)
	assert_int(int(local.get("party_max", 0))).is_equal(2)
	var online := Discord._party(true, 3, 4)
	assert_str(String(online.get("party_id", ""))).is_equal("qsj-online")
	assert_int(int(online.get("party_size", 0))).is_equal(3)
	assert_int(int(online.get("party_max", 0))).is_equal(4)
	# Never "5 of 4", however the count came out.
	assert_int(int(Discord._party(true, 5, 4).get("party_max", 0))).is_equal(5)


## The suite runs in its own scene, which is neither the boot screen nor an arena: a harness,
## so the status comes down rather than describing something that is not happening.
func test_a_harness_scene_describes_nothing() -> void:
	assert_dict(Discord._describe()).is_empty()


## A headless run has no player to speak for, so it never starts. The suite itself runs
## headless, which is what makes this checkable.
func test_a_headless_run_publishes_nothing() -> void:
	assert_str(DisplayServer.get_name()).is_equal("headless")
	assert_bool(Discord._running).is_false()


## The application id is the one the Developer Portal issued, not nOSS's.
func test_the_application_is_this_games() -> void:
	assert_int(Discord.APP_ID).is_equal(1570486206884483202)
	assert_str(Discord.LOGO).is_equal("logo")
