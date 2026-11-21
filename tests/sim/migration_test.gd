extends GdUnitTestSuite
## The pure logic host migration rests on (M9).
##
## [b]Two of the three things a migration gets wrong are invisible from a
## screen.[/b] A rebased tick is off by a number nobody can see; a chair handed
## back to the wrong person looks exactly like a chair handed back to the right
## one until somebody shoots. Both are arithmetic over data, so both are tested
## here rather than argued about over four processes - which is the same division
## tools/migration_check.sh assumes: it measures the handover, these measure what
## the handover is made of.
##
## The third - whether a dead host is noticed, dialled around and taken over
## from - needs real processes and real sockets, and is the check's.

const TICK := 1.0 / 60.0
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _tuning: RiderTuning
var _rails: RailsPath


func before_test() -> void:
	_layout = ArenaLayout.new()
	_layout.pass_separations = PackedFloat32Array([500.0, 380.0, 280.0])
	_tuning = RiderTuning.new()
	_rails = RailsPath.with_layout(_layout)


func _make_mount(lane: int) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, _tuning, RifleTuning.new())
	add_child(mount)
	mount.place_for_pass(500.0)
	return mount


## A pair with something to lose: wounds, a ripped plate, a degraded horse and
## rounds in the chamber, all dated to ticks in one epoch.
func _wounded_pair(at_tick: int) -> Dictionary:
	var mounts := {
		RailsPath.LANE_A: _make_mount(RailsPath.LANE_A),
		RailsPath.LANE_B: _make_mount(RailsPath.LANE_B),
	}
	var a: Mount = mounts[RailsPath.LANE_A]
	var b: Mount = mounts[RailsPath.LANE_B]
	a.take_horse_hit(at_tick - 300)
	a.take_horse_hit(at_tick - 90)
	a.rifle.ammo = 2
	b.rifle.ammo = 1
	var primary := a.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	primary.peer_id = 884422
	primary.wound_ticks = PackedInt32Array([at_tick - 450, at_tick - 12])
	primary.graze_tick = at_tick - 200
	var second := a.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.peer_id = 884422
	second.shield_broken_tick = at_tick - 60
	var enemy := b.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	enemy.peer_id = 17
	enemy.death_tick = at_tick - 5
	return mounts


# --- Rebasing: the tick is the thing that does not survive ---

func test_rebasing_moves_every_remembered_tick_by_one_offset() -> void:
	# The fault this exists for: netfox sets its counter back to zero in
	# NetworkTime.start, so a snapshot taken at tick 9000 and restored as it
	# stands describes a match whose every wound lands 9000 ticks from now -
	# which reads as a pair of unhurt riders with whole plates.
	var mounts := _wounded_pair(9000)
	var snapshot := MatchState.capture(9000, mounts)
	snapshot.timeline = [[8400, RoundFlow.PHASE_CHARGE, 1, 2], [9300, RoundFlow.PHASE_CROSS, 1, 2]]

	# Taken over by a peer whose clock has just started: its "now" is 0.
	snapshot.rebase(0 - 9000)

	assert_int(snapshot.tick).is_equal(0)
	var a := snapshot.riders[RailsPath.LANE_A] as MatchState.RiderSnapshot
	assert_array(Array(a.horse_hit_ticks)).is_equal([-300, -90])
	var primary := a.seats[Hitboxes.SEAT_PRIMARY] as MatchState.SeatSnapshot
	assert_array(Array(primary.wound_ticks)).is_equal([-450, -12])
	assert_int(primary.graze_tick).is_equal(-200)
	# A phase still in the future stays in the future, and one already in force
	# stays in force: the whole account moves, so every "how long ago" survives.
	assert_array(snapshot.timeline).is_equal([
		[-600, RoundFlow.PHASE_CHARGE, 1, 2], [300, RoundFlow.PHASE_CROSS, 1, 2],
	])


