extends GdUnitTestSuite
## The tourney as data (M20): the code, the draw, the ramp, the odds, the day, and a bracket ridden
## to its end without a single node.
##
## [b]The claims worth defending are the reproducible ones[/b]: a code is the whole tourney, so it
## has to read back to the same rows and draw the same field; and a save is the whole tourney, so
## a resumed one carries on at the same digest. The ramp and the odds are measured at full size by
## tools/tourney_check.sh; here they are held to the same rule over fewer draws.


func _config(teams := 1, size := 16, grade: StringName = &"county") -> TourneyConfig:
	var c := TourneyConfig.new()
	c.teams = teams
	c.size = size
	c.grade = grade
	return c


func test_a_code_reads_back_to_every_row_and_the_seed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for i in 300:
		var c := TourneyConfig.new()
		c.teams = rng.randi_range(1, 2)
		c.size = TourneyConfig.SIZES[rng.randi_range(0, 3)]
		c.grade = TourneyConfig.GRADES[rng.randi_range(0, 3)]
		var partners := ["rolled", "couch", "page", "champion", Roster.id_for(rng.randi_range(0, 127))]
		c.partner = partners[rng.randi_range(0, partners.size() - 1)]
		c.couch = rng.randf() < 0.3
		c.final_bo5 = rng.randf() < 0.5
		c.third_place = rng.randf() < 0.5
		c.season = TourneyConfig.SEASONS[rng.randi_range(0, 2)]
		c.weather = TourneyConfig.WEATHERS[rng.randi_range(0, 4)]
		c.time = TourneyConfig.TIMES[rng.randi_range(0, 5)]
		c.landscape = TourneyConfig.LANDSCAPES[rng.randi_range(0, 4)]
		c.terrain = TourneyConfig.TERRAINS[rng.randi_range(0, 3)]
		c.ammo = TourneyConfig.AMMOS[rng.randi_range(0, 2)]
		c.rounds = rng.randi_range(TourneyConfig.ROUNDS_MIN, TourneyConfig.ROUNDS_MAX)
		var s := rng.randi() & (TourneyCode.SEED_RANGE - 1)
		var code := TourneyCode.encode(c, s)
		assert_int(code.length()).is_equal(14)
		var back := TourneyCode.decode(code)
		assert_bool(back.is_empty()).override_failure_message(code).is_false()
		assert_dict((back[0] as TourneyConfig).to_dict()).is_equal(c.to_dict())
		assert_int(int(back[1])).is_equal(s)
		# Forgiving of case and dashes.
		assert_bool(TourneyCode.is_valid(code.to_lower().replace("-", " "))).is_true()


func test_a_code_from_before_seven_a_pass_reads_the_same_tourney() -> void:
	# Written by v0.20.1, before the picker went to 1-7 (v0.20.2). Each is [code, the rows it
	# was written from, seed]; a row it leaves out is the default.
	var codes := [
		["8HZ9-6TD3-YTJV", {"rounds": 3}, 12345],
		["H7FN-8UJR-SSZD", {"rounds": 6, "final_bo5": true, "teams": 2, "size": 8}, 777],
		["BEGD-7F9M-YG5E", {"rounds": 1, "season": "winter", "size": 32}, 16777215],
		["EAXN-VHGQ-6ZNC", {"rounds": 5, "teams": 2, "size": 4}, 42],
		["8HZ9-6XG8-QJ86", {"rounds": 4, "ammo": MatchRules.AmmoMode.DRIP_CARRY}, 9],
	]
	for entry: Array in codes:
		var back := TourneyCode.decode(String(entry[0]))
		assert_bool(back.is_empty()).override_failure_message(String(entry[0])).is_false()
		var want := TourneyConfig.new().to_dict().merged(entry[1] as Dictionary, true)
		assert_dict((back[0] as TourneyConfig).to_dict()).is_equal(TourneyConfig.from_dict(want).to_dict())
		assert_int(int(back[1])).is_equal(int(entry[2]))
		# And this build writes the very same code for it.
		assert_str(TourneyCode.encode(back[0] as TourneyConfig, int(entry[2]))).is_equal(String(entry[0]))


