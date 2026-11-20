extends Node
class_name BotRider
## A rider nobody is holding: the three practice kinds, driven host-side.
##
## [b]It is M2's [code]target_rider.gd[/code] grown a decision.[/b] That file
## existed so the quickscope could be tuned without a second machine, and its
## class comment promised M7 would replace what it decides and not where it
## plugs in. This is that: the same [RiderInput] a player writes, on a chair
## claimed through the same mapping ([constant MatchSim.BOT_PEER_ID]), with the
## same authority rules - so the simulation, the charge, the ammunition and the
## shot path cannot tell a bot from a person.
##
## [b]Two clocks, and they are not interchangeable.[/b] Riding input is written
## on [signal _NetworkTime.before_tick_loop] so exactly one sample feeds each
## tick; the trigger is pulled on [signal _NetworkTime.after_tick_loop], because
## by then the rollback has simulated up to [code]tick - 1[/code] and the rider
## carries the state the host files under [code]tick[/code]. [LocalPlayer] is
## split the same way for the same reason, and [method MatchSim.fire] says what
## goes wrong otherwise: a third of a metre at a gallop, and most of a head at
## 500 m.
##
## [b]No magnetism, deliberately.[/b] [AimAssist] exists so a thumbstick stays
## competitive with a mouse (docs/DESIGN.md, "Rifle & quickscoping"), and a bot
## has no thumbstick. It uses that class only for its geometry - the function
## that turns a world point into an aim, which tests/net/shot_check.gd already
## uses as a perfect aim - and then spoils that perfect aim by exactly its
## tier's error. Letting a bot keep the assist as well would make every tier
## better than its numbers say.
##
## [b]Host-side only.[/b] A bot writes input, and input is replicated like any
## player's, so a client sees a bot ride and shoot without knowing it is one.
## That also means nothing here has to be deterministic across peers - only
## repeatable, so that a practice run and a tier comparison measure the bot
## rather than the seed. See [BotDifficulty].

## How close the aim has to be to the point it is tracking before the bot
## commits to a scope-in, in degrees.
##
## [b]Generous, because this is a decision and not the aim itself.[/b] The tier's
## own error is applied after this gate and may be larger than it; the gate is
## only there to stop a bot scoping while its rifle is still swinging across the
## arena, which wastes the snap window it is about to time.
const AIM_READY_DEG := 1.5

## How much of the plate's remaining swing a bot second asks for in one tick (M29). Below 0.6, the
## gain at which a proportional steer starts to ring against two ticks of input delay.
const PLATE_GAIN := 0.4

## How far past the plate's reach a second will still try to cover something, in
## metres. Beyond this the point is unreachable and the plate stays where it is
## rather than flailing at the edge of its arc.
const PLATE_GIVE_UP_M := 4.0

var rider: Rider
var sim: MatchSim
var bot: BotDifficulty
## The mounts on the line, by lane. Taken from the simulation at setup and held
## as the same dictionary rather than asked for each tick, so the bot can also
## be driven by a test that builds two horses and no session - which is the only
## way the decisions below get pinned without four processes.
var mounts := {}

## Used for its geometry only - see the class comment.
var _assist: AimAssist
## The aim this bot is holding, before its error is added. Kept here rather than
## read back off the rider so the rate limit applies to its own intention: a
## rider's [member Rider.aim_yaw] is the error-spoiled value, and limiting the
## swing against that would make the error push the aim around.
var _aim := Vector2.ZERO
## Tick something first became worth shooting at, or -1. The reaction delay is
## measured from here.
var _noticed_tick := -1
## Tick the current scope-in began, or -1 when the rifle is down. Also what the
## shot's timing error is hashed from, so one attempt has one intended moment
## rather than a fresh one every tick.
var _attempt_tick := -1
## What a second is covering now, as a seat id, and which pass it took that job
## for. [b]One plate, one job, one pass[/b] - see [method _drive_second].
var _covering := Hitboxes.SEAT_PRIMARY
var _committed_pass := -1
var _decided_tick := -1

## Shots this bot has fired and landed, for the harness and for M8's stats.
var shots := 0
var hits := 0


