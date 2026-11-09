extends GdUnitTestSuite
## The tier table (M7): a difficulty setting, and not a playstyle.
##
## [b]The claim worth defending is that the tiers are ordered.[/b] M7 decided a
## tier is a set of human limits rather than a hit roll, which means difficulty
## is an emergent property of seven numbers rather than a dial - and seven
## numbers are exactly enough to accidentally make the middle tier the hardest
## one. If a tier were better in one place and worse in another it would not be a
## difficulty setting at all; whichever one a player found hardest would be the
## one they called "the good bot" regardless of its name.
##
## The second claim is that nothing here is random. A practice run has to be
## repeatable or a tier that looked harder than another was a tier that got
## luckier, and the comparison in tools/bot_check.sh would be measuring a seed.

const TIERS := [BotDifficulty.Tier.SQUIRE, BotDifficulty.Tier.KNIGHT,
	BotDifficulty.Tier.CHAMPION]

var _rifle: RifleTuning


func before_test() -> void:
	_rifle = RifleTuning.new()


func _duel(tier: BotDifficulty.Tier) -> BotDifficulty:
	return BotDifficulty.of(BotDifficulty.Kind.DUEL, tier)


# --- The ordering ---

func test_every_capability_improves_with_the_tier() -> void:
	# Each of these is "lower is better" or "higher is better", and each has to
	# move the same way the whole length of the table.
	var lower_is_better := ["reaction_ms", "aim_error_deg", "lead_error_m", "window_error_ms"]
	var higher_is_better := ["aim_rate_deg", "engage_range_m", "cover_skill", "steady_skill"]
	for field: String in lower_is_better:
		var previous := INF
		for tier: BotDifficulty.Tier in TIERS:
			var value := float(_duel(tier).get(field))
			assert_float(value).override_failure_message(
				"%s should fall as the tier rises: %s has %.3f after %.3f"
				% [field, BotDifficulty.tier_name(tier), value, previous]).is_less(previous)
			previous = value
	for field: String in higher_is_better:
		var previous := -INF
		for tier: BotDifficulty.Tier in TIERS:
			var value := float(_duel(tier).get(field))
			assert_float(value).override_failure_message(
				"%s should rise with the tier: %s has %.3f after %.3f"
				% [field, BotDifficulty.tier_name(tier), value, previous]).is_greater(previous)
			previous = value


func test_the_head_is_taken_from_further_out_as_the_tier_rises() -> void:
	# Not monotone in the same way: a squire never goes for the head at all, and
	# zero means never rather than "at point blank".
	assert_float(_duel(BotDifficulty.Tier.SQUIRE).head_from_m).is_equal(0.0)
	assert_bool(_duel(BotDifficulty.Tier.SQUIRE).takes_the_head_at(10.0)).is_false()
	assert_float(_duel(BotDifficulty.Tier.CHAMPION).head_from_m).is_greater(
		_duel(BotDifficulty.Tier.KNIGHT).head_from_m)


func test_a_tier_only_takes_the_head_inside_its_own_range() -> void:
	var knight := _duel(BotDifficulty.Tier.KNIGHT)
	assert_bool(knight.takes_the_head_at(knight.head_from_m - 1.0)).is_true()
	assert_bool(knight.takes_the_head_at(knight.head_from_m + 1.0)).is_false()


func test_nobody_fires_past_their_engage_range() -> void:
	for tier: BotDifficulty.Tier in TIERS:
		var bot := _duel(tier)
		assert_bool(bot.will_fire_at(bot.engage_range_m - 1.0)).is_true()
		assert_bool(bot.will_fire_at(bot.engage_range_m + 1.0)).override_failure_message(
			"a %s should not spend a round past %.0f m"
			% [BotDifficulty.tier_name(tier), bot.engage_range_m]).is_false()


# --- The kinds ---

func test_only_the_duel_bot_fires() -> void:
	assert_bool(BotDifficulty.of(BotDifficulty.Kind.DUMMY).fires()).is_false()
	assert_bool(BotDifficulty.of(BotDifficulty.Kind.MOBILE).fires()).is_false()
	assert_bool(_duel(BotDifficulty.Tier.SQUIRE).fires()).is_true()
	# And a kind that does not fire will not fire at any range, whatever tier it
	# was handed: the gate is the kind, so a dummy cannot be talked into it.
	var dummy := BotDifficulty.of(BotDifficulty.Kind.DUMMY, BotDifficulty.Tier.CHAMPION)
	assert_bool(dummy.will_fire_at(1.0)).is_false()


