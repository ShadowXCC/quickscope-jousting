extends Node3D
class_name Mount
## One horse, simulated authoritatively, carrying one or two riders.
##
## Part of the strict [code]sim/[/code] boundary in docs/DESIGN.md: this reads
## no input directly and touches no camera, material or viewport. It owns the
## movement state and nothing else.
##
## [b]Why this node exists, and what it was before.[/b] Through M1 to M4 a
## [Rider] was one node fusing the horse, the person on it and the rifle, and it
## carried all seven replicated rails scalars. M5 puts two players on one horse -
## a primary in the saddle and a second seated in front - so the horse became a
## thing in its own right and a [Rider] became a [b]seat[/b] on it. Everything
## about where the pair are is here; everything about either person is on their
## seat.
##
## That split is why none of M1 to M4's geometry had to move. The pass ladder,
## the crossing, the ride-out and the turnaround are all questions about two
## bodies closing on each other, and with one horse per team a team still
## [i]is[/i] one body. A 2v2 arena holds two mounts, exactly as a 1v1 one does.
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
## randomness, no reading the clock, no touching the other mount.

## Rails state, replicated. Order here is the order in [MatchState].
## Metres ridden along this mount's side.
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
##
## [b]One lean for the pair.[/b] It is a roll of the whole mount, so both riders
## go over together - which is right, because it is the horse that leans. The
## seat offsets are along local Z and a roll about Z does not move them, so the
## two bodies stay in line through it.
var lean := 0.0

## Which way the mount is facing, in radians of world yaw.
##
## [b]Replicated state, like [member side], and for the same reason.[/b] It was
## derived from the round timeline at first, which works only while a turnaround
## runs to a fixed schedule. It does not: a horse short of the next pass's line
## runs out to it and then wheels round, while one that overshot wheels first and
## canters in - so [i]when[/i] it spins depends on [i]where[/i] it is, and the
## heading is simulated rather than read off the clock.
##
## Everything that reads it already reads it off the mount: the shot line takes
## it as an argument, and [HitboxHistory] stores it with each sample so a rewind
## rebuilds the pose the riders really had.
var heading := 0.0

## Which side of the tilt the mount is on, 0 or 1 as [RailsPath] numbers them.
##
## [b]Replicated state, not a derivation, and the difference cost a bug.[/b] It
## looks derivable - [method side_for_pass] is a pure function of the shared
## timeline - and the first version of this was. But the swap is a [i]state
## transition[/i]: it mirrors [member distance] onto the far side's rail at the
## same instant, so the two numbers only mean anything together. Keeping the side
## outside netfox's managed state meant a rollback restored the distance and not
## the side, and the resimulation then found the side already swapped, concluded
## there was nothing to do, and left the mount with an unmirrored distance.
##
## It only ever struck the mount whose input crossed the network, because that is
## the only input late enough to force a resimulation - so one mount mirrored and
## the other did not, and a pass that should have begun 412 m apart began 9 m
## apart. Found by tools/round_check.sh in a drip run, where three horse hits
## apiece had slowed the pass enough for late input to land on the swap tick.
##
## Anything that indexes rollback state has to roll back with it.
var side := RailsPath.LANE_A

## Ticks the horse took a round on.
##
## [b]The horse's, not a rider's, because the pair share it.[/b] docs/DESIGN.md
## has the horse body block shots and degrade speed and handling without ever
## dying, so a hit here costs the whole team and belongs to neither person. In
## 2v2 that is the one piece of damage a second can inflict on a team it cannot
## yet reach, and it is why [method Hitboxes.consider_mount] resolves to no seat.
##
## Ticks rather than counts, matching [Rider]: the effects of damage are read off
## the tick they landed on, so a restored mount has to answer "how degraded was
## this at tick N" the same way. See [Damage].
var horse_hit_ticks := PackedInt32Array()
## What this horse wears (M22): a Destrier's or a Courser's speed, how much a hit lames it. Set from
## the rules on every peer ([method MatchSim.apply_gear]); never state, never sent.
var horse_mods: Gear.Mods = Gear.NONE

