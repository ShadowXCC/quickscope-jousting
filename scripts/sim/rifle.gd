extends Node
class_name Rifle
## The rifle: the accuracy curve, the bolt, and the line a shot travels on.
##
## Part of the strict [code]sim/[/code] boundary - no input polling, no camera,
## no rendering. The client layer reads the same functions to draw the scope and
## to apply magnetism, which is the point: [b]one implementation of the shot
## line, used by the shooter to predict and by the host to resolve.[/b] A second
## copy of this maths on the client would be a second opinion about where a
## bullet went, and the whole of M2's done-when is that there is only one.
##
## [b]Why none of this is replicated per tick.[/b]
##
## [br]- [b]Scope state is.[/b] [member Rider.scope_time] and the pair
##   [member Rider.scope_up_tick] / [member Rider.scope_down_tick] are ordinary
##   rollback state, advanced from the [code]scope[/code] input, so they
##   predict, roll back and resimulate like lean does, and every peer knows how
##   far into the scope a rider is and when it last came up or went down.
## [br]- [b]The bolt is not.[/b] It is derived from [member last_shot_tick] and
##   that pair, and a shot is keyed to the tick the trigger was pulled on - so
##   the shooter and the host compute the same cooldown from the same numbers
##   without sending it. Replicating the cooldown instead would charge the
##   shooter its own latency: the host learns about the shot a round trip after
##   the shooter fired, and would start the bolt then. Keyed to the pair, a
##   shot message that arrives late is instead weighed against a scope history
##   the host recorded at the time, and the answer it reaches is the shooter's
##   own.
## [br]- [b]The bolt is worked with the rifle down.[/b] A shot leaves a spent
##   chamber; the cycle runs only while the carrier is unscoped, and
##   [method Rider._advance_scope] will not let the scope back up until it is
##   home. That gate and [method cycle_start] are one rule read from two places,
##   which is load-bearing - see the note on each.
## [br]- [b]Nothing random is stored.[/b] Spread and sway are pure functions of
##   the fire tick (see [method cone_deviation] and [method sway_at]), so there
##   is no RNG stream position to replicate, to rewind, or to carry through a
##   host migration. It also means the shooter's predicted shot line and the
##   host's resolved one are identical by construction rather than by tolerance.
##
## [b]Ammunition, added in M3, is counted here and decided elsewhere.[/b] The
## rifle holds the count and spends it; [AmmoEconomy] decides when a round is
## earned, because that is a question about the gap between two riders and only
## the host can answer it. Each award and each spend is keyed to a tick and
## applied idempotently, so the shooter charging its own bolt and the host
## confirming the same tick back are one event, not two.

## A tick far enough in the past that the bolt is ready at the start of a match
## without special-casing "has never fired".
const NEVER := -1000000

var tuning: RifleTuning
## Which team this rifle belongs to. One rifle a mount from M5, inherited rather
## than handed over, so the lane is both the owner and the seed that makes the
## two teams' sway and spread differ.
var lane := RailsPath.LANE_A

## Tick the last shot was fired on - the tick the [i]shooter[/i] pulled the
## trigger on, not the tick anyone learned about it.
var last_shot_tick := NEVER
## Shots fired, for the overlay and for M8's stats. Not used in any calculation,
## so a disagreement about it cannot change where a bullet goes.
var shots_fired := 0

## Rounds chambered and ready. See [AmmoEconomy] for where they come from.
var ammo := 0
## Last tick a round was handed over, and last tick one was spent. Both only
## move forward, which is what makes the messages carrying them idempotent.
var _chambered_tick := NEVER
var _spent_tick := NEVER


func configure(p_lane: int, p_tuning: RifleTuning) -> void:
	lane = p_lane
	tuning = p_tuning


func reset() -> void:
	last_shot_tick = NEVER
	shots_fired = 0
	ammo = 0
	_chambered_tick = NEVER
	_spent_tick = NEVER


# --- Ammunition ---

## Whether there is anything to fire.
func has_round() -> bool:
	return ammo > 0


## Take [param rounds] handed over at [param tick], up to the cap.
##
## Idempotent in the tick, like [method note_shot]: the host broadcasts the
## award and a peer that has already applied it must not take it twice.
##
## [param replace] is what a pass start does under the supply rules that do not
## carry ammunition over ([method MatchRules.pass_start_supply]): the rider is
## left holding exactly [param rounds] rather than that many more. It is kept on
## the same tick guard as an award, so emptying a chamber at a turnaround cannot
## be applied twice either - which matters because, unlike an award, it is
## derived on every peer rather than broadcast.
func chamber(tick: int, rounds: int, cap: int, replace: bool = false) -> void:
	if tick <= _chambered_tick:
		return
	if not replace and rounds <= 0:
		return
	_chambered_tick = tick
	ammo = mini(maxi(0, rounds), cap) if replace else AmmoEconomy.capped(ammo, rounds, cap)


