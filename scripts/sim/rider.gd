extends Node3D
class_name Rider
## One mounted rider, simulated authoritatively.
##
## Part of the strict [code]sim/[/code] boundary in docs/DESIGN.md: this reads
## no input and touches no camera, material or viewport. It owns movement state
## and nothing else. Input arrives as the [code]in_*[/code] properties, which
## netfox records from whichever peer has authority and ships to the host;
## [LocalPlayer] is what fills them in on that peer.
##
## [b]State is rails scalars, not a transform.[/b] The horse is on rails, so the
## whole authoritative movement state is seven floats. The node's position and
## rotation are derived from them every tick. That is deliberate: it keeps the
## replicated state tiny, makes client-side prediction exact instead of
## approximate, and gives [MatchState] something trivial to serialize - which is
## what keeps host migration (M9) possible.
##
## Simulation runs in [method _rollback_tick], called by netfox's rollback loop
## at 60 Hz, possibly several times for the same tick when a late input forces a
## resimulation. So it must be a pure function of (state, input, delta): no
## randomness, no reading the clock, no touching other riders.

## Rails state, replicated. Order here is the order in [MatchState].
## Metres ridden along this rider's lane.
var distance := 0.0
## Metres from the tilt barrier. Always positive; see [RailsPath].
var lateral := 0.0
## Current speed along the rails, m/s.
var speed := 0.0
## Current weave speed across the lane, m/s. Signed: positive is away from the
## tilt. Replicated because without it a client's prediction would snap at
## every correction instead of carrying the weave through it.
var lateral_velocity := 0.0
## Lean, radians. Positive leans toward the tilt, down behind the horse's neck.
var lean := 0.0
## Where the rider is looking, radians, relative to the lane heading. Carried in
## state as well as input so remote riders aim correctly without input
## broadcast; the rifle hangs off these.
var aim_yaw := 0.0
var aim_pitch := 0.0
## Seconds the scope has been coming up, 0 when the rifle is at the hip.
##
## Replicated state rather than something the client keeps to itself, because
## the accuracy curve is authoritative: the snap window, the cone and the sway
## are all read off this number, so the host has to hold the same one. It is a
## pure function of the [code]scope[/code] input and so predicts, rolls back and
## resimulates exactly like [member lean] does - which is the only reason it can
## be replicated this cheaply. See [Rifle] for what is deliberately [i]not[/i]
## replicated alongside it.
var scope_time := 0.0

## Which way the rider is facing, in radians of world yaw.
##
## [b]Replicated state, like [member side], and for the same reason.[/b] It was
## derived from the round timeline at first, which works only while a turnaround
## runs to a fixed schedule. It does not: a horse short of the next pass's line
## runs out to it and then wheels round, while one that overshot wheels first and
## canters in - so [i]when[/i] it spins depends on [i]where[/i] it is, and the
## heading is simulated rather than read off the clock.
##
## Everything that reads it already reads it off the rider: the shot line takes
## it as an argument, and [HitboxHistory] stores it with each sample so a rewind
## rebuilds the pose the rider really had.
var heading := 0.0

## Which side of the tilt the rider is on, 0 or 1 as [RailsPath] numbers them.
##
## [b]Replicated state, not a derivation, and the difference cost a bug.[/b] It
## looks derivable - [method side_at] is a pure function of the shared timeline -
## and the first version of this was. But the swap is a [i]state transition[/i]:
## it mirrors [member distance] onto the far side's rail at the same instant, so
## the two numbers only mean anything together. Keeping the side outside netfox's
## managed state meant a rollback restored the distance and not the side, and the
## resimulation then found the side already swapped, concluded there was nothing
## to do, and left the rider with an unmirrored distance.
##
## It only ever struck the rider whose input crossed the network, because that is
## the only input late enough to force a resimulation - so one rider mirrored and
## the other did not, and a pass that should have begun 412 m apart began 9 m
## apart. Found by tools/round_check.sh in a drip run, where three horse hits
## apiece had slowed the pass enough for late input to land on the swap tick.
##
## Anything that indexes rollback state has to roll back with it.
var side := RailsPath.LANE_A