## The team's rifle.
##
## [b]One rifle per mount, not one per rider.[/b] docs/DESIGN.md's second
## inherits the rifle when its primary dies, and M5 decided the pair share a
## single chamber count rather than passing rounds to each other - so there is
## exactly one rifle on a team and the question is only who is holding it. That
## is [method carrier_seat_at], a pure function of the tick.
##
## Keeping it here is also what makes the handoff cost nothing: no object moves,
## no ammunition is transferred, and the bolt carries on from the tick the last
## shot was fired on whoever is now behind it.
@onready var rifle: Rifle = $Rifle

## Identity. Not replicated as state - the host assigns it over RPC, because
## Godot 4.7 hands out random peer ids (M0 spike finding).
##
## A lane is the mount's, and so the team's: it decides which side of the tilt
## the pair start on, seeds the rifle's sway, keys the rewind history and holds
## the score. A person is identified by a lane [i]and[/i] a seat - see
## [method Hitboxes.target_id].
var lane := RailsPath.LANE_A

var tuning: RiderTuning
var rifle_tuning: RifleTuning
var round_tuning: RoundTuning
var rails: RailsPath
## The round timeline, shared with [MatchSim] and the other mount. What makes
## the phase a function of the tick rather than of who asked when.
var flow: RoundFlow

## Ticks this mount has been simulated, and how many of those were
## resimulations. Rollback health, surfaced by the M1 ride check.
var sim_ticks := 0
var resim_ticks := 0

## Ticks already simulated in the rollback loop now running, so the second
## synchronizer's offer of a tick is dropped.
##
## [b]Cleared at the start of every loop, which is not a detail.[/b] A guard that
## remembered across loops skipped a tick for real: netfox resimulates
## overlapping ranges, so the first tick of one loop is routinely the last tick
## of the one before - and that tick would then be restored from authoritative
## state and never advanced, leaving every tick after it in that loop computed
## from a stale pose. It cost three quickscopes in nine their snap window before
## it was found, because what it corrupts most visibly is scope time.
var _stepped := {}


## The properties netfox replicates for the mount. Named here rather than
## configured in the scene so a fresh checkout is reproducible, for the same
## reason the netfox autoloads are declared in project.godot.
##
## The seats add their own - see [constant Rider.STATE_PROPERTIES] - and all of
## them hang off one [code]RollbackSynchronizer[/code] rooted here. See
## [method MatchSim._attach_netfox].
const STATE_PROPERTIES := [
	"distance", "lateral", "speed", "lateral_velocity", "lean", "side", "heading",
]
## Derived, and the only thing worth interpolating for display.
const INTERPOLATED_PROPERTIES := ["position", "rotation"]

## How near the next pass's line counts as being on it, in metres. Inside this
## the horse is wheeled rather than asked to shuffle the last few centimetres.
const ARRIVED_M := 0.5

## This mount was simulated for [param tick], whether or not it moved.
##
## The cue for the host to record a [HitboxHistory] sample. A signal rather than
## the mount writing to the history itself: the history is a netcode concern and
## the simulation should not know who is listening - and this fires during
## resimulation too, which is what keeps the history describing a past the host
## still believes in.
signal simulated(tick: int)


func configure(p_lane: int, p_rails: RailsPath, p_tuning: RiderTuning,
		p_rifle_tuning: RifleTuning = null, p_round_tuning: RoundTuning = null,
		p_flow: RoundFlow = null) -> void:
	lane = p_lane
	# The first pass is ridden on the lane's own side, and a mount that is
	# configured but not yet placed still has to be somewhere real: leaving this
	# at its declared default would put every mount on side A whatever lane it
	# was given.
	side = RailsPath.side_for(p_lane, 0)
	rails = p_rails
	tuning = p_tuning
	rifle_tuning = p_rifle_tuning if p_rifle_tuning != null else RifleTuning.new()
	round_tuning = p_round_tuning if p_round_tuning != null else RoundTuning.new()
	flow = p_flow if p_flow != null else RoundFlow.new()
	# Seat indices first: a seat is identified by where it sits, and everything
	# below - its offset, its role, its place in the rewind's order - reads that
	# number. The scene names the nodes, so the name is the index.
	for seat: int in Hitboxes.SEATS:
		var rider := seat_at(seat)
		if rider != null:
			rider.seat = seat
	for rider in seats():
		rider.configure_seat(self)


