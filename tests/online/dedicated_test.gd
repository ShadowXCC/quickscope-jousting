extends GdUnitTestSuite
## The dedicated server's pieces that are pure data (M24): join tickets, the server's orders, the
## report's signature - and the one rule a sim test can settle, that an absent rider can still be hit.
## The rest is tools/dedicated_check.sh, which needs real processes.

const KEY := "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
## Minted by tools/mint_ticket.py with the key above (bytes 0..31) - a second implementation, so the
## two agreeing is a check on both. iat 1795000000, two minutes to live, build 0.24.0.
const PY_TICKET := "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJxc2oiLCJtaWQiOiJtLXZlY3RvciIsInN1YiI6Ijc2NTYxMTkwMDAwMDAwMDAxIiwibmFtZSI6IkFubiIsImlhdCI6MTc5NTAwMDAwMCwiZXhwIjoxNzk1MDAwMTIwLCJqdGkiOiIwMGMwZmZlZTAwYzBmZmVlIiwiYmxkIjoiMC4yNC4wIn0.BaKsPOvoP-Fb-_BaO4yZWv50slaKU-M_j3DSnRfK_3Q"
const PY_TOKEN := "m239f558da657f5e"
const PY_SIG := "9eb2cfcbbb2861d10c4c429deeffbe2065d390b9a390592bb5c596d0def15a78"
## Minted by the service (service/src/Qsj.Service/Game/JoinTickets.cs, M25) with the same key: the
## third implementation. Its JSON escapes a name's non-ASCII and angle brackets as \uXXXX, upper case,
## where Python writes lower case, so the bytes differ from the Python minter's and must still read.
const CS_TICKET := "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJxc2oiLCJtaWQiOiJtLWNzMDAwMDAwMDAiLCJzdWIiOiI3NjU2MTE5MDAwMDAwMDAwMiIsIm5hbWUiOiJTZXIgXHUwMEM2bGxyaWMgXHUwMDNDQm9cdTAwM0UiLCJpYXQiOjE3OTUwMDAwMDAsImV4cCI6MTc5NTAwMDEyMCwianRpIjoiMDEyMzQ1Njc4OWFiY2RlZiIsImJsZCI6IjAuMjUuMCJ9.ic1qjm9DuV7OFppTy3tV7aWIxzPg1ix4ihVSlQsacYc"
const T0 := 1795000000
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")


func _key() -> PackedByteArray:
	return JoinTicket.key_from(KEY)


func _ticket(overrides := {}) -> String:
	var c := JoinTicket.claims_for("m-1", "76561190000000001", "Ann", T0, "0.24.0")
	c.merge(overrides, true)
	return JoinTicket.mint(_key(), c)


# --- Tickets ---

func test_a_ticket_made_here_reads_back() -> void:
	var read := JoinTicket.read(_ticket(), _key(), T0 + 5)
	assert_bool(read.ok).override_failure_message(String(read.why)).is_true()
	assert_str(String(read.claims.sub)).is_equal("76561190000000001")
	assert_str(String(read.claims.mid)).is_equal("m-1")
	assert_str(String(read.claims.name)).is_equal("Ann")


func test_a_ticket_the_python_minter_made_reads_here() -> void:
	var read := JoinTicket.read(PY_TICKET, _key(), T0 + 60)
	assert_bool(read.ok).override_failure_message(String(read.why)).is_true()
	assert_str(String(read.claims.jti)).is_equal("00c0ffee00c0ffee")
	assert_str(JoinTicket.seat_token("m-vector", "76561190000000001")).is_equal(PY_TOKEN)


func test_a_ticket_the_service_minted_reads_here() -> void:
	var read := JoinTicket.read(CS_TICKET, _key(), T0 + 60)
	assert_bool(read.ok).override_failure_message(String(read.why)).is_true()
	assert_str(String(read.claims.name)).is_equal("Ser " + String.chr(0xC6) + "llric <Bo>")
	assert_str(String(read.claims.mid)).is_equal("m-cs00000000")
	assert_str(String(read.claims.bld)).is_equal("0.25.0")


func test_the_report_signature_matches_the_python_one() -> void:
	var body := '{"match":"m-vector","reason":"complete"}'.to_utf8_buffer()
	assert_str(JoinTicket.sign_hex(_key(), body)).is_equal(PY_SIG)
	assert_str(MatchReport.signature(body, _key())).is_equal("sha256=" + PY_SIG)


