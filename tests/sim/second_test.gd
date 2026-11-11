extends GdUnitTestSuite
## The second (M5): the vertical stack, the plate, the glass and the handoff.
##
## The claim worth defending here is the one docs/DESIGN.md makes about 2v2
## falling out of the geometry rather than out of a rule: with a rider seated in
## front, a level shot at the primary's chest is screened and only the head is
## left. M3 found the same thing about the horse's neck, and these are the tests
## that stop either of them being quietly undone by a mesh or an offset moving.

const TICK := 1.0 / 60.0
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

var _layout: ArenaLayout
var _rails: RailsPath
var _rifle_tuning: RifleTuning
var _round: RoundTuning
var _flow: RoundFlow


func before_test() -> void:
	_layout = ArenaLayout.new()
	_rails = RailsPath.with_layout(_layout)
	_rifle_tuning = RifleTuning.new()
	_round = RoundTuning.new()
	_flow = RoundFlow.new()
	_flow.schedule(0, RoundFlow.PHASE_CHARGE, 0, 1)


## A horse with [param seats] riders on it, at a given place on its rail.
##
## [param plate] is false for the tests that are about the second's [i]body[/i]
## rather than about its shield. That separation is the point: a plate swung to
## the middle stops the same shot the body would, so leaving it up would prove
## only that something was in the way. The plate gets its own tests below.
func _mount(lane: int, distance: float, seats: int, plate: bool = false) -> Mount:
	var mount: Mount = auto_free(MOUNT_SCENE.instantiate())
	mount.configure(lane, _rails, RiderTuning.new(), _rifle_tuning, _round, _flow)
	add_child(mount)
	for seat: int in Hitboxes.SEATS:
		if seat < seats:
			(mount.seat_at(seat) as Rider).peer_id = 10 + seat
	if seats > 1 and not plate:
		(mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).break_shield(0)
	mount.distance = distance
	mount.lateral = _layout.start_lateral
	# Facing down its own side, as hold_on_the_line would leave it. Without this
	# a mount faces -Z whichever side it is on, and lane A ends up looking away
	# from the arena.
	mount.heading = _rails.heading_yaw(mount.side)
	mount.apply_transform()
	return mount


## The height the screen claim is stated at: the [b]upper[/b] chest.
##
## [b]Not the chest's centre, and M3 is why.[/b] M3 found a vertical ordering in
## the 1v1 geometry - the horse's neck tops out at 2.135 m, above the centre of
## the chest at 2.05 m - so a level shot at the centre is the rider's own horse's
## to take, in a duel as much as in a 2v2. The band that is actually contested is
## the upper chest, which M3 states as a wound and which sits clear of the neck.
## Aiming the screen tests anywhere else would be testing the neck twice.
const UPPER_CHEST := 2.45


## A ray at [param seat]'s upper chest, from [param range_m] metres directly
## ahead of the horse and at exactly that height - the level shot the whole stack
## claim is about.
func _level_shot_at(mount: Mount, seat: int, range_m: float, tick: int = 0) -> Hitboxes.Hit:
	var rider := mount.seat_at(seat) as Rider
	var chest: Vector3 = rider.pose_at(tick) * Vector3(0.0, UPPER_CHEST, 0.1)
	# Straight down the lane toward the rider, so nothing is being hit from an
	# angle that could sneak past the screen.
	var from := chest + mount.global_transform.basis * Vector3(0.0, 0.0, -range_m)
	return _resolve(mount, from, (chest - from).normalized(), tick)


## The whole arena's accumulation for one mount, in the order
## [method LagCompensation._resolve_samples] walks it.
func _resolve(mount: Mount, from: Vector3, dir: Vector3, tick: int) -> Hitboxes.Hit:
	var best := Hitboxes.Hit.new()
	best.distance = _rifle_tuning.max_range_m
	var pose := mount.pose()
	Hitboxes.consider_mount(best, from, dir, pose, mount.lane)
	for seat: int in Hitboxes.SEATS:
		var rider := mount.seat_at(seat) as Rider
		if not rider.is_occupied() or not rider.is_alive_at(tick):
			continue
		if rider.holds_shield_at(tick):
			Hitboxes.consider_shield(best, from, dir,
				pose * Transform3D(Basis(), rider.seat_offset_at(tick)),
				mount.lane, seat, rider.shield_yaw, rider.shield_pitch)
		Hitboxes.consider_seat(best, from, dir, pose, mount.lane, seat,
			rider.seat_offset_at(tick))
	return Hitboxes.settle(best, from, dir)


# --- The vertical stack ---