func _ready() -> void:
	rifle.configure(lane, rifle_tuning)

	# The transform has to be re-derived after every tick loop, not only inside
	# _rollback_tick.
	#
	# A peer does not simulate a mount it has no input for: for a remote mount
	# netfox writes the authoritative rails scalars straight onto this node and
	# never calls _rollback_tick (the M0 spike saw the same asymmetry). Deriving
	# the transform only while simulating therefore leaves every remote mount
	# frozen at its spawn point while its state updates correctly underneath -
	# which is exactly the bug the first ride check caught.
	#
	# This connection is made here, in _ready, so that it runs before the
	# TickInterpolator that MatchSim adds afterwards: the interpolator snapshots
	# the transform on the same signal, and has to see the refreshed one.
	NetworkTime.after_tick_loop.connect(_refresh_transform)
	# Cleared per loop rather than per tick: see _stepped.
	NetworkRollback.before_loop.connect(_on_before_loop)


func _exit_tree() -> void:
	if NetworkTime.after_tick_loop.is_connected(_refresh_transform):
		NetworkTime.after_tick_loop.disconnect(_refresh_transform)
	if NetworkRollback.before_loop.is_connected(_on_before_loop):
		NetworkRollback.before_loop.disconnect(_on_before_loop)


func _on_before_loop() -> void:
	_stepped.clear()


## A mount this peer does not simulate still has to face the right way: netfox
## writes its rails scalars straight onto the node and never calls
## [method _rollback_tick], so the transform has to be derived here as well.
##
## [b]It must not touch [member side].[/b] That is replicated state now, paired
## with the distance it indexes: netfox carries it for a mount this peer does not
## simulate, and the tick function owns it for one it does. Deriving it here as
## well put a second writer on it that knew nothing about the mirror - see
## [member side].
func _refresh_transform() -> void:
	if rails == null:
		return
	apply_transform()


# --- The seats ---

## Every seat on this mount, in seat order, whether or not anybody is in it.
##
## [b]Both seats always exist, even in 1v1, and that is a netcode requirement
## rather than tidiness.[/b] netfox addresses replicated state by node path, so
## the node tree has to be identical on every peer - and a client's copy of
## [MatchRules] is only overwritten by the host's [i]after[/i] the arena is
## built. Spawning seats to suit a team size the client has not been told yet
## would leave the two peers with different trees and nothing to say so. So the
## shape is fixed at two seats a mount, and [member MatchRules.team_size] decides
## only whether anybody is given the second one.
##
## An unclaimed seat is an empty chair: not drawn, no hitboxes, no screen, no
## plate. That is also what makes docs/DESIGN.md's short-handed rule - "the round
## rides 2v1" - cost nothing to implement.
## [b]The seat accessors are deliberately untyped.[/b] A [Rider] holds a typed
## reference to its [Mount] - it reads a dozen things off the horse and wants the
## checking - and two [code]class_name[/code] scripts cannot both resolve the
## other's members while they are being parsed. So the edge is broken here, on
## the side that needs it least: these return [Node] and the calls through them
## are dynamic. Everything outside the pair ([MatchSim], [HitboxHistory]) sees
## both types normally and casts on the way in.
func seats() -> Array:
	var out := []
	for seat: int in Hitboxes.SEATS:
		var rider := seat_at(seat)
		if rider != null:
			out.append(rider)
	return out


## The rider in [param seat], or null if this mount has no such node.
func seat_at(seat: int) -> Node:
	return get_node_or_null(NodePath(Hitboxes.seat_name(seat).capitalize()))


## The rider in [param seat] if somebody is actually in it, else null.
func occupant(seat: int) -> Node:
	var rider := seat_at(seat)
	return rider if rider != null and rider.is_occupied() else null


## Whether this mount carries a second at all this round.
##
## Read off the seat mapping rather than off the second's condition, which is the
## whole point: see [method sight_is_raised].
func has_second() -> bool:
	return occupant(Hitboxes.SEAT_SECOND) != null


## Seats with somebody in them who was alive at [param tick].
func living_at(tick: int) -> Array:
	var out := []
	for rider in seats():
		if rider.is_occupied() and rider.is_alive_at(tick):
			out.append(rider)
	return out


## Whether anybody on this mount was still up at [param tick].
##
## [b]What ends a round in 2v2.[/b] docs/DESIGN.md: a team loses when every
## rider on it is dead, the second having inherited the rifle on the way. In 1v1
## there is one seat and this is the rider's own pulse, which is what it was
## through M3 and M4.
func is_alive_at(tick: int) -> bool:
	return not living_at(tick).is_empty()


