extends GdUnitTestSuite
## The damage table, and what being hit costs afterwards.
##
## docs/DESIGN.md's verification list: "head/torso/limb/horse/shield outcomes,
## wound stacking, two-torso-hits-kill". The table is small and completely
## specified, so it is settled here rather than discovered in a playtest.
##
## The condition half - what a wound and a degraded horse do to speed, weave,
## sway and the bolt - is here too, because every one of those numbers is read
## by the simulation at the tick a shot was fired on, and a disagreement about
## any of them is a shot the shooter and the host resolve differently.

var _rider_tuning: RiderTuning
var _rifle_tuning: RifleTuning


func before_test() -> void:
	_rider_tuning = RiderTuning.new()
	_rifle_tuning = RifleTuning.new()


# --- The table ---

func test_a_head_shot_kills() -> void:
	assert_int(Damage.outcome(Hitboxes.ZONE_HEAD, 0, true)).is_equal(Damage.OUTCOME_KILL)
	assert_int(Damage.outcome(Hitboxes.ZONE_HEAD, 1, true)).is_equal(Damage.OUTCOME_KILL)


func test_two_torso_hits_kill() -> void:
	# The headline of the damage model: torso wounds, the second wound kills.
	assert_int(Damage.outcome(Hitboxes.ZONE_TORSO, 0, true)).is_equal(Damage.OUTCOME_WOUND)
	assert_int(Damage.outcome(Hitboxes.ZONE_TORSO, 1, true)).is_equal(Damage.OUTCOME_KILL)
	assert_int(Damage.outcome(Hitboxes.ZONE_TORSO, 2, true)).is_equal(Damage.OUTCOME_KILL)


func test_a_limb_grazes_and_the_horse_blocks() -> void:
	assert_int(Damage.outcome(Hitboxes.ZONE_LIMB, 0, true)).is_equal(Damage.OUTCOME_GRAZE)
	assert_int(Damage.outcome(Hitboxes.ZONE_LIMB, 1, true)).is_equal(Damage.OUTCOME_GRAZE)
	assert_int(Damage.outcome(Hitboxes.ZONE_HORSE, 0, true)).is_equal(Damage.OUTCOME_HORSE)
	# However wounded the rider, the horse's body still protects it.
	assert_int(Damage.outcome(Hitboxes.ZONE_HORSE, 1, true)).is_equal(Damage.OUTCOME_HORSE)


func test_the_shield_blocks_whatever_it_is_hit_with() -> void:
	# M5 gives the second a plate to swing; the table knows about it now so the
	# wire format and the outcome list do not have to grow a case later.
	assert_int(Damage.outcome(Hitboxes.ZONE_SHIELD, 0, true)).is_equal(Damage.OUTCOME_SHIELD)
	assert_int(Damage.outcome(Hitboxes.ZONE_SHIELD, 1, true)).is_equal(Damage.OUTCOME_SHIELD)


func test_nothing_and_the_world_do_nothing() -> void:
	assert_int(Damage.outcome(Hitboxes.ZONE_NONE, 0, true)).is_equal(Damage.OUTCOME_NONE)
	assert_int(Damage.outcome(Hitboxes.ZONE_WORLD, 0, true)).is_equal(Damage.OUTCOME_NONE)


func test_a_round_fired_at_a_body_changes_nothing() -> void:
	# The round is over and the scoreboard is not a function of how many times a
	# body was hit. It matters because a shot in flight when the kill landed
	# still resolves perfectly well.
	for zone: int in [Hitboxes.ZONE_HEAD, Hitboxes.ZONE_TORSO, Hitboxes.ZONE_LIMB,
			Hitboxes.ZONE_HORSE, Hitboxes.ZONE_SHIELD]:
		assert_int(Damage.outcome(zone, 0, false)) \
			.override_failure_message("a %s hit on a dead rider did something"
				% Hitboxes.ZONE_NAMES[zone]).is_equal(Damage.OUTCOME_NONE)


