extends GdUnitTestSuite
## The field (M19): 128 knights, the same on every install.
##
## [b]The claim worth defending is the first one[/b]: the committed file is exactly what the
## generator makes from the numbers in this repository, so "the same on every install" is a fact
## about bytes rather than a hope. Then the shape decided at Start M19 - an even spread, four styles
## dealt evenly, no two names or devices alike - and the draw.


func test_the_roster_regenerates_byte_for_byte() -> void:
	var made := RosterMaker.text(RosterMaker.build(Lines.data().get("knights", {}),
		RosterMaker.camo_ids(CamoDefinition.Slot.HORSE), RosterMaker.camo_ids(CamoDefinition.Slot.RIFLE),
		RosterMaker.tourney_camo_ids(CamoDefinition.Slot.HORSE),
		RosterMaker.tourney_camo_ids(CamoDefinition.Slot.RIFLE)))
	assert_str(FileAccess.get_file_as_string(Roster.FILE)).override_failure_message(
		"resources/knights/roster.json is not what tools/gen_roster.gd makes: regenerate it").is_equal(made)


func test_there_are_128_and_every_one_loads() -> void:
	assert_int(Roster.all().size()).is_equal(Roster.SIZE)
	for i in Roster.SIZE:
		assert_bool(Roster.has(Roster.id_for(i))).override_failure_message(
			"%s is missing" % Roster.id_for(i)).is_true()


func test_the_spread_is_even_and_every_tier_has_every_style() -> void:
	for tier: BotDifficulty.Tier in BotDifficulty.ORDER:
		var n := Roster.matching(tier).size()
		assert_int(n).override_failure_message("%s has %d" % [BotDifficulty.tier_name(tier), n]) \
			.is_between(21, 22)
		for style: BotStyle.Style in BotStyle.PICKS:
			assert_int(Roster.matching(tier, style).size()).override_failure_message(
				"%s %s" % [BotDifficulty.tier_name(tier), BotStyle.name_of(style)]).is_greater_equal(4)
	# The biggest King's Joust (M20) needs 63 knights from Knight up, with none twice.
	var top := 0
	for tier: BotDifficulty.Tier in [BotDifficulty.Tier.KNIGHT, BotDifficulty.Tier.BANNERET,
			BotDifficulty.Tier.CHAMPION]:
		top += Roster.matching(tier).size()
	assert_int(top).is_greater_equal(63)


func test_no_two_knights_share_a_name_or_a_device() -> void:
	var names := {}
	var devices := {}
	for k: Knight in Roster.all():
		assert_bool(names.has(k.full_name())).override_failure_message(k.full_name()).is_false()
		assert_bool(devices.has(k.device)).override_failure_message(k.full_name()).is_false()
		assert_bool(Heraldry.is_valid(k.device)).is_true()
		assert_int(Heraldry.charge_of(k.device)).is_greater(0)
		assert_bool(Profile.HONORIFICS.has(k.honorific)).is_true()
		assert_bool(CamoLibrary.has(k.horse)).override_failure_message(String(k.horse)).is_true()
		assert_bool(CamoLibrary.has(k.rifle)).override_failure_message(String(k.rifle)).is_true()
		names[k.full_name()] = true
		devices[k.device] = true


func test_an_id_is_a_shape_check() -> void:
	assert_bool(Roster.is_id("k042")).is_true()
	assert_bool(Roster.is_id("k127")).is_true()
	for not_one: String in ["knight", "k42", "k0420", "K042", "kxyz", "", "page", "mobile"]:
		assert_bool(Roster.is_id(not_one)).override_failure_message(not_one).is_false()
	# No tier key looks like a knight, so a chair's key is one or the other.
	for key: String in BotDifficulty.KEYS:
		assert_bool(Roster.is_id(key)).is_false()


func test_a_knight_rides_as_its_tier_and_style() -> void:
	var k := Roster.all()[0]
	var bot := BotDifficulty.from_key(k.id)
	assert_object(bot).is_not_null()
	assert_int(bot.tier).is_equal(k.tier)
	assert_int(bot.style).is_equal(k.style)
	assert_str(bot.key()).is_equal(k.id)
	assert_bool(bot.fires()).is_true()
	assert_str(bot.describe()).is_equal(k.short_name())