func test_another_key_is_a_bad_signature() -> void:
	var read := JoinTicket.read(_ticket(), JoinTicket.new_key(), T0 + 5)
	assert_bool(read.ok).is_false()
	assert_str(String(read.why)).is_equal("bad signature")
	assert_dict(read.claims).is_empty()


func test_a_changed_claim_breaks_the_signature() -> void:
	var parts := _ticket().split(".")
	var claims: Dictionary = JoinTicket.peek(_ticket())
	claims.sub = "76561190000000002"
	var forged := "%s.%s.%s" % [parts[0], JoinTicket._b64url(JSON.stringify(claims).to_utf8_buffer()), parts[2]]
	var read := JoinTicket.read(forged, _key(), T0 + 5)
	assert_bool(read.ok).is_false()
	assert_str(String(read.why)).is_equal("bad signature")


func test_only_hs256_is_taken() -> void:
	for alg: String in ["none", "HS512", "RS256", ""]:
		var head := JoinTicket._b64url(JSON.stringify({"alg": alg, "typ": "JWT"}).to_utf8_buffer())
		var parts := _ticket().split(".")
		var read := JoinTicket.read("%s.%s.%s" % [head, parts[1], parts[2] if alg != "none" else ""], _key(), T0 + 5)
		assert_bool(read.ok).override_failure_message(alg).is_false()
		assert_str(String(read.why)).is_equal("wrong algorithm")


func test_an_expired_ticket_says_so_and_keeps_its_claims() -> void:
	var read := JoinTicket.read(_ticket(), _key(), T0 + JoinTicket.TTL_SEC + 1)
	assert_bool(read.ok).is_false()
	assert_bool(read.expired).is_true()
	assert_str(String(read.claims.sub)).is_equal("76561190000000001")


func test_a_long_lived_ticket_is_refused_whatever_its_signature() -> void:
	var read := JoinTicket.read(_ticket({"exp": T0 + JoinTicket.MAX_TTL_SEC + 1}), _key(), T0 + 5)
	assert_bool(read.ok).is_false()
	assert_str(String(read.why)).is_equal("lifetime too long")


func test_a_ticket_from_the_future_is_refused_past_the_skew() -> void:
	assert_bool(JoinTicket.read(_ticket(), _key(), T0 - JoinTicket.SKEW_SEC + 1).ok).is_true()
	var read := JoinTicket.read(_ticket(), _key(), T0 - JoinTicket.SKEW_SEC - 1)
	assert_str(String(read.why)).is_equal("issued in the future")


func test_nonsense_is_not_a_ticket() -> void:
	for junk: String in ["", "a.b", "a.b.c.d", "!!!.###.$$$", "eyJ.eyJ.x", _ticket().replace(".", "")]:
		assert_bool(JoinTicket.read(junk, _key(), T0).ok).override_failure_message(junk).is_false()
	assert_bool(JoinTicket.read(_ticket(), PackedByteArray(), T0 + 5).ok).is_false()


func test_a_ticket_missing_a_claim_is_refused() -> void:
	for field: String in ["mid", "sub", "jti", "bld", "iat", "exp"]:
		var c := JoinTicket.claims_for("m-1", "1", "Ann", T0, "0.24.0")
		c.erase(field)
		assert_bool(JoinTicket.read(JoinTicket.mint(_key(), c), _key(), T0 + 5).ok).override_failure_message(field).is_false()


func test_the_seat_token_is_never_the_ticket_and_differs_by_match() -> void:
	var token := JoinTicket.seat_token("m-1", "76561190000000001")
	assert_bool(_ticket().contains(token)).is_false()
	assert_int(token.length()).is_less_equal(Room.TOKEN_MAX)
	assert_str(token).is_not_equal(JoinTicket.seat_token("m-2", "76561190000000001"))
	assert_str(token).is_not_equal(JoinTicket.seat_token("m-1", "76561190000000002"))
	assert_str(token).is_equal(JoinTicket.seat_token("m-1", "76561190000000001"))