func test_only_the_dummy_rides_straight() -> void:
	assert_bool(BotDifficulty.of(BotDifficulty.Kind.DUMMY).manoeuvres()).is_false()
	assert_bool(BotDifficulty.of(BotDifficulty.Kind.MOBILE).manoeuvres()).is_true()
	assert_bool(_duel(BotDifficulty.Tier.KNIGHT).manoeuvres()).is_true()


# --- Keys ---

func test_every_key_names_a_bot_and_names_itself_back() -> void:
	for key: String in BotDifficulty.KEYS:
		var bot := BotDifficulty.from_key(key)
		assert_object(bot).override_failure_message("%s should parse" % key).is_not_null()
		assert_str(bot.key()).override_failure_message(
			"%s round-trips to %s" % [key, bot.key()]).is_equal(key)


func test_an_unknown_key_is_refused_rather_than_guessed_at() -> void:
	# The caller complains; a bot nobody asked for is how a tier comparison ends
	# up measuring nothing. See Boot's --bot= and MatchRules.from_dict.
	assert_object(BotDifficulty.from_key("legend")).is_null()
	assert_object(BotDifficulty.from_key("")).is_null()


func test_keys_are_case_and_space_insensitive() -> void:
	assert_str(BotDifficulty.from_key("  KNIGHT ").key()).is_equal("knight")


# --- The trigger, and determinism ---

func test_a_champion_always_fires_inside_the_snap_window() -> void:
	var bot := _duel(BotDifficulty.Tier.CHAMPION)
	for tick in 200:
		var at := bot.fire_at_scope(_rifle, tick * 7)
		assert_bool(_rifle.snap_start_seconds() <= at and at <= _rifle.snap_end_seconds()) \
			.override_failure_message(
				"a champion fired at %.3f s, outside the %.3f-%.3f window"
				% [at, _rifle.snap_start_seconds(), _rifle.snap_end_seconds()]).is_true()


func test_a_squire_misses_the_window_both_ways() -> void:
	# The whole point of the loose tier: some shots go early into the cone and
	# some late into the sway, which is a mistake with a visible cause rather
	# than a number quietly reducing its accuracy.
	var bot := _duel(BotDifficulty.Tier.SQUIRE)
	var early := 0
	var late := 0
	var inside := 0
	for tick in 400:
		var at := bot.fire_at_scope(_rifle, tick * 13)
		if at < _rifle.snap_start_seconds():
			early += 1
		elif at > _rifle.snap_end_seconds():
			late += 1
		else:
			inside += 1
	assert_int(early).override_failure_message("a squire should sometimes fire early").is_greater(0)
	assert_int(late).override_failure_message("a squire should sometimes fire late").is_greater(0)
	assert_int(inside).override_failure_message("a squire should sometimes hit it").is_greater(0)


func test_the_trigger_is_never_asked_for_before_the_rifle_is_up() -> void:
	for tier: BotDifficulty.Tier in TIERS:
		var bot := _duel(tier)
		for tick in 200:
			assert_float(bot.fire_at_scope(_rifle, tick * 11)).is_greater_equal(0.0)


func test_the_same_tick_gives_the_same_shot_every_time() -> void:
	# A practice run has to be repeatable, for the reason Rifle.cone_deviation
	# gives: a tier that works twice is a tier, and one that works once was luck.
	var bot := _duel(BotDifficulty.Tier.KNIGHT)
	for tick: int in [0, 1, 97, 1234, 60000]:
		var first := bot.fire_at_scope(_rifle, tick)
		var error := bot.aim_error(tick, 280.0)
		for _repeat in 4:
			assert_float(bot.fire_at_scope(_rifle, tick)).is_equal(first)
			assert_vector(bot.aim_error(tick, 280.0)).is_equal(error)


func test_two_tiers_do_not_make_the_same_mistakes() -> void:
	# The phases are seeded by the tier, so a comparison run is not two bots
	# wandering in step - which would make the difference between them smaller
	# than their numbers say.
	var knight := _duel(BotDifficulty.Tier.KNIGHT)
	var champion := _duel(BotDifficulty.Tier.CHAMPION)
	var different := 0
	for tick in 120:
		if knight.aim_error(tick * 5, 280.0).normalized() \
				.distance_to(champion.aim_error(tick * 5, 280.0).normalized()) > 0.01:
			different += 1
	assert_int(different).is_greater(60)