func test_a_state_older_than_the_new_epoch_still_happened() -> void:
	# M29: a successor's clock starts at zero, so a plate ripped away before the snapshot was
	# rebased to a negative tick - which is "never" - and came out of the handover whole. A death
	# the same way would have stood a dead rider back up.
	var mounts := _wounded_pair(989)
	var second := (mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.peer_id = 7
	second.shield_broken_tick = 943
	var snapshot := MatchState.capture(989, mounts)
	snapshot.rebase(0 - 989)
	var restored := _wounded_pair(0)
	snapshot.restore(restored, false)
	var back := (restored[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_SECOND) as Rider
	assert_int(back.shield_broken_tick).is_equal(0)
	assert_bool(back.shield_intact_at(0)).is_false()
	assert_bool(back.shield_intact_at(90)).is_false()
	var enemy := (restored[RailsPath.LANE_B] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	assert_bool(enemy.is_alive_at(90)).is_false()
	assert_int(MatchState.shift_event(943, -989)).is_equal(0)
	assert_int(MatchState.shift_event(-1, -989)).is_equal(-1)


func test_rebasing_leaves_never_alone() -> void:
	# -1 means "this did not happen", and arithmetic on it would make it happen:
	# a rider whose plate was whole would come out of a migration with it ripped
	# away at a tick in the past.
	var mounts := _wounded_pair(500)
	var snapshot := MatchState.capture(500, mounts)
	var untouched := snapshot.riders[RailsPath.LANE_B] as MatchState.RiderSnapshot
	var second := untouched.seats[Hitboxes.SEAT_SECOND] as MatchState.SeatSnapshot
	assert_int(second.death_tick).is_equal(-1)
	assert_int(second.shield_broken_tick).is_equal(-1)

	snapshot.rebase(-500)

	assert_int(second.death_tick).is_equal(-1)
	assert_int(second.shield_broken_tick).is_equal(-1)
	assert_int(MatchState.shift_tick(-1, 4000)).is_equal(-1)
	assert_int(MatchState.shift_tick(0, 4000)).is_equal(4000)


func test_a_rebased_wound_is_still_the_same_wound() -> void:
	# The claim that matters, stated the way the simulation asks it: Damage reads
	# condition by asking "how wounded was this rider at tick N", so a rebased
	# snapshot has to answer that identically in the new epoch.
	var mounts := _wounded_pair(9000)
	var before := (mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var wounds_then := before.wounds_at(9000)
	var snapshot := MatchState.capture(9000, mounts)
	snapshot.rebase(-8980)

	var fresh := _make_mount(RailsPath.LANE_A)
	(snapshot.riders[RailsPath.LANE_A] as MatchState.RiderSnapshot).apply_to(fresh)
	var after := fresh.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	assert_int(after.wounds_at(20)).override_failure_message(
		"a rebased rider is not as wounded at its own 'now' as it was at the old one"
	).is_equal(wounds_then)


func test_rebasing_by_nothing_changes_nothing() -> void:
	var mounts := _wounded_pair(600)
	var snapshot := MatchState.capture(600, mounts)
	var before := snapshot.to_dict()
	snapshot.rebase(0)
	assert_dict(snapshot.to_dict()).is_equal(before)


# --- Restoring without position: what the re-form needs ---

func test_restoring_condition_only_leaves_the_horses_where_they_are() -> void:
	# The pass is re-ridden from its line, so the line is where the horses
	# belong - but the wounds, the plate and the chamber have to be exactly what
	# the old host had. See MatchSim.assume_authority.
	var mounts := _wounded_pair(400)
	var snapshot := MatchState.capture(400, mounts)

	var fresh := {
		RailsPath.LANE_A: _make_mount(RailsPath.LANE_A),
		RailsPath.LANE_B: _make_mount(RailsPath.LANE_B),
	}
	var on_the_line: Mount = fresh[RailsPath.LANE_A]
	on_the_line.hold_on_the_line(280.0, 2)
	var placed_distance := on_the_line.distance
	var placed_side := on_the_line.side

	snapshot.restore(fresh, false)

	assert_float(on_the_line.distance).override_failure_message(
		"restoring condition moved the horse off the line it was placed on"
	).is_equal_approx(placed_distance, 0.0001)
	assert_int(on_the_line.side).is_equal(placed_side)
	# And everything that is not a position came through.
	assert_int(on_the_line.rifle.ammo).is_equal(2)
	assert_array(Array(on_the_line.horse_hit_ticks)).is_equal([100, 310])
	var primary := on_the_line.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	assert_array(Array(primary.wound_ticks)).is_equal([-50, 388])
	assert_int((on_the_line.seat_at(Hitboxes.SEAT_SECOND) as Rider).shield_broken_tick).is_equal(340)


func test_a_restore_never_writes_back_a_peer_id() -> void:
	# A peer id names a session, not a person: after a migration the chair's
	# occupant has a new one, so writing the old one onto a live rider would hand
	# the chair to nobody. The host re-seats by token instead.
	var mounts := _wounded_pair(400)
	var snapshot := MatchState.capture(400, mounts)
	var fresh := {RailsPath.LANE_A: _make_mount(RailsPath.LANE_A)}
	(fresh[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY).peer_id = 991
	snapshot.restore(fresh, false)
	assert_int((fresh[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY).peer_id).is_equal(991)


# --- Tokens: who comes back to which horse ---

func test_a_snapshot_remembers_who_was_in_each_chair() -> void:
	var mounts := _wounded_pair(400)
	var table := SeatTable.new()
	table.claim(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY), 884422, 0, "alice")
	table.claim(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND), 884422, 1, "alice")
	table.claim(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY), -1, 0, SeatTable.BOT_TOKEN)

	var snapshot := MatchState.from_bytes(
		MatchState.capture(400, mounts, table.to_owners()).to_bytes())

	# A splitscreen pair is one token in two chairs, told apart only by slot - so
	# a snapshot that carried the token and not the slot would put both players
	# back in one chair.
	var first := snapshot.owner_of(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY))
	var beside := snapshot.owner_of(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND))
	assert_str(String(first["token"])).is_equal("alice")
	assert_str(String(beside["token"])).is_equal("alice")
	assert_int(int(first["slot"])).is_equal(0)
	assert_int(int(beside["slot"])).is_equal(1)
	# A bot-held chair is as recognisable after a handover as a person's, which
	# is what lets the new host fill it itself rather than leaving it empty.
	assert_str(snapshot.token_of(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY))) \
		.is_equal(SeatTable.BOT_TOKEN)
	# And an empty chair names nobody, rather than naming whoever was there last.
	assert_str(snapshot.token_of(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND))) \
		.is_equal("")