## Whether the bot is in the middle of a shot: rifle coming up, trigger to
## follow once the window arrives. What a test asks instead of waiting for a
## round to actually go, and what tells a riding decision from a shooting one.
func is_lining_up() -> bool:
	return _attempt_tick >= 0


## What this bot is covering with the plate, as a seat id. Only meaningful for a
## second.
func covering() -> int:
	return _covering


## The pass this bot took its current plate job for, or -1 before it has taken
## one. A test asks this to tell a commitment from a coincidence.
func committed_pass() -> int:
	return _committed_pass


## The point on this mount the plate is being asked to shadow right now.
##
## Public because the harness measures the screen against it: whether the plate
## is doing the job the bot chose is a different question from whether the bot
## chose the job the enemy happened to take, and only the first one is about
## this code. See tools/bot_check.sh.
func cover_point(tick: int) -> Vector3:
	return _cover_point(_covering, tick)


func setup(p_rider: Rider, p_sim: MatchSim = null, p_bot: BotDifficulty = null) -> void:
	rider = p_rider
	sim = p_sim
	bot = p_bot if p_bot != null else BotDifficulty.of(BotDifficulty.Kind.MOBILE)
	if p_sim != null:
		mounts = p_sim.mounts
	_aim = Vector2(rider.aim_yaw, rider.aim_pitch) if rider != null else Vector2.ZERO
	if rider != null and rider.rails != null:
		_assist = AimAssist.with_tuning(rider.rails, rider.rifle_tuning)


func _ready() -> void:
	NetworkTime.before_tick_loop.connect(_on_before_loop)
	# After NetworkRollback's own handler, like LocalPlayer: this node is created
	# at run time and that one is an autoload, so connecting here puts the
	# trigger after the simulation. That ordering is the whole reason the shot
	# resolves against the tick the shooter was really on.
	NetworkTime.after_tick_loop.connect(_on_after_loop)
	if sim != null:
		sim.shot_resolved.connect(_on_shot_resolved)


func _exit_tree() -> void:
	if NetworkTime.before_tick_loop.is_connected(_on_before_loop):
		NetworkTime.before_tick_loop.disconnect(_on_before_loop)
	if NetworkTime.after_tick_loop.is_connected(_on_after_loop):
		NetworkTime.after_tick_loop.disconnect(_on_after_loop)


func _on_before_loop() -> void:
	drive(NetworkTime.tick)


func _on_after_loop() -> void:
	maybe_fire(NetworkTime.tick)


## Count what its shots did, so a harness can ask whether a tier is a tier
## without inferring it from the score. Nothing in the bot's behaviour reads
## these: a bot that knew its own hit rate would be a bot correcting toward one,
## which is the dice roll M7 decided against.
func _on_shot_resolved(shot: Dictionary) -> void:
	if rider == null or int(shot.get("shooter", -1)) != rider.target_id():
		return
	if shot.get("reject", "") != "":
		return
	shots += 1
	if int(shot.get("zone", Hitboxes.ZONE_NONE)) != Hitboxes.ZONE_NONE \
			and int(shot.get("target", -1)) >= 0:
		hits += 1


# --- Riding ---

## Write this bot's input for [param tick].
##
## Takes the tick rather than reading it so the whole brain can be driven from a
## unit test with no session, no clock and no window - the same reason
## [RoundFlow] and [MatchRules] keep their decisions as pure functions.
func drive(tick: int) -> void:
	if rider == null or rider.input == null or bot == null:
		return
	# Authority over the input node, never the rider: the rider belongs to the
	# host for its whole life. See RiderInput.
	if not rider.input.is_multiplayer_authority():
		return

	if not rider.is_alive_at(tick):
		# A body does not steer. Cleared rather than left, or the last throttle a
		# dying bot asked for would drive its horse for the rest of the round.
		rider.input.clear()
		_release()
		return

	if not bot.manoeuvres():
		_drive_dummy()
		return
	if rider.holds_shield_at(tick):
		_drive_second(tick)
		return
	if bot.fires() and rider.holds_rifle_at(tick):
		_drive_duellist(tick)
		return
	_drive_mobile(tick)