func is_alive() -> bool:
	return is_alive_at(0x7FFFFFFF)


## Which seat is driving at [param tick], or -1 if nobody is.
##
## [b]The primary drives.[/b] docs/DESIGN.md keeps throttle, weave and lean with
## the rifle carrier - braking to steady a long shot and sprinting to deny the
## opponent their scope-in is the mind-game layer, and it belongs to the person
## taking the shot. The second holds the plate and the glass.
##
## [b]A function of the tick, never an authority.[/b] When the primary dies the
## second inherits both the reins and the rifle, which looks like it wants
## netfox's input authority moved mid-round. It must not be: netfox caches
## authority in [code]process_settings()[/code], so an authority that changes
## mid-round is a transition two peers apply at different ticks and nothing
## would say so. Instead both seats always submit a full input set, this decides
## whose counts, and a seat that is not driving has its throttle, weave and lean
## ignored. Nothing's authority ever changes, and a resimulation asking about the
## same tick gets the same answer.
func driver_seat_at(tick: int) -> int:
	for seat: int in Hitboxes.SEATS:
		var rider := occupant(seat)
		if rider != null and rider.is_alive_at(tick):
			return seat
	return -1


## The input the horse is being ridden on at [param tick], or null.
func driver_input_at(tick: int) -> RiderInput:
	var seat := driver_seat_at(tick)
	if seat < 0:
		return null
	var rider := seat_at(seat)
	return rider.input as RiderInput if rider != null else null


## The rider who was driving at [param tick], or null.
func driver_at(tick: int) -> Node:
	var seat := driver_seat_at(tick)
	return seat_at(seat) if seat >= 0 else null


## Which seat was holding the rifle at [param tick], or -1.
##
## The same seat that is driving, and deliberately so: one person rides and
## shoots, the other screens and ranges, and a handoff moves both jobs at once.
## That is what makes docs/DESIGN.md's "the team collapses into the already-tuned
## 1v1 ruleset" true rather than aspirational.
func carrier_seat_at(tick: int) -> int:
	return driver_seat_at(tick)


func carrier_at(tick: int) -> Node:
	return driver_at(tick)


## Whether the survivor has clambered back into the saddle by [param tick] (M5).
##
## [b]Derived from the primary's death tick, and deliberately late.[/b] The
## reseat moves a rider's hitboxes, and a client learns of a death half a round
## trip after it happened - so a pose that changed [i]on[/i] the death tick would
## be a pose the shooter and the host disagree about for exactly as long as the
## message was in flight, which is a divergence M2's done-when exists to keep at
## zero. Waiting [member RoundTuning.reseat_ms] is comfortably longer than the
## round trip this design supports, so by the time the seat moves every peer
## knows why.
##
## Derived rather than scheduled, so that a peer which has just learned of the
## death answers correctly about [i]past[/i] ticks too - which is what a rewind
## asks.
func reseated_at(tick: int) -> bool:
	var primary := occupant(Hitboxes.SEAT_PRIMARY)
	if primary == null or primary.death_tick < 0:
		return false
	if occupant(Hitboxes.SEAT_SECOND) == null:
		return false
	return tick >= primary.death_tick + round_tuning.reseat_ticks()


# --- Placement ---

## Put the mount on the line for a pass. Host and clients both call this with the
## same arguments, so they agree without a message.
##
## Only a round start places mounts now: a pass boundary leaves them exactly
## where the turnaround left them, which is the whole reason the ride-out exists
## (see [RoundFlow]). [param pass_index] is still taken, because it decides which
## side of the tilt this mount starts the pass on.
func place_for_pass(separation: float, pass_index: int = 0) -> void:
	hold_on_the_line(separation, pass_index)
	rifle.reset()
	for rider in seats():
		rider.place()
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


## Forget everything a round did to the pair: the horse's degrade, and every
## seat's wounds, graze, body and plate.
func clear_condition() -> void:
	horse_hit_ticks = PackedInt32Array()
	for rider in seats():
		rider.clear_condition()


# --- Condition ---

## Hits the horse had taken by [param tick].
func horse_hits_at(tick: int) -> int:
	return Damage.count_by(horse_hit_ticks, tick)


func horse_hits() -> int:
	return horse_hit_ticks.size()


func take_horse_hit(tick: int) -> void:
	horse_hit_ticks.append(tick)


