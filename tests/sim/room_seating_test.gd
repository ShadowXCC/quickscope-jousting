extends GdUnitTestSuite
## The lobby room's hands on the match (M15, docs/UI_FLOW.md §4.9), on a real [MatchSim] in the
## tree with this process playing host and nobody else connected.
##
## [b]Why a sim and not a table.[/b] The rules are small - a held start, closed seating, a bot that
## makes way, rules that un-ready everyone - but each is a line in a seating path the harnesses run
## thousands of times with every switch off, so what matters is that each switch does exactly its
## one thing, and that the off position is v0.14.0's behaviour.

const A1 := 0
const A2 := 1
const B1 := 2
const B2 := 3
const STRANGER := 55

var _sim: MatchSim
var _was_server := false


func before_test() -> void:
	_was_server = NetClock.is_server
	NetClock.is_server = true
	_sim = auto_free(MatchSim.new())
	_sim.rules = MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 2, "knight")
	_sim.local_players = 1
	add_child(_sim)
	_sim.begin(true)


func after_test() -> void:
	NetClock.is_server = _was_server


func test_the_host_sits_down_on_begin() -> void:
	assert_int(_sim.seats.peer_of(A1)).is_equal(1)


func test_a_bot_of_any_tier_in_any_empty_chair() -> void:
	assert_bool(_sim.seat_bot(B1, "champion")).is_true()
	assert_bool(_sim.seat_bot(A2, "squire")).is_true()
	assert_int(_sim.seats.peer_of(B1)).is_equal(MatchSim.BOT_PEER_ID)
	assert_str(_sim.rules.bot_for(B1).key()).is_equal("champion")
	assert_str(_sim.rules.bot_for(A2).key()).is_equal("squire")
	# A chair nobody named falls back to the rules' one tier, as before M15.
	assert_str(_sim.rules.bot_for(B2).key()).is_equal("knight")
	# A tier change on a bot's chair keeps the bot and changes the tier.
	assert_bool(_sim.seat_bot(B1, "dummy")).is_true()
	assert_str(_sim.rules.bot_key_for(B1)).is_equal("dummy")
	# A person's chair is not the host's to fill.
	assert_bool(_sim.seat_bot(A1, "knight")).is_false()
	assert_int(_sim.seats.peer_of(A1)).is_equal(1)


func test_clearing_a_chair_takes_the_bot_and_its_tier() -> void:
	_sim.seat_bot(B1, "champion")
	assert_bool(_sim.clear_chair(B1)).is_true()
	assert_bool(_sim.seats.is_free(B1)).is_true()
	assert_bool(_sim.rules.chair_bots.has(B1)).is_false()
	assert_bool(_sim.clear_chair(A1)).override_failure_message("a person is not cleared").is_false()


## Off, a full arena turns an arrival away, as it always did; on, a bot makes way (decided at
## Start M15).
func test_a_bot_makes_way_only_when_asked_to() -> void:
	for target: int in [A2, B1, B2]:
		_sim.seat_bot(target, "knight")
	_sim._seat_local_players(STRANGER, 1)
	assert_array(_sim.seats.seats_of(STRANGER)).is_empty()
	_sim.bots_yield = true
	_sim._seat_local_players(STRANGER, 1)
	# Primaries first, as a free chair would have been dealt.
	assert_int(_sim.seats.seat_of(STRANGER)).is_equal(B1)
	assert_bool(_sim.rules.chair_bots.has(B1)).is_false()
	assert_int(_sim.bot_seats().size()).is_equal(2)


func test_a_person_may_take_a_bots_chair_in_a_room() -> void:
	_sim.seat_bot(B1, "knight")
	_sim.request_seat(B1, 0)
	assert_int(_sim.seats.peer_of(B1)).is_equal(MatchSim.BOT_PEER_ID)
	_sim.bots_yield = true
	_sim.request_seat(B1, 0)
	assert_int(_sim.seats.peer_of(B1)).is_equal(1)
	assert_bool(_sim.seats.is_free(A1)).is_true()


## Shut while a match rides: an arrival is not seated and nobody moves, and the bench is seated
## when the doors open again.
func test_closed_seating_makes_a_spectator_and_opening_seats_them() -> void:
	_sim.seating_open = false
	_sim._on_peer_joined(STRANGER)
	_sim._wanted[STRANGER] = 1
	assert_array(_sim.seats.seats_of(STRANGER)).is_empty()
	_sim.request_seat(B1, 0)
	assert_int(_sim.seats.peer_of(A1)).override_failure_message("nobody moves mid-match").is_equal(1)
	assert_int(_sim.seat_waiting()).is_equal(0)
	_sim.seating_open = true
	# seat_waiting asks the multiplayer API who is connected, and nobody is: so the bench is seated
	# through the same top-up path the room uses for a known peer.
	_sim._seat_local_players(STRANGER, int(_sim._wanted[STRANGER]))
	assert_int(_sim.seats.seat_of(STRANGER)).is_equal(B1)


