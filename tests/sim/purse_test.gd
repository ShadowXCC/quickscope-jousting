extends GdUnitTestSuite
## The Long Road's purse as data (M22, docs/DESIGN.md "The purse" and "Settled at Start M22"): kits,
## the pack across a fall-back and an old save, shops and events reproducible from a code, the house
## keeping its edge, the dealer refusing a last life, perks, Bribe, and a knight joining a 1v1 run.

const ALL_UNLOCKS := ["kit_marksman", "remount", "great_helm", "glass_cannon", "kit_pilgrim",
	"heavy_plate", "courser", "long_glass", "blood_money", "kit_gambler", "legendary", "kit_pauper"]


func _config(teams := 1, grade: StringName = &"drover") -> RoadConfig:
	var c := RoadConfig.new()
	c.teams = teams
	c.grade = grade
	return c


func _run(seed_value := 4242, teams := 1, kit: StringName = RoadUnlocks.PLAIN, pool: Array = []) -> RoadRun:
	return RoadRun.start(Road.roll(_config(teams), seed_value), kit, pool)


# --- Kits and the code ---

func test_kits_set_off_as_decided() -> void:
	var plain := _run()
	assert_int(plain.lives).is_equal(3)
	assert_int(plain.pack.purse(0)).is_equal(RoadPurse.START)
	var marksman := _run(1, 1, RoadUnlocks.MARKSMAN)
	assert_bool(marksman.pack.has_gear(RoadPack.PRIMARY, Gear.STEADY)).is_true()
	var pilgrim := _run(1, 1, RoadUnlocks.PILGRIM)
	assert_int(pilgrim.lives).is_equal(4)
	assert_int(pilgrim.cap).is_equal(10)
	assert_float(pilgrim.pack.crown_scale()).is_equal_approx(0.75, 0.001)
	var gambler := _run(1, 1, RoadUnlocks.GAMBLER)
	assert_int(gambler.lives).is_equal(2)
	assert_int(gambler.pack.purse(0)).is_equal(150)
	assert_bool(gambler.pack.trinkets.has(String(RoadGoods.LOADED_DIE))).is_true()
	var pauper := _run(1, 1, RoadUnlocks.PAUPER, ALL_UNLOCKS)
	assert_bool(pauper.sells(Gear.STEADY)).is_false()
	assert_bool(pauper.sells(RoadGoods.MEND)).is_true()
	assert_float(pauper.pack.crown_scale()).is_equal_approx(1.5, 0.001)


func test_the_code_does_not_carry_the_kit() -> void:
	var c := _config()
	c.kit = RoadUnlocks.GAMBLER
	var code := RoadCode.encode(c, 777)
	c.kit = RoadUnlocks.PLAIN
	assert_str(RoadCode.encode(c, 777)).is_equal(code)
	var back := RoadCode.decode(code)
	assert_str(String((back[0] as RoadConfig).kit)).is_equal("plain")


func test_unlocks_come_off_the_record() -> void:
	var sheet := StatSheet.new()
	assert_array(RoadUnlocks.kits_for(sheet)).is_equal([RoadUnlocks.PLAIN])
	RoadRecord.note_finish(sheet, &"drover", 1, false, 50)
	assert_bool(RoadUnlocks.kits_for(sheet).has(RoadUnlocks.MARKSMAN)).is_true()
	assert_bool(RoadUnlocks.has(sheet, &"great_helm")).is_false()
	RoadRecord.note_feat(sheet, "gates")
	assert_bool(RoadUnlocks.has(sheet, &"great_helm")).is_true()
	RoadRecord.note_feat(sheet, "hoh", 2)
	RoadRecord.note_feat(sheet, "hoh", 1)
	assert_int(RoadRecord.feat(sheet, "hoh")).is_equal(2)
	# The feats survive a hand-edited file, and the grades' sums ignore them.
	var back := RoadRecord.cleaned(JSON.parse_string(JSON.stringify(sheet.road)))
	assert_int(int((back["feats"] as Dictionary).get("gates", 0))).is_equal(1)
	assert_int(RoadRecord.runs(sheet)).is_equal(0)
	# A locked piece is not in a run's pool until the record says so.
	var run := _run()
	assert_bool(run.sells(Gear.GREAT_HELM)).is_false()
	assert_bool(_run(4242, 1, RoadUnlocks.PLAIN, ["great_helm"]).sells(Gear.GREAT_HELM)).is_true()


# --- The pack ---

