extends GdUnitTestSuite
## The Long Road as data (M21): the code, the road, the ramp, the styles, the clock, the seasons,
## and a run ridden to the capital and fallen back without a single node.
##
## [b]The claims worth defending are the reproducible ones[/b], as the tourney's are: a code is the
## whole road, a save is the whole run, and a fall-back puts back exactly the town it was kept at.
## tools/road_check.sh measures the ramp over 1,000 roads a grade; here it is held to the same
## rule over fewer.

const FIRST_CHAMPION := {&"pilgrim": 5, &"drover": 3, &"knight": 2, &"king": 1}


func _config(teams := 1, grade: StringName = &"drover", partner := "rolled") -> RoadConfig:
	var c := RoadConfig.new()
	c.teams = teams
	c.grade = grade
	c.partner = partner
	return c


func test_a_code_reads_back_to_every_row_and_the_seed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2111
	for i in 300:
		var c := RoadConfig.new()
		c.teams = rng.randi_range(1, 2)
		c.grade = RoadConfig.GRADES[rng.randi_range(0, 3)]
		var partners := ["rolled", "couch", Roster.id_for(rng.randi_range(0, 127))]
		c.partner = partners[rng.randi_range(0, 2)]
		c.ammo = RoadConfig.AMMOS[rng.randi_range(0, 2)]
		c.rounds = rng.randi_range(RoadConfig.ROUNDS_MIN, RoadConfig.ROUNDS_MAX)
		var s := rng.randi() & (RoadCode.SEED_RANGE - 1)
		var code := RoadCode.encode(c, s)
		assert_int(code.length()).is_equal(14)
		var back := RoadCode.decode(code)
		assert_bool(back.is_empty()).override_failure_message(code).is_false()
		assert_dict((back[0] as RoadConfig).to_dict()).is_equal(c.to_dict())
		assert_int(int(back[1])).is_equal(s)
		assert_bool(RoadCode.is_valid(code.to_lower().replace("-", " "))).is_true()


func test_a_tourney_code_does_not_read_as_a_road() -> void:
	var read := 0
	for i in 200:
		var t := TourneyConfig.new()
		var code := TourneyCode.encode(t, i * 7919)
		if RoadCode.is_valid(code):
			read += 1
		# And the other way about.
		assert_bool(TourneyCode.is_valid(RoadCode.encode(RoadConfig.new(), i * 104729))).is_false()
	# The salted check lets about one in 31 through by chance; the rows refuse most of those.
	assert_int(read).is_less_equal(10)


func test_a_code_rolls_the_same_road_every_time() -> void:
	var a := Road.roll(_config(2, &"knight"), 0xC0FFEE)
	var b := Road.from_code(a.code)
	assert_str(b.digest()).is_equal(a.digest())
	assert_str(b.partner_id).is_equal(a.partner_id)
	assert_str(b.capital).is_equal(a.capital)
	assert_str(Road.roll(_config(2, &"knight"), 0xC0FFEF).digest()).is_not_equal(a.digest())


func test_seven_stretches_of_six_to_eight_stops_to_the_capital() -> void:
	for n in 60:
		var r := Road.roll(_config(), n * 31337)
		for s in Road.STRETCHES:
			var st := r.stretch(s)
			assert_int(st.steps.size()).is_between(Road.STEPS_MIN, Road.STEPS_MAX)
			assert_bool(((st.steps[0] as Array)[0] as Road.Stop).is_joust()).is_true()
			var last: Road.Stop = (st.steps[st.steps.size() - 1] as Array)[0]
			assert_str(String(last.kind)).is_equal(String(Road.CAPITAL if s == Road.CAPITAL_STRETCH \
				else Road.GATE))
			assert_int(last.wins).is_equal(3)
			assert_str(st.town).is_not_empty()
			var jousts := 0
			for i in st.steps.size() - 1:
				var options: Array = st.steps[i]
				assert_int(options.size()).is_between(1, 3)
				var kinds := {}
				for stop: Road.Stop in options:
					kinds[stop.kind] = true
				assert_int(kinds.size()).is_equal(options.size())
				if (options[0] as Road.Stop).is_joust():
					jousts += 1
			assert_int(jousts).is_between(4, 5)
		# Past the capital: no gates and no towns.
		var on := r.stretch(Road.STRETCHES)
		assert_bool(on.is_ride_on()).is_true()
		assert_str(on.town).is_empty()