func test_a_held_start_waits_for_the_room() -> void:
	_sim.hold_start = true
	_sim.require_ready = true
	_sim.seat_bot(B1, "knight")
	assert_bool(_sim.can_start()).override_failure_message("the host is not ready yet").is_false()
	_sim.set_local_ready(true, 0)
	assert_bool(_sim.can_start()).is_true()
	assert_int(_sim.flow.latest().phase).is_equal(RoundFlow.PHASE_FORMING)
	assert_bool(_sim.start_held()).is_true()
	assert_int(_sim.flow.latest().phase).is_not_equal(RoundFlow.PHASE_FORMING)


## Off, a filled and ready arena forms its own first round: v0.14.0, which every harness needs.
func test_without_a_hold_the_arena_rides_by_itself() -> void:
	_sim.seat_bot(B1, "knight")
	assert_int(_sim.flow.latest().phase).is_not_equal(RoundFlow.PHASE_FORMING)


func test_new_rules_unready_everyone_and_empty_the_seconds() -> void:
	_sim.hold_start = true
	_sim.require_ready = true
	_sim.seat_bot(A2, "squire")
	_sim.seat_bot(B1, "knight")
	_sim.set_local_ready(true, 0)
	assert_bool(_sim.is_ready(A1)).is_true()
	var duel := _sim.rules.copy()
	duel.team_size = 1
	_sim.set_rules(duel)
	assert_int(_sim.rules.team_size).is_equal(1)
	assert_bool(_sim.is_ready(A1)).override_failure_message("a new rule asks again").is_false()
	assert_bool(_sim.seats.is_free(A2)).override_failure_message("a duel has no second").is_true()
	assert_bool(_sim.rules.chair_bots.has(A2)).is_false()
	assert_str(_sim.rules.bot_key_for(B1)).override_failure_message("a kept chair keeps its bot").is_equal("knight")
	assert_bool(_sim.is_ready(B1)).override_failure_message("a bot is always ready").is_true()


func test_the_rules_hold_while_a_match_rides() -> void:
	_sim.seating_open = false
	var other := _sim.rules.copy()
	other.rounds_to_win = 9
	_sim.set_rules(other)
	assert_int(_sim.rules.rounds_to_win).is_equal(3)


# --- Named knights (M19) ---

func test_a_tier_in_a_chair_is_a_named_knight_when_the_rules_ask_for_them() -> void:
	_sim.rules.bot_style = "rusher"
	assert_bool(_sim.seat_bot(B1, "banneret")).is_true()
	var k := _sim.rules.knight_for(B1)
	assert_object(k).is_not_null()
	assert_int(k.tier).is_equal(BotDifficulty.Tier.BANNERET)
	assert_int(k.style).is_equal(BotStyle.Style.RUSHER)
	assert_str(_sim.rules.bot_for(B1).key()).is_equal(k.id)
	# A knight wears its own camo, on the paint path.
	assert_str(String(_sim._seat_loadout(B1).horse)).is_equal(String(k.horse))
	assert_int(CamoDresser.device_of(_sim, B1)).is_equal(k.device)


func test_filling_the_chairs_draws_different_knights() -> void:
	_sim.rules.bot_style = "random"
	_sim.fill_bot_seats()
	var ids := {}
	for target: int in [A2, B1, B2]:
		var k := _sim.rules.knight_for(target)
		assert_object(k).override_failure_message("chair %d has no knight" % target).is_not_null()
		assert_int(k.tier).is_equal(BotDifficulty.Tier.KNIGHT)
		ids[k.id] = true
	assert_int(ids.size()).is_equal(3)


func test_without_a_style_a_tier_is_a_plain_bot_as_before() -> void:
	assert_bool(_sim.seat_bot(B1, "champion")).is_true()
	assert_object(_sim.rules.knight_for(B1)).is_null()
	assert_str(_sim.rules.bot_for(B1).key()).is_equal("champion")
	assert_int(CamoDresser.device_of(_sim, B1)).is_equal(Heraldry.NONE)


func test_a_knight_can_be_seated_by_id_and_an_unknown_one_cannot() -> void:
	var k := Roster.all()[9]
	assert_bool(_sim.seat_bot(B2, k.id)).is_true()
	assert_object(_sim.rules.knight_for(B2)).is_same(k)
	assert_bool(_sim.seat_bot(B1, "k999")).is_false()
