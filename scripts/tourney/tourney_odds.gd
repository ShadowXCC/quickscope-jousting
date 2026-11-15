extends RefCounted
class_name TourneyOdds
## How the bots' own matches go (M20): rolled, not ridden (decided at planning), on tier odds
## nudged by style matchups, to plausible scores.
##
## [b]Lively[/b] (decided at Start M20): a tier apart the favourite wins 70% of the time, two apart
## 85%, three or more 95%. A style that beats the other's is worth 8 points either way round:
## Rusher beats Marksman beats Weaver beats Ambusher beats Rusher. A tier is still a set of human
## limits for a bot that rides (M7); this is only what a tier is worth on paper, for the matches
## nobody watches.
##
## [b]The score comes from the rounds, not the other way round.[/b] A match is rolled round by
## round with the one per-round chance that makes the match chance come out right for its length,
## so a 2-1 is likelier between near equals and a 2-0 between a Page and a Champion, and the
## favourite wins exactly as often as the table says (tools/tourney_check.sh rolls 10,000).

## Match win chance for the favourite by tier gap, in percent.
const BY_GAP := {0: 50.0, 1: 70.0, 2: 85.0}
const FAR_GAP := 95.0
## Points a style is worth against the one it beats.
const STYLE_EDGE := 8.0
## The cycle: each beats the next.
const BEATS := {BotStyle.Style.RUSHER: BotStyle.Style.MARKSMAN,
	BotStyle.Style.MARKSMAN: BotStyle.Style.WEAVER,
	BotStyle.Style.WEAVER: BotStyle.Style.AMBUSHER,
	BotStyle.Style.AMBUSHER: BotStyle.Style.RUSHER}
## Never certain: a Page can always get lucky.
const FLOOR := 3.0
## An upset is a win the winner had less than this chance of.
const UPSET_BELOW := 0.34
## What a person counts as when the crowd and the stamp decide who the underdog was: the middle of
## the ladder (decided at Start M20, as a default). People are never rolled.
const PERSON_RANK := 2


## Chance, 0 to 1, that an entrant of rank [param a] and style [param a_style] beats one of rank
## [param b] and style [param b_style]. Ranks are places on [constant BotDifficulty.ORDER].
static func chance(a: int, a_style: int, b: int, b_style: int) -> float:
	var gap := absi(a - b)
	var fav := float(BY_GAP.get(gap, FAR_GAP))
	var pct := fav if a > b else (100.0 - fav if a < b else 50.0)
	if BEATS.get(a_style, -1) == b_style:
		pct += STYLE_EDGE
	elif BEATS.get(b_style, -1) == a_style:
		pct -= STYLE_EDGE
	return clampf(pct, FLOOR, 100.0 - FLOOR) / 100.0


## The per-round chance that makes a first-to-[param wins] match come out at [param match_chance].
static func round_chance(match_chance: float, wins: int) -> float:
	var lo := 0.0
	var hi := 1.0
	for i in 40:
		var mid := (lo + hi) * 0.5
		if match_of(mid, wins) < match_chance:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5


## Chance of taking a first-to-[param wins] match, winning each round with [param q].
static func match_of(q: float, wins: int) -> float:
	var total := 0.0
	for k in wins:
		total += _choose(wins - 1 + k, k) * pow(q, wins) * pow(1.0 - q, k)
	return total


static func _choose(n: int, k: int) -> float:
	var out := 1.0
	for i in k:
		out = out * float(n - i) / float(i + 1)
	return out


## Roll a match: [code]{"winner": 0 or 1, "score": [a, b], "chance": a's chance}[/code].
static func roll(a: int, a_style: int, b: int, b_style: int, wins: int,
		rng: RandomNumberGenerator) -> Dictionary:
	var p := chance(a, a_style, b, b_style)
	var q := round_chance(p, wins)
	var score := [0, 0]
	while score[0] < wins and score[1] < wins:
		if rng.randf() < q:
			score[0] += 1
		else:
			score[1] += 1
	return {"winner": 0 if score[0] >= wins else 1, "score": score, "chance": p}


## Whether a win by rank [param winner] over rank [param loser] (styles aside) was an upset.
static func is_upset(winner: int, winner_style: int, loser: int, loser_style: int) -> bool:
	return chance(winner, winner_style, loser, loser_style) < UPSET_BELOW