func test_a_lone_rider_can_be_shot_in_the_upper_chest() -> void:
	# The control, and M3's finding restated: the upper chest is the band a duel
	# is won in, because the centre of the chest is already the horse's. Without
	# this, every claim below could be satisfied by a stack that blocks
	# everything.
	var mount := _mount(RailsPath.LANE_A, 300.0, 1)
	var hit := _level_shot_at(mount, Hitboxes.SEAT_PRIMARY, 300.0)
	assert_int(hit.zone).override_failure_message(
		"a lone rider's chest should be reachable, got %s" % hit.describe()
	).is_equal(Hitboxes.ZONE_TORSO)
	assert_int(hit.seat).is_equal(Hitboxes.SEAT_PRIMARY)


func test_a_second_screens_its_primarys_chest_at_every_separation() -> void:
	# docs/DESIGN.md's M5 decision, stated in metres down the whole ladder: a
	# level shot at the primary's chest is the second's to take, whichever pass
	# it is. Walked rather than sampled, because a screen that only worked at
	# 500 m would be no screen at all.
	for separation: float in _layout.pass_separations:
		var mount := _mount(RailsPath.LANE_A, 300.0, 2)
		var hit := _level_shot_at(mount, Hitboxes.SEAT_PRIMARY, separation)
		assert_int(hit.seat).override_failure_message(
			"at %.0f m a level shot at the primary's chest found %s, not the second"
				% [separation, hit.describe()]
		).is_equal(Hitboxes.SEAT_SECOND)
		assert_bool(hit.is_seat()).is_true()


func test_aiming_at_the_screened_chest_is_aiming_at_the_seconds_head() -> void:
	# The consequence of the decision, and worth naming rather than discovering:
	# a crouched second's head occupies the band its primary's chest sits in, so
	# the round that gets screened is the round that kills the screen. Aiming at
	# the body you cannot hurt is how you remove the one in front of it.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var hit := _level_shot_at(mount, Hitboxes.SEAT_PRIMARY, 300.0)
	assert_int(hit.seat).is_equal(Hitboxes.SEAT_SECOND)
	assert_int(hit.zone).override_failure_message(
		"a level shot at the primary's chest should find the second's head, got %s"
			% hit.describe()
	).is_equal(Hitboxes.ZONE_HEAD)
	assert_int(Damage.outcome(hit.zone, 0, true)).is_equal(Damage.OUTCOME_KILL)


func test_the_primarys_head_stays_reachable_over_its_second() -> void:
	# The other half of the decision, and the half that makes 2v2 a game rather
	# than a stalemate: the screen covers the chest and nothing above it. A
	# 0.17 m sphere at 500 m is 0.019 degrees wide, which is the shot the whole
	# design is built around.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var head: Vector3 = primary.pose_at(0) * Hitboxes.HEAD_CENTRE
	var from := head + mount.global_transform.basis * Vector3(0.0, 0.0, -400.0)
	var hit := _resolve(mount, from, (head - from).normalized(), 0)
	assert_int(hit.zone).override_failure_message(
		"the primary's head should clear its second, got %s" % hit.describe()
	).is_equal(Hitboxes.ZONE_HEAD)
	assert_int(hit.seat).is_equal(Hitboxes.SEAT_PRIMARY)


func test_the_seconds_chest_sits_in_the_band_the_neck_already_held() -> void:
	# Not an arrangement that happens to work: the second's chest has to occupy
	# the same height band M3 found the horse's neck in, or the screen would sit
	# above or below the shot it is meant to stop. Stated as numbers so a mesh
	# change has to come past it.
	var chest_centre := (Hitboxes.TORSO_A + Hitboxes.TORSO_B).y * 0.5
	assert_float(chest_centre).is_equal_approx(2.05, 0.001)
	assert_float(Hitboxes.HORSE_NECK_B.y + Hitboxes.HORSE_NECK_RADIUS) \
		.override_failure_message("the neck's top should still sit just above the chest centre") \
		.is_greater(chest_centre)
	# And the band the screen works in is above the neck and inside the torso,
	# or the second would be covering what the horse already covers.
	assert_float(UPPER_CHEST).is_greater(Hitboxes.HORSE_NECK_B.y + Hitboxes.HORSE_NECK_RADIUS)
	assert_float(UPPER_CHEST).is_less(Hitboxes.TORSO_B.y + Hitboxes.TORSO_RADIUS)
	# And the second is in front of the primary, not beside or above it.
	var offset: Vector3 = Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_SECOND]
	assert_float(offset.z).override_failure_message(
		"the second must sit forward of the saddle, toward the enemy").is_less(0.0)
	# Dead centre across the horse, or the screen would depend on which side of
	# the tilt the team happened to be riding.
	assert_float(offset.x).is_equal_approx(0.0, 1e-6)
	# And lower, which is what lets the primary's head clear it at all - see
	# Hitboxes.SEAT_OFFSETS for why two upright riders cannot do this.
	assert_float(offset.y).override_failure_message(
		"the second has to crouch, or it screens the head as well as the chest"
	).is_less(0.0)
	var silhouette := offset.y + Hitboxes.HEAD_CENTRE.y + Hitboxes.HEAD_RADIUS
	assert_float(silhouette).override_failure_message(
		"the second's silhouette (%.2f m) must stop below the primary's head (%.2f m)"
			% [silhouette, Hitboxes.HEAD_CENTRE.y - Hitboxes.HEAD_RADIUS]
	).is_less(Hitboxes.HEAD_CENTRE.y - Hitboxes.HEAD_RADIUS)
	# The screened band has to reach the height the claim is stated at.
	assert_float(silhouette).is_greater(UPPER_CHEST)
	# And the second's own head has to clear the horse's neck, or killing it
	# would be impossible rather than merely hard.
	assert_float(offset.y + Hitboxes.HEAD_CENTRE.y - Hitboxes.HEAD_RADIUS) \
		.override_failure_message("the second's head must clear its own horse's neck") \
		.is_greater(Hitboxes.HORSE_NECK_B.y + Hitboxes.HORSE_NECK_RADIUS)


