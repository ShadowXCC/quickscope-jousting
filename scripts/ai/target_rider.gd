extends Node
class_name TargetRider
## A rider that rides and never fires: something to quickscope at.
##
## [b]Not a bot, and not pretending to be.[/b] It exists because the snap window
## has to be tuned on a mouse and on a controller in the same sitting
## (docs/DESIGN.md, "Notable Risks"), and doing that by running a host and a
## client on one machine means riding both sides at once. So this fills the
## other lane with a moving target and nothing more: no scope, no trigger, no
## decisions.
##
## It is the seed of M7's [code]bot_rider.gd[/code] rather than a throwaway,
## because of where it sits. It writes the same [RiderInput] a player would, on
## a lane claimed through the same mapping, with the same authority rules - so
## the simulation, the charge and the shot path cannot tell the difference, which
## is what docs/DESIGN.md means by practice never being a separate code path.
## M7 replaces what this decides, not where it plugs in.
##
## Host-side only: it is the host that fills in input for an unclaimed or
## bot-claimed lane.

## Metres from the tilt the target weaves between.
@export var weave_near := 1.4
@export var weave_far := 6.0
## Seconds for one full weave across and back. Slow enough to be led, fast
## enough that a held scope cannot simply park on it.
@export var weave_period := 5.5
## Seconds for one throttle cycle, so range closes at a changing rate and the
## target cannot be ranged once and forgotten.
@export var throttle_period := 7.0

var rider: Rider


func setup(p_rider: Rider) -> void:
	rider = p_rider


func _ready() -> void:
	NetworkTime.before_tick_loop.connect(_drive)


func _exit_tree() -> void:
	if NetworkTime.before_tick_loop.is_connected(_drive):
		NetworkTime.before_tick_loop.disconnect(_drive)


## Deterministic in the tick, so a practice run is repeatable: a snap window
## that works twice is a snap window, and one that works once was luck.
func _drive() -> void:
	if rider == null or not rider.input.is_multiplayer_authority():
		return
	var seconds := float(NetworkTime.tick) / NetworkTime.tickrate

	# Weave toward whichever side of the lane it is not on, steered rather than
	# commanded, so the rider's own acceleration limits still shape the motion.
	var wanted := lerpf(weave_near, weave_far, 0.5 + 0.5 * sin(TAU * seconds / weave_period))
	rider.input.strafe = clampf((wanted - rider.lateral) * 0.8, -1.0, 1.0)

	rider.input.throttle = 0.6 * sin(TAU * seconds / throttle_period)
	# Leans into the tilt on the near half of the weave, which is the behaviour
	# worth practising against: it puts the horse between the shot and the rider.
	rider.input.lean = clampf((weave_far - wanted) / maxf(0.001, weave_far - weave_near), 0.0, 1.0)
	rider.input.scope = false