## Ticks the rider's own wounds landed on, and the tick a limb was last grazed.
##
## [b]Ticks rather than counts, because a shot is resolved at the tick it was
## fired on.[/b] The host may answer a client's shot several ticks after it was
## taken, and the sway and the bolt that shot was fired with are the ones the
## rider's condition implied [i]then[/i]. Counting instead would make the
## shooter's prediction and the host's resolution disagree about a shot fired
## around the moment a hit landed. See [Damage].
var wound_ticks := PackedInt32Array()
var horse_hit_ticks := PackedInt32Array()
var graze_tick := -1
## Tick this rider was killed on, or -1. The round ends on it (see [RoundFlow]),
## but the few ticks between the kill and the phase change still have to
## simulate, so death is a tick like the others rather than a flag.
var death_tick := -1

## The rifle. Scope state lives above as replicated state; the bolt and the shot
## line live on the rifle, which holds nothing that has to cross the wire.
@onready var rifle: Rifle = $Rifle

## Where this rider's input is filled in, by whichever peer is riding it. On its
## own node because netfox decides where to send input from the owner of the
## node holding the state - see [RiderInput] for what goes wrong otherwise.
@onready var input: RiderInput = $Input

## Identity. Not replicated as state - the host assigns it over RPC, because
## Godot 4.7 hands out random peer ids (M0 spike finding).
var lane := RailsPath.LANE_A
var peer_id := 0

var tuning: RiderTuning
var rifle_tuning: RifleTuning
var round_tuning: RoundTuning
var rails: RailsPath
## The round timeline, shared with [MatchSim] and every other rider. What makes
## the phase a function of the tick rather than of who asked when.
var flow: RoundFlow

## Ticks this rider has been simulated, and how many of those were
## resimulations. Rollback health, surfaced by the M1 ride check.
var sim_ticks := 0
var resim_ticks := 0


## The properties netfox replicates. Named here rather than configured in the
## scene so a fresh checkout is reproducible, for the same reason the netfox
## autoloads are declared in project.godot.
const STATE_PROPERTIES := [
	"distance", "lateral", "speed", "lateral_velocity", "lean", "aim_yaw", "aim_pitch",
	"scope_time", "side", "heading",
]
## Derived, and the only thing worth interpolating for display.
const INTERPOLATED_PROPERTIES := ["position", "rotation"]


## Longest a scope-in is tracked for, in seconds. The accuracy curve has
## nothing left to say after a fraction of a second; this only stops a rider who
## has held the scope for an hour carrying a number whose precision has gone.
const SCOPE_TIME_MAX := 10.0

## How near the next pass's line counts as being on it, in metres. Inside this
## the horse is wheeled rather than asked to shuffle the last few centimetres.
const ARRIVED_M := 0.5

## This rider was simulated for [param tick], whether or not it moved.
##
## The cue for the host to record a [HitboxHistory] sample. A signal rather than
## the rider writing to the history itself: the history is a netcode concern and
## the rider should not know who is listening - and this fires during
## resimulation too, which is what keeps the history describing a past the host
## still believes in.
signal simulated(tick: int)


func configure(p_lane: int, p_rails: RailsPath, p_tuning: RiderTuning,
		p_rifle_tuning: RifleTuning = null, p_round_tuning: RoundTuning = null,
		p_flow: RoundFlow = null) -> void:
	lane = p_lane
	# The first pass is ridden on the lane's own side, and a rider that is
	# configured but not yet placed still has to be somewhere real: leaving this
	# at its declared default would put every rider on side A whatever lane it
	# was given.
	side = RailsPath.side_for(p_lane, 0)
	rails = p_rails
	tuning = p_tuning
	rifle_tuning = p_rifle_tuning if p_rifle_tuning != null else RifleTuning.new()
	round_tuning = p_round_tuning if p_round_tuning != null else RoundTuning.new()
	flow = p_flow if p_flow != null else RoundFlow.new()


func _ready() -> void:
	rifle.configure(lane, rifle_tuning)

	# The transform has to be re-derived after every tick loop, not only inside
	# _rollback_tick.
	#
	# A peer does not simulate a rider it has no input for: for a remote rider
	# netfox writes the authoritative rails scalars straight onto this node and
	# never calls _rollback_tick (the M0 spike saw the same asymmetry). Deriving
	# the transform only while simulating therefore leaves every remote rider
	# frozen at its spawn point while its state updates correctly underneath -
	# which is exactly the bug the first ride check caught.
	#
	# This connection is made here, in _ready, so that it runs before the
	# TickInterpolator that MatchSim adds afterwards: the interpolator snapshots
	# the transform on the same signal, and has to see the refreshed one.
	NetworkTime.after_tick_loop.connect(_refresh_transform)