## Spend the round fired at [param tick].
##
## [b]Only the host's resolution spends a round, never the trigger pull.[/b] A
## refused shot has to leave the count where it was, and the bolt already stops
## a second trigger pull from going anywhere, so there is nothing for a local
## prediction to buy here except a count that has to be put back.
func spend(tick: int) -> void:
	if tick <= _spent_tick:
		return
	_spent_tick = tick
	ammo = maxi(0, ammo - 1)


# --- The bolt ---

## The bolt cycle in ticks, lengthened by a wound - docs/DESIGN.md's +20% - and by the carrier's
## gear (M22: Quick bolt, a Rusted bolt), passed in rather than written to the tuning.
func bolt_ticks(wounds: int = 0, mods: Gear.Mods = null) -> int:
	var scale := 1.0 + tuning.wound_bolt_bonus * float(maxi(0, wounds))
	if mods != null:
		scale *= mods.bolt
	return maxi(1, roundi(tuning.bolt_cycle_seconds() * scale * NetworkTime.tickrate))


## The tick the bolt cycle began on, or [constant NEVER] if none is owed or one
## has not begun.
##
## [param up] and [param down] are the carrier's [member Rider.scope_up_tick]
## and [member Rider.scope_down_tick]; the rider is scoped exactly while
## [code]up > down[/code].
##
## [b]The first branch is the whole trick.[/b] A scope that came up after the
## shot is itself proof that the cycle ran, because
## [method Rider._advance_scope] will not let it up until the bolt is home. So
## "has this rifle been worked" needs no latch, no accumulator and nothing on
## the wire - it is one comparison against state that was already replicated for
## the accuracy curve. [b]If that gate is ever softened this stops being proof[/b]
## and the answer here becomes wrong rather than merely generous.
func cycle_start(up: int, down: int) -> int:
	# Nothing has been fired, so nothing is owed. Asked outright rather than
	# left to the sentinels: at rest the pair is NEVER and NEVER + 1, which
	# falls through to the third branch and names a cycle that finished a
	# million ticks ago. True, harmless, and not what this function claims to
	# return.
	if last_shot_tick == NEVER:
		return NEVER
	# The shot predates this scope-in, so the gate let the scope up and the
	# cycle it was waiting on is long over.
	if last_shot_tick < up:
		return NEVER
	# Fired with the scope still up: a spent chamber, and the bolt will not be
	# touched until the rider lets it down.
	if down <= up:
		return NEVER
	# Unscoped since the shot - or already unscoped when it was fired, which is a
	# no-scope and cycles from the fire tick exactly as it always did.
	return maxi(last_shot_tick, down)


## A round is spent and the rider has not let the scope down, so the cycle has
## not started.
##
## Kept apart from the cycle running because the HUD and the trigger have
## different things to say about the two: this one is waiting on the player, the
## other on the rifle.
func spent_and_scoped(up: int, down: int) -> bool:
	return last_shot_tick >= up and down <= up


## Ticks still to wait, 0 if ready. Also 0 while spent and scoped, which is why
## nothing may read this alone to decide whether a shot may be taken - see
## [method can_fire].
func bolt_remaining(tick: int, up: int, down: int, wounds: int = 0, mods: Gear.Mods = null) -> int:
	var start := cycle_start(up, down)
	return 0 if start == NEVER else maxi(0, start + bolt_ticks(wounds, mods) - tick)


## Whether the bolt is clear as of [param tick]. Pure in the tick and in the
## carrier's scope pair, so it gives the same answer during a resimulation and
## on either peer.
##
## [b]The host and the shooter call this with live values and still cannot
## disagree.[/b] The host asks at the fire tick while holding the pair as it
## stands now, which may be older than that tick - the usual case, the shooter's
## clock running ahead - or newer, a shot message that arrived late. Newer only
## ever forgives: [param up] can have passed the shot only by a re-scope, and
## the gate permits one only once the cycle finished, so a newer pair can turn
## blocked into clear and never the reverse. Older reaches the same answer by
## the third branch of [method cycle_start]. So none of this is sent and none of
## it needs a bound.
##
## Says nothing about ammunition: whether there is a round to fire is a separate
## question, asked by [MatchSim] so that a harness measuring hit registration
## can suspend the economy without suspending the bolt.
func can_fire(tick: int, up: int, down: int, wounds: int = 0, mods: Gear.Mods = null) -> bool:
	return not spent_and_scoped(up, down) \
		and bolt_remaining(tick, up, down, wounds, mods) <= 0


