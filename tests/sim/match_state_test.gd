extends GdUnitTestSuite
## The snapshot that keeps host migration (M9) possible.
##
## docs/DESIGN.md asks for a fully serializable snapshot of the authoritative
## sim from the first commit, so that migration is "serialize, elect, transfer,
## re-handshake" rather than an archaeology project. These tests are what stop
## that quietly rotting: a field added to [Rider] and not to [MatchState] means
## a migration silently loses it, and nothing else would notice until M9.

const TICK := 1.0 / 60.0
const RIDER_SCENE := preload("res://scenes/rider/rider.tscn")

var _layout: ArenaLayout
var _tuning: RiderTuning
var _rails: RailsPath


func before_test() -> void:
	_layout = ArenaLayout.new()
	_layout.pass_separations = PackedFloat32Array([500.0])
	_tuning = RiderTuning.new()
	_rails = RailsPath.with_layout(_layout)


func _make_rider(lane: int, peer_id: int) -> Rider:
	# The real scene, so a node the rider depends on cannot be added to the game
	# and left out of the tests unnoticed.
	var rider: Rider = auto_free(RIDER_SCENE.instantiate())
	rider.configure(lane, _rails, _tuning, RifleTuning.new())
	add_child(rider)
	rider.place_for_pass(500.0)
	rider.peer_id = peer_id
	return rider


## Two riders, ridden somewhere non-trivial so a lost field shows up.
func _ridden_pair() -> Dictionary:
	var riders := {
		RailsPath.LANE_A: _make_rider(RailsPath.LANE_A, 1),
		RailsPath.LANE_B: _make_rider(RailsPath.LANE_B, 884422),
	}
	var i := 0
	for lane: int in riders:
		var rider: Rider = riders[lane]
		rider.input.throttle = 1.0 if i == 0 else -1.0
		rider.input.strafe = -1.0 if i == 0 else 1.0
		rider.input.lean = 1.0
		# Scoped, so scope_time is a non-zero state property rather than a zero
		# that would survive a round trip whether or not it was carried.
		rider.input.scope = true
		for t in range(90):
			rider.advance(TICK, t)
		i += 1
	return riders


func test_every_replicated_state_property_is_in_the_snapshot() -> void:
	# The guard against drift: if a property is added to Rider.STATE_PROPERTIES
	# and not to the snapshot, migration would lose it silently.
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(1234, riders)
	var written: Dictionary = (snapshot.riders[RailsPath.LANE_A] as MatchState.RiderSnapshot).to_dict()
	# to_dict uses short keys, so compare against what a round trip restores
	# rather than against the key names.
	assert_int(written.size()).is_greater(0)

	var fresh := _make_rider(RailsPath.LANE_A, 1)
	(MatchState.from_dict(snapshot.to_dict()).riders[RailsPath.LANE_A] as MatchState.RiderSnapshot).apply_to(fresh)
	var original: Rider = riders[RailsPath.LANE_A]
	for property: String in Rider.STATE_PROPERTIES:
		# Through float() because not every replicated property is one: `side`
		# is an int, being the index of the rail the distance is measured along.
		assert_float(float(fresh.get(property))).override_failure_message(
			"state property '%s' did not survive a MatchState round trip" % property
		).is_equal_approx(float(original.get(property)), 0.0001)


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
		var before: Rider = riders[lane]
		var after: MatchState.RiderSnapshot = restored.riders[lane]
		assert_float(after.distance).is_equal_approx(before.distance, 0.0001)
		assert_float(after.lateral).is_equal_approx(before.lateral, 0.0001)
		assert_int(after.peer_id).is_equal(before.peer_id)
		assert_int(after.lane).is_equal(before.lane)


func test_restoring_puts_riders_back_where_they_were() -> void:
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(10, riders)
	var where := {}
	for lane: int in riders:
		where[lane] = (riders[lane] as Rider).position

	# Scatter them, then restore.
	for lane: int in riders:
		(riders[lane] as Rider).place_for_pass(140.0)
	snapshot.restore(riders)

	for lane: int in riders:
		assert_vector((riders[lane] as Rider).position).override_failure_message(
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


func test_fields_the_later_milestones_fill_are_already_in_the_format() -> void:
	# Declared now so M3 and M5 fill them in rather than reshaping the format
	# and invalidating every stored snapshot.
	var riders := _ridden_pair()
	var snapshot := MatchState.capture(1, riders)
	var rider_snapshot: MatchState.RiderSnapshot = snapshot.riders[RailsPath.LANE_A]
	rider_snapshot.wound_ticks = PackedInt32Array([480])
	rider_snapshot.horse_hit_ticks = PackedInt32Array([120, 300])
	rider_snapshot.graze_tick = 510
	rider_snapshot.death_tick = 900
	rider_snapshot.ammo = 3
	rider_snapshot.shield_intact = true

	var restored := MatchState.from_bytes(snapshot.to_bytes())
	var after: MatchState.RiderSnapshot = restored.riders[RailsPath.LANE_A]
	# Ticks rather than counts, so that a restored rider gives the same answer
	# to "how wounded was this at tick N" as the one it replaced - which is what
	# a shot resolved after a migration is read against.
	assert_array(after.wound_ticks).is_equal(PackedInt32Array([480]))
	assert_array(after.horse_hit_ticks).is_equal(PackedInt32Array([120, 300]))
	assert_int(after.graze_tick).is_equal(510)
	assert_int(after.death_tick).is_equal(900)
	assert_int(after.ammo).is_equal(3)
	assert_bool(after.shield_intact).is_true()