func _exit_tree() -> void:
	if NetworkTime.after_tick_loop.is_connected(_refresh_transform):
		NetworkTime.after_tick_loop.disconnect(_refresh_transform)


## A rider this peer does not simulate still has to face the right way: netfox
## writes its rails scalars straight onto the node and never calls
## [method _rollback_tick], so the heading has to be derived here as well. It is
## a pure function of the tick and the shared timeline, so this agrees with what
## the host simulated without being told.
##
## [b]It must not touch [member side].[/b] That is replicated state now, paired
## with the distance it indexes: netfox carries it for a rider this peer does not
## simulate, and the tick function owns it for one it does. Deriving it here as
## well put a second writer on it that knew nothing about the mirror - see
## [member side].
func _refresh_transform() -> void:
	if rails == null:
		return
	apply_transform()


## Put the rider on the line for a pass. Host and clients both call this with
## the same arguments, so they agree without a message.
##
## Only a round start places riders now: a pass boundary leaves them exactly
## where the turnaround left them, which is the whole reason the ride-out exists
## (see [RoundFlow]). [param pass_index] is still taken, because it decides
## which side of the tilt this rider starts the pass on.
func place_for_pass(separation: float, pass_index: int = 0) -> void:
	hold_on_the_line(separation, pass_index)
	aim_yaw = 0.0
	aim_pitch = 0.0
	scope_time = 0.0
	rifle.reset()
	clear_input()
	apply_transform()


## The on-the-line state for a pass, as a pure function of the pass.
##
## [b]Held every tick of ROUND_START, not written once at the boundary.[/b] That
## is not belt and braces: [member distance], [member lateral] and
## [member speed] are netfox rollback properties. A value written to one between
## tick loops is discarded the moment a rollback spans that tick - netfox
## restores the state it had buffered and resimulates from there - so a one-off
## placement survives only until the next late input, silently.
##
## It showed up as a second round beginning its first pass wherever the first
## round had ended: 229 m apart instead of 500, with the whole ladder shifted
## under it and the ammunition thresholds handed out against the wrong gap.
## Found by tools/round_check.sh, which is the only test that plays two rounds.
##
## Idempotent, because it is a statement about where the line is rather than a
## move toward it, which is what makes it safe to run every tick and through any
## number of resimulations.
func hold_on_the_line(separation: float, pass_index: int) -> void:
	side = RailsPath.side_for(lane, pass_index)
	distance = rails.start_distance(separation)
	lateral = rails.clamp_lateral(rails.layout.start_lateral)
	speed = tuning.base_speed
	lateral_velocity = 0.0
	lean = 0.0
	heading = rails.heading_yaw(side)


## Forget everything a round did to a rider: wounds, horse damage, the graze and
## the body. docs/DESIGN.md restores the shield at round start too, which is M5.
func clear_condition() -> void:
	wound_ticks = PackedInt32Array()
	horse_hit_ticks = PackedInt32Array()
	graze_tick = -1
	death_tick = -1


# --- Condition ---

## Wounds this rider was carrying at [param tick].
func wounds_at(tick: int) -> int:
	return Damage.count_by(wound_ticks, tick)


## Hits the horse had taken by [param tick].
func horse_hits_at(tick: int) -> int:
	return Damage.count_by(horse_hit_ticks, tick)


func is_alive_at(tick: int) -> bool:
	return death_tick < 0 or tick < death_tick


## Wounds now, which is what the host reads when deciding what a hit does.
func wounds() -> int:
	return wound_ticks.size()


func horse_hits() -> int:
	return horse_hit_ticks.size()


func is_alive() -> bool:
	return death_tick < 0


func take_wound(tick: int) -> void:
	wound_ticks.append(tick)


func take_horse_hit(tick: int) -> void:
	horse_hit_ticks.append(tick)


func take_graze(tick: int) -> void:
	graze_tick = maxi(graze_tick, tick)


func die(tick: int) -> void:
	if death_tick < 0:
		death_tick = tick


func clear_input() -> void:
	input.clear()


