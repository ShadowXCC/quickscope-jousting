extends GdUnitTestSuite
## The seating rule (M6): who is in which chair, when one machine holds two.
##
## [b]This is the test that exists because the old rule was not wrong, only
## unable to count.[/b] A seat keyed to a peer id answered every question in M1
## to M5 correctly, and goes on answering them plausibly once a machine has two
## players - it just answers about the wrong player. So the interesting cases
## here are the ones where a pair and a lone peer are indistinguishable at the
## peer level: a second claim, a move that must not evict a team-mate, a
## disconnect, and the default chair a joining player is given.

const A_PRIMARY := 0
const A_SECOND := 1
const B_PRIMARY := 2
const B_SECOND := 3
## As MatchRules.team_size reads for a duel and for a 2v2.
const DUEL := 1
const TEAM := 2

var _seats: SeatTable


func before_test() -> void:
	_seats = SeatTable.new()


func test_starts_empty() -> void:
	for target: int in SeatTable.TARGETS:
		assert_bool(_seats.is_free(target)).is_true()
		assert_int(_seats.peer_of(target)).is_equal(SeatTable.NOBODY)
	assert_int(_seats.free_seat(TEAM)).is_equal(A_PRIMARY)
	assert_array(_seats.seats_of(7)).is_empty()


## The balanced order, unchanged from M5: primaries before seconds, so two
## players who turn up separately meet as a duel rather than as a team of two.
func test_free_seats_fill_primaries_first() -> void:
	assert_int(_seats.free_seat(TEAM)).is_equal(A_PRIMARY)
	_seats.claim(A_PRIMARY, 11)
	assert_int(_seats.free_seat(TEAM)).is_equal(B_PRIMARY)
	_seats.claim(B_PRIMARY, 12)
	assert_int(_seats.free_seat(TEAM)).is_equal(A_SECOND)
	_seats.claim(A_SECOND, 13)
	assert_int(_seats.free_seat(TEAM)).is_equal(B_SECOND)
	_seats.claim(B_SECOND, 14)
	assert_int(_seats.free_seat(TEAM)).is_equal(-1)


## A second's chair is not part of a duel, so a full duel is two chairs and not
## four - the whole of what team_size does.
func test_a_duel_offers_two_chairs() -> void:
	assert_bool(SeatTable.is_offered(A_SECOND, DUEL)).is_false()
	assert_bool(SeatTable.is_offered(A_SECOND, TEAM)).is_true()
	_seats.claim(A_PRIMARY, 11)
	_seats.claim(B_PRIMARY, 12)
	assert_int(_seats.free_seat(DUEL)).is_equal(-1)
	assert_int(_seats.free_seat(TEAM)).is_equal(A_SECOND)


# --- One peer, two chairs ---

## The case the whole class is for: one peer in two chairs, told apart by slot.
func test_one_peer_holds_two_chairs() -> void:
	_seats.claim(B_PRIMARY, 42, 0)
	_seats.claim(B_SECOND, 42, 1)

	assert_array(_seats.seats_of(42)).is_equal([B_PRIMARY, B_SECOND])
	assert_int(_seats.slots_of(42)).is_equal(2)
	assert_int(_seats.seat_of(42, 0)).is_equal(B_PRIMARY)
	assert_int(_seats.seat_of(42, 1)).is_equal(B_SECOND)
	assert_int(_seats.seat_of(42, 2)).is_equal(-1)
	assert_bool(_seats.holds(42, B_SECOND)).is_true()
	assert_bool(_seats.holds(42, A_PRIMARY)).is_false()
	assert_int(_seats.occupants(RailsPath.LANE_B)).is_equal(2)
	assert_int(_seats.occupants(RailsPath.LANE_A)).is_equal(0)


## A couch duel: the same machine on both sides of the tilt. Allowed, because M6
## decided a local pair may take any two free chairs.
func test_a_pair_may_sit_on_opposite_lanes() -> void:
	_seats.claim(A_PRIMARY, 42, 0)
	_seats.claim(B_PRIMARY, 42, 1)
	assert_array(_seats.lanes_of(42)).is_equal([RailsPath.LANE_A, RailsPath.LANE_B])
	assert_int(_seats.occupants(RailsPath.LANE_A)).is_equal(1)
	assert_int(_seats.occupants(RailsPath.LANE_B)).is_equal(1)


## A claim is an owner, not an increment: re-seating slot 1 leaves slot 0 where
## it was.
func test_a_slot_is_not_a_count() -> void:
	_seats.claim(B_PRIMARY, 42, 0)
	_seats.claim(B_SECOND, 42, 1)
	_seats.vacate(B_SECOND)
	_seats.claim(A_SECOND, 42, 1)

	assert_int(_seats.seat_of(42, 0)).is_equal(B_PRIMARY)
	assert_int(_seats.seat_of(42, 1)).is_equal(A_SECOND)
	assert_bool(_seats.is_free(B_SECOND)).is_true()


