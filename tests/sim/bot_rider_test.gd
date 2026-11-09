extends GdUnitTestSuite
## The bot's decisions (M7), driven tick by tick with no session and no window.
##
## [b]Why this can be a unit test at all.[/b] A bot writes a [RiderInput] and
## nothing else - the same node a player writes - so the whole brain is a
## function of two horses and a tick. [BotRider] therefore takes the tick as an
## argument rather than reading the clock, and holds the mounts it was given
## rather than asking a [MatchSim] for them. That is the same discipline
## [RoundFlow] and [MatchRules] keep, and it is what lets the behaviour be pinned
## without four processes: tools/bot_check.sh proves a bot can kill a player over
## a real link, and this proves the bot is making the decisions it claims to.
##
## What is deliberately not here is the trigger. Pulling it needs the whole shot
## path - authority, the bolt, the ammunition, the rewind - so the harness owns
## that, and what is checked here is the intent: that the rifle comes up, at the
## right moment, at the right target, and for reasons a person would have.

const TICK := 1.0 / 60.0
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _rails: RailsPath
var _rider_tuning: RiderTuning
var _rifle_tuning: RifleTuning
var _round: RoundTuning
var _flow: RoundFlow
var _mounts := {}


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_rider_tuning = RiderTuning.new()
	_rifle_tuning = RifleTuning.new()
	_round = RoundTuning.new()
	_flow = RoundFlow.new()
	# Riding, and armed, from tick zero: these tests are about what a bot does
	# during a pass, so the pass is simply in force.
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)
	_mounts = {}


## A horse on [param lane] with [param seats] riders, [param separation] metres
## from the other team's.
func _mount(lane: int, separation: float, seats: int = 1) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, _rider_tuning, _rifle_tuning, _round, _flow)
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		if seat < seats:
			(mount.seat_at(seat) as Rider).peer_id = 10 + lane * 2 + seat
	mount.distance = _rails.start_distance(separation)
	mount.lateral = _layout.start_lateral
	mount.heading = _rails.heading_yaw(mount.side)
	mount.apply_transform()
	_mounts[lane] = mount
	return mount


## A bot in a seat, wired to the mounts built so far. Not added to the tree, so
## it never connects to the clock: every tick here is driven by hand.
func _bot(rider: Rider, difficulty: BotDifficulty) -> BotRider:
	var bot: BotRider = auto_free(BotRider.new())
	bot.setup(rider, null, difficulty)
	bot.mounts = _mounts
	return bot


## Advance every mount and its riders for [param tick], in the order
## [method Mount._rollback_tick] does it: the horse first, so a rider's aim is
## resolved against a pose that is already current.
func _tick(tick: int) -> void:
	for lane: Variant in _mounts:
		var mount := _mounts[lane] as Mount
		mount.advance(TICK, tick)
		for rider: Node in mount.seats():
			rider.step(TICK, tick)


## Run [param bot] for [param ticks], the way netfox would: input written before
## the tick loop, then the simulation.
func _run(bot: BotRider, ticks: int, start: int = 0) -> void:
	for i in ticks:
		var tick := start + i
		bot.drive(tick)
		_tick(tick)


# --- The dummy ---

func test_a_dummy_holds_its_line_and_never_scopes() -> void:
	var mine := _mount(RailsPath.LANE_A, 500.0)
	_mount(RailsPath.LANE_B, 500.0)
	var rider := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.DUMMY))

	var worst_drift := 0.0
	for i in 300:
		_run(bot, 1, i)
		worst_drift = maxf(worst_drift, absf(mine.lateral - _layout.start_lateral))
		assert_bool(rider.input.scope).is_false()
		assert_float(rider.input.lean).is_equal(0.0)
	# Holds the line it started on rather than weaving off it.
	assert_float(worst_drift).override_failure_message(
		"a dummy wandered %.2f m off its line" % worst_drift).is_less(0.5)


func test_a_dummy_rides_at_the_slowest_pace_the_horse_has() -> void:
	# It cannot stand still - min_speed is a canter - and this is the honest
	# version of standing still. The genuinely static targets are PracticeRange's.
	var mine := _mount(RailsPath.LANE_A, 500.0)
	_mount(RailsPath.LANE_B, 500.0)
	var bot := _bot(mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider,
		BotDifficulty.of(BotDifficulty.Kind.DUMMY))
	_run(bot, 240)
	assert_float(mine.speed).is_equal_approx(_rider_tuning.min_speed, 0.2)
	assert_float(mine.speed).is_greater(0.0)


# --- The mobile target ---