## A dummy: down the lane at a walk, holding its line.
##
## [b]A full brake and not a stop.[/b] [member RiderTuning.min_speed] is 8 m/s,
## so the slowest a horse goes is a canter - this is as still as a chair gets,
## and it is why M7 also has [PracticeRange], whose dummies really do stand
## still. What this is for is the damage table: a rider coming at you on a known
## line at a known pace, so a head, a chest, an arm and a horse can be told
## apart by their consequences rather than by guesswork.
func _drive_dummy() -> void:
	var input := rider.input
	input.throttle = -1.0
	# Steered back to the line it started on rather than commanded to it, so the
	# horse's own lateral limits still shape the motion - a dummy that teleported
	# across the lane would not be a target, it would be a glitch.
	var line := rider.rails.layout.start_lateral if rider.rails != null else 2.0
	input.strafe = clampf((line - rider.lateral) * 0.8, -1.0, 1.0)
	input.lean = 0.0
	input.scope = false
	input.aim_yaw = 0.0
	input.aim_pitch = 0.0


## A mobile target: weaves, leans into the tilt, changes pace, never fires.
##
## M2's numbers, kept: slow enough to be led, fast enough that a held scope
## cannot simply park on it, and leaning on the near half of the weave because
## that is the behaviour worth practising against - it puts the horse between
## the shot and the rider.
func _drive_mobile(tick: int) -> void:
	var input := rider.input
	var seconds := float(tick) / NetworkTime.tickrate
	var wanted := lerpf(bot.weave_near, bot.weave_far,
		0.5 + 0.5 * sin(TAU * seconds / bot.weave_period))
	input.strafe = clampf((wanted - rider.lateral) * 0.8, -1.0, 1.0)
	# M2's pace for a plain bot (cruise 0, swing 0.6); a style moves the centre and the swing (M19).
	input.throttle = clampf(bot.cruise_throttle
		+ bot.throttle_swing * sin(TAU * seconds / bot.throttle_period), -1.0, 1.0)
	input.lean = clampf((bot.weave_far - wanted)
		/ maxf(0.001, bot.weave_far - bot.weave_near), 0.0, 1.0) * bot.cover_skill
	input.scope = false
	input.aim_yaw = 0.0
	input.aim_pitch = 0.0


## A duel bot: tracks, scopes, times the window, and takes cover when it is not
## the one shooting.
func _drive_duellist(tick: int) -> void:
	var input := rider.input
	var target := _target_at(tick)
	if target == null:
		_release()
		_drive_mobile(tick)
		return

	var point := _aim_point(target, tick)
	var origin := _sight_at(tick)
	var range_m := origin.distance_to(point)
	var wanted := _assist.aim_at(rider, point)

	# Rate limited toward the point, so a target that crosses faster than the
	# bot can swing gets away from it. The error goes on afterwards: applying it
	# before the limit would let a loose tier's wander eat its whole swing.
	_aim = _step_aim(_aim, wanted, bot.aim_step(NetworkTime.ticktime))
	var error := bot.aim_error(tick, range_m)
	input.aim_yaw = _aim.x + error.x
	input.aim_pitch = _aim.y + error.y

	if _would_take_the_shot(tick, origin, point, range_m, wanted):
		if _noticed_tick < 0:
			_noticed_tick = tick
		if tick - _noticed_tick >= bot.reaction_ticks():
			if _attempt_tick < 0:
				_attempt_tick = tick
			input.scope = true
	else:
		_release()
		input.scope = false

	if _attempt_tick >= 0 and bot.weaves_scoped:
		# A weaver keeps weaving with the scope up (M19): hard to pin down, and slow to settle its
		# own shot, which is the trade the style is. The aim and the scope above are kept.
		var scoped := input.scope
		_drive_mobile(tick)
		input.scope = scoped
		input.aim_yaw = _aim.x + error.x
		input.aim_pitch = _aim.y + error.y
	elif _attempt_tick >= 0:
		# Settling for the shot: braking is worth about two thirds of the sway
		# amplitude, and costs closing speed. How much of that trade a bot takes
		# is the tier's (see BotDifficulty.steady_skill).
		input.throttle = bot.steady_throttle()
		input.strafe = clampf((bot.weave_far - rider.lateral) * 0.4, -1.0, 1.0)
		input.lean = 0.0
	else:
		# Not shooting, so it rides: weave, and get the horse between itself and
		# a rifle that is coming up.
		_drive_mobile(tick)
		# _drive_mobile zeroes the aim, which would throw away the tracking
		# above. Put it back - the bot keeps the rifle on the target while it
		# manoeuvres, exactly as a player does.
		input.aim_yaw = _aim.x + error.x
		input.aim_pitch = _aim.y + error.y
		if _under_the_gun(tick):
			input.lean = clampf(bot.cover_skill, 0.0, 1.0)
			input.strafe = -clampf(bot.cover_skill, 0.0, 1.0)


