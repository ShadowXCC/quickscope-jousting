extends RefCounted
class_name Damage
## What a hit does, and what being hit costs afterwards.
##
## docs/DESIGN.md's damage table, as logic: a head shot kills, a torso shot
## wounds and the second wound kills, a limb grazes, the horse's body blocks the
## shot and is degraded by it, and the second's shield blocks exactly one round
## (M5). Everything here is a pure function of a zone and a rider's condition,
## so the whole table is a unit test rather than something to be discovered in a
## playtest.
##
## [b]The host decides, everyone applies.[/b] Whether a torso shot wounds or
## kills depends on what the rider was already carrying, so the outcome is
## worked out once by the host and carried in the resolved shot that every peer
## already receives. Peers apply the outcome they are told rather than deriving
## it, which is the difference between two peers agreeing and two peers
## happening to agree.
##
## [b]Effects are read off tick-stamped events, never off a timer.[/b] A wound
## is remembered as the tick it landed on, so "how wounded was this rider at
## tick N" has one answer however many times a resimulation asks it, and a graze
## that spikes the scope and fades does so identically on every peer.

const OUTCOME_NONE := 0
## The horse took it. The rider is untouched and the horse is slower for it.
const OUTCOME_HORSE := 1
## A limb: a spike of scope sway and nothing more.
const OUTCOME_GRAZE := 2
## A torso hit on an unwounded rider.
const OUTCOME_WOUND := 3
## A head shot, or a torso hit on a rider already wounded.
const OUTCOME_KILL := 4
## The second's shield ate it and is gone for the round (M5).
const OUTCOME_SHIELD := 5

const OUTCOME_NAMES := {
	OUTCOME_NONE: "none", OUTCOME_HORSE: "horse", OUTCOME_GRAZE: "graze",
	OUTCOME_WOUND: "wound", OUTCOME_KILL: "kill", OUTCOME_SHIELD: "shield",
}


## What a hit in [param zone] does to a rider already carrying [param wounds].
##
## [param alive] is checked because a round fired at a rider who is already
## down resolves perfectly well and must change nothing: the round is over and
## the scoreboard is not a function of how many times a body was hit.
static func outcome(zone: int, wounds: int, alive: bool) -> int:
	if not alive:
		return OUTCOME_NONE
	match zone:
		Hitboxes.ZONE_HEAD:
			return OUTCOME_KILL
		Hitboxes.ZONE_TORSO:
			return OUTCOME_KILL if wounds >= 1 else OUTCOME_WOUND
		Hitboxes.ZONE_LIMB:
			return OUTCOME_GRAZE
		Hitboxes.ZONE_HORSE:
			return OUTCOME_HORSE
		Hitboxes.ZONE_SHIELD:
			return OUTCOME_SHIELD
	return OUTCOME_NONE


static func outcome_name(result: int) -> String:
	return OUTCOME_NAMES.get(result, "?")


## Whether an outcome ends the round.
static func is_lethal(result: int) -> bool:
	return result == OUTCOME_KILL


## How many of [param ticks] are at or before [param tick]: the count of events
## that had happened by then.
##
## The whole of why wounds are stored as ticks. The host may resolve a shot
## several ticks after a client fired it, and the sway and the bolt that shot
## was fired with are read off the condition at the fire tick - not off the
## condition now.
static func count_by(ticks: PackedInt32Array, tick: int) -> int:
	var count := 0
	for at: int in ticks:
		if at <= tick:
			count += 1
	return count
