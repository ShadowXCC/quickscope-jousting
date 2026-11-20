extends GdUnitTestSuite
## The GRAND TOURNEY's 2v2 brackets as data (M28, settled at Start M28): eight entrants that are
## teams - two people, a couch pair, or a person beside a knight who takes the seat they did not
## pick - and a knight in a person's own chair when they go. The service pairs them (C#); a whole 2v2
## tourney on a server is tools/team_queue_check.sh.


## Ann leads Bo; Cy brings a couch partner, Dot; Eve picked SECOND alone; Fay alone, either.
func _people() -> Array:
	return [
		{"account": "76561197960200000", "name": "Ann", "team": 0, "seat": "primary"},
		{"account": "76561197960200001", "name": "Bo", "team": 0, "seat": "second"},
		{"account": "76561197960200002", "name": "Cy", "team": 1, "seat": "primary", "guest": "Dot"},
		{"account": "76561197960200003", "name": "Eve", "team": 2, "seat": "second"},
		{"account": "76561197960200004", "name": "Fay", "team": 3, "seat": "primary"},
	]


func _grand(seed_value := 88) -> Tourney:
	var c := TourneyConfig.grand_public(&"county", 4)
	c.teams = 2
	return Tourney.draw_grand(c, seed_value, _people())


func test_a_2v2_draw_is_eight_teams_of_the_people_as_paired() -> void:
	var t := _grand()
	assert_int(t.config.teams).is_equal(2)
	assert_int(t.entrants.size()).is_equal(8)
	assert_int(t.config.person_entrants()).is_equal(5)
	var ann := t.entrant_of(0)
	assert_int(t.entrant_of(1)).is_equal(ann)
	assert_str(t.name_of(ann)).is_equal("Ann & Bo")
	assert_str(t.name_of(t.entrant_of(2))).is_equal("Cy & Dot")
	assert_int(t.player_of("76561197960200001")).is_equal(1)
	assert_str(t.account_of(1)).is_equal("76561197960200001")
	assert_str(t.person_name(1)).is_equal("Bo")
	# Eve picked SECOND: her knight rides primary. Fay's rides second.
	var eve: Dictionary = t.entrants[t.entrant_of(3)]
	assert_str(str(eve.get("seat", ""))).is_equal("second")
	assert_int((eve.knights as Array).size()).is_equal(1)
	assert_int((t.entrants[t.entrant_of(4)].knights as Array).size()).is_equal(1)
	# Every knight entrant is a pair of one tier.
	for e: Dictionary in t.entrants:
		if str(e.kind) == "knight":
			assert_int((e.knights as Array).size()).is_equal(2)
	assert_str(_grand().digest()).is_equal(t.digest())


func test_a_teams_match_seats_both_people_and_puts_the_knight_where_nobody_sits() -> void:
	var t := _grand()
	# Ann & Bo against Eve and her knight, wherever the draw put them.
	var ann := t.entrant_of(0)
	var eve := t.entrant_of(3)
	t.slots[0] = ann
	t.slots[1] = eve
	var key := Tourney.key_of(0, 0)
	assert_array(t.lineup_for(key)).is_equal([0, 1, 3])
	var targets := t.targets_for(key)
	var home := t.home_side(key)
	var lane_ann := RailsPath.LANE_A if t.sides_of(key)[home] == ann else RailsPath.LANE_B
	assert_int(targets[0]).is_equal(Hitboxes.target_id(lane_ann, Hitboxes.SEAT_PRIMARY))
	assert_int(targets[1]).is_equal(Hitboxes.target_id(lane_ann, Hitboxes.SEAT_SECOND))
	assert_int(targets[2]).is_equal(Hitboxes.target_id(1 - lane_ann, Hitboxes.SEAT_SECOND))
	var rules := t.rules_for(key)
	assert_int(rules.team_size).is_equal(2)
	assert_bool(rules.chair_bots.has(Hitboxes.target_id(1 - lane_ann, Hitboxes.SEAT_PRIMARY))).is_true()
	assert_bool(rules.chair_bots.has(Hitboxes.target_id(lane_ann, Hitboxes.SEAT_SECOND))).is_false()