## A second: one plate, one job per shot, and a glass when there is a moment for
## it.
##
## [b]It covers whichever of two things the enemy rifle is nearer to pointing
## at[/b] - its primary's exposed head, or its own chest - which is the decision
## docs/DESIGN.md's M5 note says the role turns on every pass. It takes that job
## once the threat is close enough for the reading to mean anything and then
## keeps it for the pass; see [method _choose_a_job] for what re-reading it every
## few ticks did instead.
##
## [b]And it puts the plate on the incoming line, not on the thing it is
## protecting.[/b] A plate is a plate, held flat to what is coming
## ([method Hitboxes.shield_plate]); covering a point means standing in the
## shadow between that point and the muzzle, which is a different position from
## pointing at it.
func _drive_second(tick: int) -> void:
	var input := rider.input
	var threat := _threat_at(tick)
	_choose_a_job(threat, tick)

	var plate := _plate_aim(threat, tick)
	# Looking where it covers, which is where the enemy is coming from.
	input.aim_yaw = plate.x
	input.aim_pitch = plate.y
	# [b]And the plate steered there on the riding keys (M29)[/b], as a person
	# steers it: strafe across, throttle up and down (Rider._advance_shield).
	# Proportional to what is left, at a gain under the one that would ring
	# against the two ticks of input delay, and saturating at the swing rate.
	var step := rider.tuning.shield_swing_rate(rider.wounds_at(tick)) * NetworkTime.ticktime
	var plate_strafe := 0.0
	var plate_throttle := 0.0
	if step > 0.0:
		plate_strafe = clampf(-(plate.x - rider.shield_yaw) * PLATE_GAIN / step, -1.0, 1.0)
		plate_throttle = clampf((plate.y - rider.shield_pitch) * PLATE_GAIN / step, -1.0, 1.0)

	# [b]The glass is a question about the gap, not about the enemy's scope.[/b]
	# It freezes the plate, so raising it is a choice to stop screening - and the
	# first version of this raised it whenever no rifle was currently up, which
	# measured as a plate that never once got into the line: a quickscope is
	# 300 ms from the hip, shorter than any tier's reaction, so "no rifle is up"
	# was true almost always and the plate stayed frozen while the teams closed.
	# A second that waits to see a scope has already been shot. So the plate's
	# job starts at a range (see BotDifficulty.screen_from_m) and the scope only
	# ever brings the glass down early.
	input.scope = _gap_at(tick) > bot.screen_from_m() and not _under_the_gun(tick)

	# The primary drives in a 2v2, so the horse ignores these while this bot is
	# a second; from M29 they steer its plate instead. The moment its primary
	# dies it inherits the rifle and the reins together (M5's handoff), and
	# _drive_duellist writes them for the horse from the next tick.
	input.throttle = plate_throttle
	input.strafe = plate_strafe
	input.lean = 0.0


# --- Shooting ---