func test_a_mobile_target_weaves_and_never_fires() -> void:
	var mine := _mount(RailsPath.LANE_A, 500.0)
	_mount(RailsPath.LANE_B, 500.0)
	var rider := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.MOBILE))

	var nearest := INF
	var furthest := 0.0
	for i in 400:
		_run(bot, 1, i)
		nearest = minf(nearest, mine.lateral)
		furthest = maxf(furthest, mine.lateral)
		assert_bool(rider.input.scope).override_failure_message(
			"a mobile target raised its scope").is_false()
	# A real weave across the lane, not a twitch: M2 tuned the quickscope against
	# exactly this motion.
	assert_float(furthest - nearest).override_failure_message(
		"a mobile target weaved only %.2f m" % (furthest - nearest)).is_greater(2.0)


func test_a_mobile_target_never_wants_to_fire() -> void:
	var mine := _mount(RailsPath.LANE_A, 200.0)
	_mount(RailsPath.LANE_B, 200.0)
	var bot := _bot(mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider,
		BotDifficulty.of(BotDifficulty.Kind.MOBILE))
	_run(bot, 300)
	assert_bool(bot.is_lining_up()).is_false()
	assert_bool(bot.maybe_fire(300)).is_false()


# --- The duel bot ---

func test_a_duel_bot_brings_its_rifle_onto_the_enemy() -> void:
	var mine := _mount(RailsPath.LANE_A, 200.0)
	var theirs := _mount(RailsPath.LANE_B, 200.0)
	var rider := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	_run(bot, 120)

	# Where the enemy actually is, as an aim, against where the bot is pointing.
	var assist := AimAssist.with_tuning(_rails, _rifle_tuning)
	var target := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var wanted := assist.aim_at(rider, target.pose_at(120)
		* ((Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5))
	var off := absf(wrapf(wanted.x - rider.aim_yaw, -PI, PI))
	assert_float(rad_to_deg(off)).override_failure_message(
		"a champion is pointing %.2f degrees off the enemy" % rad_to_deg(off)) \
		.is_less(2.0)


func test_a_duel_bot_raises_the_scope_and_times_the_window() -> void:
	_mount(RailsPath.LANE_A, 200.0)
	_mount(RailsPath.LANE_B, 200.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var difficulty := BotDifficulty.of(BotDifficulty.Kind.DUEL, BotDifficulty.Tier.CHAMPION)
	var bot := _bot(rider, difficulty)

	# Long enough to notice, swing on, and commit.
	_run(bot, 180)
	assert_bool(rider.input.scope).override_failure_message(
		"a champion at 200 m never raised its scope").is_true()
	assert_bool(bot.is_lining_up()).is_true()
	# And the moment it is waiting for is inside the snap window.
	var at := difficulty.fire_at_scope(_rifle_tuning, 180)
	assert_bool(_rifle_tuning.snap_start_seconds() <= at
		and at <= _rifle_tuning.snap_end_seconds()).is_true()


func test_a_duel_bot_waits_out_its_reaction_before_the_rifle_moves() -> void:
	# A bot that scoped on the first tick would be reacting in 16 ms, which is
	# not a difficulty setting, it is a machine.
	_mount(RailsPath.LANE_A, 200.0)
	_mount(RailsPath.LANE_B, 200.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var squire := BotDifficulty.of(BotDifficulty.Kind.DUEL, BotDifficulty.Tier.SQUIRE)
	var bot := _bot(rider, squire)
	_run(bot, 1)
	assert_bool(rider.input.scope).override_failure_message(
		"a squire scoped on its first tick").is_false()


func test_a_slower_tier_is_slower_onto_the_target() -> void:
	# The swing limit, measured: pointed away at the start, how far has each tier
	# brought the rifle round after the same number of ticks.
	var moved := {}
	for tier: BotDifficulty.Tier in [BotDifficulty.Tier.SQUIRE, BotDifficulty.Tier.CHAMPION]:
		before_test()
		_mount(RailsPath.LANE_A, 500.0)
		_mount(RailsPath.LANE_B, 500.0)
		var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
		var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.DUEL, tier))
		# Starting with the rifle a long way off, so the swing is what is being
		# measured rather than where it happened to be pointing.
		bot._aim = Vector2(deg_to_rad(100.0), 0.0)
		rider.aim_yaw = bot._aim.x
		_run(bot, 20)
		moved[tier] = absf(100.0 - rad_to_deg(bot._aim.x))
	assert_float(moved[BotDifficulty.Tier.CHAMPION]).override_failure_message(
		"a champion swung %.1f degrees and a squire %.1f in the same 20 ticks"
		% [moved[BotDifficulty.Tier.CHAMPION], moved[BotDifficulty.Tier.SQUIRE]]) \
		.is_greater(moved[BotDifficulty.Tier.SQUIRE])


func test_nobody_scopes_at_a_range_it_will_not_fire_at() -> void:
	# A squire gives up past 185 m, so at the top of the ladder it should be
	# riding rather than holding a rifle up at something it cannot hit.
	_mount(RailsPath.LANE_A, 500.0)
	_mount(RailsPath.LANE_B, 500.0)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.SQUIRE))
	for i in 200:
		_run(bot, 1, i)
		assert_bool(bot.is_lining_up()).override_failure_message(
			"a squire committed to a shot at 500 m").is_false()