func test_seven_a_pass_fits_the_code_beside_any_seed() -> void:
	# The biggest config at seven a pass, with the biggest seed, still has to fit eleven digits.
	var c := TourneyConfig.new()
	c.teams = 2
	c.size = TourneyConfig.SIZES[-1]
	c.grade = TourneyConfig.GRADES[-1]
	c.partner = Roster.id_for(Roster.SIZE - 1)
	c.couch = true
	c.final_bo5 = true
	c.third_place = true
	c.season = TourneyConfig.SEASONS[-1]
	c.weather = TourneyConfig.WEATHERS[-1]
	c.time = TourneyConfig.TIMES[-1]
	c.landscape = TourneyConfig.LANDSCAPES[-1]
	c.terrain = TourneyConfig.TERRAINS[-1]
	c.ammo = TourneyConfig.AMMOS[-1]
	c.rounds = TourneyConfig.ROUNDS_MAX
	var room := 1
	for i in TourneyCode.PAYLOAD_DIGITS:
		room *= TourneyCode.BASE
	assert_int((TourneyCode._config_index(c) + 1) * TourneyCode.SEED_RANGE).is_less_equal(room)
	var back := TourneyCode.decode(TourneyCode.encode(c, TourneyCode.SEED_RANGE - 1))
	assert_dict((back[0] as TourneyConfig).to_dict()).is_equal(c.to_dict())
	# And nothing past the top count reads.
	assert_object(TourneyCode._config_from(TourneyCode._config_index(c) + 1)).is_null()


func test_a_mistyped_code_does_not_read() -> void:
	var code := TourneyCode.normalise(TourneyCode.encode(_config(), 123456))
	for i in code.length():
		var swapped := TourneyCode.ALPHABET[(TourneyCode.ALPHABET.find(code[i]) + 7) % TourneyCode.BASE]
		var typo := code.substr(0, i) + swapped + code.substr(i + 1)
		assert_bool(TourneyCode.is_valid(typo)).override_failure_message(typo).is_false()
	for i in code.length() - 1:
		if code[i] == code[i + 1]:
			continue
		var turned := code.substr(0, i) + code[i + 1] + code[i] + code.substr(i + 2)
		assert_bool(TourneyCode.is_valid(turned)).override_failure_message(turned).is_false()
	# No look-alikes in the alphabet (decided at Start M20).
	for c in ["0", "O", "1", "I", "L"]:
		assert_bool(TourneyCode.ALPHABET.contains(c)).is_false()


func test_a_code_draws_the_same_field_twice() -> void:
	var t := Tourney.draw(_config(2, 32, &"kings"), 999)
	var again := Tourney.from_code(t.code)
	assert_str(JSON.stringify([again.entrants, again.slots, again.venue])).is_equal(
		JSON.stringify([t.entrants, t.slots, t.venue]))
	for key in t.keys():
		assert_dict(again.pick_for(key).to_dict()).is_equal(t.pick_for(key).to_dict())


func test_every_size_and_grade_draws_a_full_field_with_no_knight_twice() -> void:
	for teams in [1, 2]:
		for size: int in TourneyConfig.SIZES:
			for grade: StringName in TourneyConfig.GRADES:
				for s in 6:
					var t := Tourney.draw(_config(teams, size, grade), s * 7919)
					assert_int(t.entrants.size()).is_equal(size)
					assert_bool(t.slots.has(-1)).is_false()
					var seen := {}
					for e: Dictionary in t.entrants:
						for id: Variant in e.knights:
							assert_bool(seen.has(id)).override_failure_message("%s twice" % id).is_false()
							seen[id] = true
						if String(e.kind) == "knight":
							assert_int((e.knights as Array).size()).is_equal(teams)


func test_the_ramp_never_falls() -> void:
	for grade: StringName in TourneyConfig.GRADES:
		var sums := {}
		var counts := {}
		for s in 200:
			var t := Tourney.draw(_config(1, 32, grade), s)
			var home := t.slots.find(0)
			for leaf in t.slots.size():
				var e := t.slots[leaf]
				if t.is_person(e):
					continue
				var d := Tourney.distance(leaf, home)
				sums[d] = float(sums.get(d, 0.0)) + float(t.entrants[e].rank)
				counts[d] = int(counts.get(d, 0)) + 1
		var last := -1.0
		for d in range(1, 6):
			var mean := float(sums[d]) / float(counts[d])
			assert_float(mean).override_failure_message("%s falls at round %d: %.2f after %.2f" % [
				grade, d, mean, last]).is_greater_equal(last)
			last = mean
		# The band is where most of the field is: about one in six may step outside.
		var band: Array = TourneyConfig.BANDS[grade]
		var outside := 0
		var total := 0
		for s in 100:
			var t := Tourney.draw(_config(1, 32, grade), 5000 + s)
			for e: Dictionary in t.entrants:
				if String(e.kind) != "knight":
					continue
				total += 1
				if int(e.rank) < int(band[0]) or int(e.rank) > int(band[1]):
					outside += 1
		assert_float(float(outside) / total).is_between(0.10, 0.23)