## Record a shot at the tick it was fired on.
##
## Idempotent in the tick, which is what makes it safe to call from a
## resimulated frame and safe to call twice for one shot - the shooter predicts
## it, then the host confirms the same tick back.
func note_shot(tick: int) -> void:
	if tick <= last_shot_tick:
		return
	last_shot_tick = tick
	shots_fired += 1


# --- The accuracy curve ---

## How far into the scope-in a rider is, 0 unscoped to 1 fully scoped. What the
## client ramps the FOV along.
func scope_blend(scope_time: float) -> float:
	if tuning.scope_in_seconds() <= 0.0:
		return 1.0 if scope_time > 0.0 else 0.0
	return clampf(scope_time / tuning.scope_in_seconds(), 0.0, 1.0)


## The snap window: perfect accuracy, no cone and no sway. [param mods] moves its edges (M22: Hair
## trigger widens it, Long glass narrows it).
func in_snap_window(scope_time: float, mods: Gear.Mods = null) -> bool:
	return scope_time >= snap_start(mods) and scope_time <= snap_end(mods)


## The snap window's edges in seconds, with the carrier's gear.
func snap_start(mods: Gear.Mods = null) -> float:
	return mods.snap_start(tuning) if mods != null else tuning.snap_start_seconds()


func snap_end(mods: Gear.Mods = null) -> float:
	return mods.snap_end(tuning) if mods != null else tuning.snap_end_seconds()


## Cone half-angle in degrees for a given scope state.
##
## Full at the hip, closing linearly as the rifle comes up, and exactly zero
## from the start of the snap window on. Past the window the cone stays zero and
## [method sway_scale] takes over - that is the difference docs/DESIGN.md draws
## between a shot that is inaccurate and one that is accurate but unsteady.
func cone_deg(scope_time: float, mods: Gear.Mods = null) -> float:
	if scope_time <= 0.0:
		return tuning.hipfire_cone_deg
	var start := snap_start(mods)
	if start <= 0.0 or scope_time >= start:
		return 0.0
	return tuning.hipfire_cone_deg * (1.0 - scope_time / start)


## Sway strength, 0 to 1: nothing at the hip, nothing through the snap window,
## then ramping in over [member RifleTuning.sway_ramp_ms].
func sway_scale(scope_time: float, mods: Gear.Mods = null) -> float:
	var end := snap_end(mods)
	if scope_time <= end:
		return 0.0
	var ramp := tuning.sway_ramp_ms * 0.001
	if ramp <= 0.0:
		return 1.0
	return clampf((scope_time - end) / ramp, 0.0, 1.0)


## How much of the sway amplitude this speed earns. Braking is worth about a
## third of a gallop, which is what makes stabilising for a long shot a real
## choice rather than flavour.
func speed_factor(speed: float, rider_tuning: RiderTuning) -> float:
	var span := rider_tuning.max_speed - rider_tuning.min_speed
	if span <= 0.0:
		return tuning.sway_at_max_speed
	var t := clampf((speed - rider_tuning.min_speed) / span, 0.0, 1.0)
	return lerpf(tuning.sway_at_min_speed, tuning.sway_at_max_speed, t)


## Where sway has carried the aim at [param seconds], in radians of yaw and
## pitch.
##
## A sum of sines rather than anything random: it has to be identical on the
## shooter and the host at the fire tick, and smooth between ticks so the client
## can draw it per frame without it juddering. The lane seeds the phases, so the
## two riders are never swaying in step.
func sway_at(seconds: float, scale: float) -> Vector2:
	if scale <= 0.0:
		return Vector2.ZERO
	var amp := deg_to_rad(tuning.sway_amp_deg) * scale
	var phase := float(lane) * 1.7
	var yaw := 0.6 * sin(TAU * tuning.sway_yaw_hz.x * seconds + phase) \
		+ 0.4 * sin(TAU * tuning.sway_yaw_hz.y * seconds + phase * 2.3)
	var pitch := 0.6 * sin(TAU * tuning.sway_pitch_hz.x * seconds + phase * 1.4) \
		+ 0.4 * sin(TAU * tuning.sway_pitch_hz.y * seconds + phase * 3.1)
	return Vector2(yaw, pitch) * amp


