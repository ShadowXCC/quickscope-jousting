extends Node3D
class_name SpikeRider
## M0 spike rider. Deliberately trivial: a one-axis slide driven by an input
## property, so netfox's input recording, state replication, prediction and
## resimulation are all exercised without any game logic in the way.

const SPEED := 10.0

## Input property, owned by whichever peer has authority over this node.
var in_throttle: float = 0.0

## How many ticks netfox has resimulated on this node (is_fresh == false).
var resim_ticks: int = 0

## How many ticks have been simulated at all.
var sim_ticks: int = 0

## Absolute distance travelled. Unlike position this cannot cancel itself out,
## so it is the honest "did this node simulate at all" signal.
var travel: float = 0.0


func _rollback_tick(delta: float, _tick: int, is_fresh: bool) -> void:
	sim_ticks += 1
	if not is_fresh:
		resim_ticks += 1
	var move := in_throttle * SPEED * delta
	position.x += move
	travel += absf(move)


## Deterministic input pattern, so both peers can agree on what should have
## happened. Reverses every 15 ticks to force prediction misses, but drifts net
## positive so the final position is a signal rather than a round trip to zero.
func drive_input(tick: int, sign_bias: float) -> void:
	in_throttle = sign_bias * (1.0 if (tick / 15) % 2 == 0 else -0.25)