func test_a_key_round_trips_through_its_text() -> void:
	var key := JoinTicket.new_key()
	assert_int(key.size()).is_equal(32)
	assert_bool(JoinTicket.key_from(JoinTicket.key_text(key)) == key).is_true()
	assert_int(JoinTicket.key_from("not base64!").size()).is_equal(0)


# --- Orders ---

func _orders(extra := {}) -> ServerOrders:
	var d := {"match": "m-1", "mode": "ranked", "team": 1, "fill_tier": "champion",
		"seats": [{"account": "1", "target": 0}, {"account": "2", "target": 2}],
		"report_url": "https://example.invalid/r", "ready_url": "https://example.invalid/ready", "ticket_key": KEY}
	d.merge(extra, true)
	return ServerOrders.from_dict(d)


func test_orders_read_whole() -> void:
	var o := _orders()
	assert_bool(o.ok()).override_failure_message(o.why).is_true()
	assert_bool(o.is_ranked()).is_true()
	assert_int(o.target_of("2")).is_equal(2)
	assert_str(o.fill_tier).is_equal("champion")
	assert_int(o.ticket_key.size()).is_equal(32)
	assert_str(o.ready_url).is_equal("https://example.invalid/ready")
	# The plan's defaults (docs/DESIGN.md, settled at Start M24).
	assert_float(o.join_sec).is_equal(90.0)
	assert_float(o.ready_sec).is_equal(30.0)
	assert_float(o.return_sec).is_equal(60.0)
	assert_float(o.lifetime_sec).is_equal(5400.0)


func test_orders_without_a_match_or_a_seat_or_a_known_mode_are_refused() -> void:
	assert_bool(_orders({"match": ""}).ok()).is_false()
	assert_bool(_orders({"seats": []}).ok()).is_false()
	assert_bool(_orders({"mode": "deathmatch"}).ok()).is_false()


func test_orders_drop_a_seat_twice_taken_an_account_twice_named_and_a_chair_not_offered() -> void:
	var o := _orders({"seats": [{"account": "1", "target": 0}, {"account": "2", "target": 0},
		{"account": "1", "target": 2}, {"account": "3", "target": 1}, {"account": "4", "target": 9},
		{"account": "5", "target": 3}, "junk"]})
	# 1 in chair 0; 2 wanted 0 too; 1 again; 3 in a second's chair a 1v1 does not offer; 4 nowhere;
	# 5 in B's second's chair, likewise.
	assert_int(o.seats.size()).is_equal(1)
	var two := _orders({"team": 2, "seats": [{"account": "1", "target": 0}, {"account": "3", "target": 1}]})
	assert_int(two.seats.size()).is_equal(2)


func test_orders_clamp_what_they_are_given() -> void:
	var o := _orders({"join_sec": -5, "lifetime_sec": 1e9, "port": 99999, "team": 7, "fill_tier": "dummy"})
	assert_float(o.join_sec).is_equal(1.0)
	assert_float(o.lifetime_sec).is_equal(6.0 * 3600.0)
	assert_int(o.port).is_equal(65535)
	assert_int(o.team).is_equal(Hitboxes.SEATS_PER_MOUNT)
	# A stand-in knight shoots back: a dummy is no opponent to finish a match against.
	assert_str(o.fill_tier).is_equal("knight")


func test_the_rules_are_the_standard_joust_with_named_knights() -> void:
	var r := _orders({"team": 2, "wins": 2}).rules()
	assert_int(r.team_size).is_equal(2)
	assert_int(r.rounds_to_win).is_equal(2)
	assert_int(r.rounds_per_pass).is_equal(MatchRules.STANDARD_ROUNDS)
	assert_str(r.bot_key).is_equal("champion")
	assert_str(r.bot_style).is_equal("random")
	assert_bool(r.has_pin()).is_false()


func test_the_description_never_names_a_key() -> void:
	var o := _orders({"report_key": KEY})
	assert_bool(o.describe().contains(KEY)).is_false()


# --- The absent rider ---