## Pull the trigger if this bot meant to on [param tick]. Returns whether a shot
## was taken, so a test can ask rather than infer.
func maybe_fire(tick: int) -> bool:
	if rider == null or sim == null or bot == null or not bot.fires():
		return false
	if _attempt_tick < 0 or not rider.input.is_multiplayer_authority():
		return false
	if rider.scope_time < bot.fire_at_scope(rider.rifle_tuning, _attempt_tick):
		return false
	if not sim.fire(rider):
		# Refused - most often the bolt, which the tier's own timing can ask
		# into. The attempt is kept, but holding the scope up is no longer a way
		# to wait the bolt out: it is worked with the rifle down, so a spent
		# chamber stays spent until the rifle comes down. What gets the bot out
		# of that is _would_take_the_shot, which gates on the same can_fire and
		# drops the scope on the next tick - see the else branch there.
		return false
	_attempt_tick = -1
	_noticed_tick = -1
	# Let the scope down. Until M13's rule this was policy - holding it would
	# have put every shot after the first into the sway, the quickscope loop run
	# backwards. Now it is also the only way to work the bolt at all, so a bot
	# that stopped doing this would fire exactly once a pass.
	rider.input.scope = false
	return true


## Whether this bot would commit to a shot at [param tick].
##
## [b]Everything here is a reason a person would have.[/b] The gate the rules
## impose is [method MatchSim.can_fire] - armed, alive, carrying the rifle, bolt
## clear, a round in the chamber - and the rest is judgement: whether it is close
## enough to try at all, whether the rifle is pointed near enough to be worth
## scoping, and whether the barrier is in the way.
##
## [b]The bolt half of that gate now also means "and the rifle has been down
## long enough to work it".[/b] Which is why the else branch at the call site
## drops the scope rather than merely declining to raise it: for a bot holding a
## spent chamber, putting the rifle down is the only thing that makes progress,
## and it falls out of the cover behaviour it was already running. A bot that fired into the tilt
## would not read as a weak bot, it would read as a broken one.
func _would_take_the_shot(tick: int, origin: Vector3, point: Vector3,
		range_m: float, wanted: Vector2) -> bool:
	if not bot.fires() or range_m > _reach(tick):
		return false
	if not _fires_on_this_pass(tick) or _holding_for_the_turn(tick):
		return false
	if not _inside_the_arc(wanted):
		# A rider's aim stops 170 degrees off its heading (RiderTuning.aim_yaw_limit_deg), so once
		# the horses have crossed, a target more than about 25 m behind is past it: the shot would
		# go where the clamp left the rifle. Every bot waits for the turnaround to bring the back
		# round. Only the ambusher did at M19; the plain tiers joined it at v0.20.2, with
		# bot_check re-baselined for both that and the five rounds a pass.
		return false
	if sim != null and not sim.can_fire(rider, tick):
		return false
	if absf(wrapf(wanted.x - _aim.x, -PI, PI)) > deg_to_rad(AIM_READY_DEG) \
			or absf(wanted.y - _aim.y) > deg_to_rad(AIM_READY_DEG):
		return false
	if sim != null and sim.lag != null and sim.lag.world != null \
			and not sim.lag.world.is_clear(origin, point, sim.barrier_length_at(tick)):
		return false
	return true


func _release() -> void:
	_attempt_tick = -1
	_noticed_tick = -1


## How far out this bot will shoot at [param tick]. Its tier's range, unless it is an ambusher
## (M19): short in the charge, and its whole range once the horses have crossed and a back is
## turned - riding out to the line, and further in the turnaround.
func _reach(tick: int) -> float:
	if not bot.holds_for_turn:
		return bot.engage_range_m
	var phase := rider.flow.phase_at(tick) if rider != null and rider.flow != null else -1
	if phase == RoundFlow.PHASE_TURN:
		return bot.engage_range_m * BotStyle.TURN_REACH
	if phase == RoundFlow.PHASE_CROSS:
		return bot.engage_range_m
	return bot.engage_range_m * BotStyle.CHARGE_REACH


## Whether the horses have crossed this pass, so the enemy's back is to this bot.
func _in_the_turn(tick: int) -> bool:
	if rider == null or rider.flow == null:
		return false
	var phase := rider.flow.phase_at(tick)
	return phase == RoundFlow.PHASE_CROSS or phase == RoundFlow.PHASE_TURN


