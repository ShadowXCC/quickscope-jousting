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
## The Long Road's gear turning a hit (M22, docs/DESIGN.md "a perk that changes a hit's outcome"):
## outcomes of their own rather than a graze or a wound with a note, so every peer applies the same
## change to the same guard and a killcam or a migration's snapshot carries it as it carries a wound.
## A headshot the Great helm turned: a wound, and the helm is gone.
const OUTCOME_HELM := 6
## A torso hit the Breastplate turned (once a joust): a graze.
const OUTCOME_BREASTPLATE := 7
## A torso hit Heavy plate turned (once a round): a graze.
const OUTCOME_HEAVY := 8
## A killing hit Iron will held (once a joust, a boss's): a wound.
const OUTCOME_IRON_WILL := 9

const OUTCOME_NAMES := {
	OUTCOME_NONE: "none", OUTCOME_HORSE: "horse", OUTCOME_GRAZE: "graze",
	OUTCOME_WOUND: "wound", OUTCOME_KILL: "kill", OUTCOME_SHIELD: "shield",
	OUTCOME_HELM: "helm", OUTCOME_BREASTPLATE: "breastplate", OUTCOME_HEAVY: "heavy plate",
	OUTCOME_IRON_WILL: "iron will",
}

## What a rider's gear still has to give at the moment a hit lands (M22): each guard true while it
## can still turn one. Built by the sim from the rider's mods and its once-a-joust ticks.
class Guard extends RefCounted:
	var helm := false
	var breastplate := false
	var heavy := false
	var iron_will := false
	var glass := false

	func any() -> bool:
		return helm or breastplate or heavy or iron_will or glass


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


## [method outcome], with what the rider's gear still has to give (M22). The order is the decision:
## the helm turns a headshot first; on the torso the Breastplate, then Heavy plate, take the hit as a
## graze before Glass cannon can make it lethal; and Iron will holds whatever would still kill.
static func outcome_with(zone: int, wounds: int, alive: bool, guard: Guard) -> int:
	if guard == null or not guard.any():
		return outcome(zone, wounds, alive)
	if not alive:
		return OUTCOME_NONE
	var result := outcome(zone, wounds, alive)
	match zone:
		Hitboxes.ZONE_HEAD:
			if guard.helm:
				return OUTCOME_HELM
		Hitboxes.ZONE_TORSO:
			if guard.breastplate:
				return OUTCOME_BREASTPLATE
			if guard.heavy:
				return OUTCOME_HEAVY
			if guard.glass:
				result = OUTCOME_KILL
	if result == OUTCOME_KILL and guard.iron_will:
		return OUTCOME_IRON_WILL
	return result


## Whether an outcome hurt the rider the way a wound does: a wound, or one of the gear's that ends as
## one (M22).
static func is_wound(result: int) -> bool:
	return result == OUTCOME_WOUND or result == OUTCOME_HELM or result == OUTCOME_IRON_WILL


## Whether an outcome was a graze, the gear's included.
static func is_graze(result: int) -> bool:
	return result == OUTCOME_GRAZE or result == OUTCOME_BREASTPLATE or result == OUTCOME_HEAVY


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