func clear_input() -> void:
	for rider in seats():
		rider.clear_input()


# --- The simulation ---

## Called by netfox's rollback loop. Pure in (state, input, delta).
##
## [b]Offered the same tick twice, and simulates it once.[/b] A mount is managed
## by two [code]RollbackSynchronizer[/code]s, one per rider, because netfox's
## input history holds one owner's input per synchronizer - see
## [method MatchSim._attach_netfox] for what sharing one costs. Both of them have
## this node in their list, so both offer it every tick, and the guard below is
## what makes that one simulation rather than two. It is also why a [Rider] is
## not rollback-aware: the horse steps its riders itself.
##
## Dropping the second call rather than the first is deliberate: both are made in
## the same stage, after every synchronizer has restored its own state and input
## for the tick, so the first call already has both riders' input in front of it.
func _rollback_tick(delta: float, tick: int, is_fresh: bool) -> void:
	if _stepped.has(tick):
		return
	_stepped[tick] = true
	sim_ticks += 1
	if not is_fresh:
		resim_ticks += 1
	if is_riding(tick):
		advance(delta, tick)
	else:
		# A mount on the line is held there, inside the tick function, so that
		# netfox's rollback cannot undo the placement. See hold_on_the_line.
		var entry := flow.at(tick)
		# A round start, and from M9 a re-form after a host migration: both put
		# the pair back on a pass's line and both have to survive a rollback.
		# See RoundFlow.LINE_PHASES.
		if RoundFlow.LINE_PHASES.has(entry.phase) and rails != null:
			hold_on_the_line(rails.layout.separation_for_pass(entry.pass_index),
				entry.pass_index)
		# Nothing else is touched: a mount on the line has been placed by
		# hold_on_the_line, and one standing over a body keeps the heading and
		# the side it stopped with.
		apply_transform(tick)
	# Then the riders, against a pose that is already current for the tick.
	for rider: Node in seats():
		rider.step(delta, tick)
	# Emitted whether or not the mount moved. A pair still on the line are still
	# targets, and the host resolves shots against what this records.
	simulated.emit(tick)


## Whether the horse is moving as of [param tick]. A pure function of the tick
## and the agreed timeline, so it survives rollback and resimulation unchanged.
##
## A horse with nobody left alive on it stops, which is how a round ends: in 1v1
## that is the rider dying, and in 2v2 it is the team being wiped out.
func is_riding(tick: int) -> bool:
	return flow.rides_at(tick) and is_alive_at(tick)


## Which side of the tilt this mount rides on [param pass_index].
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
	# Whoever has the reins at this tick. A seat that is not driving does not get
	# to steer the horse - see driver_seat_at.
	var drive := driver_input_at(tick)
	# And the driver's own condition is what the horse pays for: a wounded rider
	# rides worse, which is docs/DESIGN.md's -25% max speed.
	var driver := driver_at(tick)
	var driver_wounds: int = driver.wounds_at(tick) if driver != null else 0
	var weight: float = (driver as Rider).mods.drive_speed if driver is Rider else 1.0

	_advance_lean(delta, drive)
	if not turning:
		_advance_lateral(delta, drive, horse_hits_at(tick))
	if turning:
		_advance_turn(delta, tick, elapsed)
	else:
		_advance_speed(delta, drive, driver_wounds, horse_hits_at(tick), weight)
		_advance_distance(delta)
	apply_transform(tick)


## Cross to the other side of the tilt. Called from the spin, at the half-turn.
##
## [b]The swap is a change of coordinates, not a move.[/b] It happens at the one
## instant the mount is side-on, standing on the barrier's line with no speed, so
## mirroring the distance and leaving the lateral at zero puts it back exactly
## where it was.
func _cross_over() -> void:
	side = RailsPath.opposing_lane(side)
	distance = rails.mirrored_distance(distance)
	# Zero rather than nearly zero: the position has to be continuous by
	# construction, not by a rate happening to be fast enough.
	lateral = 0.0
	lateral_velocity = 0.0


func _advance_lean(delta: float, drive: RiderInput) -> void:
	var wanted := drive.lean if drive != null else 0.0
	var target := clampf(wanted, -1.0, 1.0) * tuning.lean_max()
	lean = move_toward(lean, target, tuning.lean_rate() * delta)