func test_the_ramp_stays_in_its_grade_and_champions_come_when_the_table_says() -> void:
	for grade: StringName in RoadConfig.GRADES:
		var inside := 0
		var total := 0
		for n in 150:
			var r := Road.roll(_config(1, grade), n * 7 + 1)
			for s in Road.STRETCHES:
				var band := r.band_of(s)
				for options: Array in r.stretch(s).steps:
					for stop: Road.Stop in options:
						if not stop.is_joust() or stop.kind == Road.GATE or stop.kind == Road.CAPITAL:
							continue
						var lo := int(band[0])
						var hi := int(band[1]) + (1 if stop.kind == Road.OFFER else 0)
						assert_int(stop.rank).is_between(lo - 1, mini(hi + 1, 5))
						total += 1
						if stop.rank >= lo and stop.rank <= hi:
							inside += 1
						if s < int(FIRST_CHAMPION[grade]) and stop.kind != Road.OFFER:
							assert_int(stop.rank).override_failure_message("%s: a Champion at stretch %d"
								% [grade, s + 1]).is_less(5)
		assert_float(float(inside) / float(total)).override_failure_message(
			"%s: %d of %d inside the band" % [grade, inside, total]).is_greater(0.85)


func test_styles_arrive_in_order_and_road_folk_ride_plain() -> void:
	for n in 80:
		var r := Road.roll(_config(), n * 13 + 5)
		for s in Road.STRETCHES:
			var allowed: Array = r.styles_of(s)
			for options: Array in r.stretch(s).steps:
				for stop: Road.Stop in options:
					if not stop.is_joust():
						continue
					if stop.kind == Road.SKIRMISH:
						assert_int(stop.style).is_equal(BotStyle.Style.PLAIN)
						assert_int(stop.wins).is_equal(1)
					else:
						assert_bool(allowed.has(stop.style)).is_true()
	assert_array(Road.STYLE_PHASES[0]).contains_exactly([BotStyle.Style.RUSHER])
	assert_int((Road.STYLE_PHASES[3] as Array).size()).is_equal(4)


func test_road_folk_are_their_own_cast_and_never_in_the_roll() -> void:
	assert_int(Roster.all().size()).is_equal(Roster.SIZE)
	assert_int(Roster.folk().size()).is_equal(30)
	for k: Knight in Roster.folk():
		assert_bool(Roster.is_folk_id(k.id)).is_true()
		assert_bool(Roster.is_id(k.id)).is_false()
		assert_int(k.style).is_equal(BotStyle.Style.PLAIN)
		assert_str(k.honorific).is_empty()
		assert_str(k.full_name()).contains(", ")
		assert_bool(MatchRules.is_bot_key(k.id)).is_true()
		assert_str(BotDifficulty.from_key(k.id).key()).is_equal(k.id)


func test_a_partner_rides_at_the_roads_tier_and_keeps_their_own_record() -> void:
	var own := Roster.knight("k042")
	var key := Roster.ranked("k042", "page")
	assert_bool(Roster.is_ranked(key)).is_true()
	assert_bool(MatchRules.is_bot_key(key)).is_true()
	var at := Roster.knight(key)
	assert_str(at.id).is_equal("k042")
	assert_int(at.tier).is_equal(BotDifficulty.Tier.PAGE)
	assert_int(at.style).is_equal(own.style)
	# The knight's own tier never moves.
	assert_int(Roster.knight("k042").tier).is_equal(own.tier)
	var bot := BotDifficulty.from_key(key)
	assert_int(bot.tier).is_equal(BotDifficulty.Tier.PAGE)
	assert_str(bot.key()).is_equal(key)
	assert_bool(Roster.is_ranked("k042@nobody")).is_false()
	var r := Road.roll(_config(2, &"knight"), 99)
	assert_int(r.partner_rank(0)).is_equal(1)
	assert_int(r.partner_rank(9)).is_equal(5)


func test_seasons_turn_two_stretches_at_a_time_from_summer_to_a_spring_capital() -> void:
	var r := Road.roll(_config(), 1)
	var seasons: Array = []
	for s in Road.STRETCHES + 3:
		seasons.append(String(r.season_of(s)))
	assert_array(seasons).contains_exactly(["summer", "summer", "autumn", "autumn", "winter",
		"winter", "spring", "spring", "summer", "summer"])