## Called by netfox's rollback loop. Pure in (state, input, delta).
func _rollback_tick(delta: float, tick: int, is_fresh: bool) -> void:
	sim_ticks += 1
	if not is_fresh:
		resim_ticks += 1
	if is_riding(tick):
		advance(delta, tick)
	else:
		# A rider on the line is held there, inside the tick function, so that
		# netfox's rollback cannot undo the placement. See hold_on_the_line.
		var entry := flow.at(tick)
		if entry.phase == RoundFlow.PHASE_ROUND_START and rails != null:
			hold_on_the_line(rails.layout.separation_for_pass(entry.pass_index),
				entry.pass_index)
		# [b]The rifle comes down when the horse stops.[/b] Scope time is only
		# advanced while riding, so without this it freezes at whatever it held
		# when the round ended - and a player who was scoped as the kill landed
		# then watches the killcam and the scoreboard through a stuck scope,
		# with the overlay's blend reading 1 and the view locked to the sight.
		# Zeroed rather than decayed, because that is what releasing the scope
		# already does (see _advance_scope), and because it has to be a pure
		# function of the tick to survive a resimulation.
		#
		# It applies to a dead rider too, is_riding being false for one: a body
		# does not hold a rifle up.
		scope_time = 0.0
		# Nothing else is touched: a rider on the line has been placed by
		# hold_on_the_line, and one standing over a body keeps the heading and
		# the side it died with.
		apply_transform()
	# Emitted whether or not the rider moved. A rider still on the line is still a
	# target, and the host resolves shots against what this records.
	simulated.emit(tick)


## Whether the horse is moving as of [param tick]. A pure function of the tick
## and the agreed timeline, so it survives rollback and resimulation unchanged.
func is_riding(tick: int) -> bool:
	return flow.rides_at(tick) and is_alive_at(tick)


## Which side of the tilt this rider rides on [param pass_index].
##
## Not a statement about now - [member side] is that, and it is replicated. This
## answers "whose side is this pass", which is what the turnaround compares
## against to know whether it has crossed over yet.
func side_for_pass(pass_index: int) -> int:
	return RailsPath.side_for(lane, pass_index)


## The simulation itself, separable from netfox so it can be unit tested and so
## a future headless server can step it directly.
##
## [param tick] is the tick being simulated. The state it produces is the state
## netfox labels [code]tick + 1[/code], which is why the heading, the side and
## the swap between sides are all derived for that label, while the step itself
## runs under the condition in force at [param tick].
func advance(delta: float, tick: int) -> void:
	var entry := flow.at(tick)
	var turning := entry.phase == RoundFlow.PHASE_TURN
	var elapsed := tick - entry.tick

	_advance_lean(delta)
	if not turning:
		_advance_lateral(delta, horse_hits_at(tick))
	if turning:
		_advance_turn(delta, tick, elapsed)
	else:
		_advance_speed(delta, wounds_at(tick), horse_hits_at(tick))
		_advance_distance(delta)
	_advance_aim()
	_advance_scope(delta)
	apply_transform()


## Cross to the other side of the tilt. Called from the spin, at the half-turn.
##
## [b]The swap is a change of coordinates, not a move.[/b] It happens at the one
## instant the rider is side-on, standing on the barrier's line with no speed, so
## mirroring the distance and leaving the lateral at zero puts it back exactly
## where it was.
func _cross_over() -> void:
	side = RailsPath.opposing_lane(side)
	distance = rails.mirrored_distance(distance)
	# Zero rather than nearly zero: the position has to be continuous by
	# construction, not by a rate happening to be fast enough.
	lateral = 0.0
	lateral_velocity = 0.0


func _advance_lean(delta: float) -> void:
	var target := clampf(input.lean, -1.0, 1.0) * tuning.lean_max()
	lean = move_toward(lean, target, tuning.lean_rate() * delta)


func _advance_lateral(delta: float, horse_hits: int) -> void:
	# Leaning costs weave speed: the whole point of lean is that cover is paid
	# for with mobility.
	var lean_fraction := absf(lean) / tuning.lean_max() if tuning.lean_max() > 0.0 else 0.0
	var penalty := 1.0 - tuning.lean_lateral_penalty * lean_fraction
	# A hit horse handles worse as well as running slower - docs/DESIGN.md has it
	# degrade both, and this is where the weave pays for it.
	var handling := tuning.handling_scale(horse_hits)
	var target := clampf(input.strafe, -1.0, 1.0) * tuning.lateral_speed * penalty * handling

	lateral_velocity = move_toward(lateral_velocity, target, tuning.lateral_accel * handling * delta)
	var moved := lateral + lateral_velocity * delta
	var clamped := rails.clamp_lateral(moved)
	if not is_equal_approx(moved, clamped):
		# Pressed into the tilt or the outer rail; stop rather than keep a
		# velocity that would fight the next input.
		lateral_velocity = 0.0
	lateral = clamped