func test_a_teammate_who_goes_is_replaced_in_their_own_chair_and_keeps_the_placing_reached() -> void:
	var t := _grand()
	var team := t.entrant_of(0)
	var k := Roster.draw(BotDifficulty.Tier.KNIGHT, -1, null, Callable(), [])
	# Ann, the primary, goes: Bo rides on second, a knight in Ann's chair, and the team is still theirs.
	assert_bool(t.stand_in(0, k.id)).is_true()
	var e: Dictionary = t.entrants[team]
	assert_str(str(e.kind)).is_equal("person")
	assert_int(int(e.player)).is_equal(1)
	assert_str(str(e.get("seat", ""))).is_equal("second")
	assert_array(e.knights as Array).is_equal([k.id])
	assert_int(t.entrant_of(0)).is_equal(-1)
	assert_int(t.player_of("76561197960200000")).is_equal(0)
	assert_str(t.person_name(0)).is_equal("Ann")
	assert_int(t.placing_of_player(0)).is_equal(8)
	assert_bool(t.is_finished(0)).is_true()
	assert_bool(t.is_finished(1)).is_false()
	# Then Bo: nobody of theirs is left, and the team is knights' from here, rolled like any.
	var k2 := Roster.draw(BotDifficulty.Tier.KNIGHT, -1, null, Callable(), [k.id])
	assert_bool(t.stand_in(1, k2.id)).is_true()
	assert_str(str(t.entrants[team].kind)).is_equal("knight")
	assert_int((t.entrants[team].knights as Array).size()).is_equal(2)
	assert_int(t.player_of("76561197960200000")).is_equal(0)
	assert_int(t.player_of("76561197960200001")).is_equal(1)


func test_the_wire_carries_a_2v2_tourney_to_the_same_digest() -> void:
	var t := _grand()
	t.stand_in(1, Roster.draw(BotDifficulty.Tier.SQUIRE, -1, null, Callable(), []).id)
	var back := Tourney.from_wire(JSON.parse_string(JSON.stringify(t.to_dict())))
	assert_str(back.digest()).is_equal(t.digest())
	assert_str(back.name_of(back.entrant_of(2))).is_equal("Cy & Dot")
	assert_int(back.player_of("76561197960200001")).is_equal(1)


## The service's draw names every field for everyone, null where it has nothing (found at M28: str(null)
## is "<null>", and a solo was drawn as a couch pair with a partner of that name). The server reads its
## orders, which say nothing; the clients the service's word, which says null. Both must draw alike.
func test_the_services_nulls_draw_the_same_tourney_as_its_silence() -> void:
	var nulls := []
	for p: Dictionary in _people():
		var q := p.duplicate()
		if not q.has("guest"):
			q["guest"] = null
		nulls.append(q)
	var c := TourneyConfig.grand_public(&"county", 4)
	c.teams = 2
	var from_nulls := Tourney.draw_grand(c, 88, JSON.parse_string(JSON.stringify(nulls)))
	assert_str(from_nulls.digest()).is_equal(_grand().digest())
	assert_str(from_nulls.name_of(from_nulls.entrant_of(4))).is_equal("Fay")


## The server draws from its orders, every client from the service's draw message (settled at Start
## M27), and they must draw one bracket. Found at M28 twice over: the clients read the message's null
## guest as "<null>", and the server's orders made an empty guest "Rider" - each a couch pair that was
## not there.
func test_the_servers_orders_and_the_draw_message_draw_one_2v2_bracket() -> void:
	var config := {"ammo": 0, "couch": false, "final_bo5": true, "grade": "county", "landscape": "random", "online": 2,
		"partner": "knight", "rounds": 5, "season": "random", "size": 8, "teams": 2, "terrain": "random", "third": false,
		"time": "day", "weather": "random"}
	# As the service says it: every field for everyone, null where there is nothing.
	var message: Array = JSON.parse_string(JSON.stringify([
		{"account": "76561197961200008", "name": "Hal", "team": 0, "seat": "primary", "guest": null},
		{"account": "76561197961200009", "name": "Ivy", "team": 0, "seat": "second", "guest": null},
		{"account": "76561197961200010", "name": "Jo", "team": 1, "seat": "primary", "guest": null}]))
	var client := Tourney.draw_grand(TourneyConfig.from_dict(JSON.parse_string(JSON.stringify(config))), 3584898, message)
	# As the orders say it: a tier each, and no guest at all where there is none.
	var entrants := []
	for p: Dictionary in message:
		var q := p.duplicate()
		q["tier"] = "knight"
		q.erase("guest")
		entrants.append(q)
	var orders := ServerOrders.from_dict({"match": "m-x", "mode": "grand", "team": 2, "entrants": entrants,
		"tourney": {"config": config, "seed": 3584898}, "report_url": "x", "ready_url": "y"})
	var server := Tourney.draw_grand(orders.grand_config, orders.grand_seed, orders.entrants)
	assert_str(server.digest()).is_equal(client.digest())
	assert_str(server.name_of(server.entrant_of(2))).is_equal("Jo")
	assert_int((server.entrants[server.entrant_of(2)].knights as Array).size()).is_equal(1)
