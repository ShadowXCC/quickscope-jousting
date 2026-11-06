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

@export_group("Turnaround")
## How hard the turn hauls the horse to a stop, in m/s^2. Stronger than a
## player's own brake: the rider is not asking the horse, and the stop has to
## finish inside [member turn_spin_start_ms] from any speed the rider could
## have been carrying.
@export var turn_brake := 20.0
## When the 180 degree spin starts and how long it takes, in milliseconds from
## the start of the turn. The remainder of [member turn_ms] is the rider getting
## back under way on the new leg, with the throttle live again.
@export var turn_spin_start_ms := 1000.0
@export var turn_spin_ms := 1200.0
## How fast the horse is walked sideways across the tilt plane during the spin,
## in m/s.
##
## Riders swap sides at the turn (see [method RailsPath.side_for]), so the spin
## also has to carry the horse around the end of the barrier. This has to be
## quick enough to bring a rider in from the outer rail - 12 m - inside half a
## spin, which at 1200 ms is 600 ms, so anything above 20 m/s will do. The swap
## itself does not depend on it: [method Rider._advance_side] puts the lateral at
## exactly zero, so the rate decides how the crossing looks and not whether the
## position stays continuous.
@export var turn_cross_rate := 24.0

@export_group("Safety")
## Metres of lane that must remain ahead of a rider during the ride-out. Inside
## this, the turn is called early whether or not the pair have opened to the
## next pass separation.
##
## [b]This is what makes a draw unreachable.[/b] A rider pinned against the end
## of its rail cannot open the gap any further, so without it a pass whose
## riders drifted off centre could ride out forever and never turn.
@export var turn_lane_margin := 40.0


func round_start_ticks() -> int:
	return maxi(1, roundi(round_start_ms * 0.001 * NetworkTime.tickrate))


func turn_ticks() -> int:
	return maxi(1, roundi(turn_ms * 0.001 * NetworkTime.tickrate))


func round_end_ticks() -> int:
	return maxi(1, roundi(round_end_ms * 0.001 * NetworkTime.tickrate))


func phase_lead_ticks() -> int:
	return maxi(0, roundi(phase_lead_ms * 0.001 * NetworkTime.tickrate))


## Where the spin has got to [param elapsed] ticks into a turn, 0 to 1.
##
## Eased rather than linear so the horse does not snap into and out of the
## rotation, and a pure function of the elapsed ticks so every peer - and every
## resimulation of the same tick - derives the same heading.
func spin_progress(elapsed_ticks: int) -> float:
	var start := turn_spin_start_ms * 0.001 * NetworkTime.tickrate
	var span := maxf(1.0, turn_spin_ms * 0.001 * NetworkTime.tickrate)
	return smoothstep(0.0, 1.0, clampf((float(elapsed_ticks) - start) / span, 0.0, 1.0))


## Whether the horse is still being brought round at [param elapsed] ticks, and
## so is not under the rider's throttle.
func is_spinning(elapsed_ticks: int) -> bool:
	var progress := spin_progress(elapsed_ticks)
	return progress > 0.0 and progress < 1.0


## Whether the horse is still being hauled to a stop.
func is_braking(elapsed_ticks: int) -> bool:
	return float(elapsed_ticks) < turn_spin_start_ms * 0.001 * NetworkTime.tickrate