## Whether [param wanted] (an aim in the rider's frame) is one the rider can actually hold.
func _inside_the_arc(wanted: Vector2) -> bool:
	if rider == null or rider.tuning == null:
		return true
	return absf(wrapf(wanted.x, -PI, PI)) <= deg_to_rad(rider.tuning.aim_yaw_limit_deg) - 0.01


## Whether this pass is one it fires on at all (M19: the page's "close passes only").
func _fires_on_this_pass(tick: int) -> bool:
	if bot.max_pass_m <= 0.0 or sim == null or sim.layout == null or rider.flow == null:
		return true
	return sim.layout.separation_for_pass(rider.flow.pass_at(tick)) <= bot.max_pass_m + 0.5


## Whether an ambusher is keeping its last rounds for after the cross (M19,
## [constant BotStyle.HELD_ROUNDS]). Free ammunition has no last round, so it holds nothing back.
func _holding_for_the_turn(tick: int) -> bool:
	if not bot.holds_for_turn or _in_the_turn(tick) or sim == null:
		return false
	if sim.ammo_is_free() or rider.mount == null or rider.mount.rifle == null:
		return false
	return rider.mount.rifle.ammo <= BotStyle.HELD_ROUNDS


# --- Reading the world ---

## The enemy rider this bot is shooting at: the one carrying the rifle, because
## that is the one that can shoot back. Falls to whoever is left if the carrier
## is dead and the handoff has not landed yet.
func _target_at(tick: int) -> Rider:
	var enemy := _enemy_mount()
	if enemy == null:
		return null
	var carrier := enemy.carrier_at(tick) as Rider
	if carrier != null and carrier.is_occupied() and carrier.is_alive_at(tick):
		return carrier
	for seat: int in Hitboxes.SEATS:
		var other := enemy.seat_at(seat) as Rider
		if other != null and other.is_occupied() and other.is_alive_at(tick):
			return other
	return null


## The enemy rifle, as a rider: who this bot's team has to worry about. The same
## question as [method _target_at] from the other side, and separate from it so a
## second can ask it without being a shooter.
func _threat_at(tick: int) -> Rider:
	var enemy := _enemy_mount()
	if enemy == null:
		return null
	var carrier := enemy.carrier_at(tick) as Rider
	if carrier == null or not carrier.is_occupied() or not carrier.is_alive_at(tick):
		return null
	return carrier


func _enemy_mount() -> Mount:
	if rider == null:
		return null
	return mounts.get(RailsPath.opposing_lane(rider.lane)) as Mount


## Whether an enemy rifle is up and pointed roughly this way: the cue a person
## actually has, since a scope coming up is replicated state everybody can see.
##
## Reaction-delayed like every other read, by taking the scope state as of the
## bot's own cadence rather than this instant.
func _under_the_gun(tick: int) -> bool:
	var threat := _threat_at(tick)
	if threat == null:
		return false
	if threat.scope_time <= 0.0:
		return false
	return tick - _noticed_threat_tick(threat, tick) >= 0


## When the bot is allowed to have noticed the rifle. A scope that came up inside
## the reaction window has not been seen yet.
func _noticed_threat_tick(threat: Rider, tick: int) -> int:
	var up_for := roundi(threat.scope_time * NetworkTime.tickrate)
	return tick - up_for + bot.reaction_ticks()


## Where this bot's shot would start, which is also where it is looking from.
func _sight_at(tick: int) -> Vector3:
	if rider == null or rider.mount == null:
		return Vector3.ZERO
	return rider.mount.pose() * rider.sight_offset_at(tick)


## The point on a target this bot is trying to put the round through: the chest
## by default, the head once it is close enough to believe in it.
##
## [b]The upper chest, because the middle of the chest is the horse.[/b] The
## first firing bot aimed at the torso capsule's centre and landed every single
## hit on the animal - the neck screens that line at every separation on the
## ladder. See [constant Hitboxes.CHEST_POINT]; the same measurement moved
## [AimAssist]'s pull, which had the same point in it.
func _aim_point(target: Rider, tick: int) -> Vector3:
	var pose := target.pose_at(tick)
	var origin := _sight_at(tick)
	var chest: Vector3 = pose * Hitboxes.CHEST_POINT
	if not bot.takes_the_head_at(origin.distance_to(chest)):
		return chest
	return pose * Hitboxes.HEAD_CENTRE


