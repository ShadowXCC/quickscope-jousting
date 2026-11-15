extends GdUnitTestSuite
## Riding styles (M19): how a bot rides and when it shoots, never how well it aims.
##
## [b]The claim worth defending is the boundary.[/b] A style that touched an aim column would make
## a Champion Rusher a different tier from a Champion Marksman, and "accuracy is the tier's" would
## be a comment rather than a fact. So every column of [BotDifficulty] a style may not write is
## enumerated here and pinned to the tier's, for every tier and every style.


func _plain(tier: BotDifficulty.Tier) -> BotDifficulty:
	return BotDifficulty.of(BotDifficulty.Kind.DUEL, tier)


func _styled(tier: BotDifficulty.Tier, style: int) -> BotDifficulty:
	return BotStyle.apply(_plain(tier), style)


## Every exported number and flag on a bot.
func _columns() -> Array[String]:
	var out: Array[String] = []
	for prop: Dictionary in BotDifficulty.new().get_property_list():
		if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		if int(prop.type) in [TYPE_FLOAT, TYPE_INT, TYPE_BOOL]:
			out.append(String(prop.name))
	return out


func test_a_style_never_touches_a_column_that_is_not_its_own() -> void:
	var columns := _columns()
	# The aim columns are certainly in the list, or this test would be checking nothing.
	for aim: String in ["reaction_ms", "aim_rate_deg", "aim_error_deg", "lead_error_m",
			"window_bias_ms", "window_error_ms", "head_from_m", "max_pass_m"]:
		assert_bool(columns.has(aim)).override_failure_message(aim).is_true()
	for tier: BotDifficulty.Tier in BotDifficulty.ORDER:
		var plain := _plain(tier)
		for style: int in BotStyle.PICKS:
			var styled := _styled(tier, style)
			for column: String in columns:
				if BotStyle.COLUMNS.has(column):
					continue
				assert_that(styled.get(column)).override_failure_message(
					"%s %s changed %s" % [BotDifficulty.tier_name(tier), BotStyle.name_of(style),
						column]).is_equal(plain.get(column))


func test_plain_is_todays_bot() -> void:
	for tier: BotDifficulty.Tier in BotDifficulty.ORDER:
		var plain := _plain(tier)
		var styled := _styled(tier, BotStyle.Style.PLAIN)
		for column: String in _columns():
			assert_that(styled.get(column)).is_equal(plain.get(column))
		assert_float(plain.cruise_throttle).is_equal(0.0)
		assert_float(plain.throttle_swing).is_equal(0.6)
		assert_bool(plain.holds_for_turn).is_false()
		assert_bool(plain.weaves_scoped).is_false()


func test_each_style_rides_like_itself() -> void:
	for tier: BotDifficulty.Tier in BotDifficulty.ORDER:
		var plain := _plain(tier)
		var rusher := _styled(tier, BotStyle.Style.RUSHER)
		var marksman := _styled(tier, BotStyle.Style.MARKSMAN)
		var ambusher := _styled(tier, BotStyle.Style.AMBUSHER)
		var weaver := _styled(tier, BotStyle.Style.WEAVER)
		# The rusher sprints and shoots close; the marksman brakes and shoots far.
		assert_float(rusher.cruise_throttle).is_greater(0.5)
		assert_float(rusher.engage_range_m).is_less(plain.engage_range_m)
		assert_float(marksman.engage_range_m).is_greater_equal(500.0)
		assert_float(marksman.steady_skill).is_greater(plain.steady_skill)
		assert_float(marksman.cruise_throttle).is_less(0.0)
		# The ambusher waits for the turn; the weaver swings wide and fast, scope up or not.
		assert_bool(ambusher.holds_for_turn).is_true()
		assert_float(weaver.weave_far - weaver.weave_near).is_greater(
			(plain.weave_far - plain.weave_near) * 1.5)
		assert_float(weaver.weave_period).is_less(plain.weave_period)
		assert_bool(weaver.weaves_scoped).is_true()
		# A second's habit (2v2): a rusher's plate comes up early, a marksman's glass stays up.
		assert_float(rusher.screen_from_m()).is_greater(plain.screen_from_m())
		assert_float(marksman.screen_from_m()).is_less(plain.screen_from_m())