## docs/DESIGN.md: "Their rider rides on, neutral, and can still be hit." Until M24 a departure
## emptied the chair, and an empty chair has no volumes.
func test_an_absent_rider_can_still_be_hit_and_an_empty_chair_cannot() -> void:
	var layout := ArenaLayout.new()
	var rails := RailsPath.with_layout(layout)
	var tuning := RifleTuning.new()
	var lag := LagCompensation.create(rails, StaticWorld.from_layout(layout), tuning)
	var victim: Mount = auto_free(MOUNT_SCENE.instantiate())
	victim.configure(RailsPath.LANE_B, rails, RiderTuning.new(), tuning)
	add_child(victim)
	var rider := victim.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var eye := Vector3(-2.0, Hitboxes.HEAD_CENTRE.y, -100.0)
	var answers := {}
	for peer: int in [MatchSim.ABSENT_PEER_ID, SeatTable.NOBODY]:
		rider.peer_id = peer
		victim.distance = 250.0
		victim.lateral = 4.0
		victim.lean = 0.0
		victim.apply_transform()
		lag.history_for(RailsPath.LANE_B).clear()
		lag.record(RailsPath.LANE_B, 100, victim)
		var head := lag.history_for(RailsPath.LANE_B).at(100).pose(rails, RailsPath.LANE_B) * Hitboxes.HEAD_CENTRE
		var res := lag.resolve_at(RailsPath.LANE_A, 100, 100, eye, (head - eye).normalized(), 500.0)
		answers[peer] = res.hit.zone
	assert_int(int(answers[MatchSim.ABSENT_PEER_ID])).is_equal(Hitboxes.ZONE_HEAD)
	assert_int(int(answers[SeatTable.NOBODY])).is_not_equal(Hitboxes.ZONE_HEAD)
	assert_bool(MatchSim.ABSENT_PEER_ID < 0 and MatchSim.ABSENT_PEER_ID != MatchSim.BOT_PEER_ID).is_true()


# --- 2v2 (M28) ---

## A matchmade 2v2's table (settled at Start M28): a couch pair is one account in two chairs side by
## side, slot 0 and slot 1; a knight second is a chair with a tier and no account.
func test_orders_seat_a_couch_pair_and_knight_seconds() -> void:
	var o := _orders({"team": 2, "seats": [
		{"account": "1", "target": 0, "slot": 0}, {"account": "1", "target": 1, "slot": 1, "name": "Bo"},
		{"account": "2", "target": 2}],
		"knights": [{"target": 3, "tier": "squire"}]})
	assert_bool(o.ok()).override_failure_message(o.why).is_true()
	assert_array(Array(o.accounts())).is_equal(["1", "2"])
	assert_array(o.targets_of("1")).is_equal([0, 1])
	assert_str(o.guest_of("1")).is_equal("Bo")
	assert_str(o.guest_of("2")).is_equal("")
	assert_int(o.knights.size()).is_equal(1)
	assert_str(String(o.knights[0].tier)).is_equal("squire")


func test_orders_refuse_a_couch_pair_across_lanes_a_second_slot_first_and_a_knight_in_a_taken_chair() -> void:
	var o := _orders({"team": 2, "seats": [
		{"account": "1", "target": 0}, {"account": "1", "target": 2, "slot": 1},
		{"account": "3", "target": 3, "slot": 1}, {"account": "1", "target": 1, "slot": 0}],
		"knights": [{"target": 0, "tier": "knight"}, {"target": 1, "tier": "dummy"}]})
	# 1 across lanes, 3 with no first chair, and 1's slot 0 twice: all dropped.
	assert_int(o.seats.size()).is_equal(1)
	# The knight in 0 sits where 1 does; the one in 1 rides at the orders' tier, never a dummy.
	assert_int(o.knights.size()).is_equal(1)
	assert_int(int(o.knights[0].target)).is_equal(1)
	assert_str(String(o.knights[0].tier)).is_equal(o.fill_tier)


func test_a_couch_pair_is_held_in_both_chairs_by_its_one_token() -> void:
	var sim := MatchSim.new()
	sim.rules = MatchRules.new()
	sim.rules.team_size = 2
	add_child(sim)
	await get_tree().process_frame
	var was := NetClock.is_server
	NetClock.is_server = true
	sim.seat_people({"tok-a": [0, 1], "tok-b": 2})
	assert_array(sim.seats.seats_of_token("tok-a")).contains_exactly_in_any_order([0, 1])
	assert_int(sim.seats.slot_of(1)).is_equal(1)
	assert_array(sim.seats.seats_of_token("tok-b")).is_equal([2])
	NetClock.is_server = was
	sim.queue_free()