func test_the_lands_drift_and_never_stay_put() -> void:
	var r := Road.roll(_config(), 4242)
	for s in 12:
		assert_str(String(r.land(s))).is_not_equal(String(r.land(s + 1)))
	var st := r.stretch(2)
	var first := r.pick_for(st.first_g, 12.0)
	var last := r.pick_for(st.first_g + st.steps.size() - 1, 12.0)
	assert_str(String(first.landscape)).is_equal(String(r.land(2)))
	assert_str(String(first.land_b)).is_equal(String(r.land(3)))
	assert_float(first.blend).is_less(last.blend)
	assert_bool(first.road).is_true()
	assert_str(String(last.place)).is_equal("town")
	var capital := r.pick_for(r.stretch(Road.CAPITAL_STRETCH).first_g \
		+ r.stretch(Road.CAPITAL_STRETCH).steps.size() - 1, 12.0)
	assert_str(String(capital.place)).is_equal("capital")
	# A pick the road made reads back whole.
	assert_bool(WorldPick.from_dict(first.to_dict()).equals(first)).is_true()


func test_a_pick_from_before_the_road_hashes_the_same() -> void:
	var pick := WorldPick.new()
	assert_bool(pick.to_dict().has("season")).is_false()
	assert_bool(pick.to_dict().has("road")).is_false()
	assert_bool(pick.to_dict().has("land_b")).is_false()
	assert_bool(pick.snow_lies()).is_false()
	pick.season = &"winter"
	assert_bool(pick.snow_lies()).is_true()
	assert_float(Atmosphere.of(pick).snow).is_equal(1.0)


func test_every_joust_hour_is_one_held_to_the_read() -> void:
	for h in range(0, 96):
		assert_bool(Road.JOUST_HOURS.has(Road.joust_hour(float(h) * 0.25))).is_true()
	assert_float(Road.joust_hour(19.9)).is_equal(19.25)
	assert_float(Road.joust_hour(20.1)).is_equal(Road.NIGHT)
	assert_float(Road.joust_hour(3.0)).is_equal(Road.NIGHT)


## Ride option 0 at every step, winning everything, to the capital.
func _ride_to_capital(run: RoadRun) -> Dictionary:
	var hours := []
	var guard := 0
	while run.phase != "capital" and guard < 200:
		guard += 1
		match run.phase:
			"map":
				var stop := run.choose(0)
				hours.append(Road.joust_hour(run.hour()))
				if stop.is_joust():
					run.record_joust(true, [stop.wins, 0], {})
				run.advance()
			"town":
				run.leave_town()
	return {"hours": hours}


func test_a_run_rides_to_the_capital_meeting_nobody_twice() -> void:
	for n in 25:
		var run := RoadRun.start(Road.roll(_config(1 + n % 2, RoadConfig.GRADES[n % 4]), n * 977))
		var seen := {}
		var ridden := _ride_to_capital(run)
		assert_str(run.phase).is_equal("capital")
		assert_bool(run.capital_won).is_true()
		assert_int(run.towns_reached).is_equal(Road.STRETCHES - 1)
		for entry: Dictionary in run.log:
			for id: Variant in entry.opponents:
				var base := Roster.base_of(String(id))
				assert_bool(seen.has(base)).override_failure_message("%s twice" % base).is_false()
				seen[base] = true
				assert_str(base).is_not_equal(run.road.partner_id)
			if String(entry.kind) == "skirmish":
				for id: Variant in entry.opponents:
					assert_bool(Roster.is_folk_id(String(id)) or Roster.is_id(String(id))).is_true()
		# About Day 9 at the capital, a quarter of the stops at night.
		assert_int(run.day()).is_between(7, 12)
		var nights := 0
		for h: float in ridden.hours:
			if h == Road.NIGHT:
				nights += 1
		var share := float(nights) / float(ridden.hours.size())
		assert_float(share).override_failure_message("%.2f at night" % share).is_between(0.12, 0.38)
		assert_int(run.renown).is_greater(0)


func test_skirmishes_are_ridden_by_road_folk() -> void:
	var folk := 0
	for n in 20:
		var run := RoadRun.start(Road.roll(_config(), n * 11 + 3))
		_ride_to_capital(run)
		for entry: Dictionary in run.log:
			if String(entry.kind) == "skirmish":
				for id: Variant in entry.opponents:
					if Roster.is_folk_id(String(id)):
						folk += 1
	assert_int(folk).is_greater(100)