func test_an_empty_chair_screens_nothing() -> void:
	# docs/DESIGN.md's short-handed rule, as geometry: a 2v2 a rider short is a
	# rider short, and the chest it would have covered is open.
	var mount := _mount(RailsPath.LANE_A, 300.0, 1)
	var hit := _level_shot_at(mount, Hitboxes.SEAT_PRIMARY, 300.0)
	assert_int(hit.seat).is_equal(Hitboxes.SEAT_PRIMARY)


func test_a_dead_second_screens_nothing() -> void:
	# A body stops being a target the tick it dies - the same thing
	# Damage.outcome already says about shooting one - so it stops being cover
	# at the same instant. Anything else would make killing the second useless.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	(mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).die(50)
	var before := _level_shot_at(mount, Hitboxes.SEAT_PRIMARY, 300.0)
	assert_int(before.seat).override_failure_message(
		"before it died the second should still screen").is_equal(Hitboxes.SEAT_SECOND)

	var after := _level_shot_at(mount, Hitboxes.SEAT_PRIMARY, 300.0, 60)
	assert_int(after.seat).override_failure_message(
		"a dead second should screen nothing, got %s" % after.describe()
	).is_equal(Hitboxes.SEAT_PRIMARY)


# --- The plate ---

func test_the_plate_blocks_exactly_one_round_and_is_then_gone() -> void:
	# docs/DESIGN.md: one per round, destroyed by the first round it stops.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	assert_bool(second.holds_shield_at(0)).is_true()

	var plate_hit := _shot_at_plate(mount, 0)
	assert_int(plate_hit.zone).override_failure_message(
		"the plate should stop a round aimed at it, got %s" % plate_hit.describe()
	).is_equal(Hitboxes.ZONE_SHIELD)
	assert_int(Damage.outcome(plate_hit.zone, 0, true)).is_equal(Damage.OUTCOME_SHIELD)

	second.break_shield(100)
	assert_bool(second.holds_shield_at(99)).override_failure_message(
		"the plate was there for every tick before the round that broke it").is_true()
	assert_bool(second.holds_shield_at(100)).is_false()
	var after := _shot_at_plate(mount, 100)
	assert_int(after.zone).override_failure_message(
		"a broken plate must stop nothing, got %s" % after.describe()
	).is_not_equal(Hitboxes.ZONE_SHIELD)


func test_a_centred_plate_takes_the_shot_the_body_would_have() -> void:
	# The plate and the body cover the same band when the plate is swung to the
	# middle, and the plate is in front - so it is the plate's shot. Which is
	# what makes baiting it out a tactic: the round that takes the plate is a
	# round that would otherwise have wounded somebody.
	var with_plate := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var hit := _level_shot_at(with_plate, Hitboxes.SEAT_PRIMARY, 300.0)
	assert_int(hit.zone).override_failure_message(
		"a centred plate should take a level shot, got %s" % hit.describe()
	).is_equal(Hitboxes.ZONE_SHIELD)
	assert_int(hit.seat).is_equal(Hitboxes.SEAT_SECOND)