func _advance_lateral(delta: float, drive: RiderInput, horse_hits: int) -> void:
	# Leaning costs weave speed: the whole point of lean is that cover is paid
	# for with mobility.
	var lean_fraction := absf(lean) / tuning.lean_max() if tuning.lean_max() > 0.0 else 0.0
	var penalty := 1.0 - tuning.lean_lateral_penalty * lean_fraction
	# A hit horse handles worse as well as running slower - docs/DESIGN.md has it
	# degrade both, and this is where the weave pays for it.
	var handling := tuning.handling_scale(horse_hits, horse_mods.lame)
	var strafe := drive.strafe if drive != null else 0.0
	var target := clampf(strafe, -1.0, 1.0) * tuning.lateral_speed * penalty * handling

	lateral_velocity = move_toward(lateral_velocity, target, tuning.lateral_accel * handling * delta)
	var moved := lateral + lateral_velocity * delta
	var clamped := rails.clamp_lateral(moved)
	if not is_equal_approx(moved, clamped):
		# Pressed into the tilt or the outer rail; stop rather than keep a
		# velocity that would fight the next input.
		lateral_velocity = 0.0
	lateral = clamped


func _advance_speed(delta: float, drive: RiderInput, wounds: int, horse_hits: int,
		weight: float = 1.0) -> void:
	var throttle := drive.throttle if drive != null else 0.0
	# The horse's gear and the driver's weight scale the whole band, after the damage does (M22).
	var target := tuning.target_speed(throttle, tuning.speed_scale(wounds, horse_hits, horse_mods.lame)) \
		* horse_mods.speed * weight
	var rate := tuning.accel if target > speed else tuning.brake
	speed = move_toward(speed, target, rate * delta)


## The turnaround: the game takes both mounts, however unevenly they rode the
## pass, and hands back an even start.
##
## Throttle decides the shooting and when the crossing happens; it never decides
## where the next pass begins. So the turn leaves each mount on the exact start
## line of the next pass - the same place, on the same tick, whatever it did with
## the pass before.
##
## [b]A horse only ever travels the way it is facing.[/b] That is the whole
## reason this is driven by where the mount is rather than by the clock. One
## whose pass ended short of the next line keeps running out to it and then
## wheels round; one that overshot wheels round first and canters in. Both move
## forward, which is simply what a horse would do - and it makes the order of the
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
## The weave, the lean and both riders' aim stay their own throughout: standing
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


## How far this mount is from the crossing, in metres, whichever side it is on
## and whichever way it is facing.
func _from_crossing() -> float:
	return absf(rails.position_at(side, distance, 0.0).z)


## Move along the rail toward [param line] metres from the crossing, and hold
## there once arrived.
##
## [b]Driven at the target rather than interpolated from an anchor.[/b] The line
## is a pure function of the pass, so moving toward it needs no memory of where
## the pass ended - which is what makes this idempotent and safe to resimulate.
## The hold is what makes two mounts level however differently they rode.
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
	# mount already past the crossing reads the far one.
	if distance > rails.start_distance(0.0):
		target = rails.mirrored_distance(target)
	var wheeled := side != side_for_pass(flow.at(tick).pass_index)
	var left := round_tuning.run_ticks_left(elapsed, flow.span_at(tick), wheeled)
	var seconds := maxf(0.0001, float(left) / NetworkTime.tickrate)
	var rate := maxf(round_tuning.turn_haul_speed, absf(target - distance) / seconds)
	var moved := move_toward(distance, target, rate * delta)
	speed = absf(moved - distance) / maxf(delta, 0.0001)
	distance = moved
	# And back out to the pass's starting offset from the barrier, so the mount
	# is on the line in every respect by the time the charge comes.
	lateral = move_toward(lateral, rails.clamp_lateral(rails.layout.start_lateral),
		round_tuning.turn_cross_rate * delta)
	lateral_velocity = 0.0