func test_wounds_carry_into_the_next_jousts_rules_and_an_inn_mends_them() -> void:
	var run := RoadRun.start(Road.roll(_config(2), 77))
	var stop := run.choose(0)
	run.record_joust(true, [stop.wins, 1], {"primary": 1, "second": 0, "horse": 2})
	run.advance()
	var next := run.choose(0)
	while not next.is_joust():
		run.advance()
		next = run.choose(0)
	var rules := run.rules_for(next)
	assert_bool(rules.carry).is_true()
	var primary := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)
	assert_int(rules.carried_wounds(primary)).is_equal(1)
	assert_int(rules.carried_hits(RailsPath.LANE_A)).is_equal(2)
	assert_int(rules.carried_hits(RailsPath.LANE_B)).is_equal(0)
	# The partner sits behind you at the road's tier.
	var second := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)
	assert_str(String(rules.chair_bots[second])).is_equal(run.partner_key())
	# And it all crosses the wire as numbers.
	var back := MatchRules.from_dict(rules.to_dict())
	assert_int(back.carried_wounds(primary)).is_equal(1)
	assert_int(back.carried_hits(RailsPath.LANE_A)).is_equal(2)
	assert_bool(back.carry).is_true()
	assert_str(back.call).is_equal(rules.call)
	var day := run.day()
	run.rest()
	assert_int(int(run.wounds.primary)).is_equal(0)
	assert_int(run.horse).is_equal(0)
	assert_float(run.hour()).is_equal(Road.DAWN)
	assert_int(run.day()).is_greater_equal(day)


func test_rules_from_a_hand_edited_save_are_held_in_range() -> void:
	var d := MatchRules.new().to_dict()
	assert_bool(d.has("carry")).is_false()
	d["carry"] = true
	d["carried"] = {"0": 99, "77": 1}
	d["carried_horse"] = {"1": -4, "9": 2, "0": 2}
	d["crowd_scale"] = 40.0
	d["place"] = "Ash" + String.chr(1) + "vale"
	d["call"] = "road_gate"
	var rules := MatchRules.from_dict(d)
	assert_int(rules.carried_wounds(0)).is_equal(MatchRules.CARRY_MAX)
	assert_bool(rules.carried.has(77)).is_false()
	assert_int(rules.carried_hits(RailsPath.LANE_A)).is_equal(2)
	assert_bool(rules.carried_horse.has(9)).is_false()
	assert_float(rules.crowd_scale).is_equal(1.0)
	assert_str(rules.place).is_empty()
	assert_str(rules.call).is_equal("road_gate")


func test_out_of_lives_falls_back_to_the_town_as_it_was_reached() -> void:
	var run := RoadRun.start(Road.roll(_config(), 5150))
	# Out of lives before the first town ends the run (decided at Start M21).
	assert_bool(run.can_fall_back()).is_false()
	while run.phase != "town":
		var stop := run.choose(0)
		if stop.is_joust():
			run.record_joust(true, [stop.wins, 0], {})
		run.advance()
	var kept := run.state_digest()
	var town := run.current().town
	run.leave_town()
	var first := run.choose(0)
	var ahead := run.opponents(first.key).duplicate()
	while not first.is_joust():
		run.advance()
		first = run.choose(0)
		ahead = run.opponents(first.key).duplicate()
	for _i in 3:
		run.lose_life()
	run.record_joust(false, [0, first.wins], {"primary": 1})
	assert_bool(run.is_out_of_lives()).is_true()
	assert_bool(run.can_fall_back()).is_true()
	run.fall_back()
	assert_str(run.state_digest()).is_equal(kept)
	assert_str(run.phase).is_equal("town")
	assert_str(run.current().town).is_equal(town)
	assert_int(run.fallbacks).is_equal(0)
	assert_int(run.lives).is_equal(3)
	assert_bool(run.can_fall_back()).is_false()
	# The road ahead is the same road.
	run.leave_town()
	var again := run.choose(0)
	while not again.is_joust():
		run.advance()
		again = run.choose(0)
	assert_str(again.key).is_equal(first.key)
	assert_array(run.opponents(again.key)).is_equal(ahead)


func test_a_knight_ridden_past_comes_back_a_tier_up() -> void:
	var run := RoadRun.start(Road.roll(_config(), 8080))
	var stop := run.choose(0)
	while stop.kind != Road.JOUST:
		run.advance()
		stop = run.choose(0)
	var beaten_by := String(run.opponents(stop.key)[0])
	run.lose_life()
	run.record_joust(false, [0, 2], {})
	assert_bool(run.may_ride_past()).is_true()
	run.ride_past()
	assert_str(String(run.rival.id)).is_equal(beaten_by)
	assert_int(int(run.rival.stretch)).is_between(1, 2)
	var own := BotDifficulty.rank_of(Roster.knight(beaten_by).tier)
	assert_int(int(run.rival.rank)).is_equal(mini(own + 1, 5))
	var waits: Road.Stop = run.options_at(int(run.rival.stretch), int(run.rival.step))[0]
	assert_str(String(waits.kind)).is_equal("rival")
	assert_str(RoadRun.call_for(waits)).is_equal("road_rival")


