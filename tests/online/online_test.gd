extends GdUnitTestSuite
## The queue's client (M26) where it is pure: what the service says turned into state, the lines a
## player reads, and the orders' new fields. The rest - a real queue, a real server - is
## tools/queue_check.sh.

const ONLINE := preload("res://scripts/online/online.gd")


func _online() -> Node:
	# Not the autoload, and never in the tree: no banner, no socket, no service.
	var o: Node = ONLINE.new()
	o.disabled = true
	return auto_free(o)


# --- What the service says ---

func test_hello_says_whether_this_build_may_queue_and_where_it_stands() -> void:
	var o := _online()
	o._on_message({"op": "hello", "steam_id": "7656", "can_queue": false, "why": "Update the game.",
		"standing": {"tier": "", "placements": 3, "of": 5, "label": "Unranked · 3/5"},
		"queues": {"casual": {"open": true, "message": ""}, "ranked": {"open": false, "message": "Not open yet."}}})
	assert_bool(o.can_queue).is_false()
	assert_str(o.why_not).is_equal("Update the game.")
	assert_str(String(o.standing.label)).is_equal("Unranked · 3/5")
	assert_bool(bool(o.switches.ranked.open)).is_false()


func test_status_keeps_the_queues_and_the_wait_from_the_services_clock() -> void:
	var o := _online()
	o._on_message({"op": "status", "queued": ["casual", "ranked"], "since": 1000, "now": 31000,
		"searching": {"casual": 3, "ranked": 1}, "servers_busy": false})
	assert_array(Array(o.queued)).contains_exactly(["casual", "ranked"])
	assert_int(o.waited()).is_between(29, 31)
	assert_int(int(o.searching.casual)).is_equal(3)
	o._on_message({"op": "status", "queued": [], "since": 0, "now": 32000, "searching": {}})
	assert_bool(o.is_queued()).is_false()
	assert_int(o.waited()).is_equal(0)


func test_a_found_match_opens_a_prompt_once_and_remembers_the_queues_for_requeue() -> void:
	var o := _online()
	var opened: Array = []
	o.found.connect(func(mode: String) -> void: opened.append(mode))
	o._on_message({"op": "status", "queued": ["casual", "ranked"], "since": 1, "now": 2})
	o._on_message({"op": "found", "id": "f-1", "mode": "ranked", "seconds": 15, "count": 0, "of": 2})
	o._on_message({"op": "found", "id": "f-1", "mode": "ranked", "seconds": 12, "count": 0, "of": 2})
	assert_array(opened).contains_exactly(["ranked"])
	assert_array(Array(o.last_queues)).contains_exactly(["casual", "ranked"])
	assert_bool(o.is_queued()).is_false()
	assert_int(o.prompt_left()).is_between(11, 12)
	o._on_message({"op": "accepted", "count": 1, "of": 2, "you": true})
	assert_bool(bool(o.prompt.you)).is_true()
	o._on_message({"op": "requeued", "message": "Opponent didn't accept. Back in queue."})
	assert_bool(o.prompt.is_empty()).is_true()


func test_ready_hands_over_a_ride_with_the_address_and_ticket() -> void:
	var o := _online()
	var rides: Array = []
	o.ride.connect(func(intent: Dictionary) -> void: rides.append(intent))
	o._on_message({"op": "found", "id": "f-2", "mode": "casual", "seconds": 15})
	o._on_message({"op": "ready", "mode": "casual", "match": "m-1", "address": "10.1.2.3:47910", "ticket": "t.t.t"})
	assert_int(rides.size()).is_equal(1)
	var intent: Dictionary = rides[0]
	assert_str(String(intent.address)).is_equal("10.1.2.3")
	assert_int(int(intent.port)).is_equal(47910)
	assert_str(String(intent.ticket)).is_equal("t.t.t")
	assert_str(String(intent.matchmade)).is_equal("casual")
	assert_str(String(intent.mode)).is_equal("join")
	assert_str(o.riding).is_equal("casual")
	assert_bool(o.prompt.is_empty()).is_true()


func test_a_match_once_ridden_is_never_ridden_again() -> void:
	# The service repeats "ready" to a client that reconnects in the handover; back on the queue page
	# after the match, that must not send the player to the same server.
	var o := _online()
	var rides: Array = []
	o.ride.connect(func(intent: Dictionary) -> void: rides.append(intent))
	var ready := {"op": "ready", "mode": "casual", "match": "m-9", "address": "10.1.2.3:47910", "ticket": "t.t.t"}
	o._on_message(ready)
	o._on_message(ready)
	assert_int(rides.size()).is_equal(1)


func test_a_ban_closes_the_line_with_its_reason() -> void:
	var o := _online()
	o._on_message({"op": "status", "queued": ["ranked"], "since": 1, "now": 2})
	o._on_message({"op": "closed", "why": "banned", "message": "Banned. Cheating."})
	assert_int(o.link).is_equal(o.Link.FAILED)
	assert_str(o.link_error).is_equal("Banned. Cheating.")
	assert_bool(o.is_queued()).is_false()


func test_pong_measures_the_ping() -> void:
	var o := _online()
	o._on_message({"op": "pong", "t": Time.get_ticks_msec() - 160})
	assert_int(o.ping_ms).is_between(160, 400)
	assert_bool(o.high_ping()).is_true()