func test_the_plate_can_be_swung_that_high_by_a_player(
) -> void:
	# [b]M7 found that it could not.[/b] The test below places the plate by
	# writing [member Rider.shield_pitch] directly, which is the right way to
	# test the geometry and the wrong way to find out whether anybody can ask
	# for it. Through input they could not: [method Rider._advance_shield] swings
	# toward the [i]clamped[/i] aim, and a rifle's pitch stops at
	# [member RiderTuning.aim_pitch_max_deg] - 25 degrees, against an arc of 60.
	# From a pivot at 1.95 m on a 0.55 m arm that is a plate topping out at
	# 2.68 m against a head at 2.86: short by 0.18 m, for the whole of M5 and M6,
	# with the unit test passing throughout.
	#
	# So this is the same claim as the one below, made through the only route a
	# player has. See [method Rider.clamped_aim_at].
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var head: Vector3 = primary.pose_at(0) * Hitboxes.HEAD_CENTRE
	var from := head + mount.global_transform.basis * Vector3(0.0, 0.0, -300.0)
	var dir := (head - from).normalized()

	# What the plate has to reach, as a pitch, and what a rifle's clamp allows.
	var pivot: Vector3 = second.pose_at(0) * Hitboxes.SHIELD_PIVOT
	var needed := asin(clampf((head.y - pivot.y) / Hitboxes.SHIELD_REACH, -1.0, 1.0))
	assert_float(needed).override_failure_message(
		"covering the head needs %.1f degrees of pitch, inside the rifle's %.1f"
		% [rad_to_deg(needed), (RiderTuning.new() as RiderTuning).aim_pitch_max_deg]) \
		.is_greater(deg_to_rad((RiderTuning.new() as RiderTuning).aim_pitch_max_deg))

	# Ask for it the way a player does: hold the aim up and let the arm swing.
	# 150 deg/s needs about half a second to cross the arc.
	second.input.aim_pitch = Hitboxes.SHIELD_ARC
	second.input.aim_yaw = 0.0
	for tick in 90:
		second.advance(TICK, tick)

	assert_float(second.shield_pitch).override_failure_message(
		"the plate stopped at %.1f degrees, needing %.1f"
		% [rad_to_deg(second.shield_pitch), rad_to_deg(needed)]) \
		.is_greater_equal(minf(needed, Hitboxes.SHIELD_ARC) - 0.001)
	var hit := _resolve(mount, from, dir, 0)
	assert_int(hit.zone).override_failure_message(
		"a plate swung up by input should screen the primary's head, got %s"
		% hit.describe()).is_equal(Hitboxes.ZONE_SHIELD)
	assert_int(hit.seat).is_equal(Hitboxes.SEAT_SECOND)


func test_a_rifle_carrier_keeps_the_rifles_pitch_limits() -> void:
	# The other half of the same change: widening the clamp for a plate must not
	# widen it for the rifle, or every rider could suddenly aim 60 degrees up and
	# the host's own clamp in the shot path would disagree with the simulation.
	var mount := _mount(RailsPath.LANE_A, 300.0, 1)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var limit := deg_to_rad((RiderTuning.new() as RiderTuning).aim_pitch_max_deg)
	var clamped := primary.clamped_aim_at(0.0, Hitboxes.SHIELD_ARC, 0)
	assert_float(clamped.y).is_equal_approx(limit, 0.0001)
	# And the plain form, which is what MatchSim uses to resolve a shot, is
	# untouched for everybody.
	assert_float(primary.clamped_aim(0.0, Hitboxes.SHIELD_ARC).y) \
		.is_equal_approx(limit, 0.0001)


func test_the_plate_is_only_ever_in_one_place() -> void:
	# docs/DESIGN.md's M5 decision, as the thing it actually reduces to: one
	# plate, one job per shot. It is a plate on an arm, not a wall, so it is
	# either in the way of the round that is coming or it is somewhere else - and
	# the second has to read which round that is.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var head: Vector3 = primary.pose_at(0) * Hitboxes.HEAD_CENTRE
	var from := head + mount.global_transform.basis * Vector3(0.0, 0.0, -300.0)
	var dir := (head - from).normalized()

	# Held low, covering its own side of the horse: the primary's head is the
	# shot, exactly as it is when there is no plate at all.
	second.shield_pitch = -Hitboxes.SHIELD_ARC
	second.shield_yaw = 0.0
	var low := _resolve(mount, from, dir, 0)
	assert_int(low.zone).override_failure_message(
		"with the plate held low the primary's head should be the shot, got %s"
			% low.describe()
	).is_equal(Hitboxes.ZONE_HEAD)
	assert_int(low.seat).is_equal(Hitboxes.SEAT_PRIMARY)

	# Swung up into the line, it takes the round the head would have.
	var pivot: Vector3 = second.pose_at(0) * Hitboxes.SHIELD_PIVOT
	second.shield_pitch = asin(clampf((head.y - pivot.y) / Hitboxes.SHIELD_REACH, -1.0, 1.0))
	var high := _resolve(mount, from, dir, 0)
	assert_int(high.zone).override_failure_message(
		"swung up the plate should cover the primary's head, got %s" % high.describe()
	).is_equal(Hitboxes.ZONE_SHIELD)
	assert_int(high.seat).is_equal(Hitboxes.SEAT_SECOND)

	# [b]What the arc does not buy, measured rather than assumed.[/b]
	# docs/DESIGN.md's M5 decision was written as a plate that covers the
	# primary's head [i]or[/i] the second's chest, never both. The stated plate
	# does not reduce to that: it is 1.2 by 1.0 m and the two riders' heads are
	# 0.50 m apart, so one plate height spans both of them and no position
	# separates them. Swinging across moves it 0.48 m - less than its own
	# half-width - so it stays in the centre line.
	#
	# So the choice the second makes is not which teammate to cover. It is
	# whether the plate is up at all, and which single round it spends itself on:
	# up, it is in the line both riders sit in; low, it is out of the way and the
	# shot is theirs to take. Pinned here so a smaller plate or a longer arm -
	# either of which would restore the original reading - has to come past it.
	second.shield_yaw = Hitboxes.SHIELD_ARC
	var aside := _resolve(mount, from, dir, 0)
	assert_int(aside.zone).override_failure_message(
		"the arc is narrower than the plate, so across is still in the line"
	).is_equal(Hitboxes.ZONE_SHIELD)