func test_a_gate_cannot_be_ridden_past() -> void:
	var run := RoadRun.start(Road.roll(_config(), 31))
	while true:
		var stop := run.choose(0)
		if stop.kind == Road.GATE:
			break
		run.advance()
	assert_bool(run.may_ride_past()).is_false()


func test_a_save_is_the_whole_run() -> void:
	var run := RoadRun.start(Road.roll(_config(2, &"king"), 1234))
	run.profiles.append("p1")
	for _i in 5:
		if run.phase == "town":
			run.leave_town()
		var stop := run.choose(0)
		if stop.is_joust():
			run.record_joust(true, [stop.wins, 1], {"primary": 1})
		run.advance()
	var back := RoadRun.from_dict(JSON.parse_string(JSON.stringify(run.to_dict())) as Dictionary)
	assert_object(back).is_not_null()
	assert_str(back.digest()).is_equal(run.digest())
	assert_str(back.describe()).is_equal(run.describe())


func test_the_couch_pair_can_swap_chairs() -> void:
	var run := RoadRun.start(Road.roll(_config(2, &"drover", "couch"), 64))
	assert_int(run.people()).is_equal(2)
	var primary := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)
	var second := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)
	assert_array(run.targets()).contains_exactly([primary, second])
	run.swapped = true
	assert_array(run.targets()).contains_exactly([second, primary])
	# Typed, or MatchSim.seat_locals refuses it at run time (found riding road_check's couch).
	assert_int(run.targets().get_typed_builtin()).is_equal(TYPE_INT)
	run.seat = "knight"
	assert_int(run.people()).is_equal(1)
	var stop := run.choose(0)
	while not stop.is_joust():
		run.advance()
		stop = run.choose(0)
	assert_str(String(run.rules_for(stop).chair_bots[second])).is_equal(run.partner_key())


func test_a_crowd_by_place_grows_with_renown() -> void:
	var run := RoadRun.start(Road.roll(_config(), 9))
	var pick := WorldPick.new()
	assert_str(RoadRun.crowd_for(pick)).is_equal(MatchRules.CROWD_NONE)
	pick.place = &"village"
	assert_str(RoadRun.crowd_for(pick)).is_equal(MatchRules.CROWD_GALLERY)
	var few := run.crowd_scale(pick)
	run.renown = 5000
	assert_float(run.crowd_scale(pick)).is_greater(few)
	pick.place = &"capital"
	assert_str(RoadRun.crowd_for(pick)).is_equal(MatchRules.CROWD_FINAL)
	# A smaller crowd is the bigger one's subset.
	for j in 40:
		if CrowdSpec.filled(0, j, 1, 0.4):
			assert_bool(CrowdSpec.filled(0, j, 1, 1.0)).is_true()


func test_renown_pays_by_tier_and_more_for_the_bosses() -> void:
	var stop := Road.Stop.new()
	stop.rank = 3
	stop.kind = Road.JOUST
	var plain := RoadRun.renown_for(stop, [2, 1], {})
	stop.kind = Road.OFFER
	assert_int(RoadRun.renown_for(stop, [2, 1], {})).is_greater(plain)
	stop.kind = Road.GATE
	assert_int(RoadRun.renown_for(stop, [3, 1], {})).is_greater(plain * 2)
	stop.kind = Road.JOUST
	assert_int(RoadRun.renown_for(stop, [2, 0], {})).is_equal(plain + RoadRun.RENOWN_CLEAN)
	assert_int(RoadRun.renown_for(stop, [2, 1], {"noscopes": 2})).is_equal(plain + 10)


func test_a_run_saved_at_a_town_reads_back_at_that_town() -> void:
	# At a town the cursor stands one past the stretch's last stop; reading the save once put it
	# back on the gate, and the checkpoint no longer matched (found riding road_check's fall).
	var run := RoadRun.start(Road.roll(_config(), 777))
	while run.phase != "town":
		var stop := run.choose(0)
		if stop.is_joust():
			run.record_joust(true, [stop.wins, 0], {})
		run.advance()
	assert_str(run.snapshot_digest()).is_equal(run.state_digest())
	var back := RoadRun.from_dict(JSON.parse_string(JSON.stringify(run.to_dict())) as Dictionary)
	assert_str(back.phase).is_equal("town")
	assert_int(back.step).is_equal(run.step)
	assert_str(back.state_digest()).is_equal(run.state_digest())
	assert_str(back.snapshot_digest()).is_equal(run.snapshot_digest())
