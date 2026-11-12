extends GdUnitTestSuite
## What a player hears, as arithmetic.
##
## [b]Worth pinning because the audio cannot be checked any other way.[/b] A
## harness has no ears and a screenshot has no sound, so every claim M11 makes
## about the mix - that an enemy rifle at 480 m arrives most of a second after
## its round, that your own does not, that a hoof does not drown a shot - is a
## claim about these functions. [SoundField] was written to be measurable for
## exactly that reason.

const EPS := 0.001


func _ear(at: Vector3 = Vector3.ZERO, facing: float = 0.0) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(0.0, facing, 0.0)), at)


# --- The delay, which is the feature ---

func test_a_shot_across_the_longest_pass_arrives_most_of_a_second_late() -> void:
	# 500 m is the first rung of docs/DESIGN.md's ladder.
	var heard := SoundField.hear(Vector3(0.0, 0.0, -500.0), _ear(), 12.0)
	assert_float(heard.delay).is_equal_approx(500.0 / 343.0, EPS)
	assert_float(heard.delay).is_greater(1.4)


func test_the_closest_pass_still_delays_a_shot_by_a_third_of_a_second() -> void:
	# 140 m is the last rung, and even there the round beats the crack.
	var heard := SoundField.hear(Vector3(0.0, 0.0, -140.0), _ear(), 12.0)
	assert_float(heard.delay).is_equal_approx(140.0 / 343.0, EPS)
	assert_float(heard.delay).is_greater(0.4)


func test_your_own_rifle_is_not_delayed_at_all() -> void:
	var heard := SoundField.at_hand(1.0)
	assert_float(heard.delay).is_equal(0.0)
	assert_bool(heard.audible).is_true()


# --- The level ---

func test_a_rifle_is_plainly_audible_across_the_lists() -> void:
	# Carry 12 puts the reference at 144 m, so a 500 m shot is down about 11 dB:
	# quiet, placed, and unmistakably a rifle.
	var heard := SoundField.hear(Vector3(0.0, 0.0, -500.0), _ear(), 12.0)
	assert_bool(heard.audible).is_true()
	assert_float(heard.gain_db).is_between(-14.0, -8.0)


func test_a_hoof_at_a_hundred_metres_is_not() -> void:
	# It is not silent - it is 20 dB under the horse beneath you, which is the
	# difference between hearing the enemy's gallop and hearing your own.
	var near := SoundField.hear(Vector3(0.0, 0.0, -8.0), _ear(), 1.2)
	var far := SoundField.hear(Vector3(0.0, 0.0, -100.0), _ear(), 1.2)
	assert_float(near.gain_db).is_equal(0.0)
	assert_float(far.gain_db).is_less(-15.0)


func test_nothing_inside_the_reference_distance_is_quieter_than_full() -> void:
	for metres in [0.0, 1.0, 5.0, SoundField.REFERENCE_M]:
		assert_float(SoundField.level_db(metres, 1.0)).is_equal(0.0)


func test_level_never_falls_through_the_floor() -> void:
	assert_float(SoundField.level_db(100000.0, 0.1)).is_greater_equal(
		SoundField.FLOOR_DB - 1.0)


# --- Near and far are two recordings ---

func test_the_far_recording_takes_over_past_the_threshold() -> void:
	assert_str(String(SoundBank.rifle_for(SoundField.FAR_M - 1.0))) \
		.is_equal(String(SoundBank.RIFLE_NEAR))
	assert_str(String(SoundBank.rifle_for(SoundField.FAR_M + 1.0))) \
		.is_equal(String(SoundBank.RIFLE_FAR))


# --- The pan ---

func test_a_source_dead_ahead_is_centred() -> void:
	assert_int(SoundField.bucket_for(Vector3(0.0, 0.0, -200.0), _ear())) \
		.is_equal(SoundField.PAN_CENTRE)


func test_a_source_to_the_right_pans_right_and_to_the_left_pans_left() -> void:
	var right := SoundField.bucket_for(Vector3(50.0, 0.0, -1.0), _ear())
	var left := SoundField.bucket_for(Vector3(-50.0, 0.0, -1.0), _ear())
	assert_float(SoundField.PAN[right]).is_greater(0.5)
	assert_float(SoundField.PAN[left]).is_less(-0.5)