## Move an aim toward [param wanted] by at most [param step] radians, the long
## way round never being the way round: yaw wraps, and at a turnaround a rider
## can be looking almost backwards.
static func _step_aim(from: Vector2, wanted: Vector2, step: float) -> Vector2:
	var delta := Vector2(wrapf(wanted.x - from.x, -PI, PI), wanted.y - from.y)
	return from + delta.limit_length(step)


# --- The plate ---

## Take a job for this pass, and then hold it.
##
## [b]One plate, one job per pass - and it has to be per pass, which the first
## build of this found out the hard way.[/b] docs/DESIGN.md's M5 note says the
## second chooses [i]every pass[/i] whether it covers the primary's exposed head
## or its own chest, and the first version read the threat again on every
## reaction tick instead. The two candidate positions are a hundred degrees
## apart, the plate swings at 150 deg/s, and an enemy's aim wanders across the
## midpoint constantly - so the plate spent the whole pass in transit between two
## places and arrived at neither. Measured as a screen that was in the line on 14
## of 552 chances.
##
## So the choice is made once, when the threat first comes inside the range the
## plate matters at, and kept until the pass changes. That is also the decision
## the role is supposed to be about: committing, and living with it.
func _choose_a_job(threat: Rider, tick: int) -> void:
	var pass_index := rider.flow.pass_at(tick) if rider.flow != null else 0
	if pass_index != _committed_pass:
		# A new pass: the job is open again, and stays open until the rifles are
		# close enough for the reading to mean anything.
		_committed_pass = -1
	if _committed_pass >= 0:
		return
	if threat == null or _gap_at(tick) > bot.screen_from_m():
		# Nothing to read yet. Screen the primary in the meantime, which is the
		# chair holding the rifle and the one the team cannot afford to lose.
		_covering = Hitboxes.SEAT_PRIMARY
		return
	if _decided_tick < 0:
		_decided_tick = tick
	if tick - _decided_tick < bot.reaction_ticks():
		return
	_covering = _worth_covering(threat, tick)
	_committed_pass = pass_index
	_decided_tick = -1


## Which seat's protection is worth the plate: this bot's own, or its primary's
## head.
##
## Decided by where the enemy rifle is actually pointed, which is what a person
## watching a scope come up is reading too.
func _worth_covering(threat: Rider, tick: int) -> int:
	if threat == null or rider == null or rider.mount == null:
		return Hitboxes.SEAT_PRIMARY
	var primary := rider.mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
	if primary == null or not primary.is_occupied() or not primary.is_alive_at(tick):
		return Hitboxes.SEAT_SECOND

	var origin: Vector3 = threat.mount.pose() * threat.sight_offset_at(tick)
	var dir := threat.mount.rifle.direction_of(threat.mount.heading,
		threat.aim_yaw, threat.aim_pitch, Vector2.ZERO)
	var mine := _cover_point(Hitboxes.SEAT_SECOND, tick)
	var theirs := _cover_point(Hitboxes.SEAT_PRIMARY, tick)
	# Whichever the muzzle is nearer to, by angle - the same measure the aim
	# itself is in, so a long pass does not make both look identical.
	var to_mine := (mine - origin).normalized()
	var to_theirs := (theirs - origin).normalized()
	return Hitboxes.SEAT_SECOND if dir.dot(to_mine) > dir.dot(to_theirs) \
		else Hitboxes.SEAT_PRIMARY