# --- The aim error ---

func test_the_error_is_smooth_rather_than_jittery() -> void:
	# A per-tick hash would be unhittable to track and would read as a machine.
	# One tick of wander must be a small fraction of the amplitude.
	var bot := _duel(BotDifficulty.Tier.SQUIRE)
	var amplitude := bot.aim_error(0, 280.0).length()
	for tick in 120:
		var step := bot.aim_error(tick + 1, 280.0) - bot.aim_error(tick, 280.0)
		assert_float(step.length()).override_failure_message(
			"the aim jumped %.5f rad in one tick against an amplitude of %.5f"
			% [step.length(), amplitude]).is_less(amplitude * 0.5)


func test_the_error_passes_through_zero() -> void:
	# Which is what gives a tier a hit rate instead of a hard cutoff at its own
	# error: some shots in the cycle are on the money.
	var bot := _duel(BotDifficulty.Tier.KNIGHT)
	var smallest := INF
	var largest := 0.0
	for tick in 600:
		var size := bot.aim_error(tick, 280.0).length()
		smallest = minf(smallest, size)
		largest = maxf(largest, size)
	assert_float(smallest).is_less(largest * 0.1)


func test_a_better_tier_holds_a_steadier_aim_at_every_range() -> void:
	for range_m: float in [140.0, 280.0, 500.0]:
		var worst := 0.0
		var previous := INF
		for tier: BotDifficulty.Tier in TIERS:
			var bot := _duel(tier)
			worst = 0.0
			for tick in 400:
				worst = maxf(worst, bot.aim_error(tick, range_m).length())
			assert_float(worst).override_failure_message(
				"at %.0f m a %s wanders %.5f rad, worse than the tier below (%.5f)"
				% [range_m, BotDifficulty.tier_name(tier), worst, previous]).is_less(previous)
			previous = worst


func test_the_lead_error_is_metres_and_the_aim_error_is_degrees() -> void:
	# The two halves have to behave differently or there was no reason to have
	# both: angular error costs more metres further out, and lead error costs
	# more degrees closer in. Measured as metres at the target, the lead half is
	# flat with range and the angular half grows.
	var bot := _duel(BotDifficulty.Tier.KNIGHT)
	var only_lead := BotDifficulty.of(BotDifficulty.Kind.DUEL, BotDifficulty.Tier.KNIGHT)
	only_lead.aim_error_deg = 0.0
	var only_angle := BotDifficulty.of(BotDifficulty.Kind.DUEL, BotDifficulty.Tier.KNIGHT)
	only_angle.lead_error_m = 0.0

	for pair: Array in [[140.0, 500.0]]:
		var near := pair[0] as float
		var far := pair[1] as float
		var lead_near := only_lead.aim_error(30, near).length() * near
		var lead_far := only_lead.aim_error(30, far).length() * far
		assert_float(lead_far).override_failure_message(
			"the lead error should cost about the same metres at any range")\
			.is_equal_approx(lead_near, lead_near * 0.05)

		var angle_near := only_angle.aim_error(30, near).length() * near
		var angle_far := only_angle.aim_error(30, far).length() * far
		assert_float(angle_far).override_failure_message(
			"the angular error should cost more metres the further out it is")\
			.is_greater(angle_near * 2.0)

	# And the whole error is the two together, not one or the other.
	assert_float(bot.aim_error(30, 280.0).length()).is_greater(
		maxf(only_lead.aim_error(30, 280.0).length(), only_angle.aim_error(30, 280.0).length()))


# --- Naming ---

func test_a_bot_can_say_what_it_is() -> void:
	assert_str(BotDifficulty.of(BotDifficulty.Kind.DUMMY).describe()).is_equal("dummies")
	assert_str(BotDifficulty.of(BotDifficulty.Kind.MOBILE).describe()).is_equal("mobile targets")
	assert_str(_duel(BotDifficulty.Tier.CHAMPION).describe()).is_equal("champion bots")


func test_the_steadying_throttle_is_a_brake() -> void:
	# Braking is what settles the sway, so this is negative or the tier is
	# sprinting into its own long shot.
	for tier: BotDifficulty.Tier in TIERS:
		assert_float(_duel(tier).steady_throttle()).is_less_equal(0.0)
	assert_float(_duel(BotDifficulty.Tier.CHAMPION).steady_throttle()).is_less(
		_duel(BotDifficulty.Tier.SQUIRE).steady_throttle())
