extends RefCounted
class_name AmmoEconomy
## Distance-gated chambering: when a closing rider is handed its next round.
##
## docs/DESIGN.md's ammo rule is a drip rather than a magazine. A rider carries
## at most a full chamber ([method MatchSim.chamber_size], five) and earns one each
## time the gap to the opponent first falls through one of
## [member RifleTuning.chamber_thresholds_m] - 450, 350, 250, 180 and 120 m since
## v0.20.2 (it was 400, 250 and 120) - once per pass. Nothing is handed out on
## the way back out, which is what makes a round
## held through the crossing worth something: it is the only round there is
## until the next charge.
##
## [b]The drip is one of three supply rules, not the only one.[/b] Which rule a
## match plays under is a [MatchRules] choice made by the host; this is the half
## of it that depends on where the riders are, so under
## [constant MatchRules.AmmoMode.FIXED_PER_PASS] there is nothing here to do and
## [method take] always answers zero. Whether unspent rounds survive a
## turnaround is decided at the pass start by
## [method MatchRules.pass_start_supply], not here.
##
## [b]Driven by the gap falling, not by where a rider is.[/b] A threshold is
## taken when the pass's closest approach so far passes it, so the whole state
## is one number per pass - and asking twice about the same tick, as a
## resimulation does, cannot award a second round.
##
## [b]Host-side.[/b] Chambering is a decision about the pair, and only the host
## knows both riders' authoritative positions. Each award is broadcast as its
## own tick-stamped message and applied identically everywhere, the way
## [MatchSim] broadcasts a resolved shot - so no per-tick ammo count has to
## cross the wire and no peer has to guess.

## Closest the pair have come on this pass, which starts at the gap the pass
## began with. See [method begin_pass].
var pass_closest := INF

## Thresholds, descending. Set from [member RifleTuning.chamber_thresholds_m].
var thresholds: PackedFloat32Array = PackedFloat32Array()

## The match's supply rule. Never null: a fresh [MatchRules] is the default
## match, so an economy built without one behaves like an unconfigured host
## rather than crashing.
var rules: MatchRules = MatchRules.new()


static func with_thresholds(p_thresholds: PackedFloat32Array,
		p_rules: MatchRules = null) -> AmmoEconomy:
	var economy := AmmoEconomy.new()
	economy.thresholds = p_thresholds
	if p_rules != null:
		economy.rules = p_rules
	return economy


## Start a pass with the pair [param gap] metres apart. docs/DESIGN.md calls
## this RE-ARM and puts it after the turnaround.
##
## Only the thresholds are re-armed here. What a rider is holding as the pass
## begins is [method MatchRules.pass_start_supply]'s business, because that part
## is the same on every peer and so needs no host to decide it.
##
## [b]A pass only earns the thresholds it closes through.[/b] Opening at the gap
## rather than at infinity is what makes that true: a pass that starts at 140 m
## has already missed the four marks above it and gets one round, where a pass
## from 500 m gets five. That is the escalation docs/DESIGN.md's shrinking
## ladder is for - the closer the pass, the less ammunition it hands out - and
## it is why unspent rounds carry over rather than being cleared here: ammunition
## saved on a long pass is the only ammunition a short one will have.
func begin_pass(gap: float) -> void:
	pass_closest = maxf(0.0, gap)


## How many thresholds a gap of [param gap] metres has fallen through.
func crossed(gap: float) -> int:
	var count := 0
	for threshold: float in thresholds:
		if gap <= threshold:
			count += 1
	return count


## How many rounds this gap earns, and remember it.
##
## Returns 0 for a gap that is no closer than the pass has already been, which
## is every tick of a ride-out and every resimulated tick of a charge.
func take(gap: float) -> int:
	if not rules.drips():
		return 0
	if gap >= pass_closest:
		return 0
	var earned := crossed(gap) - crossed(pass_closest)
	pass_closest = gap
	return maxi(0, earned)


## What a rider would be holding after [param rounds] awards, given what it
## holds now. The cap bites at award time, so rounds earned while full are lost
## rather than banked.
static func capped(ammo: int, rounds: int, cap: int) -> int:
	return mini(cap, ammo + rounds) if rounds > 0 else mini(ammo, cap)