## The point on this mount the plate is being asked to shadow: its primary's
## head, or this bot's own chest.
func _cover_point(seat: int, tick: int) -> Vector3:
	var pose := rider.mount.pose()
	if seat == Hitboxes.SEAT_PRIMARY:
		var primary := rider.mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
		var offset: Vector3 = primary.seat_offset_at(tick) if primary != null \
			else Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_PRIMARY]
		return pose * (offset + Hitboxes.HEAD_CENTRE)
	return pose * (rider.seat_offset_at(tick)
		+ (Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5)


## The aim that puts the plate in the shadow of what it is covering, as yaw and
## pitch in the rider's own frame.
##
## [b]The plate goes on the line, not on the point.[/b] Its centre sits at
## [constant Hitboxes.SHIELD_REACH] from a pivot on the second's shoulder, so
## covering something means putting that centre between it and the muzzle. This
## finds the nearest point to the pivot on the segment from the enemy's sight to
## the covered point, and asks for the direction of it - which for a primary's
## head behind and above the pivot comes out as a plate held high, and for the
## second's own chest as one held low.
func _plate_aim(threat: Rider, tick: int) -> Vector2:
	var held := Vector2(rider.aim_yaw, rider.aim_pitch)
	if rider.mount == null:
		return held
	var pose: Transform3D = rider.mount.pose() \
		* Transform3D(Basis(), rider.seat_offset_at(tick))
	var pivot: Vector3 = pose * Hitboxes.SHIELD_PIVOT
	var point := _cover_point(_covering, tick)
	# Where the shot would come from. With no rifle on the field, from down the
	# lane, which is where one comes from if one comes at all.
	var origin := point + (point - pivot).normalized() * -100.0 if threat == null \
		else threat.mount.pose() * threat.sight_offset_at(tick)

	var on_line := _nearest_on_segment(origin, point, pivot)
	if pivot.distance_to(on_line) > PLATE_GIVE_UP_M:
		return held

	# [b]Into the seat's own frame, which carries the lean[/b]: a plate on a
	# rider rolled toward the tilt is swung in that rolled frame, and the arc is
	# measured there. See [method Hitboxes.shield_plate], which applies the swing
	# in exactly this basis.
	var basis := pose.basis.inverse()
	var wanted := on_line - pivot
	var pitch := 0.0
	if wanted.length() > 0.001:
		pitch = asin(clampf((basis * wanted).normalized().y, -1.0, 1.0))

	# [b]The yaw comes from the bearing to the shot, not from the direction the
	# plate is being asked to travel in - and that distinction was a real
	# fault.[/b] Covering a head behind and above the pivot asks for a plate held
	# almost vertically, and a vertical vector has no horizontal part worth
	# taking an angle of: its yaw is float noise. It came out as PI, clamped to
	# the edge of the arc, and left the plate parked at the corner of its travel,
	# 0.48 m off to one side - where it blocked the line on a still horse and
	# slid off it on a weaving one. Measured as a plate that got into the line on
	# zero of 1190 chances over an impaired link.
	#
	# The bearing is the right number anyway: the plate's face is fixed to the
	# rider ([method Hitboxes.shield_plate] swings its position, not its facing),
	# so the yaw is where along the arc it stands, and the place to stand is
	# between the muzzle and what it is covering.
	var bearing := basis * (origin - pivot)
	var yaw := 0.0
	if Vector2(bearing.x, bearing.z).length() > 0.01:
		yaw = atan2(-bearing.x, -bearing.z)

	return Vector2(
		clampf(yaw, -Hitboxes.SHIELD_ARC, Hitboxes.SHIELD_ARC),
		clampf(pitch, -Hitboxes.SHIELD_ARC, Hitboxes.SHIELD_ARC),
	)


## Metres of ground between the two teams, as the bot can see it.
##
## Read off the mounts rather than asked of the simulation, so the brain stays
## drivable by a test with two horses and no session.
func _gap_at(_tick: int) -> float:
	var enemy := _enemy_mount()
	if rider == null or rider.mount == null or enemy == null or rider.rails == null:
		return INF
	return rider.rails.gap_between(rider.mount.distance, enemy.distance)


## The point on segment [param a]..[param b] nearest to [param p].
static func _nearest_on_segment(a: Vector3, b: Vector3, p: Vector3) -> Vector3:
	var span := b - a
	var length_sq := span.length_squared()
	if length_sq <= 0.0001:
		return a
	return a + span * clampf((p - a).dot(span) / length_sq, 0.0, 1.0)