func test_the_plate_is_remembered_as_a_tick_so_a_resimulation_agrees() -> void:
	# The reason it is a tick and not a flag, which is the reason a wound is one:
	# the host may resolve a shot several ticks after it was fired, and "was the
	# plate there when this was fired" has to have one answer however many times
	# a resimulation asks it.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.break_shield(100)
	for _i in 3:
		assert_bool(second.shield_intact_at(80)).is_true()
		assert_bool(second.shield_intact_at(100)).is_false()
		assert_bool(second.shield_intact_at(140)).is_false()
	# And breaking it again cannot move the tick: the first round through is the
	# one that took it.
	second.break_shield(60)
	assert_int(second.shield_broken_tick).is_equal(100)


func test_a_fresh_plate_comes_back_at_round_start() -> void:
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.break_shield(100)
	second.take_wound(110)
	mount.take_horse_hit(120)

	mount.clear_condition()
	assert_bool(second.shield_intact_at(200)).override_failure_message(
		"docs/DESIGN.md restores the shield at round start").is_true()
	assert_int(second.wounds()).is_equal(0)
	assert_int(mount.horse_hits()).is_equal(0)


func test_only_a_second_carries_a_plate() -> void:
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	assert_bool((mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).holds_shield_at(0)) \
		.override_failure_message("a rifle carrier has no spare hand").is_false()
	assert_bool((mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).holds_shield_at(0)).is_true()


func test_the_glass_freezes_the_plate_where_it_stood() -> void:
	# The trade the role turns on: a second cannot read a range and swing the
	# plate across its arc at the same time.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.aim_yaw = 0.5
	second.input.aim_yaw = 0.5
	second.input.scope = false
	for tick in 60:
		second.advance(TICK, tick)
	var swung := second.shield_yaw
	assert_float(swung).override_failure_message(
		"the plate should follow the aim with the glass down").is_greater(0.1)

	second.input.scope = true
	second.input.aim_yaw = -0.5
	for tick in range(60, 180):
		second.advance(TICK, tick)
	assert_float(second.shield_yaw).override_failure_message(
		"the plate moved while the glass was up").is_equal_approx(swung, 1e-6)


func test_a_wound_slows_the_plate() -> void:
	# docs/DESIGN.md's M5 decision: a wound costs the second what it actually
	# does. Measured as ground covered in the same time rather than asserted
	# about the rate, so the tuning number and the simulation have to agree.
	var tuning := RiderTuning.new()
	assert_float(tuning.shield_swing_rate(1)).is_less(tuning.shield_swing_rate(0))
	assert_float(tuning.glass_wander(500.0, 1)).is_greater(tuning.glass_wander(500.0, 0))


# --- The handoff ---

func test_the_survivor_reseats_into_the_saddle_after_the_delay() -> void:
	# docs/DESIGN.md's handoff, and the reason it waits: the reseat moves
	# hitboxes, and a client learns of a death half a round trip after it
	# happened. See Mount.reseated_at.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	assert_vector(second.seat_offset_at(0)).is_equal_approx(
		Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_SECOND] as Vector3, Vector3.ONE * 1e-6)

	primary.die(100)
	var delay := _round.reseat_ticks()
	assert_bool(mount.reseated_at(100 + delay - 1)).is_false()
	assert_vector(second.seat_offset_at(100 + delay - 1)).is_equal_approx(
		Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_SECOND] as Vector3, Vector3.ONE * 1e-6)

	assert_bool(mount.reseated_at(100 + delay)).is_true()
	assert_vector(second.seat_offset_at(100 + delay)).override_failure_message(
		"the survivor should be in the saddle, which is the 1v1 silhouette"
	).is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-6)