func test_the_pan_follows_the_ear_rather_than_the_lane() -> void:
	# The same source, after the listener has turned about - which is what the
	# turnaround at the end of every pass does to a rider.
	var source := Vector3(50.0, 0.0, 0.0)
	var ahead := SoundField.bucket_for(source, _ear())
	var turned := SoundField.bucket_for(source, _ear(Vector3.ZERO, PI))
	assert_float(SoundField.PAN[ahead]).is_greater(0.0)
	assert_float(SoundField.PAN[turned]).is_less(0.0)


func test_a_source_on_top_of_the_listener_is_centred_rather_than_undefined() -> void:
	assert_int(SoundField.bucket_for(Vector3.ZERO, _ear())).is_equal(SoundField.PAN_CENTRE)


# --- Two players on one sofa ---

func test_the_nearer_of_two_ears_is_the_one_that_hears_it() -> void:
	var ears: Array[Transform3D] = [_ear(Vector3(0.0, 0.0, 0.0)),
		_ear(Vector3(0.0, 0.0, -40.0))]
	var source := Vector3(0.0, 0.0, -38.0)
	assert_vector(SoundField.nearest(source, ears).origin) \
		.is_equal(Vector3(0.0, 0.0, -40.0))


func test_with_no_ears_at_all_the_answer_is_the_origin_and_not_a_crash() -> void:
	var none: Array[Transform3D] = []
	assert_vector(SoundField.nearest(Vector3.ONE, none).origin).is_equal(Vector3.ZERO)


# --- The bank ---

func test_every_sound_the_build_promises_is_on_disk() -> void:
	for id: StringName in SoundBank.every():
		assert_bool(ResourceLoader.exists("%s%s.wav" % [SoundBank.DIR, id])) \
			.override_failure_message("no sound file for '%s'" % id).is_true()


func test_a_zone_maps_to_the_sound_of_being_hit_there() -> void:
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_HEAD))).is_equal("hit_body")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_HORSE))).is_equal("hit_horse")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_SHIELD))).is_equal("hit_plate")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_WORLD))).is_equal("hit_ground")


## [b]The arena is not all one material, and it used to sound like it was
## (v0.13.3).[/b] Every solid answered ZONE_WORLD, so the lists thudded like
## turf - which is a worse fault than silence because nothing reports it. The
## lists are stone and the outer rails are wood; ArenaDressing says so in as
## many words, and these are the two sounds that follow from that.
func test_the_world_sounds_like_whatever_the_round_stopped_in() -> void:
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_WORLD, StaticWorld.ID_TILT))) \
		.is_equal("hit_stone")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_WORLD, StaticWorld.ID_RAIL_LEFT))) \
		.is_equal("hit_wood")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_WORLD, StaticWorld.ID_RAIL_RIGHT))) \
		.is_equal("hit_wood")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_WORLD, StaticWorld.ID_GROUND))) \
		.is_equal("hit_ground")


## A surface is only ever consulted for a world hit: a round in a rider sounds
## like a rider wherever it was standing.
func test_a_surface_cannot_change_what_a_rider_sounds_like() -> void:
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_HEAD, StaticWorld.ID_TILT))) \
		.is_equal("hit_body")
	assert_str(String(SoundBank.impact_for(Hitboxes.ZONE_HORSE, StaticWorld.ID_RAIL_LEFT))) \
		.is_equal("hit_horse")


## [b]The default is the turf, and that is what keeps every older caller
## right.[/b] A surface arrives only on a world hit that named one, so anything
## asking the way it asked before v0.13.3 gets the answer it got before.
func test_an_unnamed_surface_is_the_ground_it_always_was() -> void:
	assert_str(String(SoundBank.world_impact_for(&""))).is_equal("hit_ground")
	assert_str(String(SoundBank.world_impact_for(&"NotASurface"))).is_equal("hit_ground")


func test_the_rifle_carries_further_than_anything_else() -> void:
	# Not a style point: the carry table is the mix, and a shot that does not
	# out-reach a hoofbeat is a duel you cannot hear coming.
	var rifle := SoundBank.carry(SoundBank.RIFLE_NEAR)
	for id: StringName in [SoundBank.HOOF, SoundBank.BOLT, SoundBank.HIT_BODY,
			SoundBank.HIT_PLATE, SoundBank.CHAMBER]:
		assert_float(SoundBank.carry(id)).is_less(rifle)
