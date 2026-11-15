extends GdUnitTestSuite
## The killcam's recording, as a ring buffer.
##
## [b]Worth a unit test even though nothing in the match depends on it.[/b] A
## killcam is a picture rather than a claim (see [ReplayBuffer]), so a wrong
## answer here cannot cost anybody a round - but it can cost the player's trust
## in a shot that was honest, which is the same loss by a slower route. A replay
## that shows the victim a metre from where the round went is indistinguishable,
## to the person watching, from hit registration being broken.
##
## The case that brought this suite into being is
## [method test_a_skipped_tick_does_not_shift_everything_behind_it]: the ring
## addresses a tick by counting back from its write head, and the recorder runs
## once a frame - so at any frame rate below the tick rate the ticks it is handed
## skip. The first implementation closed those gaps up, which left every sample
## older than the first gap answering with its neighbour's pose.

## Instantiated rather than constructed: a Mount reaches for its own Rifle and
## seat nodes, and a seat for its Input, which only the scene has. The killcam's
## ghosts are built the same way, from MatchSim.MOUNT_SCENE.
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _rails: RailsPath
var _tuning: RiderTuning
var _mount: Mount
var _rider: Rider


func before_test() -> void:
	var layout := ArenaLayout.new()
	_rails = RailsPath.with_layout(layout)
	_tuning = RiderTuning.new()
	_mount = auto_free(MOUNT_SCENE.instantiate()) as Mount
	_mount.configure(RailsPath.LANE_A, _rails, _tuning)
	add_child(_mount)
	_rider = _mount.seat_at(Hitboxes.SEAT_PRIMARY)
	_rider.peer_id = 1


## Record the team at [param tick] with a distance that identifies it, so a
## sample read back can be checked against the tick it claims to be.
func _record(buffer: ReplayBuffer, tick: int) -> void:
	_mount.distance = float(tick) * 2.0
	_mount.lateral = 3.0
	_mount.heading = 0.25
	buffer.record(_mount, tick)


# --- Reading back what was recorded ---

func test_a_recorded_tick_reads_back_exactly() -> void:
	var buffer := ReplayBuffer.with_capacity(60)
	_record(buffer, 100)
	var sample := buffer.at(100)
	assert_object(sample).is_not_null()
	assert_int(sample.tick).is_equal(100)
	assert_float(sample.distance).is_equal_approx(200.0, 0.0001)
	assert_float(sample.lateral).is_equal_approx(3.0, 0.0001)
	assert_float(sample.heading).is_equal_approx(0.25, 0.0001)


func test_every_tick_in_a_full_ring_answers_with_its_own_pose() -> void:
	var buffer := ReplayBuffer.with_capacity(60)
	for tick in range(1, 61):
		_record(buffer, tick)
	for tick in range(1, 61):
		var sample := buffer.at(tick)
		assert_object(sample) \
			.override_failure_message("tick %d should still be held" % tick).is_not_null()
		assert_float(sample.distance).is_equal_approx(float(tick) * 2.0, 0.0001)


func test_the_oldest_ticks_fall_out_of_the_ring() -> void:
	var buffer := ReplayBuffer.with_capacity(30)
	for tick in range(1, 101):
		_record(buffer, tick)
	assert_int(buffer.last_tick()).is_equal(100)
	assert_int(buffer.first_tick()).is_equal(71)
	assert_object(buffer.at(70)).is_null()
	# And what is still held is still right, which is what makes the overwrite
	# safe rather than merely survivable.
	for tick in range(71, 101):
		assert_float(buffer.at(tick).distance).is_equal_approx(float(tick) * 2.0, 0.0001)


func test_a_tick_in_the_future_is_not_invented() -> void:
	var buffer := ReplayBuffer.with_capacity(30)
	_record(buffer, 50)
	assert_object(buffer.at(51)).is_null()
	assert_object(buffer.at(9999)).is_null()


# --- The gap, which is the whole reason this suite exists ---