## Where in the cone this particular shot went, in radians of yaw and pitch.
##
## Keyed to the fire tick and the lane and nothing else. The bolt cycle is 54
## ticks, so one rider cannot fire twice on the same tick and the tick alone
## identifies a shot - which means the shooter and the host derive the same
## deviation with nothing sent between them, and a resimulation derives it again
## unchanged.
##
## [b]Not stored, and deliberately not an RNG.[/b] An RNG would need its stream
## position replicated, rewound with rollback, and carried through a host
## migration, and would still be reproducible only if every peer consumed
## exactly the same number of rolls in the same order.
func cone_deviation(tick: int, cone_degrees: float) -> Vector2:
	if cone_degrees <= 0.0:
		return Vector2.ZERO
	# sqrt spreads the points evenly over the disc; without it they bunch at the
	# centre and the cone is tighter than its number claims.
	var radius := deg_to_rad(cone_degrees) * sqrt(_unit(tick, 1))
	var angle := TAU * _unit(tick, 2)
	return Vector2(cos(angle), sin(angle)) * radius


## Keeps every intermediate value non-negative and inside 62 bits, so the mixing
## below is plain modular arithmetic with no reliance on how a shift treats a
## sign bit. The result is the same on every platform, which is the only
## property being asked of it.
const _MASK := 0x3FFFFFFFFFFFFFFF


func _unit(tick: int, salt: int) -> float:
	var x := (tick * 0x9E3779B1 + lane * 0x85EBCA77 + salt * 0xC2B2AE35) & _MASK
	x = ((x ^ (x >> 31)) * 0x27220A95) & _MASK
	x = ((x ^ (x >> 29)) * 0x165667B1) & _MASK
	x = (x ^ (x >> 32)) & _MASK
	return float(x & 0xFFFFFF) / 16777216.0


# --- The shot line ---

## Where a shot starts: the sight, carried by the mount's pose.
##
## Lean moves this and does not move [method direction_of]: a roll about the
## direction you are looking does not change where you are looking, but it does
## swing the sight down and in toward the tilt. So leaning changes where you
## shoot from, not where you shoot - which is what makes it cover rather than a
## penalty.
##
## [b][param sight] is passed in from M5 rather than read off the tuning.[/b]
## Where the sight sits is no longer one number: it depends on which seat the
## carrier is in and on whether it is standing in the stirrups to shoot over a
## second in front of it (see [method Rider.sight_offset_at]). The shooter and
## the host both derive it from the same two facts and hand it here, so there is
## still exactly one place a shot's origin is computed.
func origin_of(pose: Transform3D, sight: Vector3 = Vector3.INF) -> Vector3:
	return pose * (tuning.sight_offset if sight == Vector3.INF else sight)


## The direction a shot leaves on: the rider's aim, plus wherever sway has
## carried it, plus this shot's place in the cone.
func direction_of(heading_yaw: float, aim_yaw: float, aim_pitch: float, offset: Vector2) -> Vector3:
	var yaw := heading_yaw + aim_yaw + offset.x
	var pitch := aim_pitch + offset.y
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


## The complete shot line for a rider in a given state: everything above, in the
## one place both the shooter and the host call.
##
## [param tick] is the tick the trigger was pulled on, and is what makes the
## result reproducible: given the same rider state it returns the same line
## however many times it is asked, on whichever peer.
func line_for(heading: float, pose: Transform3D, tick: int,
		aim_yaw: float, aim_pitch: float, scope_time: float, speed: float,
		rider_tuning: RiderTuning, wounds: int = 0, graze_tick: int = -1,
		sight: Vector3 = Vector3.INF, mods: Gear.Mods = null, separation: float = 0.0) -> Array:
	var sway := sway_at(float(tick) / NetworkTime.tickrate,
		total_sway_scale(scope_time, speed, rider_tuning, tick, wounds, graze_tick, mods, separation))
	var cone := cone_deviation(tick, cone_deg(scope_time, mods))
	return [origin_of(pose, sight), direction_of(heading, aim_yaw, aim_pitch, sway + cone)]


## Everything that decides how much the aim is wandering, as one number.
##
## [b]One place, because three things read it.[/b] The sim derives the shot line
## from it, the camera sways the view by it, and the scope's ring is drawn from
## it. Three copies of this product would be three different accounts of how
## steady the rifle is, and the player would be able to tell.
##
## [param mods] and [param separation] are the carrier's gear (M22) and the pass being ridden, which
## Long glass reads: arguments, so a chair without gear is the product it always was.
func total_sway_scale(scope_time: float, speed: float, rider_tuning: RiderTuning,
		tick: int, wounds: int = 0, graze_tick: int = -1, mods: Gear.Mods = null,
		separation: float = 0.0) -> float:
	var scale := sway_scale(scope_time, mods) * speed_factor(speed, rider_tuning) \
		* tuning.condition_sway_scale(tick, wounds, graze_tick, mods.wound_sway if mods != null else 1.0)
	return scale * mods.sway_at(separation) if mods != null else scale