func test_a_style_has_a_name_both_ways() -> void:
	for style: int in BotStyle.PICKS:
		assert_int(BotStyle.from_name(BotStyle.name_of(style))).is_equal(style)
	assert_int(BotStyle.from_name("berserker")).is_equal(-1)


# --- The ladder (M19: six tiers) ---

func test_the_derived_tiers_sit_between_their_neighbours() -> void:
	for pair: Array in [[BotDifficulty.Tier.SQUIRE, BotDifficulty.Tier.HEDGE_KNIGHT,
			BotDifficulty.Tier.KNIGHT], [BotDifficulty.Tier.KNIGHT, BotDifficulty.Tier.BANNERET,
			BotDifficulty.Tier.CHAMPION]]:
		var lo := BotDifficulty.columns_of(pair[0])
		var mid := BotDifficulty.columns_of(pair[1])
		var hi := BotDifficulty.columns_of(pair[2])
		for column: String in BotDifficulty.COLUMNS:
			var a := float(lo[column])
			var b := float(hi[column])
			assert_float(float(mid[column])).override_failure_message(
				"%s %s" % [BotDifficulty.tier_name(pair[1]), column]).is_between(minf(a, b), maxf(a, b))
	# Geometric for a time, so the hedge knight's reaction is nearer the knight than the average.
	assert_float(float(BotDifficulty.columns_of(BotDifficulty.Tier.HEDGE_KNIGHT).reaction_ms)) \
		.is_equal_approx(sqrt(520.0 * 320.0), 0.001)


func test_the_three_written_in_m7_keep_their_numbers() -> void:
	var knight := _plain(BotDifficulty.Tier.KNIGHT)
	assert_float(knight.reaction_ms).is_equal(320.0)
	assert_float(knight.engage_range_m).is_equal(310.0)
	assert_float(knight.window_bias_ms).is_equal(52.0)
	assert_float(_plain(BotDifficulty.Tier.SQUIRE).engage_range_m).is_equal(185.0)
	assert_float(_plain(BotDifficulty.Tier.CHAMPION).head_from_m).is_equal(320.0)
	# And their enum values, which seed the aim wander (see BotDifficulty.Tier).
	assert_int(BotDifficulty.Tier.SQUIRE).is_equal(0)
	assert_int(BotDifficulty.Tier.KNIGHT).is_equal(1)
	assert_int(BotDifficulty.Tier.CHAMPION).is_equal(2)


func test_a_page_fires_only_on_the_close_passes_and_never_at_the_head() -> void:
	var page := _plain(BotDifficulty.Tier.PAGE)
	var layout := ArenaLayout.new()
	assert_float(page.head_from_m).is_equal(0.0)
	var passes := 0
	for i in layout.pass_separations.size():
		if layout.separation_for_pass(i) <= page.max_pass_m + 0.5:
			passes += 1
	assert_int(passes).is_equal(3)
	for tier: BotDifficulty.Tier in BotDifficulty.ORDER:
		if tier != BotDifficulty.Tier.PAGE:
			assert_float(_plain(tier).max_pass_m).is_equal(0.0)


func test_the_duel_keys_are_the_ladder() -> void:
	assert_int(BotDifficulty.DUEL_KEYS.size()).is_equal(BotDifficulty.ORDER.size())
	for i in BotDifficulty.ORDER.size():
		assert_str(BotDifficulty.DUEL_KEYS[i]).is_equal(BotDifficulty.tier_name(BotDifficulty.ORDER[i]))
		assert_int(BotDifficulty.rank_of(BotDifficulty.ORDER[i])).is_equal(i)