func test_a_held_chair_keeps_its_name_and_slot_and_an_emptied_one_does_not() -> void:
	# The difference between a chair whose occupant has gone and one whose
	# occupant is dialling back in. claim() cannot express the second, which is
	# why hold() exists.
	var table := SeatTable.new()
	table.claim(1, 884422, 1, "alice")

	table.hold(1, 1, "alice")
	assert_int(table.peer_of(1)).is_equal(SeatTable.NOBODY)
	assert_bool(table.is_free(1)).override_failure_message(
		"a held chair must read as free, or a short-handed round would wait for it"
	).is_true()
	assert_str(table.token_of(1)).is_equal("alice")
	assert_int(table.slot_of(1)).is_equal(1)
	assert_array(table.seats_of_token("alice")).is_equal([1])

	table.vacate(1)
	assert_str(table.token_of(1)).is_equal("")
	assert_int(table.slot_of(1)).is_equal(0)
	assert_array(table.seats_of_token("alice")).is_empty()


func test_a_token_finds_its_own_chair_and_not_its_team_mates() -> void:
	var table := SeatTable.new()
	table.claim(0, 5, 0, "alice")
	table.claim(2, 5, 1, "alice")
	table.claim(1, 9, 0, "bob")
	assert_int(table.seat_of_token("alice", 0)).is_equal(0)
	assert_int(table.seat_of_token("alice", 1)).is_equal(2)
	assert_int(table.seat_of_token("bob", 0)).is_equal(1)
	assert_int(table.seat_of_token("bob", 1)).is_equal(-1)
	assert_int(table.seat_of_token("", 0)).is_equal(-1)
	assert_int(table.seat_of_token("nobody", 0)).is_equal(-1)