func test_the_odds_are_lively() -> void:
	var k := BotStyle.Style.WEAVER
	assert_float(TourneyOdds.chance(3, k, 3, k)).is_equal_approx(0.50, 0.001)
	assert_float(TourneyOdds.chance(4, k, 3, k)).is_equal_approx(0.70, 0.001)
	assert_float(TourneyOdds.chance(5, k, 3, k)).is_equal_approx(0.85, 0.001)
	assert_float(TourneyOdds.chance(5, k, 0, k)).is_equal_approx(0.95, 0.001)
	assert_float(TourneyOdds.chance(0, k, 5, k)).is_equal_approx(0.05, 0.001)
	# Rusher beats Marksman beats Weaver beats Ambusher beats Rusher, by 8 points.
	var r := BotStyle.Style.RUSHER
	var m := BotStyle.Style.MARKSMAN
	var a := BotStyle.Style.AMBUSHER
	assert_float(TourneyOdds.chance(3, r, 3, m)).is_equal_approx(0.58, 0.001)
	assert_float(TourneyOdds.chance(3, m, 3, k)).is_equal_approx(0.58, 0.001)
	assert_float(TourneyOdds.chance(3, k, 3, a)).is_equal_approx(0.58, 0.001)
	assert_float(TourneyOdds.chance(3, a, 3, r)).is_equal_approx(0.58, 0.001)
	assert_float(TourneyOdds.chance(3, r, 3, k)).is_equal_approx(0.50, 0.001)


func test_rolled_matches_land_on_the_odds_at_plausible_scores() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for wins in [2, 3]:
		var won := 0
		var close := 0
		for i in 10000:
			var out := TourneyOdds.roll(4, BotStyle.Style.WEAVER, 3, BotStyle.Style.WEAVER, wins, rng)
			var score: Array = out.score
			assert_int(maxi(int(score[0]), int(score[1]))).is_equal(wins)
			assert_int(mini(int(score[0]), int(score[1]))).is_less(wins)
			if int(out.winner) == 0:
				won += 1
			if absi(int(score[0]) - int(score[1])) == 1:
				close += 1
		assert_float(won / 10000.0).is_between(0.67, 0.73)
		assert_int(close).is_greater(1000)


func test_a_tourney_ridden_and_won_ends_with_the_rider_on_top() -> void:
	var t := Tourney.draw(_config(1, 16), 4242)
	var rides := 0
	while t.next_ride() != "":
		var key := t.next_ride()
		var side := t.sides_of(key).find(t.entrant_of(0))
		var score := [0, 0]
		score[side] = 2
		score[1 - side] = 1
		t.record_ride(key, side, score, {"kills": 3, "headshots": 1, "noscopes": 0, "world": "Clear, dawn"})
		rides += 1
		assert_int(rides).is_less_equal(4)
	assert_int(rides).is_equal(4)
	assert_bool(t.is_done()).is_true()
	assert_int(t.champion()).is_equal(t.entrant_of(0))
	assert_int(t.placing(t.entrant_of(0))).is_equal(1)
	assert_int((t.road[0] as Array).size()).is_equal(4)


func test_a_loss_puts_you_out_and_the_rest_is_rolled() -> void:
	var t := Tourney.draw(_config(1, 32), 31337)
	var key := t.next_ride()
	assert_str(t.round_key(key)).is_equal("r32")
	var side := t.sides_of(key).find(t.entrant_of(0))
	var score := [0, 0]
	score[1 - side] = 2
	t.record_ride(key, 1 - side, score)
	assert_bool(t.is_out(0)).is_true()
	assert_str(t.next_ride()).is_equal("")
	assert_bool(t.is_done()).is_true()
	assert_bool(t.is_person(t.champion())).is_false()
	assert_int(t.placing(t.entrant_of(0))).is_equal(32)
	assert_str(t.placing_text(t.entrant_of(0))).is_equal("Out in the Round of 32")


