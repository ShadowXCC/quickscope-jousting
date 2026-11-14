extends RefCounted
class_name WorldPick
## What world a match is ridden in (M17): a seed, a landscape, a terrain, a weather and an hour.
##
## [b]The roll, not the rule.[/b] [MatchRules] carries what the host asked for - a landscape or
## Random - and the host resolves that into one of these when a match begins
## ([method MatchSim.begin], [method MatchSim.restart_match]). It travels beside the rules on the
## same cadence, so a late joiner is told it for free and a migration successor keeps its last
## copy, as it keeps the rules.
##
## [b]Data, and no rendering[/b] (docs/DESIGN.md, "The architecture"): everything under
## [code]scripts/world/[/code] is numbers, so the endless mode can build a world without a match
## and a headless peer can hash one without a window.
##
## [b]Cosmetic, end to end.[/b] Nothing in the simulation reads any of this. The flat field a shot
## stops on is one size in every world ([member ArenaLayout.ground_margin]), so a roll can never
## change who got shot.

## A rule that has not been pinned.
const RANDOM := &"random"

const LANDSCAPES: Array[StringName] = [&"valley", &"countryside", &"moor", &"forest"]
const TERRAINS: Array[StringName] = [&"hills", &"bowl", &"plain"]
const WEATHERS: Array[StringName] = [&"clear", &"rain", &"storm", &"snow"]
const TIMES: Array[StringName] = [&"dawn", &"noon", &"dusk", &"night"]

## The odds, as weights (decided at planning, v0.16.3): fair days are commonest. Landscapes and
## terrains are equal.
const WEATHER_ODDS := {&"clear": 40, &"rain": 25, &"snow": 20, &"storm": 15}
const TIME_ODDS := {&"noon": 40, &"dawn": 20, &"dusk": 20, &"night": 20}

## The stops on the continuous clock (the endless seam): time is an hour from 0 to 24, and these
## are where a match's four times sit on it.
const HOURS := {&"dawn": 6.5, &"noon": 12.0, &"dusk": 18.5, &"night": 23.0}

## Short and plain, as the menus say them.
const NAMES := {
	&"valley": "Valley", &"countryside": "Countryside", &"moor": "Moor", &"forest": "Forest",
	&"hills": "Hills", &"bowl": "Bowl", &"plain": "Plain",
	&"clear": "Clear", &"rain": "Rain", &"storm": "Storm", &"snow": "Snow",
	&"dawn": "Dawn", &"noon": "Noon", &"dusk": "Dusk", &"night": "Night",
	&"random": "Random",
}

## How hard rain or snow falls (decided at Start M18: rolled per match, light to heavy). A number
## rather than a name, so the endless mode can ease one into another; these are the three a match
## rolls, with equal odds. Clear weather carries one too and ignores it.
const INTENSITIES: Array[float] = [0.35, 0.65, 1.0]
const INTENSITY_DEFAULT := 0.65

## What every peer's arena is built in before the host has said anything: the world a client
## looks at while it waits, and the one a session with no host roll keeps.
const DEFAULT_SEED := 0x5EED17

var seed := DEFAULT_SEED
var landscape: StringName = &"countryside"
var terrain: StringName = &"hills"
var weather: StringName = &"clear"
## An hour from 0 to 24. See [constant HOURS].
var hour := 12.0
## How hard it falls, 0 to 1. See [constant INTENSITIES].
var intensity := INTENSITY_DEFAULT


static func default_pick() -> WorldPick:
	return WorldPick.new()


## Resolve four rules into a world. Each rule is a key from its list or [constant RANDOM];
## a key this build does not know is treated as random rather than trusted.
##
## [param seed_value] is the world's seed; 0 rolls one from [param rng] as well.
static func resolve(p_landscape: StringName, p_terrain: StringName, p_weather: StringName,
		p_time: StringName, rng: RandomNumberGenerator, seed_value: int = 0) -> WorldPick:
	var pick := WorldPick.new()
	pick.landscape = _one_of(p_landscape, LANDSCAPES, {}, rng)
	pick.terrain = _one_of(p_terrain, TERRAINS, {}, rng)
	pick.weather = _one_of(p_weather, WEATHERS, WEATHER_ODDS, rng)
	pick.hour = float(HOURS[_one_of(p_time, TIMES, TIME_ODDS, rng)])
	pick.seed = seed_value if seed_value != 0 else (rng.randi() & 0x7FFFFFFF) | 1
	# Rolled last (M18), so every roll before it lands where it did at M17.
	pick.intensity = INTENSITIES[rng.randi_range(0, INTENSITIES.size() - 1)]
	return pick