func _advance_speed(delta: float, wounds: int, horse_hits: int) -> void:
	var target := tuning.target_speed(input.throttle, tuning.speed_scale(wounds, horse_hits))
	var rate := tuning.accel if target > speed else tuning.brake
	speed = move_toward(speed, target, rate * delta)


## The turnaround: the game takes both riders, however unevenly they rode the
## pass, and hands back an even start.
##
## Throttle decides the shooting and when the crossing happens; it never decides
## where the next pass begins. So the turn leaves each rider on the exact start
## line of the next pass - the same place, on the same tick, whatever it did with
## the pass before.
##
## [b]A horse only ever travels the way it is facing.[/b] That is the whole
## reason this is driven by where the rider is rather than by the clock. A rider
## whose pass ended short of the next line keeps running out to it and then
## wheels round; one that overshot wheels round first and canters in. Both move
## forward, which is simply what a rider would do - and it makes the order of the
## movements a question about position rather than about elapsed time.
##
## [br]1. [b]Run out[/b] to the line, if short of it, still facing outward.
## [br]2. [b]Haul up[/b] once there.
## [br]3. [b]Wheel[/b] 180 degrees, crossing the barrier's line halfway - open
##    ground by then, because the lists are withdrawn for exactly this stretch of
##    the turn (see [method RoundFlow.barrier_length_at]).
## [br]4. [b]Canter in[/b] to the line, if the pass left it beyond it.
## [br]5. [b]Hold[/b] there until the charge.
##
## The weave, the lean and the aim stay the rider's own throughout: standing
## still with no way to flinch would be a punishment rather than a risk.
func _advance_turn(delta: float, tick: int, elapsed: int) -> void:
	var entry := flow.at(tick)
	var line := rails.layout.separation_for_pass(entry.pass_index + 1) * 0.5
	var crossed := side != side_for_pass(entry.pass_index)

	if not crossed:
		# Still facing the way the pass ended: run out to the line if short of
		# it, otherwise haul up and wheel.
		if _from_crossing() < line - ARRIVED_M:
			_advance_run(delta, line, elapsed, tick)
			return
		speed = move_toward(speed, 0.0, round_tuning.turn_brake * delta)
		_advance_distance(delta)
		if is_zero_approx(speed):
			_advance_wheel(delta, entry.pass_index)
		return

	# Crossed over: finish the wheel, then come in to the line and hold.
	if not is_equal_approx(heading, rails.heading_yaw(side)):
		speed = 0.0
		_advance_wheel(delta, entry.pass_index)
		return
	_advance_run(delta, line, elapsed, tick)


## How far this rider is from the crossing, in metres, whichever side it is on
## and whichever way it is facing.
func _from_crossing() -> float:
	return absf(rails.position_at(side, distance, 0.0).z)


## Move along the rail toward [param line] metres from the crossing, and hold
## there once arrived.
##
## [b]Driven at the target rather than interpolated from an anchor.[/b] The line
## is a pure function of the pass, so moving toward it needs no memory of where
## the pass ended - which is what makes this idempotent and safe to resimulate.
## The hold is what makes two riders level however differently they rode.
##
## [b]The pace is a floor, not a limit.[/b] The host sizes the turn so that
## [member RoundTuning.turn_haul_speed] suffices, but a freak ride-out can ask
## for more than [member RoundTuning.turn_max_ms] allows - and arriving is not
## optional, because an even start is the point of the phase. So the rate rises
## to whatever covers the ground in the ticks left. Both numbers are known at the
## tick, so this stays a pure function of it.
func _advance_run(delta: float, line: float, elapsed: int, tick: int) -> void:
	var target := rails.start_distance(line * 2.0)
	# Measured along this side's rail: the start distance is the near end, and a
	# rider already past the crossing reads the far one.
	if distance > rails.start_distance(0.0):
		target = rails.mirrored_distance(target)
	var wheeled := side != side_for_pass(flow.at(tick).pass_index)
	var left := round_tuning.run_ticks_left(elapsed, flow.span_at(tick), wheeled)
	var seconds := maxf(0.0001, float(left) / NetworkTime.tickrate)
	var rate := maxf(round_tuning.turn_haul_speed, absf(target - distance) / seconds)
	var moved := move_toward(distance, target, rate * delta)
	speed = absf(moved - distance) / maxf(delta, 0.0001)
	distance = moved
	# And back out to the pass's starting offset from the barrier, so the rider
	# is on the line in every respect by the time the charge comes.
	lateral = move_toward(lateral, rails.clamp_lateral(rails.layout.start_lateral),
		round_tuning.turn_cross_rate * delta)
	lateral_velocity = 0.0