func test_a_duel_bot_rides_rather_than_sits_still_while_it_closes() -> void:
	var mine := _mount(RailsPath.LANE_A, 500.0)
	_mount(RailsPath.LANE_B, 500.0)
	var bot := _bot(mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider,
		BotDifficulty.of(BotDifficulty.Kind.DUEL, BotDifficulty.Tier.KNIGHT))
	var nearest := INF
	var furthest := 0.0
	for i in 300:
		_run(bot, 1, i)
		nearest = minf(nearest, mine.lateral)
		furthest = maxf(furthest, mine.lateral)
	assert_float(furthest - nearest).override_failure_message(
		"a duel bot out of range should still be weaving, moved %.2f m"
		% (furthest - nearest)).is_greater(1.0)


func test_a_dead_bot_stops_steering() -> void:
	var mine := _mount(RailsPath.LANE_A, 200.0)
	_mount(RailsPath.LANE_B, 200.0)
	var rider := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	_run(bot, 120)
	rider.die(120)
	bot.drive(121)
	assert_float(rider.input.throttle).is_equal(0.0)
	assert_float(rider.input.strafe).is_equal(0.0)
	assert_bool(rider.input.scope).is_false()
	assert_bool(bot.is_lining_up()).is_false()


func test_a_bot_shoots_at_the_rifle_carrier_rather_than_the_screen() -> void:
	# The carrier is the one that can shoot back, which is the target a person
	# would pick. In 2v2 the second is 0.7 m in front of it, so this is a real
	# choice and not a formality.
	_mount(RailsPath.LANE_A, 200.0, 1)
	var theirs := _mount(RailsPath.LANE_B, 200.0, 2)
	var rider := (_mounts[RailsPath.LANE_A] as Mount).seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(rider, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	_run(bot, 150)

	var assist := AimAssist.with_tuning(_rails, _rifle_tuning)
	var carrier := theirs.carrier_at(150) as Rider
	var second := theirs.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var to_carrier := absf(assist.aim_at(rider, carrier.pose_at(150)
		* Hitboxes.HEAD_CENTRE).y - rider.aim_pitch)
	var to_second := absf(assist.aim_at(rider, second.pose_at(150)
		* Hitboxes.HEAD_CENTRE).y - rider.aim_pitch)
	assert_float(to_carrier).override_failure_message(
		"the bot is aiming at the second rather than at the rifle").is_less(to_second)


# --- The second ---

func test_a_bot_second_puts_the_plate_between_the_rifle_and_its_primary() -> void:
	# M7's decision: a bot in the second chair screens. With the enemy rifle
	# pointed at its primary's head, the plate has to end up in that line.
	var mine := _mount(RailsPath.LANE_A, 280.0, 2)
	var theirs := _mount(RailsPath.LANE_B, 280.0, 1)
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var primary := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var enemy := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider

	# The enemy lines up the primary's head, which is the shot the screen exists
	# to answer.
	var assist := AimAssist.with_tuning(_rails, _rifle_tuning)
	var aim := assist.aim_at(enemy, primary.pose_at(0) * Hitboxes.HEAD_CENTRE)
	enemy.aim_yaw = aim.x
	enemy.aim_pitch = aim.y
	enemy.scope_time = _rifle_tuning.snap_start_seconds()

	var bot := _bot(second, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	assert_bool(second.holds_shield_at(0)).is_true()
	# Long enough for the plate to cross its arc: 150 deg/s over 60 ticks.
	for i in 120:
		bot.drive(i)
		_tick(i)
		# Held on the target: the enemy is not a bot here, it is a fixed threat.
		enemy.aim_yaw = aim.x
		enemy.aim_pitch = aim.y
		enemy.scope_time = _rifle_tuning.snap_start_seconds()

	assert_int(bot.covering()).override_failure_message(
		"the bot second is covering its own chest while its primary is aimed at") \
		.is_equal(Hitboxes.SEAT_PRIMARY)

	# And the plate is actually in the way: the enemy's shot at the head now
	# resolves on the shield.
	var origin: Vector3 = theirs.pose() * enemy.sight_offset_at(120)
	var at: Vector3 = primary.pose_at(120) * Hitboxes.HEAD_CENTRE
	var dir := (at - origin).normalized()
	var hit := Hitboxes.Hit.new()
	hit.distance = 1200.0
	var pose: Transform3D = mine.pose() * Transform3D(Basis(), second.seat_offset_at(120))
	Hitboxes.consider_shield(hit, origin, dir, pose, mine.lane,
		Hitboxes.SEAT_SECOND, second.shield_yaw, second.shield_pitch)
	hit = Hitboxes.settle(hit, origin, dir)
	assert_int(hit.zone).override_failure_message(
		"the plate ended at yaw %.1f pitch %.1f degrees and did not screen the head"
		% [rad_to_deg(second.shield_yaw), rad_to_deg(second.shield_pitch)]) \
		.is_equal(Hitboxes.ZONE_SHIELD)


func test_a_bot_second_covers_itself_when_it_is_the_one_aimed_at() -> void:
	var mine := _mount(RailsPath.LANE_A, 280.0, 2)
	var theirs := _mount(RailsPath.LANE_B, 280.0, 1)
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var enemy := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider

	var assist := AimAssist.with_tuning(_rails, _rifle_tuning)
	var aim := assist.aim_at(enemy, second.pose_at(0)
		* ((Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5))
	enemy.aim_yaw = aim.x
	enemy.aim_pitch = aim.y
	enemy.scope_time = _rifle_tuning.snap_start_seconds()

	var bot := _bot(second, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	for i in 60:
		bot.drive(i)
		_tick(i)
		enemy.aim_yaw = aim.x
		enemy.aim_pitch = aim.y
		enemy.scope_time = _rifle_tuning.snap_start_seconds()
	assert_int(bot.covering()).override_failure_message(
		"the bot second is screening its primary while the rifle is on its own chest") \
		.is_equal(Hitboxes.SEAT_SECOND)


func test_a_bot_second_keeps_the_glass_down_while_a_rifle_is_up() -> void:
	# The glass freezes the plate, so raising it under fire is giving up the
	# screen for a range nobody will live to use.
	var mine := _mount(RailsPath.LANE_A, 280.0, 2)
	var theirs := _mount(RailsPath.LANE_B, 280.0, 1)
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var enemy := theirs.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	enemy.scope_time = _rifle_tuning.snap_start_seconds()

	var bot := _bot(second, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	for i in 90:
		enemy.scope_time = _rifle_tuning.snap_start_seconds()
		bot.drive(i)
		assert_bool(second.input.scope).override_failure_message(
			"the bot second raised the glass with a rifle on it").is_false()
		_tick(i)


func test_a_bot_second_takes_a_range_when_nothing_is_pointed_at_it() -> void:
	var mine := _mount(RailsPath.LANE_A, 500.0, 2)
	_mount(RailsPath.LANE_B, 500.0, 1)
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var bot := _bot(second, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))
	var raised := false
	for i in 400:
		bot.drive(i)
		raised = raised or second.input.scope
		_tick(i)
	assert_bool(raised).override_failure_message(
		"the bot second never raised the glass with no rifle up").is_true()


func test_a_bot_second_becomes_a_shooter_when_it_inherits_the_rifle() -> void:
	# M5's handoff, from the bot's side: the plate stops being its job and the
	# rifle starts, with no new decision anywhere - holds_rifle_at changes its
	# answer and the same brain takes the other branch.
	var mine := _mount(RailsPath.LANE_A, 200.0, 2)
	_mount(RailsPath.LANE_B, 200.0, 1)
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var primary := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(second, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))

	_run(bot, 30)
	assert_bool(bot.is_lining_up()).override_failure_message(
		"a second was lining up a shot it has no rifle for").is_false()

	primary.die(30)
	assert_bool(second.holds_rifle_at(40)).is_true()
	_run(bot, 200, 40)
	assert_bool(bot.is_lining_up()).override_failure_message(
		"the survivor never brought the inherited rifle up").is_true()


func test_a_bot_second_stops_screening_a_body() -> void:
	# The complement of the handoff: the plate is not a thing a survivor is
	# still holding over a corpse. M5 made that true of the rules
	# ([method Rider.holds_shield_at] stops answering yes the moment the rifle
	# moves); this is the bot not trying to work around it.
	var mine := _mount(RailsPath.LANE_A, 280.0, 2)
	_mount(RailsPath.LANE_B, 280.0, 1)
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var primary := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var bot := _bot(second, BotDifficulty.of(BotDifficulty.Kind.DUEL,
		BotDifficulty.Tier.CHAMPION))

	assert_bool(second.holds_shield_at(0)).is_true()
	primary.die(10)
	_run(bot, 60, 10)
	assert_bool(second.holds_shield_at(70)).override_failure_message(
		"a survivor carrying the rifle still answers for a plate").is_false()
	# And it is flying the rifle rather than parking the plate: the glass input
	# is the scope now, and a second never scopes while it is screening.
	assert_bool(bot.is_lining_up()).override_failure_message(
		"the survivor is neither screening nor shooting").is_true()