func test_the_rules_carry_a_knight_by_id() -> void:
	var k := Roster.all()[5]
	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 2, k.id)
	rules.chair_bots[2] = Roster.all()[6].id
	rules.chair_bots[3] = "knight"
	rules.bot_style = "random"
	var back := MatchRules.from_dict(rules.to_dict())
	assert_str(back.bot_key).is_equal(k.id)
	assert_str(String(back.chair_bots[2])).is_equal(Roster.all()[6].id)
	assert_str(String(back.chair_bots[3])).is_equal("knight")
	assert_str(back.bot_style).is_equal("random")
	assert_object(back.knight_for(2)).is_same(Roster.all()[6])
	assert_object(back.knight_for(3)).is_null()
	# Unset, the style stays off the wire, so a dictionary from before M19 reads the same.
	assert_bool(MatchRules.new().to_dict().has("style")).is_false()


func test_the_draw_fits_the_ask_and_does_not_repeat() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	Roster.last_drawn = ""
	var last := ""
	for i in 40:
		var k := Roster.draw(BotDifficulty.Tier.BANNERET, BotStyle.Style.WEAVER, rng)
		assert_int(k.tier).is_equal(BotDifficulty.Tier.BANNERET)
		assert_int(k.style).is_equal(BotStyle.Style.WEAVER)
		assert_str(k.id).override_failure_message("drawn twice running").is_not_equal(last)
		last = k.id
	var any := Roster.draw(BotDifficulty.Tier.PAGE, -1, rng, Callable(), [])
	assert_int(any.tier).is_equal(BotDifficulty.Tier.PAGE)


func test_the_draw_favours_knights_not_yet_met() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pool := Roster.matching(BotDifficulty.Tier.KNIGHT)
	var met_ids := {}
	for i in pool.size() / 2:
		met_ids[pool[i].id] = true
	var met := func(id: String) -> bool: return met_ids.has(id)
	var unmet_draws := 0
	for i in 600:
		Roster.last_drawn = ""
		if not met_ids.has(Roster.draw(BotDifficulty.Tier.KNIGHT, -1, rng, met).id):
			unmet_draws += 1
	# Half the pool, three times the weight: three in four draws, give or take.
	assert_int(unmet_draws).is_between(400, 500)


func test_the_draw_avoids_the_chairs_already_taken() -> void:
	var rng := RandomNumberGenerator.new()
	var pool := Roster.matching(BotDifficulty.Tier.CHAMPION, BotStyle.Style.RUSHER)
	var taken := pool.slice(0, pool.size() - 1).map(func(k: Knight) -> String: return k.id)
	Roster.last_drawn = ""
	assert_str(Roster.draw(BotDifficulty.Tier.CHAMPION, BotStyle.Style.RUSHER, rng, Callable(),
		taken).id).is_equal(pool[pool.size() - 1].id)


func test_a_knight_wears_its_own_camo() -> void:
	var k := Roster.all()[3]
	var worn := k.loadout()
	assert_str(String(worn.horse)).is_equal(String(k.horse))
	assert_str(String(worn.rifle)).is_equal(String(k.rifle))


func test_a_device_packs_and_unpacks() -> void:
	var d := Heraldry.pack(5, 9, 2, 3)
	assert_int(Heraldry.field_of(d)).is_equal(5)
	assert_int(Heraldry.charge_of(d)).is_equal(9)
	assert_int(Heraldry.tone_of(d)).is_equal(2)
	assert_int(Heraldry.placement_of(d)).is_equal(3)
	assert_str(Heraldry.describe(d)).is_equal("Quarterly, a crosshair in base")
	assert_str(Heraldry.describe(Heraldry.pack(0, 4, 0, 0))).is_equal("Plain, a crescent")
	assert_bool(Heraldry.is_valid(Heraldry.NONE)).is_false()


func test_the_record_counts_a_match_once_each_way() -> void:
	var a := RailsPath.LANE_A
	var b := RailsPath.LANE_B
	assert_array(StatsTracker.knight_fields(a, b, a)).is_equal(["met", "beaten"])
	assert_array(StatsTracker.knight_fields(a, b, b)).is_equal(["met", "lost"])
	assert_array(StatsTracker.knight_fields(a, a, a)).is_equal(["with"])
	assert_array(StatsTracker.knight_fields(a, b, -1)).is_equal(["met"])


func test_champions_wear_the_tourneys_camos_and_nobody_else_does() -> void:
	# M20 (decided at planning): the tourney's camos go on Champions only.
	for k: Knight in Roster.all():
		var horse := CamoLibrary.by_id(k.horse)
		var rifle := CamoLibrary.by_id(k.rifle)
		assert_object(horse).is_not_null()
		assert_object(rifle).is_not_null()
		var champion := k.tier == BotDifficulty.Tier.CHAMPION
		assert_bool(horse.is_tourney()).override_failure_message(k.id).is_equal(champion)
		assert_bool(rifle.is_tourney()).override_failure_message(k.id).is_equal(champion)