## Turn the horse through its half-circle, crossing the barrier's line halfway.
##
## The crossing is made at the one instant the rider is side-on and standing
## still on the line itself, so swapping the coordinates moves nothing - see
## [method _cross_over]. The lateral is walked to zero on the way in, and the
## crossing forces it to exactly zero, so the position stays continuous by
## construction rather than by a rate being fast enough.
func _advance_wheel(delta: float, pass_index: int) -> void:
	var target := rails.heading_yaw(side_for_pass(pass_index + 1))
	var rate := PI / maxf(0.0001, float(round_tuning.spin_ticks()) / NetworkTime.tickrate)
	var before: float = absf(angle_difference(heading, target))
	var toward: float = signf(angle_difference(heading, target))
	heading = wrapf(heading + toward * rate * delta, -PI, PI)
	var after: float = absf(angle_difference(heading, target))

	if side != side_for_pass(pass_index + 1):
		# Walk in to the barrier's line, and step across it at the half-turn.
		lateral = maxf(0.0, move_toward(lateral, 0.0, round_tuning.turn_cross_rate * delta))
		lateral_velocity = 0.0
		if before >= PI * 0.5 and after < PI * 0.5:
			_cross_over()
	if after <= rate * delta:
		heading = target


func _advance_distance(delta: float) -> void:
	# Always forward: a side is only ever ridden one way, and a turnaround
	# changes which side the rider is on rather than which way it is going.
	var moved := distance + speed * delta
	var clamped := rails.clamp_distance(moved)
	if not is_equal_approx(moved, clamped):
		# End of the rail. The ride-out is supposed to turn before this - see
		# [member RoundTuning.turn_lane_margin], which is what keeps a round
		# from stalling here.
		speed = 0.0
	distance = clamped


func _advance_aim() -> void:
	var aim := clamped_aim(input.aim_yaw, input.aim_pitch)
	aim_yaw = aim.x
	aim_pitch = aim.y


## An aim pair brought inside what a rider can physically bring the rifle to.
##
## Public because the shot path needs it: the host clamps a shooter's reported
## aim the same way the sim would have, so a report outside the limits resolves
## to the same line the simulation would have produced rather than to a
## different one.
func clamped_aim(yaw: float, pitch: float) -> Vector2:
	var yaw_limit := deg_to_rad(tuning.aim_yaw_limit_deg)
	return Vector2(
		clampf(yaw, -yaw_limit, yaw_limit),
		clampf(pitch, deg_to_rad(tuning.aim_pitch_min_deg), deg_to_rad(tuning.aim_pitch_max_deg)),
	)


## Scope-in progress.
##
## Releasing resets it to zero rather than winding it down, so letting go and
## re-scoping always starts a fresh snap window. That is the quickscope loop:
## the window is earned by a new scope-in, never by holding one.
func _advance_scope(delta: float) -> void:
	if input.scope:
		scope_time = minf(scope_time + delta, SCOPE_TIME_MAX)
	else:
		scope_time = 0.0


## Derive the node transform from the rails state. Lean is the roll: because
## lane A is yawed 180 degrees, the same roll value tips both riders toward the
## tilt, which is what the sign convention promises.
func apply_transform() -> void:
	position = rails.position_at(side, distance, lateral)
	rotation = Vector3(0.0, heading, lean)


## The transform this rider's hitboxes hang off. Identical to what
## [method apply_transform] writes, derived the same way, so where a rider is
## drawn and where it can be shot cannot drift apart.
func pose() -> Transform3D:
	return Hitboxes.pose_of(rails, side, distance, lateral, lean, heading)


## Metres still to go before this rider runs out of lane. Always measured
## forward: a side is only ever ridden one way.
func lane_remaining() -> float:
	return rails.layout.lane_length - distance


func describe() -> String:
	var condition := ""
	if not is_alive():
		condition = "  DOWN"
	elif wounds() > 0 or horse_hits() > 0:
		condition = "  wounds %d horse %d" % [wounds(), horse_hits()]
	return "lane %s peer %d  d=%.2f lat=%.2f v=%.2f lean=%.1f deg scope=%.0f ms ammo %d%s" % [
		RailsPath.lane_name(lane), peer_id, distance, lateral, speed, rad_to_deg(lean),
		scope_time * 1000.0, rifle.ammo, condition,
	]