func test_after_a_win_the_round_is_rolled_and_the_next_opponent_known() -> void:
	var t := Tourney.draw(_config(1, 16), 5)
	var key := t.next_ride()
	var side := t.sides_of(key).find(t.entrant_of(0))
	var score := [0, 0]
	score[side] = 2
	t.record_ride(key, side, score)
	for m in t.matches_in(0):
		assert_bool(t.results.has(Tourney.key_of(0, m))).is_true()
	var next := t.next_ride()
	assert_str(t.round_key(next)).is_equal("qf")
	assert_bool(t.sides_of(next).has(-1)).is_false()
	assert_bool(t.results.has(Tourney.key_of(1, 0)) and t.results.has(Tourney.key_of(1, 3))).is_false()


func test_a_third_place_match_is_ridden_after_a_lost_semi() -> void:
	var c := _config(1, 8)
	c.third_place = true
	var t := Tourney.draw(c, 88)
	for i in 2:
		var key := t.next_ride()
		var side := t.sides_of(key).find(t.entrant_of(0))
		var score := [0, 0]
		if i == 0:
			score[side] = 2
			t.record_ride(key, side, score)
		else:
			assert_str(t.round_key(key)).is_equal("sf")
			score[1 - side] = 2
			t.record_ride(key, 1 - side, score)
	assert_str(t.next_ride()).is_equal(Tourney.THIRD)
	var third := t.next_ride()
	var side := t.sides_of(third).find(t.entrant_of(0))
	var score := [0, 0]
	score[side] = 2
	t.record_ride(third, side, score)
	assert_bool(t.is_done()).is_true()
	assert_int(t.placing(t.entrant_of(0))).is_equal(3)


func test_yield_gives_a_placing_and_new_draw_gives_it_all_up() -> void:
	var t := Tourney.draw(_config(1, 8), 9)
	var key := t.next_ride()
	var side := t.sides_of(key).find(t.entrant_of(0))
	var score := [0, 0]
	score[side] = 2
	t.record_ride(key, side, score)
	t.yield_player(0)
	assert_bool(t.is_out(0)).is_true()
	assert_int(t.placing(t.entrant_of(0))).is_equal(4)
	assert_bool(t.is_done()).is_true()
	assert_bool(bool(t.road[0][1].yield)).is_true()
	var u := Tourney.draw(_config(1, 8), 10)
	u.yield_player(0, true)
	assert_bool(u.abandoned).is_true()
	assert_bool(u.is_done()).is_true()


func test_a_saved_tourney_carries_on_at_the_same_digest() -> void:
	var t := Tourney.draw(_config(2, 16, &"royal"), 2024)
	var key := t.next_ride()
	var side := t.sides_of(key).find(t.entrant_of(0))
	var score := [0, 0]
	score[side] = 2
	score[1 - side] = 1
	t.record_ride(key, side, score, {"kills": 4, "headshots": 2, "noscopes": 1, "world": "Rain, dawn"})
	var text := JSON.stringify(t.to_dict())
	var back := Tourney.from_dict(JSON.parse_string(text) as Dictionary)
	assert_object(back).is_not_null()
	assert_str(back.digest()).is_equal(t.digest())
	assert_str(back.next_ride()).is_equal(t.next_ride())
	# A save whose draw is not its code's is refused rather than carried on differently.
	var bent := JSON.parse_string(text) as Dictionary
	(bent.slots as Array).reverse()
	assert_object(Tourney.from_dict(bent)).is_null()