func test_the_tokens_cross_the_wire_with_the_mapping() -> void:
	var table := SeatTable.new()
	table.claim(0, 5, 0, "alice")
	table.claim(3, 9, 1, "bob")
	var wire := table.to_dicts()
	var far := SeatTable.new()
	far.apply(wire[0], wire[1], wire[2])
	assert_str(far.token_of(0)).is_equal("alice")
	assert_str(far.token_of(3)).is_equal("bob")
	assert_int(far.slot_of(3)).is_equal(1)


func test_nonsense_off_the_wire_reads_as_an_unnamed_chair() -> void:
	# A token arrives over the wire and is then used to decide who gets which
	# horse, so anything that is not a string has to degrade rather than throw -
	# the rule M8's loadouts arrive under, for the reason M8 found it: one peer
	# must not be able to stop another by declaring nonsense.
	var table := SeatTable.new()
	table.apply({0: 5}, {0: 0}, {0: ["not", "a", "token"]})
	assert_str(table.token_of(0)).is_equal("")

	var seat := MatchState.SeatSnapshot.from_dict({"seat": 0, "token": 42, "slot": 99})
	assert_str(seat.token).is_equal("")
	# And a slot outside the arena is clamped rather than indexing off the end of
	# a mount.
	assert_int(seat.slot).is_less(Hitboxes.SEATS_PER_MOUNT)


# --- The reform phase ---

func test_the_reform_holds_the_line_and_refuses_the_trigger() -> void:
	var flow := RoundFlow.new()
	flow.schedule(100, RoundFlow.PHASE_REFORM, 2, 3)
	# Held on a line, like a round start - and on pass 2's line, not pass 0's,
	# which is the whole reason LINE_PHASES reads the entry's own pass index.
	assert_bool(flow.holds_line_at(150)).is_true()
	assert_int(flow.pass_at(150)).is_equal(2)
	# Not riding, so nothing moves while the handover settles.
	assert_bool(flow.rides_at(150)).is_false()
	# And not armed. A migrated host's hitbox history starts empty, so a shot
	# resolved in the first moments after a takeover would be answered against a
	# past it does not hold. The hold outlasts the rewind window on purpose.
	assert_bool(flow.armed_at(150)).override_failure_message(
		"a rider could pull the trigger during a re-form, before the new host has any history"
	).is_false()


func test_the_reform_outlasts_the_rewind_window() -> void:
	# Not a style preference: it is what makes the first shot of a re-ridden pass
	# as honest as the last one before the migration.
	var round_tuning := RoundTuning.new()
	var rifle := RifleTuning.new()
	assert_float(round_tuning.reform_ms).override_failure_message(
		"the re-form is shorter than the rewind window, so the new host can be asked about a past it has not recorded"
	).is_greater(rifle.rewind_window_ms)


func test_a_round_start_still_places_pass_zero() -> void:
	# The phase that existed before this one, unchanged: a round always starts on
	# the first pass, which is why nothing needed the entry's pass index until a
	# migration did.
	var flow := RoundFlow.new()
	flow.schedule(10, RoundFlow.PHASE_ROUND_START, 0, 1)
	assert_bool(flow.holds_line_at(20)).is_true()
	assert_int(flow.pass_at(20)).is_equal(0)
	assert_bool(flow.armed_at(20)).is_false()


func test_every_phase_has_a_name() -> void:
	# A phase without one prints as "?" on the HUD and in every log, which is how
	# a new phase gets added and then becomes unreadable.
	for phase: int in [RoundFlow.PHASE_FORMING, RoundFlow.PHASE_ROUND_START,
			RoundFlow.PHASE_CHARGE, RoundFlow.PHASE_CROSS, RoundFlow.PHASE_TURN,
			RoundFlow.PHASE_ROUND_END, RoundFlow.PHASE_MATCH_END,
			RoundFlow.PHASE_REFORM]:
		assert_bool(RoundFlow.PHASE_NAMES.has(phase)).override_failure_message(
			"phase %d has no name" % phase).is_true()