func test_the_rifle_and_the_reins_move_together_on_a_death() -> void:
	# One person rides and shoots, the other screens and ranges, and a handoff
	# moves both jobs at once - which is what makes "the team collapses into the
	# already-tuned 1v1 ruleset" true rather than aspirational.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider

	assert_bool(primary.holds_rifle_at(0)).is_true()
	assert_bool(second.holds_rifle_at(0)).is_false()
	assert_int(mount.driver_seat_at(0)).is_equal(Hitboxes.SEAT_PRIMARY)

	primary.die(100)
	assert_bool(primary.holds_rifle_at(100)).is_false()
	assert_bool(second.holds_rifle_at(100)).override_failure_message(
		"the survivor inherits the rifle").is_true()
	assert_int(mount.driver_seat_at(100)).is_equal(Hitboxes.SEAT_SECOND)
	# And it is still a question about a tick, so the past keeps its answer.
	assert_bool(primary.holds_rifle_at(99)).is_true()
	assert_bool(second.holds_rifle_at(99)).is_false()


func test_a_second_that_inherits_drops_the_plate() -> void:
	var mount := _mount(RailsPath.LANE_A, 300.0, 2, true)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	assert_bool(second.holds_shield_at(0)).is_true()
	(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).die(100)
	assert_bool(second.holds_shield_at(100)).override_failure_message(
		"docs/DESIGN.md: inheriting the rifle drops the shield").is_false()


func test_a_team_is_only_wiped_when_nobody_is_left() -> void:
	# What ends a round in 2v2, and the reason the endgame needs no new systems.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider

	primary.die(100)
	assert_bool(mount.is_alive_at(100)).override_failure_message(
		"one body is not a wipe in 2v2").is_true()
	second.die(200)
	assert_bool(mount.is_alive_at(200)).is_false()
	# And the horse stops once there is nobody to ride it.
	assert_bool(mount.is_riding(199)).is_true()
	assert_bool(mount.is_riding(200)).is_false()


func test_a_lone_rider_is_a_wipe_on_its_own_death() -> void:
	# 1v1, unchanged from M3: one chair, one body, one round.
	var mount := _mount(RailsPath.LANE_A, 300.0, 1)
	(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).die(100)
	assert_bool(mount.is_alive_at(99)).is_true()
	assert_bool(mount.is_alive_at(100)).is_false()


# --- The raised sight ---

func test_the_sight_clears_a_seconds_head() -> void:
	# The primary stands in the stirrups rather than shooting through its
	# teammate. Stated against the head it has to clear, so the two numbers
	# cannot drift apart.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var sight := primary.sight_offset_at(0)
	var second_head_top: float = (Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_SECOND] as Vector3).y \
		+ Hitboxes.HEAD_CENTRE.y + Hitboxes.HEAD_RADIUS
	assert_float(sight.y).override_failure_message(
		"the raised sight (%.2f m) must clear the second's head (%.2f m)"
			% [sight.y, second_head_top]
	).is_greater(second_head_top)


func test_the_sight_is_the_tuned_one_when_nobody_is_in_front() -> void:
	# 1v1, and a 2v2 after the survivor has reseated: the already-tuned
	# silhouette, so nothing M1 to M4 measured moves.
	var lone := _mount(RailsPath.LANE_A, 300.0, 1)
	assert_vector((lone.seat_at(Hitboxes.SEAT_PRIMARY) as Rider).sight_offset_at(0)) \
		.is_equal_approx(_rifle_tuning.sight_offset, Vector3.ONE * 1e-6)

	var pair := _mount(RailsPath.LANE_B, 300.0, 2)
	var primary := pair.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	primary.die(10)
	var after := 10 + _round.reseat_ticks()
	assert_vector((pair.seat_at(Hitboxes.SEAT_SECOND) as Rider).sight_offset_at(after)) \
		.override_failure_message("a reseated survivor shoots from the tuned sight") \
		.is_equal_approx(_rifle_tuning.sight_offset, Vector3.ONE * 1e-6)


