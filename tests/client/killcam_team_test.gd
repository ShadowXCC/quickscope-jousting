extends GdUnitTestSuite
## The 2v2 killcam (seen at v0.18.3, fixed at M28 as settled at its Start): a kill that leaves the
## victim's side riding plays its killcam only for the player who died - and only where nobody else
## at that machine still rides, since a replay hides the live riders from every window. The round's
## last kill plays for everyone, as it always did.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")


func _mount(lane: int, riders: int) -> Mount:
	var layout := ArenaLayout.new()
	var rails := RailsPath.with_layout(layout)
	var m: Mount = auto_free(MOUNT_SCENE.instantiate())
	m.configure(lane, rails, RiderTuning.new(), RifleTuning.new())
	add_child(m)
	for seat in riders:
		(m.seat_at(seat) as Rider).peer_id = 10 + seat
	return m


func test_a_1v1_kill_always_ends_the_round() -> void:
	var m := _mount(RailsPath.LANE_B, 1)
	assert_bool(Killcam.ends_round_on(m, Hitboxes.SEAT_PRIMARY, 100)).is_true()


func test_a_2v2_first_kill_does_not_end_the_round_and_the_second_does() -> void:
	var m := _mount(RailsPath.LANE_B, 2)
	# The primary falls at tick 100; the second still rides.
	assert_bool(Killcam.ends_round_on(m, Hitboxes.SEAT_PRIMARY, 100)).is_false()
	(m.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).death_tick = 100
	# Then the second, who had inherited the rifle: nobody is left.
	assert_bool(Killcam.ends_round_on(m, Hitboxes.SEAT_SECOND, 300)).is_true()


func test_a_mid_round_killcam_is_the_dead_players_alone() -> void:
	var b := _mount(RailsPath.LANE_B, 2)
	var primary := b.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := b.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var victim := primary.target_id()
	# One player at this machine, and they died: theirs to watch.
	assert_bool(Killcam.only_the_dead([primary], victim)).is_true()
	# Their teammate on the couch still rides: nobody here watches it.
	assert_bool(Killcam.only_the_dead([primary, second], victim)).is_false()
	# Somebody else died: the living ride on.
	assert_bool(Killcam.only_the_dead([second], victim)).is_false()
	# The couch partner fell earlier: now both are down, and the replay is theirs.
	second.death_tick = 50
	assert_bool(Killcam.only_the_dead([primary, second], victim)).is_true()
