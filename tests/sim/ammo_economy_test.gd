extends GdUnitTestSuite
## Ammunition: the three supply rules a match can be played under.
##
## docs/DESIGN.md's verification list asks for "correct chambering at each
## threshold, cap respected, re-arm on pass reset". That is the drip, and it is
## here. The two other rules exist because whether unspent rounds survive a
## turnaround changes the shape of a round enough to be a choice rather than a
## guess - see [MatchRules].
##
## The property that runs through all of it: [b]asking twice about the same
## situation must not hand out a second round.[/b] A resimulation asks again
## about ticks it has already simulated, and a rebroadcast award arrives at a
## peer that has already applied it.

const CAP := 3

var _rifle_tuning: RifleTuning


func before_test() -> void:
	_rifle_tuning = RifleTuning.new()


func _economy(mode: MatchRules.AmmoMode, rounds: int = 3) -> AmmoEconomy:
	return AmmoEconomy.with_thresholds(_rifle_tuning.chamber_thresholds_m,
		MatchRules.of(mode, rounds))


# --- The thresholds ---

func test_the_thresholds_are_the_ones_the_plan_specifies() -> void:
	assert_array(_rifle_tuning.chamber_thresholds_m) \
		.is_equal(PackedFloat32Array([400.0, 250.0, 120.0]))
	assert_int(_rifle_tuning.ammo_cap).is_equal(CAP)


func test_a_round_is_earned_at_each_threshold_as_the_gap_closes() -> void:
	var economy := _economy(MatchRules.AmmoMode.DRIP_CARRY)
	economy.begin_pass(500.0)
	assert_int(economy.take(450.0)).is_equal(0)
	assert_int(economy.take(400.0)).is_equal(1)
	assert_int(economy.take(300.0)).is_equal(0)
	assert_int(economy.take(250.0)).is_equal(1)
	assert_int(economy.take(130.0)).is_equal(0)
	assert_int(economy.take(120.0)).is_equal(1)
	assert_int(economy.take(10.0)).is_equal(0)


func test_a_threshold_is_taken_once_per_pass() -> void:
	# The gap reopens after the crossing, and nothing is handed out on the way
	# back out: a round held through the crossing is the only round there is
	# until the next charge.
	var economy := _economy(MatchRules.AmmoMode.DRIP_CARRY)
	economy.begin_pass(500.0)
	assert_int(economy.take(100.0)).is_equal(3)
	assert_int(economy.take(200.0)).is_equal(0)
	assert_int(economy.take(500.0)).is_equal(0)
	assert_int(economy.take(100.0)).is_equal(0)


func test_asking_again_about_the_same_gap_earns_nothing() -> void:
	# What a resimulation does. The pass's closest approach is the whole state,
	# so an answer cannot be given twice.
	var economy := _economy(MatchRules.AmmoMode.DRIP_CARRY)
	economy.begin_pass(500.0)
	assert_int(economy.take(400.0)).is_equal(1)
	assert_int(economy.take(400.0)).is_equal(0)
	assert_int(economy.take(400.0)).is_equal(0)


func test_closing_past_several_thresholds_at_once_earns_each_of_them() -> void:
	# A lagging host can advance the gap by metres in one step, and at a
	# combined 36 m/s a tick is half a metre - but a resimulation can jump
	# further.
	var economy := _economy(MatchRules.AmmoMode.DRIP_CARRY)
	economy.begin_pass(500.0)
	assert_int(economy.take(119.0)).is_equal(3)


func test_a_short_pass_earns_only_the_thresholds_it_closes_through() -> void:
	# The escalation the shrinking ladder is for: the closer the pass, the less
	# ammunition it hands out.
	var economy := _economy(MatchRules.AmmoMode.DRIP_CARRY)
	economy.begin_pass(500.0)
	assert_int(economy.take(10.0)).is_equal(3)
	economy.begin_pass(380.0)
	assert_int(economy.take(10.0)).is_equal(2)
	economy.begin_pass(280.0)
	assert_int(economy.take(10.0)).is_equal(2)
	economy.begin_pass(200.0)
	assert_int(economy.take(10.0)).is_equal(1)
	economy.begin_pass(140.0)
	assert_int(economy.take(10.0)).is_equal(1)


# --- The cap ---

func test_the_cap_is_respected_and_rounds_earned_while_full_are_lost() -> void:
	assert_int(AmmoEconomy.capped(0, 3, CAP)).is_equal(3)
	assert_int(AmmoEconomy.capped(2, 3, CAP)).is_equal(3)
	assert_int(AmmoEconomy.capped(3, 1, CAP)).is_equal(3)
	# Not banked: a rider at the cap that earns another round is simply at the
	# cap, and the round is gone.
	assert_int(AmmoEconomy.capped(3, 3, CAP)).is_equal(3)


# --- The rules ---

func test_fixed_per_pass_hands_out_the_same_count_every_pass() -> void:
	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3)
	for pass_index in range(6):
		var supply: Array = rules.pass_start_supply(pass_index)
		assert_int(int(supply[0])).is_equal(3)
		# Replaces, or holding fire would bank rounds and this would be the
		# carrying drip with extra steps.
		assert_bool(bool(supply[1])).is_true()


func test_fixed_per_pass_has_no_thresholds_at_all() -> void:
	var economy := _economy(MatchRules.AmmoMode.FIXED_PER_PASS)
	economy.begin_pass(500.0)
	assert_int(economy.take(400.0)).is_equal(0)
	assert_int(economy.take(120.0)).is_equal(0)
	assert_bool(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS).drips()).is_false()