func test_a_skipped_tick_does_not_shift_everything_behind_it() -> void:
	# A frame that runs the tick loop twice hands the recorder 100 then 102.
	# Closing that gap up would put tick 100 in the slot tick 101 is addressed
	# through, and every older sample one slot out with it.
	var buffer := ReplayBuffer.with_capacity(60)
	_record(buffer, 98)
	_record(buffer, 99)
	_record(buffer, 100)
	_record(buffer, 102)
	assert_float(buffer.at(102).distance).is_equal_approx(204.0, 0.0001)
	assert_float(buffer.at(100).distance).is_equal_approx(200.0, 0.0001)
	assert_float(buffer.at(99).distance).is_equal_approx(198.0, 0.0001)
	assert_float(buffer.at(98).distance).is_equal_approx(196.0, 0.0001)
	# The tick nobody recorded answers with nothing rather than with a
	# neighbour's pose.
	assert_object(buffer.at(101)).is_null()


func test_a_run_of_gaps_keeps_every_recorded_tick_addressable() -> void:
	# 20 fps against a 60 Hz tick: every third tick recorded, which is the
	# realistic case on a loaded machine rather than a contrived one.
	var buffer := ReplayBuffer.with_capacity(90)
	for tick in range(300, 390, 3):
		_record(buffer, tick)
	for tick in range(300, 390, 3):
		var sample := buffer.at(tick)
		assert_object(sample) \
			.override_failure_message("tick %d should be held" % tick).is_not_null()
		assert_float(sample.distance).is_equal_approx(float(tick) * 2.0, 0.0001)


func test_a_held_frame_reads_the_last_pose_rather_than_flickering() -> void:
	# What the killcam actually calls: the replay advances a tick at a time
	# through a recording that has holes in it, and a hole has to show the pose
	# before it rather than nothing at all.
	var buffer := ReplayBuffer.with_capacity(60)
	_record(buffer, 200)
	_record(buffer, 203)
	assert_int(buffer.at_or_before(201).tick).is_equal(200)
	assert_int(buffer.at_or_before(202).tick).is_equal(200)
	assert_int(buffer.at_or_before(203).tick).is_equal(203)
	# Past the end of the recording, the newest pose is held.
	assert_int(buffer.at_or_before(260).tick).is_equal(203)
	# Before the beginning there is genuinely nothing to show.
	assert_object(buffer.at_or_before(199)).is_null()


func test_a_gap_longer_than_the_ring_empties_it_without_a_walk() -> void:
	# A peer that stalled for ten seconds. The ring must not try to invalidate
	# six hundred slots in a thirty-slot buffer, and what it holds afterwards
	# must still be true.
	var buffer := ReplayBuffer.with_capacity(30)
	for tick in range(1, 31):
		_record(buffer, tick)
	_record(buffer, 1000)
	assert_int(buffer.last_tick()).is_equal(1000)
	assert_float(buffer.at(1000).distance).is_equal_approx(2000.0, 0.0001)
	for tick in range(1, 31):
		assert_object(buffer.at(tick)) \
			.override_failure_message("tick %d should have aged out" % tick).is_null()


# --- Resimulation ---

func test_a_tick_recorded_twice_keeps_the_pose_that_was_drawn() -> void:
	# netfox resimulates, so the same tick can be offered again with a
	# corrected pose. The replay is a picture of what was on screen, so the
	# first answer is the one kept - and either way it must not consume a second
	# slot, which would shift every tick behind it.
	var buffer := ReplayBuffer.with_capacity(60)
	_record(buffer, 10)
	_record(buffer, 11)
	_mount.distance = -999.0
	buffer.record(_mount, 11)
	buffer.record(_mount, 10)
	assert_float(buffer.at(11).distance).is_equal_approx(22.0, 0.0001)
	assert_float(buffer.at(10).distance).is_equal_approx(20.0, 0.0001)
	assert_int(buffer.last_tick()).is_equal(11)


# --- What the killcam asks before it opens ---

func test_a_window_is_coverable_only_inside_what_was_recorded() -> void:
	var buffer := ReplayBuffer.with_capacity(60)
	for tick in range(100, 160):
		_record(buffer, tick)
	assert_bool(buffer.covers(100, 159)).is_true()
	assert_bool(buffer.covers(120, 140)).is_true()
	# Reaching back past the ring, or forward past the recording.
	assert_bool(buffer.covers(99, 140)).is_false()
	assert_bool(buffer.covers(140, 160)).is_false()
	assert_bool(buffer.covers(140, 120)).is_false()


