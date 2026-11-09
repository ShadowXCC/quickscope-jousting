extends Resource
class_name RoundTuning
## The shape of a round, as data: how long each phase lasts and how the
## turnaround is driven.
##
## A fourth tuning resource alongside [ArenaLayout], [RiderTuning] and
## [RifleTuning], added in M3 for the same reason [RifleTuning] was added in M2:
## docs/DESIGN.md puts every tunable in an exported resource, and the round's
## timings are neither arena geometry nor riding feel. The pass ladder itself
## stays in [ArenaLayout] with the rest of the lane's dimensions.

@export_group("Phases")
## How long riders stand on the line before the charge, in milliseconds.
##
## Also the lead the host gets on naming the first charge tick, so it has to
## outlast one reliable round trip on a bad link or a client would learn about
## the start only after it had happened. 500 ms is 30 ticks at 60 Hz, which is
## what M1 used for exactly this.
@export var round_start_ms := 500.0

## The scripted turnaround, in milliseconds. docs/DESIGN.md says ~3 s, and that
## the aim stays live throughout - which is what makes it the most dangerous
## part of a pass rather than a pause in one.
@export var turn_ms := 3000.0

## How long the arena holds after a kill before the next round forms, in
## milliseconds. M4's killcam goes here.
@export var round_end_ms := 3000.0

## How far ahead the host schedules a phase it has just decided on, in
## milliseconds.
##
## [b]A transition is named for a future tick, never for now.[/b] Riders derive
## the phase from one agreed timeline, so a client that hears about the turn
## late would otherwise keep galloping for however long the message took and
## then be snapped back. A lead longer than the one-way delay hides that
## entirely; the cost is that the turn happens a few metres past the separation
## that triggered it, which is why the pass ladder is a target rather than a
## promise.
@export var phase_lead_ms := 200.0

## How long the pair are held on the line after a host migration, before the
## pass is re-ridden (M9), in milliseconds.
##
## [b]Sized by the rewind window, not by how long the handover takes.[/b] A
## migrated host inherits an empty [HitboxHistory] for every mount but the one
## it was riding - the old host's samples died with it - so a shot taken in the
## first moments after a takeover would be resolved against a past the new host
## cannot account for. The reform is deliberately longer than
## [member RifleTuning.rewind_window_ms] so the history has refilled past the
## deepest legal rewind before anybody can pull a trigger, and it is also what
## gives a survivor dialling in time to arrive before the charge.
@export var reform_ms := 1500.0

@export_group("Turnaround")
## The turnaround, in four movements. The first two take a fixed time, the third
## takes however long it has to, and the fourth is the hand-back.
##
## [b]Why it is not one fixed length.[/b] A turn has to leave both riders on the
## next pass's start line whatever they did with the pass before it, and how far
## that is depends on how they rode. Hauling a horse up and spinning it round
## takes the same time every turn; cantering back into position does not. So the
## host measures the haul when it schedules the turn ([method turn_ticks_for])
## and puts both ticks on the timeline, and every peer reads the same duration
## off the same two entries.
##
## The order is what keeps a horse away from the barrier: the lists are
## withdrawn while the horse is being hauled up, so by the time it is walked
## across the arena's middle there is nothing standing to walk through.
## [br]1. [b]Hauled up[/b] - [member turn_brake_ms].
## [br]2. [b]Spun[/b] 180 degrees and walked across - [member turn_spin_ms],
##    with the side swapped at its midpoint.
## [br]3. [b]Brought to the line[/b] - as long as the haul needs.
## [br]4. [b]Handed back[/b] - [member turn_settle_ms], which is also when the
##    lists go back down at the next pass's length.
@export var turn_brake_ms := 600.0
@export var turn_spin_ms := 1200.0
@export var turn_settle_ms := 500.0

## How hard the turn hauls the horse to a stop, in m/s^2. Stronger than a
## player's own brake: the rider is not asking the horse, and the stop has to
## finish inside [member turn_brake_ms] from any speed it could have carried.
@export var turn_brake := 24.0

## How fast the horse is walked sideways across the barrier's line during the
## spin, in m/s.
##
## Has to bring a rider in from the outer rail - 12 m - inside half a spin. The
## swap itself does not depend on it: [method Rider._advance_side] puts the
## lateral at exactly zero, so this decides how the crossing looks and not
## whether the position stays continuous.
@export var turn_cross_rate := 30.0

## How fast the horse is brought along the rail to the next pass's start line,
## in m/s.
##
## [b]A floor, not a limit.[/b] It is what sets how long a turnaround takes, and
## 12 m/s is a canter rather than a gallop. Where the haul is longer than
## [member turn_max_ms] allows, the horse covers it faster rather than failing to
## arrive - an even start is the point of the phase, so arrival is not optional.
@export var turn_haul_speed := 12.0

