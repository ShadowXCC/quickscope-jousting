extends GdUnitTestSuite
## The snapshot that keeps host migration (M9) possible.
##
## docs/DESIGN.md asks for a fully serializable snapshot of the authoritative
## sim from the first commit, so that migration is "serialize, elect, transfer,
## re-handshake" rather than an archaeology project. These tests are what stop
## that quietly rotting: a field added to [Mount] or [Rider] and not to
## [MatchState] means a migration silently loses it, and nothing else would
## notice until M9.

const TICK := 1.0 / 60.0
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _tuning: RiderTuning
var _rails: RailsPath


func before_test() -> void:
	_layout = ArenaLayout.new()
	_layout.pass_separations = PackedFloat32Array([500.0])
	_tuning = RiderTuning.new()
	_rails = RailsPath.with_layout(_layout)


## A horse with both chairs filled, so the snapshot has to carry two riders and
## not just a mount.
func _make_rider(lane: int, peer_id: int) -> Mount:
	# The real scene, so a node the simulation depends on cannot be added to the
	# game and left out of the tests unnoticed.
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, _tuning, RifleTuning.new())
	add_child(mount)
	mount.place_for_pass(500.0)
	(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).peer_id = peer_id
	(mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).peer_id = peer_id + 7
	return mount


## Two teams, ridden somewhere non-trivial so a lost field shows up.
func _ridden_pair() -> Dictionary:
	var mounts := {
		RailsPath.LANE_A: _make_rider(RailsPath.LANE_A, 1),
		RailsPath.LANE_B: _make_rider(RailsPath.LANE_B, 884422),
	}
	var i := 0
	for lane: int in mounts:
		var mount: Mount = mounts[lane]
		for rider: Node in mount.seats():
			rider.input.throttle = 1.0 if i == 0 else -1.0
			rider.input.strafe = -1.0 if i == 0 else 1.0
			rider.input.lean = 1.0
			# Scoped, so scope_time is a non-zero state property rather than a
			# zero that would survive a round trip whether or not it was carried.
			rider.input.scope = true
		for t in range(90):
			mount.advance(TICK, t)
			for rider: Node in mount.seats():
				rider.advance(TICK, t)
		i += 1
	return mounts


func test_every_replicated_state_property_is_in_the_snapshot() -> void:
	# The guard against drift: if a property is added to Mount.STATE_PROPERTIES
	# or Rider.STATE_PROPERTIES and not to the snapshot, migration would lose it
	# silently.
	var mounts := _ridden_pair()
	var snapshot := MatchState.capture(1234, mounts)
	var written: Dictionary = (snapshot.riders[RailsPath.LANE_A] as MatchState.RiderSnapshot).to_dict()
	# to_dict uses short keys, so compare against what a round trip restores
	# rather than against the key names.
	assert_int(written.size()).is_greater(0)

	var fresh := _make_rider(RailsPath.LANE_A, 1)
	(MatchState.from_dict(snapshot.to_dict()).riders[RailsPath.LANE_A] as MatchState.RiderSnapshot).apply_to(fresh)
	var original: Mount = mounts[RailsPath.LANE_A]
	for property: String in Mount.STATE_PROPERTIES:
		# Through float() because not every replicated property is one: `side`
		# is an int, being the index of the rail the distance is measured along.
		assert_float(float(fresh.get(property))).override_failure_message(
			"mount state property '%s' did not survive a MatchState round trip" % property
		).is_equal_approx(float(original.get(property)), 0.0001)
	# And the same for every seat, which M5 added. A second's aim and plate are
	# replicated state too, so a migration that dropped them would hand the new
	# host a rider pointing somewhere it never was.
	for seat: int in Hitboxes.SEATS:
		var fresh_seat := fresh.seat_at(seat)
		var original_seat := original.seat_at(seat)
		for property: String in Rider.STATE_PROPERTIES:
			assert_float(float(fresh_seat.get(property))).override_failure_message(
				"%s state property '%s' did not survive a MatchState round trip"
				% [Hitboxes.seat_name(seat), property]
			).is_equal_approx(float(original_seat.get(property)), 0.0001)


func test_round_trip_through_a_dictionary() -> void:
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(4321, riders)
	snapshot.round_number = 2
	snapshot.pass_index = 3
	snapshot.rng_seed = 99887766
	snapshot.round_wins[RailsPath.LANE_A] = 2
	snapshot.round_wins[RailsPath.LANE_B] = 1

	var restored := MatchState.from_dict(snapshot.to_dict())
	assert_object(restored).is_not_null()
	assert_int(restored.tick).is_equal(4321)
	assert_int(restored.round_number).is_equal(2)
	assert_int(restored.pass_index).is_equal(3)
	assert_int(restored.rng_seed).is_equal(99887766)
	assert_int(restored.round_wins[RailsPath.LANE_A]).is_equal(2)
	assert_int(restored.round_wins[RailsPath.LANE_B]).is_equal(1)
	assert_int(restored.riders.size()).is_equal(2)


