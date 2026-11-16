extends RefCounted
class_name RoadPurse
## The Long Road's crowns as arithmetic (M22, docs/DESIGN.md "The purse"): what a joust pays, what a
## life and a lifted curse cost, what the den may take, and the multipliers kits, curses and trinkets
## put on it all.
##
## [b]Decided at Start M22: about a piece of gear a town.[/b] Some 250 crowns by the first town, gear
## at 150-250, items 40-120, a life at the inn 120 and a Pardon 300. These are the numbers to move
## when pilot runs say a road is too rich or too poor; [RoadGoods] holds the prices.

## Crowns for a win, by the opponent's tier (Page .. Champion), before the stop's kind.
const TIER: Array[int] = [20, 30, 40, 55, 75, 100]
const SKIRMISH := 0.6
const OFFER := 1.5
const BOSS := 2.0
const GATE := 60
const RIVAL := 40
const CAPITAL := 300
## Style, to whoever fired (decided at planning): a headshot, a no-scope, a quickscope, a long kill.
const STYLE := {"headshots": 5, "noscopes": 10, "quickscopes": 4, "long": 5}
## A win without a round lost.
const CLEAN := 15
## A couch second earns an assist share for spotting and for the plate (decided at planning): this
## much of each kill's style their primary scores while they are up, and this for a shot their plate
## stops.
const ASSIST := 0.25
const PLATE := 10

## What a run sets off with (Plain).
const START := 40
## A life at an inn, and lifting a curse there; both rise with the stretch, as prices do.
const INN_LIFE := 120
const INN_LIFT := 80
## A shrine's offering.
const OFFERING := 30

## The den (decided at planning: "stakes are capped, and the house keeps a small edge"): the least and
## the most a stake may be on stretch s, and how many plays a visit.
const STAKE_MIN := 5
const STAKE_BASE := 25
const STAKE_STEP := 15
const STAKE_TOP := 150
const PLAYS := 3


## What a won joust pays at [param stop] (kind and tier), before any multiplier.
static func for_win(stop: Road.Stop) -> int:
	var base := float(TIER[clampi(stop.rank, 0, TIER.size() - 1)])
	match stop.kind:
		Road.SKIRMISH:
			base *= SKIRMISH
		Road.OFFER:
			base *= OFFER
		Road.GATE:
			base = base * BOSS + GATE
		Road.RIVAL:
			base = base * BOSS + RIVAL
		Road.CAPITAL:
			base = base * BOSS + CAPITAL
	return roundi(base)


## A kill's style, as crowns: [param style] counts by kind ([constant STYLE]'s keys).
static func for_style(style: Dictionary) -> int:
	var total := 0
	for k: String in STYLE:
		total += int(style.get(k, 0)) * int(STYLE[k])
	return total


## One joust's winnings at stretch [param s]'s centre: the stake a couch player arriving mid-run
## brings (decided at planning: "about one joust's winnings").
static func one_joust(road: Road, s: int) -> int:
	var band := road.band_of(s)
	return TIER[clampi(roundi(float(band[2])), 0, TIER.size() - 1)]


static func inflate(base: int, s: int) -> int:
	return maxi(5, roundi(float(base) * (1.0 + RoadGoods.INFLATION * float(clampi(s, 0, 12))) / 5.0) * 5)


static func stake_cap(s: int) -> int:
	return mini(STAKE_TOP, STAKE_BASE + STAKE_STEP * maxi(0, s))