func test_buying_pays_and_owns_and_a_fall_back_puts_it_back() -> void:
	var run := _run()
	run.pack.purses[0] = 1000
	var key := "town.0.smith"
	var stock := run.stock(key, RoadGoods.SMITH)
	assert_int(stock.size()).is_equal(4)
	var gear: StringName = &""
	for id: StringName in stock:
		if RoadGoods.kind_of(id) == RoadGoods.GEAR:
			gear = id
			break
	if gear == &"":
		gear = stock[0]
	var cost := run.price_at(key, gear, false)
	run.arrive_town()
	assert_bool(run.buy(key, gear, 0)).is_true()
	assert_int(run.pack.purse(0)).is_equal(1000 - cost)
	assert_bool(run.pack.owns(gear)).is_true()
	assert_bool(run.buy(key, gear, 0)).is_false()
	# Out of lives: the fall-back is to the town as reached, before the purchase.
	run.lives = 0
	run.fall_back()
	assert_int(run.pack.purse(0)).is_equal(1000)
	assert_bool(run.pack.owns(gear)).is_false()


func test_a_version_one_save_reads_on_with_plains_purse() -> void:
	var run := _run()
	var d := run.to_dict()
	d["version"] = 1
	d.erase("pack")
	var back := RoadRun.from_dict(JSON.parse_string(JSON.stringify(d)))
	assert_object(back).is_not_null()
	assert_int(back.pack.purse(0)).is_equal(RoadPurse.START)
	assert_str(String(back.pack.kit)).is_equal("plain")
	# And a version 2 run saves and reads back to the same digest.
	run.pack.give(RoadGoods.MEND)
	run.pack.give(Gear.STEADY, RoadPack.PRIMARY)
	var again := RoadRun.from_dict(JSON.parse_string(JSON.stringify(run.to_dict())))
	assert_str(again.digest()).is_equal(run.digest())


func test_items_fire_at_the_map_unless_held() -> void:
	var run := _run()
	run.wounds[RoadRun.PRIMARY] = 1
	run.horse = 2
	run.lives = 2
	run.pack.give(RoadGoods.MEND)
	run.pack.give(RoadGoods.FARRIER)
	run.pack.give(RoadGoods.EXTRA_LIFE)
	run.pack.toggle_hold(RoadGoods.FARRIER)
	var said := run.fire_map_items()
	assert_int(said.size()).is_equal(2)
	assert_int(int(run.wounds[RoadRun.PRIMARY])).is_equal(0)
	assert_int(run.horse).is_equal(2)
	assert_int(run.lives).is_equal(3)
	assert_int(run.pack.count(RoadGoods.FARRIER)).is_equal(1)


func test_a_second_wind_saves_the_life_and_blood_money_costs_two() -> void:
	var run := _run()
	run.pack.give(RoadGoods.SECOND_WIND)
	assert_str(run.take_death()).is_equal("second_wind")
	assert_int(run.lives).is_equal(3)
	run.pack.give(RoadGoods.BLOOD_MONEY)
	assert_str(run.take_death()).is_equal("")
	assert_int(run.lives).is_equal(1)


# --- The road's purse, reproducible ---

func test_shops_events_and_dens_are_the_same_from_one_code() -> void:
	var a := _run(9001, 1, RoadUnlocks.PLAIN, ALL_UNLOCKS)
	var b := RoadRun.start(Road.from_code(a.road.code), RoadUnlocks.PLAIN, ALL_UNLOCKS)
	for s in Road.STRETCHES:
		for options: Array in a.road.stretch(s).steps:
			for stop: Road.Stop in options:
				match stop.kind:
					Road.SHOP:
						assert_array(a.stock(stop.key, RoadGoods.NOWHERE)).is_equal(b.stock(stop.key, RoadGoods.NOWHERE))
					Road.EVENT:
						assert_str(String(RoadEvents.event_at(a, stop))).is_equal(String(RoadEvents.event_at(b, stop)))
					Road.DEN:
						assert_str(String(RoadGames.game_at(a, stop.key))).is_equal(String(RoadGames.game_at(b, stop.key)))
		assert_array(a.stock("town.%d.stable" % s, RoadGoods.STABLE)).is_equal(b.stock("town.%d.stable" % s, RoadGoods.STABLE))
	# A reroll is a new roll, and the same new roll on both.
	a.pack.give(RoadGoods.LUCKY_CHARM)
	b.pack.give(RoadGoods.LUCKY_CHARM)
	a.reroll("town.0.smith")
	b.reroll("town.0.smith")
	assert_array(a.stock("town.0.smith", RoadGoods.SMITH)).is_equal(b.stock("town.0.smith", RoadGoods.SMITH))


# --- The house edge, over 10,000 plays ---

func test_crown_and_scope_keeps_a_small_edge() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 1
	var back := 0
	for i in 10000:
		back += RoadGames.crown_scope_return(i % 6, RoadGames.roll_dice(r), 10)
	var edge := 1.0 - float(back) / 100000.0
	assert_float(edge).is_between(0.01, 0.09)