## The pick these rules ask for: [param keep]'s values where the rules say Random, so a host
## pinning one row does not re-roll the others; a fresh roll for anything without a value yet.
static func satisfying(rules: MatchRules, keep: WorldPick, rng: RandomNumberGenerator) -> WorldPick:
	var rolled := resolve(StringName(rules.landscape), StringName(rules.terrain),
		StringName(rules.weather), StringName(rules.time_of_day), rng,
		keep.seed if keep != null else 0)
	if keep == null:
		return rolled
	var out := keep.copy()
	if StringName(rules.landscape) != RANDOM:
		out.landscape = rolled.landscape
	if StringName(rules.terrain) != RANDOM:
		out.terrain = rolled.terrain
	if StringName(rules.weather) != RANDOM:
		out.weather = rolled.weather
	if StringName(rules.time_of_day) != RANDOM:
		out.hour = rolled.hour
	return out


## Whether this pick is one [param rules] could have rolled.
func fits(rules: MatchRules) -> bool:
	return (StringName(rules.landscape) == RANDOM or StringName(rules.landscape) == landscape) \
		and (StringName(rules.terrain) == RANDOM or StringName(rules.terrain) == terrain) \
		and (StringName(rules.weather) == RANDOM or StringName(rules.weather) == weather) \
		and (StringName(rules.time_of_day) == RANDOM or StringName(rules.time_of_day) == time_key())


static func _one_of(rule: StringName, keys: Array[StringName], odds: Dictionary,
		rng: RandomNumberGenerator) -> StringName:
	if keys.has(rule):
		return rule
	if odds.is_empty():
		return keys[rng.randi_range(0, keys.size() - 1)]
	var total := 0
	for key: StringName in keys:
		total += int(odds.get(key, 0))
	var roll := rng.randi_range(0, maxi(0, total - 1))
	for key: StringName in keys:
		roll -= int(odds.get(key, 0))
		if roll < 0:
			return key
	return keys[0]


## The stop on the clock nearest [member hour], for naming it.
func time_key() -> StringName:
	var best: StringName = &"noon"
	var best_gap := INF
	for key: StringName in TIMES:
		var gap := absf(fposmod(hour - float(HOURS[key]) + 12.0, 24.0) - 12.0)
		if gap < best_gap:
			best_gap = gap
			best = key
	return best


func copy() -> WorldPick:
	return from_dict(to_dict())


func equals(other: WorldPick) -> bool:
	return other != null and other.to_dict() == to_dict()


## "Valley · Hills · Clear · Noon".
func describe() -> String:
	return " · ".join([name_of(landscape), name_of(terrain), name_of(weather), name_of(time_key())])


## The weather and the time, for the end of a Discord line: "Storm, night" (docs/UI_FLOW.md §6).
func conditions() -> String:
	return "%s, %s" % [name_of(weather), name_of(time_key()).to_lower()]


static func name_of(key: StringName) -> String:
	return String(NAMES.get(key, String(key).capitalize()))


func to_dict() -> Dictionary:
	return {"seed": seed, "landscape": String(landscape), "terrain": String(terrain),
		"weather": String(weather), "hour": hour, "intensity": intensity}


## Every value checked, as [method MatchRules.from_dict] checks its own: a key this build does not
## know falls back to the default world's rather than drawing nothing.
static func from_dict(d: Dictionary) -> WorldPick:
	var pick := WorldPick.new()
	pick.seed = int(d.get("seed", DEFAULT_SEED))
	var l := StringName(str(d.get("landscape", "")))
	var t := StringName(str(d.get("terrain", "")))
	var w := StringName(str(d.get("weather", "")))
	if LANDSCAPES.has(l):
		pick.landscape = l
	if TERRAINS.has(t):
		pick.terrain = t
	if WEATHERS.has(w):
		pick.weather = w
	var h := float(d.get("hour", 12.0))
	pick.hour = fposmod(h, 24.0) if is_finite(h) else 12.0
	var i := float(d.get("intensity", INTENSITY_DEFAULT))
	pick.intensity = clampf(i, 0.0, 1.0) if is_finite(i) else INTENSITY_DEFAULT
	return pick