func test_round_trip_through_bytes() -> void:
	# What a migration actually sends.
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(777, riders)
	var restored := MatchState.from_bytes(snapshot.to_bytes())
	assert_object(restored).is_not_null()
	assert_int(restored.tick).is_equal(777)
	for lane: int in riders:
		var before: Mount = riders[lane]
		var after: MatchState.RiderSnapshot = restored.riders[lane]
		assert_float(after.distance).is_equal_approx(before.distance, 0.0001)
		assert_float(after.lateral).is_equal_approx(before.lateral, 0.0001)
		assert_int(after.lane).is_equal(before.lane)
		for seat: int in Hitboxes.SEATS:
			assert_int((after.seats[seat] as MatchState.SeatSnapshot).peer_id) \
				.is_equal((before.seat_at(seat) as Rider).peer_id)


func test_restoring_puts_riders_back_where_they_were() -> void:
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(10, riders)
	var where := {}
	for lane: int in riders:
		where[lane] = (riders[lane] as Mount).position

	# Scatter them, then restore.
	for lane: int in riders:
		(riders[lane] as Mount).place_for_pass(140.0)
	snapshot.restore(riders)

	for lane: int in riders:
		assert_vector((riders[lane] as Mount).position).override_failure_message(
			"lane %s was not put back" % RailsPath.lane_name(lane)
		).is_equal_approx(where[lane], Vector3.ONE * 0.0001)


func test_a_snapshot_from_another_format_is_refused() -> void:
	# Better a refusal than a misread: a migration or a save from a build with a
	# different shape must not be half-applied.
	var riders := _ridden_pair()
	var as_dict := MatchState.capture(1, riders).to_dict()
	as_dict["format"] = MatchState.FORMAT + 1
	assert_object(MatchState.from_dict(as_dict)).is_null()


func test_restoring_a_lane_that_is_not_there_is_survivable() -> void:
	# A migration into a differently populated arena should degrade, not crash.
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(1, riders)
	var only_one := {RailsPath.LANE_A: riders[RailsPath.LANE_A]}
	snapshot.restore(only_one)
	assert_int(snapshot.riders.size()).is_equal(2)


func test_the_condition_a_round_leaves_survives_a_round_trip() -> void:
	# Every consequence a round can leave on a team: the horse's degrade, which
	# is the pair's, and each rider's wounds, graze, body and plate. All ticks
	# rather than counts or flags, so that a restored team gives the same answer
	# to "how was this at tick N" as the one it replaced - which is what a shot
	# resolved after a migration is read against.
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(1, riders)
	var mount_snapshot: MatchState.RiderSnapshot = snapshot.riders[RailsPath.LANE_A]
	mount_snapshot.horse_hit_ticks = PackedInt32Array([120, 300])
	mount_snapshot.ammo = 3
	var primary := mount_snapshot.seats[Hitboxes.SEAT_PRIMARY] as MatchState.SeatSnapshot
	primary.wound_ticks = PackedInt32Array([480])
	primary.graze_tick = 510
	primary.death_tick = 900
	var second := mount_snapshot.seats[Hitboxes.SEAT_SECOND] as MatchState.SeatSnapshot
	second.shield_broken_tick = 620
	second.shield_yaw = 0.42

	var restored := MatchState.from_bytes(snapshot.to_bytes())
	var after: MatchState.RiderSnapshot = restored.riders[RailsPath.LANE_A]
	assert_array(after.horse_hit_ticks).is_equal(PackedInt32Array([120, 300]))
	assert_int(after.ammo).is_equal(3)
	var after_primary := after.seats[Hitboxes.SEAT_PRIMARY] as MatchState.SeatSnapshot
	assert_array(after_primary.wound_ticks).is_equal(PackedInt32Array([480]))
	assert_int(after_primary.graze_tick).is_equal(510)
	assert_int(after_primary.death_tick).is_equal(900)
	var after_second := after.seats[Hitboxes.SEAT_SECOND] as MatchState.SeatSnapshot
	assert_int(after_second.shield_broken_tick).is_equal(620)
	assert_float(after_second.shield_yaw).is_equal_approx(0.42, 1e-6)