## Turn the horse through its half-circle, crossing the barrier's line halfway.
##
## The crossing is made at the one instant the mount is side-on and standing
## still on the line itself, so swapping the coordinates moves nothing - see
## [method _cross_over]. The lateral is walked to zero on the way in, and the
## crossing forces it to exactly zero, so the position stays continuous by
## construction rather than by a rate being fast enough.
##
## [b]Eased in and out from M29.[/b] Until then the heading turned at a constant
## pi per [method RoundTuning.spin_ticks], starting and stopping dead, and in
## first person that is the whole view lurching into a 150-degree-a-second spin.
## Now the angle follows half a cosine over the same time ([method wheel_turned]),
## and the time into the wheel is recovered from the angle already turned
## ([method wheel_time]) - so the step is still a pure function of state, which a
## resimulation replays, and the wheel still takes exactly
## [method RoundTuning.spin_ticks]. By symmetry the crossing still falls at the
## half-turn.
func _advance_wheel(delta: float, pass_index: int) -> void:
	var target := rails.heading_yaw(side_for_pass(pass_index + 1))
	var spin := maxf(0.0001, float(round_tuning.spin_ticks()) / NetworkTime.tickrate)
	var before: float = absf(angle_difference(heading, target))
	var toward: float = signf(angle_difference(heading, target))
	var done := clampf(PI - before, 0.0, PI)
	var at := wheel_time(done) * spin + delta
	var step := maxf(0.0, wheel_turned(at / spin) - done)
	heading = wrapf(heading + toward * step, -PI, PI)
	var after: float = absf(angle_difference(heading, target))

	if side != side_for_pass(pass_index + 1):
		# Walk in to the barrier's line, and step across it at the half-turn.
		lateral = maxf(0.0, move_toward(lateral, 0.0, round_tuning.turn_cross_rate * delta))
		lateral_velocity = 0.0
		if before >= PI * 0.5 and after < PI * 0.5:
			_cross_over()
	if at >= spin - delta * 0.5 or after <= 1e-6:
		heading = target


## How far through the wheel the heading has turned at [param fraction] of its
## time, radians: half a cosine, so it eases out of the pass and into the next.
static func wheel_turned(fraction: float) -> float:
	return PI * (1.0 - cos(PI * clampf(fraction, 0.0, 1.0))) * 0.5


## The fraction of the wheel's time at which it has turned [param done] radians:
## the inverse of [method wheel_turned].
static func wheel_time(done: float) -> float:
	return acos(clampf(1.0 - 2.0 * done / PI, -1.0, 1.0)) / PI


func _advance_distance(delta: float) -> void:
	# Always forward: a side is only ever ridden one way, and a turnaround
	# changes which side the mount is on rather than which way it is going.
	var moved := distance + speed * delta
	var clamped := rails.clamp_distance(moved)
	if not is_equal_approx(moved, clamped):
		# End of the rail. The ride-out is supposed to turn before this - see
		# [member RoundTuning.turn_lane_margin], which is what keeps a round
		# from stalling here.
		speed = 0.0
	distance = clamped


## Derive the node transform from the rails state. Lean is the roll: because
## side A is yawed 180 degrees, the same roll value tips both mounts toward the
## tilt, which is what the sign convention promises.
## [param tick] is the tick being drawn. It defaults to the live one, which is
## right for the callers outside the tick loop; the two inside it pass their own,
## because a seat offset moves at a handoff - see
## [method Rider.apply_seat_transform].
func apply_transform(tick: int = -1) -> void:
	position = rails.position_at(side, distance, lateral)
	rotation = Vector3(0.0, heading, lean)
	var at := NetworkTime.tick if tick < 0 else tick
	# The seats ride the mount's transform, but their own offsets move at a
	# handoff, so they are refreshed with it rather than set once.
	for rider in seats():
		rider.apply_seat_transform(at)


## The transform the hitboxes hang off. Identical to what
## [method apply_transform] writes, derived the same way, so where the pair are
## drawn and where they can be shot cannot drift apart.
##
## Seat volumes are this pose plus a seat offset - see
## [method Hitboxes.consider_seat] - so one transform serves the horse and both
## riders.
func pose() -> Transform3D:
	return Hitboxes.pose_of(rails, side, distance, lateral, lean, heading)


## Metres still to go before this mount runs out of lane. Always measured
## forward: a side is only ever ridden one way.
func lane_remaining() -> float:
	return rails.layout.lane_length - distance


func describe() -> String:
	var who := ""
	for rider in seats():
		if rider.is_occupied():
			who += "  %s" % rider.describe()
	var condition := ""
	if horse_hits() > 0:
		condition = "  horse %d" % horse_hits()
	return "lane %s  d=%.2f lat=%.2f v=%.2f lean=%.1f deg ammo %d%s%s" % [
		RailsPath.lane_name(lane), distance, lateral, speed, rad_to_deg(lean),
		rifle.ammo, condition, who,
	]