func test_a_match_rides_under_the_tourneys_rules() -> void:
	var c := _config(2, 4, &"kings")
	c.final_bo5 = true
	c.partner = "champion"
	var t := Tourney.draw(c, 3)
	var key := t.next_ride()
	var rules := t.rules_for(key)
	assert_int(rules.rounds_to_win).is_equal(2)
	assert_str(rules.call).is_equal("sf")
	assert_str(rules.crowd).is_equal(MatchRules.CROWD_TOURNEY)
	assert_bool(rules.has_pin()).is_true()
	assert_int(rules.team_size).is_equal(2)
	# The partner behind the rider, the pair across.
	assert_bool(rules.chair_bots.has(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND))).is_true()
	assert_bool(rules.chair_bots.has(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY))).is_true()
	assert_bool(rules.chair_bots.has(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND))).is_true()
	assert_bool(rules.chair_bots.has(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY))).is_false()
	var partner := Roster.knight(String(rules.chair_bots[1]))
	assert_int(partner.tier).is_equal(BotDifficulty.Tier.CHAMPION)
	# Read back off the wire as the same rules.
	assert_dict(MatchRules.from_dict(rules.to_dict()).to_dict()).is_equal(rules.to_dict())
	var side := t.sides_of(key).find(t.entrant_of(0))
	var score := [0, 0]
	score[side] = 2
	t.record_ride(key, side, score)
	var final_rules := t.rules_for(t.next_ride())
	assert_int(final_rules.rounds_to_win).is_equal(3)
	assert_str(final_rules.crowd).is_equal(MatchRules.CROWD_FINAL)


func test_the_day_goes_by_on_one_ground() -> void:
	for size: int in TourneyConfig.SIZES:
		var t := Tourney.draw(_config(1, size), 600 + size)
		var first := t.pick_for(Tourney.key_of(0, 0))
		var last_hour := -1.0
		var skies := {}
		for r in t.round_count():
			for m in t.matches_in(r):
				var pick := t.pick_for(Tourney.key_of(r, m))
				assert_bool(pick.same_ground(first)).is_true()
				assert_bool(skies.has(pick.sky)).is_false()
				skies[pick.sky] = true
			var hour := t.pick_for(Tourney.key_of(r, 0)).hour
			assert_float(hour).is_greater(last_hour)
			last_hour = hour
		# Dawn first, the final under the torches, and never the sun-to-moon change.
		assert_float(t.pick_for(Tourney.key_of(0, 0)).hour).is_equal(6.5)
		assert_float(t.pick_for(Tourney.key_of(t.round_count() - 1, 0)).hour).is_equal(23.0)
		for hours: Array in DayPlan.THROUGH.values():
			for h: float in hours:
				assert_bool(h > 19.6 and h < 20.6).is_false()


func test_a_season_holds_its_weather() -> void:
	var winter := _config(1, 32)
	winter.season = &"winter"
	var summer := _config(1, 32)
	summer.season = &"summer"
	for s in 20:
		var w := Tourney.draw(winter, s)
		var u := Tourney.draw(summer, s)
		for key in w.keys():
			assert_array([&"clear", &"snow"]).contains([w.pick_for(key).weather])
			assert_array([&"clear", &"rain", &"storm"]).contains([u.pick_for(key).weather])
	# A pinned weather pins its season.
	var snow := _config()
	snow.weather = &"snow"
	snow.settle()
	assert_str(String(snow.season)).is_equal("winter")


func test_couch_entrants_and_lineups() -> void:
	var c := _config(1, 8)
	c.couch = true
	var t := Tourney.draw(c, 41)
	assert_int(t.entrant_of(0)).is_equal(0)
	assert_int(t.entrant_of(1)).is_equal(1)
	var met := false
	for key in t.keys():
		var sides := t.sides_of(key)
		if t.round_of(key, t.round_count()) == 0 and t.is_person(sides[0]) and t.is_person(sides[1]):
			met = true
			assert_array(t.lineup_for(key)).is_equal([0, 1])
	var first := t.next_ride()
	if not met:
		assert_int(t.lineup_for(first).size()).is_equal(1)
	# As your second: one entrant, two riders.
	var pair := _config(2, 8)
	pair.partner = TourneyConfig.PARTNER_COUCH
	var p := Tourney.draw(pair, 41)
	assert_array(p.lineup_for(p.next_ride())).is_equal([0, 1])
	assert_bool(p.rules_for(p.next_ride()).chair_bots.has(1)).is_false()


func test_venues_are_named_and_grades_named() -> void:
	var t := Tourney.draw(_config(1, 16, &"royal"), 12)
	assert_str(t.venue).starts_with("The Royal Tourney at ")
	assert_str(t.round_name(t.next_ride())).is_equal("Round of 16")