func test_rota_keeps_its_edge_even_on_a_whole_purse() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 2
	var back := 0
	for i in 10000:
		back += RoadGames.rota_return(RoadGames.spin(r), 10)
	assert_float(1.0 - float(back) / 100000.0).is_between(0.0, 0.12)
	var lose_all := 0
	for w in RoadGames.WHEEL.size():
		if RoadGames.wedge_kind(w) == RoadGames.LOSE_ALL:
			lose_all += 1
	assert_int(lose_all).is_equal(1)
	assert_int(RoadGames.WHEEL.size()).is_equal(20)


func test_thimblerig_beats_a_middling_eye_and_cheats_more_for_more() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 3
	var cap := RoadPurse.stake_cap(2)
	var back := 0
	var palmed_low := 0
	var palmed_high := 0
	for i in 10000:
		var stake := (cap + RoadPurse.STAKE_MIN) / 2
		var shuffled := RoadGames.shuffle(r, stake, cap)
		# An eye that picks the right cup six times in ten, and one of the other two otherwise.
		var pick := int(shuffled.end) if r.randf() < 0.6 else (int(shuffled.end) + r.randi_range(1, 2)) % 3
		back += RoadGames.thimblerig_return(shuffled, pick, stake)
		palmed_low += int(bool(RoadGames.shuffle(r, RoadPurse.STAKE_MIN, cap).palmed))
		palmed_high += int(bool(RoadGames.shuffle(r, cap, cap).palmed))
	var staked := 10000 * ((cap + RoadPurse.STAKE_MIN) / 2)
	assert_float(1.0 - float(back) / float(staked)).is_between(0.0, 0.15)
	assert_int(palmed_high).is_greater(palmed_low)


func test_the_reliquary_keeps_a_small_edge() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 4
	for s: int in [0, 3, 6]:
		var price := RoadGames.box_price(s)
		var worth := 0
		for i in 10000:
			worth += RoadGames.box_worth(RoadGames.open_box(r, RoadGames.rarity(r), price, [], ALL_UNLOCKS), s)
		assert_float(1.0 - float(worth) / float(price * 10000)).is_between(0.0, 0.12)


func test_heads_or_headshots_is_fair_and_will_not_take_a_last_life() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var heads := 0
	for i in 10000:
		heads += int(RoadGames.toss(r))
	assert_int(heads).is_between(4850, 5150)
	var run := _run()
	run.lives = 1
	var res := RoadGames.play(run, "1.2.0", RoadGames.HEADS, 0, {"heads": true})
	assert_bool(bool(res.get("refused", false))).is_true()
	assert_int(run.lives).is_equal(1)
	assert_int(RoadGames.plays_left(run, "1.2.0")).is_equal(RoadPurse.PLAYS)
	run.lives = 3
	res = RoadGames.play(run, "1.2.0", RoadGames.HEADS, 0, {"heads": true})
	assert_bool(bool(res.ok)).is_true()
	assert_int(run.lives).is_equal(4 if bool(res.won) else 2)


func test_three_plays_a_visit() -> void:
	var run := _run()
	run.pack.purses[0] = 500
	for i in 3:
		assert_bool(bool(RoadGames.play(run, "0.3.0", RoadGames.CROWN_SCOPE, 0, {"stake": 5}).ok)).is_true()
	assert_bool(bool(RoadGames.play(run, "0.3.0", RoadGames.CROWN_SCOPE, 0, {"stake": 5}).ok)).is_false()


# --- Perks, bribes, a joining knight ---

func test_bosses_carry_perks_and_marked_gives_everyone_one() -> void:
	var run := _run(31337)
	var gate: Road.Stop = (run.road.stretch(0).steps.back() as Array)[0]
	var perks := run.perks_of(gate)
	var count := 0
	for k: Variant in perks:
		count += (perks[k] as Array).size()
	assert_int(count).is_equal(1)
	var capital: Road.Stop = (run.road.stretch(Road.CAPITAL_STRETCH).steps.back() as Array)[0]
	count = 0
	perks = run.perks_of(capital)
	for k: Variant in perks:
		count += (perks[k] as Array).size()
	assert_int(count).is_equal(2)
	var first: Road.Stop = (run.road.stretch(0).steps[0] as Array)[0]
	if not first.is_folk():
		assert_bool(run.perks_of(first).is_empty()).is_true()
		run.pack.give(RoadGoods.MARKED)
		assert_bool(run.perks_of(first).is_empty()).is_false()
	# The rules carry them to the far lane, and the people's gear to the near.
	run.pack.give(Gear.STEADY, RoadPack.PRIMARY)
	var rules := run.rules_for(gate)
	assert_bool(rules.gear_for(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)).has(Gear.STEADY)).is_true()
	assert_bool(rules.gear.has(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY)) \
		or rules.horse_gear.has(RailsPath.LANE_B)).is_true()