## The shortest and longest a turnaround may last, in milliseconds.
##
## The floor keeps a turn with nothing to haul from being a snap. The ceiling is
## set high enough that an ordinary turn never reaches it: the longest haul the
## ladder and the ride-out cap can produce is about 106 m, which at
## [member turn_haul_speed] is nine seconds of cantering plus the brake, the
## spin and the settle. Below that the horse would have to hurry past a gallop
## to arrive, and arriving is not optional - see [method Rider._advance_haul].
## The ceiling is still here so that a freak ride-out cannot turn into a
## half-minute interlude; it just should not be what shapes a normal turn.
@export var turn_min_ms := 3000.0
@export var turn_max_ms := 15000.0

## When the lists are fully withdrawn, in milliseconds from the start of the
## turn. Has to be before the spin starts, or a horse crosses a standing
## barrier.
@export var barrier_clear_ms := 300.0

@export_group("The handoff (M5)")
## How long after a primary's death the survivor takes to clamber into the
## saddle, in milliseconds.
##
## [b]A netcode number dressed as an animation.[/b] The reseat moves a rider's
## hitboxes, and a client learns of a death half a round trip after it happened -
## so a seat that moved [i]on[/i] the death tick would be a pose the shooter and
## the host disagree about for as long as that message was in flight, which is
## precisely the divergence M2's done-when keeps at zero. 500 ms is twice the
## 250 ms round trip at the top of the design's sweep, so by the time the seat
## moves every peer knows why it moved. See [method Mount.reseated_at].
@export var reseat_ms := 500.0

@export_group("Safety")
## Metres of lane that must remain ahead of a rider during the ride-out. Inside
## this, the turn is called early whether or not the riders are clear of the
## barrier.
##
## [b]This is what makes a draw unreachable.[/b] A rider pinned against the end
## of its rail cannot ride any further, so without it a pass whose riders
## drifted off centre could ride out forever.
@export var turn_lane_margin := 40.0


func _ticks(ms: float) -> int:
	return maxi(0, roundi(ms * 0.001 * NetworkTime.tickrate))


func round_start_ticks() -> int:
	return maxi(1, _ticks(round_start_ms))


func round_end_ticks() -> int:
	return maxi(1, _ticks(round_end_ms))


func phase_lead_ticks() -> int:
	return _ticks(phase_lead_ms)


## The hold on the line after a migration, in ticks. See [member reform_ms].
func reform_ticks() -> int:
	return maxi(1, _ticks(reform_ms))


## The handoff delay in ticks. See [member reseat_ms].
func reseat_ticks() -> int:
	return _ticks(reseat_ms)


func brake_ticks() -> int:
	return maxi(1, _ticks(turn_brake_ms))


func spin_ticks() -> int:
	return maxi(1, _ticks(turn_spin_ms))


func settle_ticks() -> int:
	return maxi(1, _ticks(turn_settle_ms))


## When the haul begins, in ticks from the start of the turn: once the horse has
## been hauled up and spun across.
func haul_from_ticks() -> int:
	return brake_ticks() + spin_ticks()


func barrier_clear_ticks() -> int:
	return _ticks(barrier_clear_ms)


## How long a turnaround should last to bring a rider [param haul_m] metres
## along the rail at a believable pace, in ticks.
##
## Host-side, called once when the turn is scheduled; the answer then lives on
## the timeline as the gap between the TURN entry and the CHARGE after it, so
## every peer reads the same duration without being told it separately.
func turn_ticks_for(haul_m: float) -> int:
	var haul := _ticks(1000.0 * maxf(0.0, haul_m) / maxf(0.1, turn_haul_speed))
	var whole := haul_from_ticks() + haul + settle_ticks()
	return clampi(whole, maxi(1, _ticks(turn_min_ms)), maxi(1, _ticks(turn_max_ms)))


## Whether the horse is still being hauled to a stop.
func is_braking(elapsed: int) -> bool:
	return elapsed < brake_ticks()


## Whether the horse is being brought along the rail to the next pass's line.
func is_hauling(elapsed: int) -> bool:
	return elapsed >= haul_from_ticks()


## Ticks left for a run along the rail to finish in, given how long this turn
## lasts and whether the horse has wheeled round yet.
##
## [b]The two runs have different budgets, and conflating them was a bug.[/b] A
## rider short of the line runs out to it [i]before[/i] the horse is hauled up
## and wheeled, so the brake and the spin still have to fit afterwards. One that
## overshot runs in [i]after[/i] wheeling, with only the settle left to come.
## Either way the rider has to be on the line before the lists go back down
## around it, so the settle is excluded from both.
func run_ticks_left(elapsed: int, span: int, wheeled: bool) -> int:
	var after := settle_ticks() if wheeled else settle_ticks() + haul_from_ticks()
	return maxi(1, (span - after) - elapsed)