func test_an_empty_buffer_answers_nothing_rather_than_guessing() -> void:
	var buffer := ReplayBuffer.with_capacity(60)
	assert_bool(buffer.is_empty()).is_true()
	assert_int(buffer.first_tick()).is_equal(-1)
	assert_int(buffer.last_tick()).is_equal(-1)
	assert_object(buffer.at(0)).is_null()
	assert_object(buffer.at_or_before(0)).is_null()
	assert_bool(buffer.covers(0, 1)).is_false()


# --- Putting a pose back on a team ---

func test_a_sample_puts_a_ghost_exactly_where_the_rider_was() -> void:
	# The killcam's ghosts are real Mount nodes driven by hand, so a sample has
	# to reproduce the transform the simulation derived - not approximately,
	# because the tracer it is staged against was resolved against that pose.
	var buffer := ReplayBuffer.with_capacity(60)
	_mount.distance = 123.5
	_mount.lateral = 4.25
	_mount.lean = 0.3
	_mount.heading = 1.1
	_mount.side = RailsPath.LANE_B
	_rider.aim_yaw = -0.2
	_rider.aim_pitch = 0.05
	_rider.scope_time = 0.18
	# The second's plate, which M5 added to the recording: a replay that lost it
	# would show a round stopping on nothing.
	var second := _mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.peer_id = 2
	second.shield_yaw = 0.31
	_mount.apply_transform()
	var was := _mount.global_transform
	buffer.record(_mount, 500)

	var ghost := auto_free(MOUNT_SCENE.instantiate()) as Mount
	ghost.configure(RailsPath.LANE_A, _rails, _tuning)
	add_child(ghost)
	buffer.at(500).apply_to(ghost)

	assert_vector(ghost.global_position).is_equal_approx(was.origin, Vector3.ONE * 0.0001)
	assert_float(ghost.rotation.y).is_equal_approx(1.1, 0.0001)
	assert_float(ghost.rotation.z).is_equal_approx(0.3, 0.0001)
	assert_int(ghost.side).is_equal(RailsPath.LANE_B)
	var ghost_primary := ghost.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	assert_float(ghost_primary.aim_yaw).is_equal_approx(-0.2, 0.0001)
	assert_float(ghost_primary.aim_pitch).is_equal_approx(0.05, 0.0001)
	assert_float(ghost_primary.scope_time).is_equal_approx(0.18, 0.0001)
	assert_float((ghost.seat_at(Hitboxes.SEAT_SECOND) as Rider).shield_yaw) \
		.is_equal_approx(0.31, 0.0001)


func test_a_ghost_reseats_its_second_at_the_replayed_tick() -> void:
	# v0.18.2. A killcam's ghosts carry death ticks now, so where a seat sits
	# depends on the tick - and applying a sample used to read the live clock.
	# Replayed at a tick before the reseat, the survivor must still be in the
	# front seat, however late in the round the replay is being watched.
	var buffer := ReplayBuffer.with_capacity(120)
	var second := _mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.peer_id = 2
	for tick in range(1000, 1060):
		_record(buffer, tick)

	var ghost := auto_free(MOUNT_SCENE.instantiate()) as Mount
	ghost.configure(RailsPath.LANE_A, _rails, _tuning)
	add_child(ghost)
	(ghost.seat_at(Hitboxes.SEAT_SECOND) as Rider).peer_id = 2
	(ghost.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).peer_id = 1
	(ghost.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).death_tick = 1000
	var reseat := 1000 + ghost.round_tuning.reseat_ticks()
	var ghost_second := ghost.seat_at(Hitboxes.SEAT_SECOND) as Rider

	buffer.at(reseat - 1).apply_to(ghost, reseat - 1)
	assert_vector(ghost_second.position).is_equal_approx(
		Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_SECOND], Vector3.ONE * 0.0001)
	buffer.at(reseat).apply_to(ghost, reseat)
	assert_vector(ghost_second.position).is_equal_approx(
		Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_PRIMARY], Vector3.ONE * 0.0001)