func test_only_a_kill_ends_the_round() -> void:
	assert_bool(Damage.is_lethal(Damage.OUTCOME_KILL)).is_true()
	for result: int in [Damage.OUTCOME_NONE, Damage.OUTCOME_HORSE, Damage.OUTCOME_GRAZE,
			Damage.OUTCOME_WOUND, Damage.OUTCOME_SHIELD]:
		assert_bool(Damage.is_lethal(result)) \
			.override_failure_message("%s ended the round" % Damage.outcome_name(result)) \
			.is_false()


func test_every_outcome_has_a_name() -> void:
	for result: int in Damage.OUTCOME_NAMES:
		assert_str(Damage.outcome_name(result)).is_not_empty()


# --- Damage is remembered as ticks ---

func test_a_condition_is_read_as_at_a_tick() -> void:
	# The whole reason wounds are stored as ticks rather than counted. The host
	# may resolve a client's shot several ticks after it was fired, and the sway
	# and the bolt that shot was fired with are the ones the rider's condition
	# implied then - not now.
	var ticks := PackedInt32Array([100, 400])
	assert_int(Damage.count_by(ticks, 99)).is_equal(0)
	assert_int(Damage.count_by(ticks, 100)).is_equal(1)
	assert_int(Damage.count_by(ticks, 399)).is_equal(1)
	assert_int(Damage.count_by(ticks, 400)).is_equal(2)
	assert_int(Damage.count_by(ticks, 99999)).is_equal(2)


func test_counting_an_empty_history_is_zero() -> void:
	assert_int(Damage.count_by(PackedInt32Array(), 500)).is_equal(0)


# --- What it costs: speed ---

func test_a_wound_costs_a_quarter_of_the_speed() -> void:
	# docs/DESIGN.md: -25% max speed per wound. The second wound kills, so this
	# never stacks past once in play.
	assert_float(_rider_tuning.speed_scale(0, 0)).is_equal_approx(1.0, 0.0001)
	assert_float(_rider_tuning.speed_scale(1, 0)).is_equal_approx(0.75, 0.0001)


func test_horse_hits_stack_to_a_floor_and_never_stop_the_horse() -> void:
	# docs/DESIGN.md: -20% each, stacking to a -60% floor, and the horse never
	# dies.
	assert_float(_rider_tuning.horse_scale(0)).is_equal_approx(1.0, 0.0001)
	assert_float(_rider_tuning.horse_scale(1)).is_equal_approx(0.8, 0.0001)
	assert_float(_rider_tuning.horse_scale(2)).is_equal_approx(0.6, 0.0001)
	assert_float(_rider_tuning.horse_scale(3)).is_equal_approx(0.4, 0.0001)
	# Floored: a fourth hit and a fortieth cost nothing more.
	assert_float(_rider_tuning.horse_scale(4)).is_equal_approx(0.4, 0.0001)
	assert_float(_rider_tuning.horse_scale(40)).is_equal_approx(0.4, 0.0001)


func test_a_wounded_rider_on_a_shot_horse_is_still_moving() -> void:
	# The penalties multiply rather than add: adding them lets one wound and
	# three horse hits reach zero, which would be a horse that died of a limp.
	assert_float(_rider_tuning.speed_scale(1, 3)).is_greater(0.0)
	assert_float(_rider_tuning.speed_scale(1, 3)).is_equal_approx(0.75 * 0.4, 0.0001)


func test_braking_is_still_a_choice_on_a_degraded_horse() -> void:
	# The band scales, not just its top. Scaling max_speed alone would leave a
	# badly degraded rider with a floor above its ceiling - a full brake faster
	# than a full sprint - and braking to stabilise a long shot is the mechanic
	# the penalty is there to tax, not to delete.
	for horse_hits in range(4):
		var scale := _rider_tuning.speed_scale(0, horse_hits)
		var sprint := _rider_tuning.target_speed(1.0, scale)
		var cruise := _rider_tuning.target_speed(0.0, scale)
		var brake := _rider_tuning.target_speed(-1.0, scale)
		assert_float(sprint).override_failure_message(
			"sprint is not faster than cruise at %d horse hits" % horse_hits).is_greater(cruise)
		assert_float(cruise).override_failure_message(
			"cruise is not faster than brake at %d horse hits" % horse_hits).is_greater(brake)