## The disconnect case. Before M6 this vacated one chair because a peer could
## only hold one; a pair pulling its cable would have left its second player on
## the horse for the rest of the match, blocking a chair it could not drive.
func test_a_leaving_peer_empties_every_chair_it_held() -> void:
	_seats.claim(A_PRIMARY, 11)
	_seats.claim(B_PRIMARY, 42, 0)
	_seats.claim(B_SECOND, 42, 1)

	assert_array(_seats.vacate_peer(42)).is_equal([B_PRIMARY, B_SECOND])
	assert_bool(_seats.is_free(B_PRIMARY)).is_true()
	assert_bool(_seats.is_free(B_SECOND)).is_true()
	assert_int(_seats.peer_of(A_PRIMARY)).is_equal(11)
	assert_array(_seats.vacate_peer(99)).is_empty()


## Vacating never means "whoever is nearby": emptying a chair nobody is in
## leaves the table alone, and NOBODY is not an owner that can be looked up.
func test_nobody_is_not_an_owner() -> void:
	_seats.claim(A_PRIMARY, 11)
	assert_array(_seats.seats_of(SeatTable.NOBODY)).is_empty()
	assert_int(_seats.seat_of(SeatTable.NOBODY, 0)).is_equal(-1)
	assert_bool(_seats.holds(SeatTable.NOBODY, A_SECOND)).is_false()
	_seats.vacate(A_SECOND)
	assert_int(_seats.peer_of(A_PRIMARY)).is_equal(11)
	# And a chair emptied forgets the slot with the peer, so a stale 1 cannot
	# make an empty chair look like somebody's second player.
	_seats.claim(B_SECOND, 42, 1)
	_seats.vacate(B_SECOND)
	assert_int(_seats.slot_of(B_SECOND)).is_equal(0)


# --- Where a joining local player sits ---

## The default that makes the milestone's case the easy one: a second player
## joining a 2v2 sits beside the first, so a couch pair rides as a team.
func test_a_joining_player_sits_beside_the_first() -> void:
	_seats.claim(A_PRIMARY, 11)
	_seats.claim(A_SECOND, 12)
	_seats.claim(B_PRIMARY, 42, 0)

	assert_int(_seats.free_seat_beside(B_PRIMARY, TEAM)).is_equal(B_SECOND)
	# Where the plain balanced order would have put them on the other team: the
	# only chair it prefers is on lane A, as the enemy's second.
	_seats.vacate(A_SECOND)
	assert_int(_seats.free_seat(TEAM)).is_equal(A_SECOND)
	assert_int(_seats.free_seat_beside(B_PRIMARY, TEAM)).is_equal(B_SECOND)


## In a duel there is no chair beside anybody, so the second player goes to the
## other lane - which is the couch duel, and the only thing a 1v1 could mean.
func test_a_joining_player_in_a_duel_takes_the_other_lane() -> void:
	_seats.claim(A_PRIMARY, 42, 0)
	assert_int(_seats.free_seat_beside(A_PRIMARY, DUEL)).is_equal(B_PRIMARY)


## A full team falls back to the balanced order rather than refusing.
func test_a_joining_player_falls_back_when_the_team_is_full() -> void:
	_seats.claim(A_PRIMARY, 11)
	_seats.claim(B_PRIMARY, 42, 0)
	_seats.claim(B_SECOND, 12)
	assert_int(_seats.free_seat_beside(B_PRIMARY, TEAM)).is_equal(A_SECOND)
	# And an arena with nothing free says so rather than offering a taken chair.
	_seats.claim(A_SECOND, 13)
	assert_int(_seats.free_seat_beside(B_PRIMARY, TEAM)).is_equal(-1)


# --- The wire ---

## The mapping travels whole and is idempotent, which is what lets a late joiner
## need no catch-up path. Both halves have to travel, or a pair's two chairs
## arrive looking like one player sitting in two places.
func test_the_table_survives_the_wire() -> void:
	_seats.claim(A_PRIMARY, 11)
	_seats.claim(B_PRIMARY, 42, 0)
	_seats.claim(B_SECOND, 42, 1)

	var wire := _seats.to_dicts()
	var there := SeatTable.new()
	there.apply(wire[0], wire[1])

	assert_int(there.seat_of(42, 1)).is_equal(B_SECOND)
	assert_array(there.seats_of(42)).is_equal([B_PRIMARY, B_SECOND])
	assert_int(there.peer_of(A_PRIMARY)).is_equal(11)
	# Applied twice, because it is sent on every population change.
	there.apply(wire[0], wire[1])
	assert_array(there.seats_of(42)).is_equal([B_PRIMARY, B_SECOND])
	# And a copy, so a later claim on this side does not reach through.
	_seats.vacate(B_SECOND)
	assert_int(there.seat_of(42, 1)).is_equal(B_SECOND)


## A chair with a bot in it has an owner that is not a person, and no local
## players to tell apart.
func test_a_bot_owns_its_chair() -> void:
	_seats.claim(A_PRIMARY, 11)
	_seats.claim(B_PRIMARY, MatchSim.BOT_PEER_ID, 0)
	assert_bool(_seats.is_free(B_PRIMARY)).is_false()
	# A bot's chair is taken, so the next free one is a second's and not the one
	# the bot is in - which is what makes practice mode fill an arena rather than
	# hand out the same chair twice.
	assert_int(_seats.free_seat(TEAM)).is_equal(A_SECOND)
	assert_array(_seats.seats_of(MatchSim.BOT_PEER_ID)).is_equal([B_PRIMARY])