func test_a_bribe_waves_a_blocker_through() -> void:
	var run := _run(555)
	var opts := run.options()
	var blocker: Road.Stop = null
	for o: Road.Stop in opts:
		if Road.BLOCKERS.has(o.kind):
			blocker = o
	assert_object(blocker).is_not_null()
	assert_bool(run.can_bribe(blocker)).is_false()
	run.pack.give(RoadGoods.BRIBE)
	run.choose(blocker.option)
	var step_before := run.step
	run.bribe()
	assert_int(run.pack.count(RoadGoods.BRIBE)).is_equal(0)
	assert_int(run.step).is_equal(step_before + 1)
	assert_int(run.renown).is_equal(0)


func test_a_knight_who_joins_makes_it_a_pair() -> void:
	var run := _run(808)
	var lives := run.lives
	run.join("k010", 1)
	assert_int(run.teams()).is_equal(2)
	assert_int(run.cap).is_equal(12)
	assert_int(run.lives).is_equal(lives + 2)
	assert_str(run.partner_id()).is_equal("k010")
	for o: Road.Stop in run.options():
		if o.is_joust():
			assert_int(run.opponents(o.key).size()).is_equal(2)
			assert_bool(run.opponents(o.key).has("k010")).is_false()
			assert_int(run.rules_for(o).team_size).is_equal(2)
	var back := RoadRun.from_dict(JSON.parse_string(JSON.stringify(run.to_dict())))
	assert_int(back.teams()).is_equal(2)
	assert_str(back.partner_key()).starts_with("k010")


func test_an_event_card_resolves_and_a_bout_rides() -> void:
	var run := _run(1212)
	var s := 1
	var stop: Road.Stop = null
	for options: Array in run.road.stretch(s).steps:
		for o: Road.Stop in options:
			if o.kind == Road.EVENT and stop == null:
				stop = o
	if stop == null:
		return
	run.stretch = stop.stretch
	run.step = stop.step
	run.here = stop.key
	run.pack.place(stop.key)["event"] = "toll"
	var card := RoadEvents.card(run, stop)
	assert_int((card.choices as Array).size()).is_equal(3)
	var res := RoadEvents.choose(run, stop, "joust_keeper")
	assert_bool((res.bout as Dictionary).is_empty()).is_false()
	var bout := run.begin_bout(res.bout as Dictionary)
	assert_bool(bout.is_folk()).is_true()
	assert_int(run.opponents(bout.key).size()).is_equal(1)
	assert_str(String(run.riding_stop().key)).is_equal(bout.key)
	var after := RoadEvents.after_bout(run, stop, run.bout, true)
	assert_bool(bool(after.done)).is_true()
	run.end_bout()
	assert_bool(run.bout.is_empty()).is_true()


# --- Rewards: camos, titles, keys ---

func test_a_capital_ridden_wins_its_grades_camos_key_and_titles() -> void:
	var sheet := StatSheet.new()
	var rules := UnlockRules.new()
	var road_camos := CamoLibrary.all().filter(func(c: CamoDefinition) -> bool: return c.is_road())
	assert_int(road_camos.size()).is_equal(8)
	for camo: CamoDefinition in road_camos:
		assert_array(Array(camo.validate())).is_empty()
		assert_bool(rules.owns(camo, sheet)).is_false()
	# No knight wears one: the locked roster was rolled before them.
	for id: Variant in RosterMaker.camo_ids(CamoDefinition.Slot.HORSE) + RosterMaker.camo_ids(CamoDefinition.Slot.RIFLE):
		assert_bool(CamoLibrary.by_id(StringName(str(id))).is_road()).is_false()
	RoadRecord.note_finish(sheet, &"drover", 7, true, 3200)
	RoadRecord.note_feat(sheet, "renown", 3200)
	for camo: CamoDefinition in road_camos:
		assert_bool(rules.owns(camo, sheet)).is_equal(camo.unlock_road == &"drover")
	assert_array(Array(RoadRecord.keys(sheet))).is_equal(["key/drover"])
	var titles := TitleBook.earned(sheet)
	for id: StringName in [&"roadworn", &"long_ridden", &"ride_till_you_died"]:
		assert_bool(titles.has(id)).override_failure_message(String(id)).is_true()
	assert_bool(titles.has(&"gatecrasher")).is_false()
	assert_bool(RoadUnlocks.kits_for(sheet).has(RoadUnlocks.PAUPER)).is_true()