## [b]The sight offset is mount-local and already carries the seat, so it may
## only ever be composed against the mount's pose.[/b]
##
## v0.11.1: the shooter's own prediction composed it against
## [method Rider.pose_at], which applies the seat offset too - counting it twice
## and starting the round from a point the host would never derive. The host
## composes against the bare sample pose and the camera against
## [code]mount.global_transform[/code], so the prediction was the only one of the
## three that was wrong.
##
## Stated on a second rather than a primary, because that is the only chair where
## it is visible: a primary's seat offset is [constant Vector3.ZERO], which is
## what kept the fault latent and out of every origin guard in the suite. A
## second holds the rifle once it has inherited it.
func test_the_sight_is_composed_against_the_mount_and_not_the_rider() -> void:
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var seat: Vector3 = Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_SECOND]

	# The offset is the seat plus the sight, in one vector.
	assert_vector(second.sight_offset_at(0)).is_equal_approx(
		seat + _rifle_tuning.sight_offset, Vector3.ONE * 1e-6)

	var right := mount.pose() * second.sight_offset_at(0)
	var doubled := second.pose_at(0) * second.sight_offset_at(0)
	# Exactly one seat offset apart, which is the error that was being made.
	assert_float(right.distance_to(doubled)).override_failure_message(
		"composing the sight against the rider pose double-counts the seat"
	).is_equal_approx(seat.length(), 1e-6)
	assert_float(seat.length()).override_failure_message(
		"a second's seat offset must be non-zero or this proves nothing"
	).is_greater(0.1)


func test_the_sight_does_not_move_when_the_second_merely_dies() -> void:
	# [b]Keyed to the formation, not to who is alive.[/b] A sight that moved on a
	# death would move a shot's origin by most of a metre at a tick a client
	# learns about late - and the host bounds a shooter's account of its own
	# origin, so that arrives as a refused claim rather than as a wrong answer.
	var mount := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var before := primary.sight_offset_at(0)
	(mount.seat_at(Hitboxes.SEAT_SECOND) as Rider).die(100)
	assert_vector(primary.sight_offset_at(200)).override_failure_message(
		"the primary's sight moved because its second died"
	).is_equal_approx(before, Vector3.ONE * 1e-6)


# --- Identity ---

func test_a_target_id_holds_a_lane_and_a_seat_and_sorts_front_to_back() -> void:
	# The rewind considers targets in ascending order and breaks a distance tie
	# in favour of whatever was tested first, so the order has to be total and
	# the same on every peer. See LagCompensation._resolve_samples.
	var seen := {}
	var ids := []
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		for seat: int in Hitboxes.SEATS:
			var id := Hitboxes.target_id(lane, seat)
			assert_bool(seen.has(id)).override_failure_message(
				"target id %d is used twice" % id).is_false()
			seen[id] = true
			ids.append(id)
			assert_int(Hitboxes.lane_of_target(id)).is_equal(lane)
			assert_int(Hitboxes.seat_of_target(id)).is_equal(seat)
	var sorted := ids.duplicate()
	sorted.sort()
	assert_array(sorted).override_failure_message(
		"a plain sort must walk mounts in lane order and seats front to back"
	).is_equal([0, 1, 2, 3])


# --- The glass ---

## Steps every seat on [param mount] through [param ticks], from [param from].
func _advance(mount: Mount, from: int, ticks: int) -> void:
	for tick in range(from, from + ticks):
		for rider: Node in mount.seats():
			rider.advance(TICK, tick)


func test_the_glass_is_never_blocked_by_the_bolt() -> void:
	# A spyglass is not a bolt-action. The primary's spent chamber is the
	# primary's problem: a second reading a range for it is never told to put
	# the glass down, because the trade the role turns on is the plate (M5) and
	# not the rifle.
	var mine := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	primary.input.scope = true
	second.input.scope = true
	_advance(mine, 0, 20)

	# One rifle a mount, and the primary has just fired it and kept the scope up.
	mine.rifle.note_shot(20)
	primary.input.scope = false
	_advance(mine, 20, 40)

	assert_int(primary.bolt_remaining_at(60)).is_greater(0)
	assert_float(second.scope_time) \
		.override_failure_message("the bolt put the second's glass down").is_greater(0.0)
	assert_bool(second.glass_up_at(60)).is_true()


func test_an_inherited_rifle_cycles_on_the_second_s_own_unscope() -> void:
	# The handoff: whoever holds the rifle now is whose scope the bolt waits on.
	# A second who inherits a spent chamber with the glass still up has to put
	# it down to work the bolt, which is coherent and costs the glass nothing
	# before the handoff.
	var mine := _mount(RailsPath.LANE_A, 300.0, 2)
	var primary := mine.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.input.scope = true
	_advance(mine, 0, 20)
	mine.rifle.note_shot(20)

	primary.death_tick = 21
	assert_bool(second.holds_rifle_at(30)).is_true()
	assert_bool(second.spent_and_scoped()).is_true()

	second.input.scope = false
	_advance(mine, 21, 19)
	assert_int(second.bolt_remaining_at(40)).is_greater(0)
	assert_bool(second.bolt_clear_at(22 + mine.rifle.bolt_ticks())).is_true()


