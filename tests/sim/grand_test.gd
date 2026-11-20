extends GdUnitTestSuite
## The GRAND TOURNEY as data (M27, docs/DESIGN.md "Online play"): up to eight people seeded apart,
## a knight standing in for a person who is gone, and the bracket as the server says it to every
## client. The service's half - lobbies, ready-up, the grade - is tested in C#; a whole tourney on a
## server is tools/grand_check.sh.


func _people(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append({"account": "765611979602%05d" % i, "name": "Rider %s" % char(65 + i)})
	return out


func _grand(n: int, seed_value := 77, grade: StringName = &"county") -> Tourney:
	return Tourney.draw_grand(TourneyConfig.grand_public(grade, n), seed_value, _people(n))


func test_a_grand_draw_is_eight_entrants_with_every_person_named_and_placed_once() -> void:
	for n in range(1, 9):
		var t := _grand(n)
		assert_int(t.config.size).is_equal(8)
		assert_int(t.config.person_entrants()).is_equal(n)
		assert_int(t.entrants.size()).is_equal(8)
		var seen := {}
		for s in t.slots:
			assert_bool(seen.has(s)).is_false()
			seen[s] = true
		for p in n:
			var e := t.entrant_of(p)
			assert_int(e).is_greater_equal(0)
			assert_str(t.name_of(e)).is_equal("Rider %s" % char(65 + p))
			assert_str(t.account_of(p)).is_equal("765611979602%05d" % p)
			assert_int(t.player_of(t.account_of(p))).is_equal(p)


func test_the_same_seed_and_people_draw_the_same_tourney_and_a_single_player_one_is_untouched() -> void:
	assert_str(_grand(5, 4242).digest()).is_equal(_grand(5, 4242).digest())
	assert_str(_grand(5, 4242).digest()).is_not_equal(_grand(5, 4243).digest())
	# A tourney of this machine's own says nothing of the Grand Tourney, so its digest is as before.
	var c := TourneyConfig.new()
	assert_bool(c.to_dict().has("online")).is_false()


## Decided at planning: "seeded apart, into different quarters, so they meet as late as possible".
## Every pair of people, in every draw, meets no sooner than the bracket allows for that many.
func test_people_are_seeded_apart_in_every_draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 27
	for n in range(2, 9):
		var want := Tourney.best_apart(n, 8)
		# 1,000 draws for each number of people: the done-when's count (docs/DESIGN.md, M27's row).
		for i in 1000:
			var t := _grand(n, rng.randi() & (TourneyCode.SEED_RANGE - 1))
			var leaves: Array[int] = []
			for s in t.slots.size():
				if t.is_person(t.slots[s]):
					leaves.append(s)
			assert_int(leaves.size()).is_equal(n)
			var halves := [0, 0]
			var quarters := [0, 0, 0, 0]
			for s in leaves:
				@warning_ignore("integer_division")
				halves[s / 4] += 1
				@warning_ignore("integer_division")
				quarters[s / 2] += 1
			# As even as can be: halves differ by at most one, and so do quarters within a half.
			assert_int(absi(int(halves[0]) - int(halves[1]))).is_less_equal(1)
			assert_int(absi(int(quarters[0]) - int(quarters[1]))).is_less_equal(1)
			assert_int(absi(int(quarters[2]) - int(quarters[3]))).is_less_equal(1)
			var closest := 99
			for a in leaves:
				for b in leaves:
					if a != b:
						closest = mini(closest, Tourney.distance(a, b))
			assert_int(closest).override_failure_message("%d people met in round %d" % [n, closest]).is_equal(want)


func test_best_apart_is_the_final_for_two_a_semi_for_four_and_round_one_beyond() -> void:
	assert_int(Tourney.best_apart(2, 8)).is_equal(3)
	assert_int(Tourney.best_apart(3, 8)).is_equal(2)
	assert_int(Tourney.best_apart(4, 8)).is_equal(2)
	assert_int(Tourney.best_apart(5, 8)).is_equal(1)
	assert_int(Tourney.best_apart(8, 8)).is_equal(1)


func test_the_knights_ramp_climbs_from_the_nearest_person() -> void:
	# Over many draws, a person's first opponent is no stronger on average than the knights they would
	# meet in the final's half.
	var near := 0.0
	var far := 0.0
	var count := 0
	for i in 200:
		var t := _grand(2, 1000 + i, &"royal")
		for s in t.slots.size():
			var e := t.slots[s]
			if t.is_person(e):
				continue
			var homes: Array[int] = []
			for h in t.slots.size():
				if t.is_person(t.slots[h]):
					homes.append(h)
			if Tourney.nearest(s, homes) == 1:
				near += float(t.entrants[e].rank)
				count += 1
			elif Tourney.nearest(s, homes) == 2:
				far += float(t.entrants[e].rank)
	assert_float(near / float(count)).is_less(far / float(count))


func test_a_knight_stands_in_and_the_person_keeps_the_placing_reached() -> void:
	var t := _grand(2, 9)
	var key := t.next_ride()
	var sides := t.sides_of(key)
	var person := sides[0] if t.is_person(sides[0]) else sides[1]
	var player := int(t.entrants[person].player)
	var account := t.account_of(player)
	# Gone before their first match: a quarter-final, so top 8.
	var k := Roster.matching(BotDifficulty.Tier.KNIGHT)[0] as Knight
	assert_bool(t.stand_in(player, k.id)).is_true()
	assert_int(t.entrant_of(player)).is_equal(-1)
	assert_int(t.stood_in_for(player)).is_equal(person)
	assert_bool(t.is_person(person)).is_false()
	assert_int(t.placing_of_player(player)).is_equal(8)
	assert_int(t.player_of(account)).is_equal(player)
	assert_str(t.account_of(player)).is_equal(account)
	assert_bool(t.is_finished(player)).is_true()
	# Twice is nothing.
	assert_bool(t.stand_in(player, k.id)).is_false()
	# The knight's place is rolled against other knights now: with the other person out too, every
	# match rolls to the end and somebody wins it.
	var other := 1 - player
	t.yield_player(other, true)
	assert_bool(t.is_done()).is_true()
	assert_int(t.champion()).is_greater_equal(0)
	assert_int(t.placing_of_player(player)).is_equal(8)


func test_a_person_who_won_their_quarter_reached_the_semi() -> void:
	var t := _grand(1, 31)
	var key := t.next_ride()
	var sides := t.sides_of(key)
	var side := 0 if t.is_person(sides[0]) else 1
	t.record_ride(key, side, [2, 0] if side == 0 else [0, 2])
	assert_int(t.reached(t.entrant_of(0))).is_equal(4)
	var k := Roster.matching(BotDifficulty.Tier.SQUIRE)[0] as Knight
	t.stand_in(0, k.id)
	assert_int(t.placing_of_player(0)).is_equal(4)
	assert_str(t.placing_text_of_player(0)).is_equal("Top 4 of 8")


func test_the_wire_carries_the_whole_tourney_to_the_same_digest() -> void:
	var t := _grand(4, 555)
	var key := t.next_ride()
	var sides := t.sides_of(key)
	t.record_ride(key, 0, [2, 1], {"world": "Valley · Hills · Rain · Dawn", "kills": 2, "headshots": 1, "noscopes": 0})
	t.stand_in(int(t.entrants[sides[0] if t.is_person(sides[0]) else sides[1]].player),
		(Roster.matching(BotDifficulty.Tier.KNIGHT)[1] as Knight).id)
	var copy := Tourney.from_wire(t.to_dict())
	assert_str(copy.digest()).is_equal(t.digest())
	assert_str(copy.next_ride()).is_equal(t.next_ride())
	# Nothing off the wire is trusted: a knight that is not on the roll is dropped, a slot past the
	# entrants is nobody.
	var bad := t.to_dict()
	(bad.entrants as Array)[7] = {"kind": "knight", "knights": ["k999", 5], "rank": 99}
	(bad.slots as Array)[0] = 40
	var read := Tourney.from_wire(bad)
	assert_array(read.entrants[7].knights as Array).is_empty()
	assert_int(int(read.entrants[7].rank)).is_equal(BotDifficulty.ORDER.size() - 1)
	assert_int(read.slots[0]).is_equal(read.entrants.size() - 1)


func test_a_public_grand_tourney_is_best_of_3_with_a_best_of_5_final_and_no_third() -> void:
	var c := TourneyConfig.grand_public(&"royal", 3)
	assert_int(c.size).is_equal(8)
	assert_int(c.wins_for(0)).is_equal(2)
	assert_int(c.wins_for(c.round_count() - 1)).is_equal(3)
	assert_bool(c.third_place).is_false()
	assert_str(String(c.grade)).is_equal("royal")
	var back := TourneyConfig.from_dict(c.to_dict())
	assert_int(back.online).is_equal(3)
	assert_dict(back.to_dict()).is_equal(c.to_dict())


# --- The online record, its titles and its camo (settled at Start M27) ---

func test_a_tourney_is_counted_once_however_often_its_server_is_rejoined() -> void:
	var sheet := StatSheet.new()
	assert_bool(GrandRecord.note_entered(sheet, "m-aaaaaaaaaa")).is_true()
	assert_bool(GrandRecord.note_entered(sheet, "m-aaaaaaaaaa")).is_false()
	assert_bool(GrandRecord.note_finish(sheet, "m-aaaaaaaaaa", 4)).is_true()
	assert_bool(GrandRecord.note_finish(sheet, "m-aaaaaaaaaa", 1)).is_false()
	assert_int(GrandRecord.entered(sheet)).is_equal(1)
	assert_int(GrandRecord.best(sheet)).is_equal(4)
	assert_int(GrandRecord.won(sheet)).is_equal(0)
	assert_bool(GrandRecord.crowned(sheet)).is_false()


func test_the_titles_are_grand_champion_so_close_and_bracket_tourist() -> void:
	var sheet := StatSheet.new()
	for i in 9:
		GrandRecord.note_entered(sheet, "m-%010d" % i)
	assert_bool(TitleBook.owns(&"bracket_tourist", sheet)).is_false()
	assert_str(TitleBook.requirement_of(&"bracket_tourist", sheet)).is_equal("9/10 Grand Tourneys entered")
	GrandRecord.note_entered(sheet, "m-0000000009")
	assert_bool(TitleBook.owns(&"bracket_tourist", sheet)).is_true()
	assert_bool(TitleBook.owns(&"so_close", sheet)).is_false()
	GrandRecord.note_finish(sheet, "m-0000000001", 2)
	assert_bool(TitleBook.owns(&"so_close", sheet)).is_true()
	assert_bool(TitleBook.owns(&"grand_champion", sheet)).is_false()
	GrandRecord.note_finish(sheet, "m-0000000002", 1)
	assert_bool(TitleBook.owns(&"grand_champion", sheet)).is_true()
	assert_bool(GrandRecord.crowned(sheet)).is_true()
	assert_int(GrandRecord.best(sheet)).is_equal(1)
	assert_str(TitleBook.text(&"grand_champion")).is_equal("Grand Champion")
	assert_str(TitleBook.text(&"so_close")).is_equal("So Close")
	assert_str(TitleBook.text(&"bracket_tourist")).is_equal("Bracket Tourist")


func test_the_laurel_pair_is_won_by_a_first_win_and_worn_by_no_knight() -> void:
	var horse := CamoLibrary.by_id(&"horse_laurel")
	var rifle := CamoLibrary.by_id(&"rifle_laurelled")
	assert_str(horse.display_name).is_equal("Laurel")
	assert_str(rifle.display_name).is_equal("Laurelled")
	var sheet := StatSheet.new()
	var rules := UnlockRules.new()
	assert_bool(rules.owns(horse, sheet)).is_false()
	assert_str(rules.requirement_of(rifle, sheet)).is_equal("Win a Grand Tourney")
	GrandRecord.note_finish(sheet, "m-0000000003", 1)
	assert_bool(rules.owns(horse, sheet)).is_true()
	assert_bool(rules.owns(rifle, sheet)).is_true()
	for k: Knight in Roster.all():
		assert_str(String(k.horse)).is_not_equal("horse_laurel")
		assert_str(String(k.rifle)).is_not_equal("rifle_laurelled")


func test_the_record_survives_the_save_and_a_hand_edit() -> void:
	var sheet := StatSheet.new()
	GrandRecord.note_entered(sheet, "m-0000000004")
	GrandRecord.note_finish(sheet, "m-0000000004", 2)
	var back := StatSheet.from_dict(JSON.parse_string(JSON.stringify(sheet.to_dict())) as Dictionary)
	assert_int(GrandRecord.second(back)).is_equal(1)
	assert_int(GrandRecord.best(back)).is_equal(2)
	assert_bool(GrandRecord.note_entered(back, "m-0000000004")).is_false()
	var edited := GrandRecord.cleaned({"entered": -3, "won": "lots", "best": 2, "seen": [5, "m-1"], "junk": 1})
	assert_dict(edited).is_equal({"best": 2, "seen": ["m-1"]})
	# A sheet with no Grand Tourney writes no "grand" at all, as before M27.
	assert_bool(StatSheet.new().to_dict().has("grand")).is_false()