# --- What a player reads ---

func test_the_rating_line_under_the_score() -> void:
	assert_str(ONLINE.rating_line({"after": "Knight II", "up": true})).is_equal("Knight II ↑")
	assert_str(ONLINE.rating_line({"after": "Knight II", "up": false})).is_equal("Knight II ↓")
	assert_str(ONLINE.rating_line({"after": "Knight I", "promoted": true, "up": true})).is_equal("Promoted: Knight I")
	assert_str(ONLINE.rating_line({"after": "Squire III", "placed": true})).is_equal("Placed: Squire III")
	assert_str(ONLINE.rating_line({"after": "Unranked · 4/5", "placement": 4, "of": 5})).is_equal("Placement 4/5")
	assert_str(ONLINE.rating_line({})).is_equal("")
	assert_str(ONLINE.rating_line({"pending": true})).is_equal("")


func test_discord_shows_the_queues_and_the_players_own_tier_in_ranked() -> void:
	var o := _online()
	o.standing = {"label": "Knight II"}
	o.queued = PackedStringArray(["casual"])
	assert_str(o.queue_line()).is_equal("In the casual queue")
	o.queued = PackedStringArray(["casual", "ranked"])
	assert_str(o.queue_line()).is_equal("In the casual and ranked queues · Knight II")
	o.queued = PackedStringArray()
	assert_str(o.queue_line()).is_equal("")
	o.riding = "ranked"
	assert_str(o.match_line("Rain, dusk")).is_equal("Ranked Joust · Knight II · Rain, dusk")
	o.riding = "casual"
	assert_str(o.match_line("Rain, dusk")).is_equal("Casual Joust 1v1 · Rain, dusk")


func test_the_banner_names_the_queues_and_the_wait() -> void:
	assert_str(ONLINE.queues_label(PackedStringArray(["ranked", "casual"]))).is_equal("Casual + Ranked")
	assert_str(ONLINE.queues_label(PackedStringArray(["ranked"]))).is_equal("Ranked")
	assert_str(ONLINE.clock_text(84)).is_equal("1:24")
	assert_str(ONLINE.clock_text(5)).is_equal("0:05")


func test_an_iso_time_from_the_service_reads_as_unix() -> void:
	assert_int(ONLINE._unix_of("2026-11-20T01:00:00+00:00")).is_equal(1795136400)
	assert_int(ONLINE._unix_of("2026-11-20T01:00:00.1234567Z")).is_equal(1795136400)


# --- The orders' new fields (M26) ---

func test_orders_carry_each_seats_stand_in_tier_and_the_rematch_url() -> void:
	var o := ServerOrders.from_dict({"match": "m-1", "mode": "casual", "wins": 3,
		"rematch_url": "http://s/v1/servers/m-1/rematch", "fill_tier": "knight",
		"seats": [{"account": "a", "target": 0, "tier": "squire"}, {"account": "b", "target": 2},
			{"account": "c", "target": 1, "tier": "nonsense"}]})
	assert_str(o.rematch_url).is_equal("http://s/v1/servers/m-1/rematch")
	assert_int(o.wins).is_equal(3)
	assert_str(o.tier_of("a")).is_equal("squire")
	assert_str(o.tier_of("b")).is_equal("knight")
	assert_str(o.tier_of("nobody")).is_equal("knight")
	var bad := ServerOrders.from_dict({"match": "m-1", "mode": "ranked", "team": 2,
		"seats": [{"account": "c", "target": 1, "tier": "nonsense"}]})
	assert_str(bad.tier_of("c")).is_equal("knight")


# --- 2v2 (M28) ---

func test_discord_says_2v2_with_the_2v2_tier_in_ranked() -> void:
	var o := _online()
	o.standing = {"label": "Knight II"}
	o.standing_2v2 = {"label": "Squire I"}
	o.queued = PackedStringArray(["casual_2v2"])
	assert_str(o.queue_line()).is_equal("In the 2v2 queue")
	o.queued = PackedStringArray(["ranked_2v2"])
	assert_str(o.queue_line()).is_equal("In the 2v2 queue · Squire I")
	o.queued = PackedStringArray(["ranked", "ranked_2v2"])
	assert_str(o.queue_line()).is_equal("In the ranked queue · Knight II")
	o.riding = "ranked"
	o.riding_team = 2
	assert_str(o.match_line("Rain, dusk")).is_equal("Ranked 2v2 · Squire I · Rain, dusk")
	o.riding = "casual"
	assert_str(o.match_line("Rain, dusk")).is_equal("Casual 2v2 · Rain, dusk")


func test_the_banner_and_the_pages_name_the_2v2_queues() -> void:
	assert_str(ONLINE.queues_label(PackedStringArray(["casual_2v2"]))).is_equal("Casual 2v2")
	assert_str(ONLINE.queues_label(PackedStringArray(["ranked_2v2", "ranked"]))).is_equal("Ranked + Ranked 2v2")
	assert_str(ONLINE.queue_of("casual", 2)).is_equal("casual_2v2")
	assert_str(ONLINE.queue_of("ranked", 1)).is_equal("ranked")


func test_a_stayer_whose_partner_left_reads_no_loss() -> void:
	assert_str(ONLINE.rating_line({"spared": true})).is_equal("Partner left. No loss.")