# --- What it costs: handling, sway and the bolt ---

func test_a_shot_horse_handles_worse_as_well_as_running_slower() -> void:
	# The user's call, and docs/DESIGN.md's own words - the horse degrades
	# "speed/handling" - so the one number is applied twice rather than being
	# given a second dial to be tuned apart from it.
	assert_float(_rider_tuning.handling_scale(0)).is_equal_approx(1.0, 0.0001)
	for horse_hits in range(1, 5):
		assert_float(_rider_tuning.handling_scale(horse_hits)) \
			.is_equal_approx(_rider_tuning.horse_scale(horse_hits), 0.0001)
		assert_float(_rider_tuning.handling_scale(horse_hits)).is_less(1.0)


func test_a_wound_makes_the_scope_harder_to_hold() -> void:
	# docs/DESIGN.md: +60% scope sway per wound.
	var steady := _rifle_tuning.condition_sway_scale(1000, 0, -1)
	var wounded := _rifle_tuning.condition_sway_scale(1000, 1, -1)
	assert_float(steady).is_equal_approx(1.0, 0.0001)
	assert_float(wounded).is_greater(steady)


func test_a_graze_spikes_the_sway_and_then_fades() -> void:
	# docs/DESIGN.md asks a limb hit for "a minor scope sway spike" and says
	# nothing about how big or how long, so the shape is asserted rather than
	# the numbers: it has to spike, decay, and be gone.
	var at_hit := _rifle_tuning.condition_sway_scale(600, 0, 600)
	var soon := _rifle_tuning.condition_sway_scale(620, 0, 600)
	var later := _rifle_tuning.condition_sway_scale(1200, 0, 600)
	assert_float(at_hit).is_greater(1.0)
	assert_float(soon).is_less(at_hit)
	assert_float(soon).is_greater(1.0)
	assert_float(later).is_equal_approx(1.0, 0.0001)


func test_a_graze_that_has_not_happened_yet_does_nothing() -> void:
	# Read at a tick, like everything else here: a shot resolved for an earlier
	# tick must not be sprayed by a graze that landed after it.
	assert_float(_rifle_tuning.condition_sway_scale(500, 0, 600)).is_equal_approx(1.0, 0.0001)


func test_a_wound_slows_the_bolt() -> void:
	# docs/DESIGN.md: +20% bolt cycle time.
	# Rifle is a Node, so the suite has to own it or gdUnit4 reports an orphan.
	var rifle := auto_free(Rifle.new()) as Rifle
	rifle.configure(RailsPath.LANE_A, _rifle_tuning)
	var clear := rifle.bolt_ticks(0)
	var wounded := rifle.bolt_ticks(1)
	assert_int(wounded).is_greater(clear)
	assert_float(float(wounded) / float(clear)) \
		.is_equal_approx(1.0 + _rifle_tuning.wound_bolt_bonus, 0.02)


func test_the_bolt_is_read_at_the_tick_the_shot_was_fired_on() -> void:
	# A rider wounded between firing and the host resolving must be charged the
	# bolt it had when it pulled the trigger, or the shooter and the host
	# disagree about whether the next shot is even allowed.
	# Rifle is a Node, so the suite has to own it or gdUnit4 reports an orphan.
	var rifle := auto_free(Rifle.new()) as Rifle
	rifle.configure(RailsPath.LANE_A, _rifle_tuning)
	rifle.note_shot(100)
	var clear_at := 100 + rifle.bolt_ticks(0)
	# Fired from the hip, so the cycle runs from the fire tick and the wound is
	# the only variable.
	var up := Rider.SCOPE_NEVER_UP
	var down := Rider.SCOPE_DOWN_SINCE
	assert_bool(rifle.can_fire(clear_at, up, down, 0)).is_true()
	assert_bool(rifle.can_fire(clear_at, up, down, 1)).is_false()
