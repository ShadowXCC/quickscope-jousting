extends Node
class_name RiderInput
## A rider's input, on a node of its own.
##
## [b]This node exists because state and input must have different owners.[/b]
##
## netfox resolves where to send a peer's input with
## [code]root.get_multiplayer_authority()[/code] - the owner of the node holding
## the [b]state[/b] - and then skips the send entirely if that owner is itself:
##
##     var state_owning_peer := root.get_multiplayer_authority()
##     elif state_owning_peer != multiplayer.get_unique_id():
##         _submit_input.rpc_id(state_owning_peer, input_tick, input_data)
##
## So with state and input on the same node, a client that owns its rider owns
## the state too, concludes that it is its own authority, and never sends its
## input anywhere. The host then simulates that rider with no input at all. That
## is measurable: the host integrated its client's rider at a flat gallop for a
## whole run, ending at exactly 303.0000 m - zero input, to four decimals -
## while the client rode a completely different line locally.
##
## Splitting them is what netfox's model actually asks for and what a
## server-authoritative game needs: the [Rider], which carries the state, stays
## owned by the host for its whole life, and this node is handed to whichever
## peer is riding. Authority here means "may fill this in", which is exactly
## what input ownership should mean.
##
## The M0 spike did not catch this. It drove each rider from the peer that owned
## it with the same deterministic pattern on both sides, so the two processes
## agreed on position whether or not any input ever crossed the wire. The M1
## ride check drives the two riders out of phase for that reason.

## Throttle, -1 full brake to +1 full sprint.
var throttle := 0.0
## Weave, -1 toward the tilt to +1 away from it.
var strafe := 0.0
## Lean, -1 to +1, positive toward the tilt.
var lean := 0.0
## Absolute aim relative to the lane heading, radians. Absolute rather than a
## delta because aim is the player's input after client-side magnetism has been
## applied to it (docs/DESIGN.md, "Rifle & quickscoping").
var aim_yaw := 0.0
var aim_pitch := 0.0
## Whether the scope is up. Held, not a press: [member Rider.scope_time] counts
## how long it has been true, and the accuracy curve is read off that.
var scope := false

## [b]Pulling the trigger is not in here, on purpose.[/b]
##
## Everything above is continuous, which is what makes it safe to send
## unreliably: a lost packet is covered by netfox's redundancy, and failing
## that, by carrying the last value forward - hold the scope and the host
## eventually agrees you are holding it. A shot is the opposite. It happens on
## exactly one tick, it must not be lost, it must not arrive twice, and it has a
## side effect the simulation cannot take back, so it cannot be resimulated the
## way rollback resimulates everything here.
##
## So a shot travels as its own reliable message carrying the tick it was fired
## on, and the tick is what makes it idempotent - see [MatchSim]'s shot path and
## [method Rifle.note_shot].
const PROPERTIES := ["throttle", "strafe", "lean", "aim_yaw", "aim_pitch", "scope"]


func clear() -> void:
	throttle = 0.0
	strafe = 0.0
	lean = 0.0
	aim_yaw = 0.0
	aim_pitch = 0.0
	scope = false