func test_the_carrying_drip_takes_nothing_away_at_a_pass_start() -> void:
	var rules := MatchRules.of(MatchRules.AmmoMode.DRIP_CARRY)
	var supply: Array = rules.pass_start_supply(2)
	assert_int(int(supply[0])).is_equal(0)
	assert_bool(bool(supply[1])).is_false()
	assert_bool(rules.drips()).is_true()


func test_the_strict_drip_empties_the_chamber_at_the_turn() -> void:
	var rules := MatchRules.of(MatchRules.AmmoMode.DRIP_STRICT)
	var supply: Array = rules.pass_start_supply(2)
	assert_int(int(supply[0])).is_equal(0)
	assert_bool(bool(supply[1])).is_true()
	assert_bool(rules.drips()).is_true()


func test_the_default_match_is_fixed_per_pass() -> void:
	# What a match plays as when nobody says otherwise.
	var rules := MatchRules.new()
	assert_int(rules.ammo_mode).is_equal(MatchRules.AmmoMode.FIXED_PER_PASS)
	assert_int(rules.rounds_per_pass).is_equal(3)


# --- The command line and the wire ---

func test_every_mode_has_a_key_and_a_name() -> void:
	for mode: int in MatchRules.MODE_NAMES:
		assert_str(MatchRules.mode_name(mode)).is_not_empty()
		assert_array(MatchRules.MODE_KEYS.values()).contains([mode])


func test_a_mode_can_be_named_on_the_command_line() -> void:
	assert_int(MatchRules.mode_from_key("fixed")).is_equal(MatchRules.AmmoMode.FIXED_PER_PASS)
	assert_int(MatchRules.mode_from_key("carry")).is_equal(MatchRules.AmmoMode.DRIP_CARRY)
	assert_int(MatchRules.mode_from_key("strict")).is_equal(MatchRules.AmmoMode.DRIP_STRICT)
	assert_int(MatchRules.mode_from_key(" STRICT ")).is_equal(MatchRules.AmmoMode.DRIP_STRICT)
	# Refused rather than guessed at, so the caller can complain.
	assert_int(MatchRules.mode_from_key("unlimited")).is_equal(-1)
	assert_int(MatchRules.mode_from_key("")).is_equal(-1)


func test_the_rules_survive_the_wire() -> void:
	for mode: int in MatchRules.MODE_NAMES:
		var sent := MatchRules.of(mode as MatchRules.AmmoMode, 2)
		var received := MatchRules.from_dict(sent.to_dict())
		assert_int(received.ammo_mode).is_equal(sent.ammo_mode)
		assert_int(received.rounds_per_pass).is_equal(2)


func test_an_unknown_mode_off_the_wire_falls_back_to_the_default() -> void:
	# A client must end up playing *some* known rule rather than none.
	var received := MatchRules.from_dict({"ammo": 99, "rounds": 3})
	assert_int(received.ammo_mode).is_equal(MatchRules.AmmoMode.FIXED_PER_PASS)


# --- The rifle's end of it ---

func test_the_rifle_counts_rounds_and_spends_them_once() -> void:
	# Rifle is a Node, so the suite has to own it or gdUnit4 reports an orphan.
	var rifle := auto_free(Rifle.new()) as Rifle
	rifle.configure(RailsPath.LANE_A, _rifle_tuning)
	assert_bool(rifle.has_round()).is_false()

	rifle.chamber(10, 2, CAP)
	assert_int(rifle.ammo).is_equal(2)
	# Idempotent in the tick: the host broadcasts an award and a peer that has
	# already applied it must not take it twice.
	rifle.chamber(10, 2, CAP)
	assert_int(rifle.ammo).is_equal(2)

	rifle.spend(20)
	assert_int(rifle.ammo).is_equal(1)
	rifle.spend(20)
	assert_int(rifle.ammo).is_equal(1)
	rifle.spend(21)
	assert_int(rifle.ammo).is_equal(0)
	# And cannot go negative, however many resolutions arrive.
	rifle.spend(22)
	assert_int(rifle.ammo).is_equal(0)


func test_a_replacing_award_sets_the_count_rather_than_adding_to_it() -> void:
	# Rifle is a Node, so the suite has to own it or gdUnit4 reports an orphan.
	var rifle := auto_free(Rifle.new()) as Rifle
	rifle.configure(RailsPath.LANE_A, _rifle_tuning)
	rifle.chamber(10, 2, CAP)
	rifle.chamber(20, 3, CAP, true)
	assert_int(rifle.ammo).is_equal(3)
	# Emptying the chamber at a turnaround is a replacing award of nothing, and
	# it is derived on every peer rather than broadcast - so it has to be
	# applied once and only once.
	rifle.chamber(30, 0, CAP, true)
	assert_int(rifle.ammo).is_equal(0)
	rifle.chamber(30, 0, CAP, true)
	assert_int(rifle.ammo).is_equal(0)


func test_a_replacing_award_is_still_capped() -> void:
	# Rifle is a Node, so the suite has to own it or gdUnit4 reports an orphan.
	var rifle := auto_free(Rifle.new()) as Rifle
	rifle.configure(RailsPath.LANE_A, _rifle_tuning)
	rifle.chamber(10, 99, CAP, true)
	assert_int(rifle.ammo).is_equal(CAP)