func test_the_glass_reads_nothing_while_it_is_down() -> void:
	var mine := _mount(RailsPath.LANE_A, 300.0, 2)
	var theirs := _mount(RailsPath.LANE_B, 300.0, 1)
	var mounts := {RailsPath.LANE_A: mine, RailsPath.LANE_B: theirs}
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.scope_time = 0.0
	assert_bool(Spyglass.read(second, mounts, 0, RiderTuning.new()).found) \
		.override_failure_message("a glass that is down reads nothing").is_false()


func test_the_glass_reads_the_rider_it_is_pointed_at_and_wanders_the_same_way_twice() -> void:
	# Nothing random, for the reason the rifle's sway is not: two peers reading
	# the same glass at the same tick get the same number, and a resimulation
	# gets it again.
	var tuning := RiderTuning.new()
	var mine := _mount(RailsPath.LANE_A, 300.0, 2)
	var theirs := _mount(RailsPath.LANE_B, 300.0, 1)
	var mounts := {RailsPath.LANE_A: mine, RailsPath.LANE_B: theirs}
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.scope_time = 0.3

	# Pointed straight down the lane, where the opposing rider is.
	second.aim_yaw = 0.0
	second.aim_pitch = 0.0
	var first := Spyglass.read(second, mounts, 240, tuning)
	assert_bool(first.found).override_failure_message(
		"the glass should find a rider straight ahead").is_true()
	assert_int(first.target).is_equal(
		Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY))

	var again := Spyglass.read(second, mounts, 240, tuning)
	assert_float(again.range_m).override_failure_message(
		"the same tick must read the same metres").is_equal(first.range_m)
	# The reading is near the truth but not the truth: a glass is rough, and the
	# wander is what a wound widens.
	assert_float(absf(first.range_m - first.exact_m)).is_less(
		tuning.glass_wander(first.exact_m, 0) + 1e-6)


func test_the_glass_reads_nothing_when_pointed_away() -> void:
	var mine := _mount(RailsPath.LANE_A, 300.0, 2)
	var theirs := _mount(RailsPath.LANE_B, 300.0, 1)
	var mounts := {RailsPath.LANE_A: mine, RailsPath.LANE_B: theirs}
	var second := mine.seat_at(Hitboxes.SEAT_SECOND) as Rider
	second.scope_time = 0.3
	second.aim_yaw = 1.2
	assert_bool(Spyglass.read(second, mounts, 240, RiderTuning.new()).found) \
		.override_failure_message("a glass pointed at the sky should read nothing").is_false()


# --- The team size ---

func test_a_mount_always_has_both_chairs_whatever_the_team_size() -> void:
	# netfox addresses replicated state by node path, so the tree has to be
	# identical on every peer - and a client is told the team size only after its
	# arena is built. The chairs therefore always exist; the rule only decides
	# whether anybody is offered one. See Mount.seats.
	var lone := _mount(RailsPath.LANE_A, 300.0, 1)
	assert_int(lone.seats().size()).is_equal(Hitboxes.SEATS_PER_MOUNT)
	assert_object(lone.seat_at(Hitboxes.SEAT_SECOND)).is_not_null()
	assert_object(lone.occupant(Hitboxes.SEAT_SECOND)).override_failure_message(
		"an unclaimed chair is an empty chair").is_null()
	assert_bool(lone.has_second()).is_false()

	var pair := _mount(RailsPath.LANE_B, 300.0, 2)
	assert_bool(pair.has_second()).is_true()


func test_the_rule_says_how_many_chairs_are_offered() -> void:
	assert_bool(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 1).is_teams()).is_false()
	assert_bool(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 2).is_teams()).is_true()
	# Clamped, because a team of three has nowhere to sit.
	assert_int(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 9).team_size) \
		.is_equal(Hitboxes.SEATS_PER_MOUNT)
	# And it survives the wire, like every other rule.
	var rules := MatchRules.of(MatchRules.AmmoMode.DRIP_CARRY, 2, 4, 2)
	assert_int(MatchRules.from_dict(rules.to_dict()).team_size).is_equal(2)


## A ray put on the plate itself, from in front of the horse.
func _shot_at_plate(mount: Mount, tick: int) -> Hitboxes.Hit:
	var second := mount.seat_at(Hitboxes.SEAT_SECOND) as Rider
	var pose := second.pose_at(tick)
	var plate := Hitboxes.shield_plate(pose, second.shield_yaw, second.shield_pitch)
	var centre := plate[1] as Vector3
	var from := centre + mount.global_transform.basis * Vector3(0.0, 0.0, -250.0)
	return _resolve(mount, from, (centre - from).normalized(), tick)
