extends Resource
class_name MatchRules
## The rules a match is played under, as opposed to how it feels to play.
##
## [ArenaLayout], [RiderTuning], [RifleTuning] and [RoundTuning] are all tuning:
## numbers that get moved until the game feels right, and which every player in
## a match necessarily shares. This is different in kind - it is a [b]choice[/b],
## made once per match, that changes what the match is. The host picks it and
## tells everyone, the way it picks the lane mapping.
##
## There is no lobby yet (M4), so for now the choice arrives on the command line
## and the default is what a match plays as if nobody says otherwise.
##
## [b]Why ammunition is a rule and not a tuning number.[/b] docs/DESIGN.md
## specifies one supply model - a distance-gated drip at 400 / 250 / 120 m with a
## cap of 3 - and that model makes the shrinking pass ladder bite: the closer the
## pass, the fewer thresholds it crosses, so the 140 m pass hands out one round
## where the 500 m pass hands out three. That is a strong rule, and whether
## unspent rounds survive the turnaround changes the whole shape of a round. It
## is not a number to settle by measurement, so it is offered as a choice rather
## than guessed at.

## How a rider is supplied with ammunition.
enum AmmoMode {
	## Every pass begins with the same number of rounds
	## ([member rounds_per_pass]) and no distance gating at all. The plainest
	## rule: the ammunition clock comes off the approach entirely, and a pass is
	## decided by the shooting rather than by the supply. The default, because it
	## is the rule that needs no explaining to someone riding their first pass.
	FIXED_PER_PASS,
	## docs/DESIGN.md's drip, with unspent rounds surviving the turnaround up to
	## the cap. Holding fire banks ammunition, which is the only way a short pass
	## late in a round has more than one round to spend.
	DRIP_CARRY,
	## The same drip, but the chamber is emptied at every turnaround. Strictly
	## escalating: by the 140 m pass everyone has exactly one round, and there is
	## no reason to hold fire.
	DRIP_STRICT,
}

const MODE_NAMES := {
	AmmoMode.FIXED_PER_PASS: "fixed per pass",
	AmmoMode.DRIP_CARRY: "drip, carries over",
	AmmoMode.DRIP_STRICT: "drip, lost at the turn",
}

## What the command line calls each mode. Also what a lobby dropdown will store.
const MODE_KEYS := {
	"fixed": AmmoMode.FIXED_PER_PASS,
	"carry": AmmoMode.DRIP_CARRY,
	"strict": AmmoMode.DRIP_STRICT,
}

@export var ammo_mode: AmmoMode = AmmoMode.FIXED_PER_PASS

## Rounds handed over at the start of each pass under
## [constant AmmoMode.FIXED_PER_PASS]. Capped by
## [member RifleTuning.ammo_cap] like everything else.
@export var rounds_per_pass := 3


static func of(mode: AmmoMode, rounds: int = 3) -> MatchRules:
	var rules := MatchRules.new()
	rules.ammo_mode = mode
	rules.rounds_per_pass = rounds
	return rules


## Parse a mode written as [code]--ammo=fixed[/code]. Returns -1 for anything
## unrecognised, so the caller can complain rather than silently play a rule
## nobody asked for.
static func mode_from_key(key: String) -> int:
	return int(MODE_KEYS.get(key.strip_edges().to_lower(), -1))


static func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "?")


func describe() -> String:
	if ammo_mode == AmmoMode.FIXED_PER_PASS:
		return "ammo: %s (%d)" % [mode_name(ammo_mode), rounds_per_pass]
	return "ammo: %s" % mode_name(ammo_mode)


## Whether rounds are earned by closing, as opposed to handed out at the start of
## a pass. Only the host can answer a threshold, because only the host knows both
## riders' authoritative positions - so this decides whether there is anything
## for it to broadcast during a pass.
func drips() -> bool:
	return ammo_mode != AmmoMode.FIXED_PER_PASS


## What a rider is given as a pass begins, and whether it replaces what the rider
## was already holding.
##
## [b]A pure function of the rules and the pass, which is why it needs no
## message.[/b] The tick a pass begins on is already agreed - it is a CHARGE
## entry on the round timeline - so every peer applies this for itself at that
## tick and arrives at the same count. Only the drip's thresholds depend on where
## the riders actually are, and those are the only awards the host broadcasts.
##
## Returns [code][rounds, replace][/code].
func pass_start_supply(_pass_index: int) -> Array:
	match ammo_mode:
		AmmoMode.FIXED_PER_PASS:
			# Replaces, because "every pass starts with three" is the rule. Were
			# it to add, holding fire would bank rounds and this would be the
			# carrying drip with extra steps.
			return [rounds_per_pass, true]
		AmmoMode.DRIP_STRICT:
			return [0, true]
		_:
			# Carries: the pass start takes nothing away and gives nothing, and
			# the thresholds do all the work.
			return [0, false]


func to_dict() -> Dictionary:
	return {"ammo": int(ammo_mode), "rounds": rounds_per_pass}


static func from_dict(d: Dictionary) -> MatchRules:
	var mode := int(d.get("ammo", AmmoMode.FIXED_PER_PASS))
	if not MODE_NAMES.has(mode):
		push_warning("[rules] unknown ammo mode %d, playing the default" % mode)
		mode = AmmoMode.FIXED_PER_PASS
	return MatchRules.of(mode as AmmoMode, int(d.get("rounds", 3)))
