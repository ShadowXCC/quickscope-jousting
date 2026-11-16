extends RefCounted
class_name Road
## One Long Road as rolled from its code (M21, docs/DESIGN.md "The Long Road"): the stretches, their
## stops and forks, the ramp, the lands, the seasons, the fronts, the towns and the capital.
##
## [b]Plain data, and a pure function of the code[/b] (decided at planning: every roll from its own
## [method rng_for]). Nothing here changes as the road is ridden; what the run has done lives in
## [RoadRun]. So a code rebuilds the road in any process, and a fall-back meets the same road ahead.
## Who an opponent is, is the one thing drawn as you ride ([method RoadRun.reveal]), because "each
## knight at most once a run" depends on who you have met; the tier and style of every stop are
## rolled here.
##
## [b]The shape[/b] (decided at Start M21): seven stretches of six to eight stops. The last stop of
## each is its gate's boss, then its town; the seventh ends at the capital, where the King's
## Champion rides in place of a gate, so there are six towns and the capital. Past it the road
## rides on in stretches of seven stops with no gates and no towns. A fork comes every two or three
## stops; most split two ways and now and then three. Shops, events and dens are rolled now and shut
## until M22, so a road is the same road once they open.
##
## [b]Steps and options.[/b] A stretch is a list of steps, each a list of the stops you can choose
## between there: one, or two or three at a fork. Every option at a step shares the step's spot and
## sky, so the world can be built behind the map before the choice is made. A step's place on the
## whole road is its [i]g[/i], which keys the clock and the weather.

const VERSION := 1
## Stretches to the capital; the last (index 6) ends at it.
const STRETCHES := 7
const CAPITAL_STRETCH := STRETCHES - 1
const STEPS_MIN := 6
const STEPS_MAX := 8
const RIDE_ON_STEPS := 7

const JOUST := &"joust"
const SKIRMISH := &"skirmish"
const OFFER := &"offer"
const GATE := &"gate"
const CAPITAL := &"capital"
const RIVAL := &"rival"
const INN := &"inn"
const SHOP := &"shop"
const EVENT := &"event"
const DEN := &"den"
const TOWN := &"town"
## An event's joust (M22): the toll keeper, a wager, an ambush, the village green, the range. Never on
## the road itself; [method RoadRun.bout_stop] makes one for the bout being ridden.
const BOUT := &"bout"
## The kinds that are ridden in the lists.
const JOUSTS: Array[StringName] = [JOUST, SKIRMISH, OFFER, GATE, CAPITAL, RIVAL, BOUT]
## Shut stops: none since M22 opened the shops, events and dens (they were shut through M21).
const SHUT: Array[StringName] = []
## The stops a Bribe waves through (decided at planning: "Blockers stand in the road. You ride them, or
## Bribe your way past"): a blocker, a road folk's, the rival. Not a gate, the capital or an offer.
const BLOCKERS: Array[StringName] = [JOUST, SKIRMISH, RIVAL]

## Each grade's ramp, by stretch: [lowest rank, highest rank, centre], on [constant BotDifficulty.ORDER]
## (0 Page .. 5 Champion). Decided at Start M21 (the grades table in docs/DESIGN.md).
const RAMPS := {
	&"pilgrim": [[0, 1, 0.2], [0, 2, 0.9], [1, 3, 1.6], [1, 3, 2.2], [2, 4, 2.8], [2, 5, 3.3],
		[3, 5, 3.9]],
	&"drover": [[0, 1, 0.5], [0, 2, 1.2], [1, 3, 2.0], [2, 5, 2.8], [2, 5, 3.4], [3, 5, 3.9],
		[4, 5, 4.5]],
	&"knight": [[1, 2, 1.5], [1, 3, 2.2], [2, 5, 3.0], [3, 5, 3.6], [3, 5, 4.1], [4, 5, 4.5],
		[4, 5, 4.8]],
	&"king": [[2, 3, 2.5], [3, 5, 3.3], [3, 5, 3.9], [4, 5, 4.3], [4, 5, 4.6], [4, 5, 4.8],
		[5, 5, 5.0]],
}
## The ride-on climbs this much a stretch past the capital, toward all Champions.
const RIDE_ON_CLIMB := 0.15
## How far a stop's tier strays from the stretch's centre, in tiers.
const SPREAD := 0.7
## How often a stop steps one tier outside its stretch's band ("the odd one from just outside it").
const OUTSIDE := 1.0 / 8.0
## How often a joust is a road folk's skirmish, by stretch (decided at Start M21: the folk ride
## plain, and the first stretches lean on them). The ride-on keeps the last.
const SKIRMISH_SHARE: Array[float] = [0.7, 0.5, 0.35, 0.25, 0.2, 0.15, 0.1]
## The knights' styles a stretch draws from: one more a stretch, all four from the fourth.
const STYLE_PHASES := [
	[BotStyle.Style.RUSHER],
	[BotStyle.Style.RUSHER, BotStyle.Style.MARKSMAN],
	[BotStyle.Style.RUSHER, BotStyle.Style.MARKSMAN, BotStyle.Style.AMBUSHER],
	[BotStyle.Style.RUSHER, BotStyle.Style.MARKSMAN, BotStyle.Style.AMBUSHER, BotStyle.Style.WEAVER],
]
## A bot partner's first tier, by grade (decided at Start M21: the grade's start). They climb one a
## town, to Champion.
const PARTNER_START := {&"pilgrim": 0, &"drover": 0, &"knight": 1, &"king": 2}

## Two stretches a season, from early summer to the capital in spring (docs/DESIGN.md), and the
## ride-on keeps turning the year.
const SEASONS: Array[StringName] = [&"summer", &"autumn", &"winter", &"spring"]

## The hours a joust may be ridden at: the four stops and the tourney's four, each held to the
## 500 m read (docs/DESIGN.md: "never 19:42-20:30").
const JOUST_HOURS: Array[float] = [6.5, 9.0, 12.0, 14.0, 16.5, 18.5, 19.25, 23.0]
const NIGHT := 23.0
const DAWN := 6.5
## The clock moves two to six hours a stop (decided at Start M21: about four).
const HOURS_MIN := 2
const HOURS_MAX := 6
const START_HOUR := 9.0
## Nobody rides in the small hours: a stop that would fall past this camps until dawn.
const CAMP_FROM := 1.0
## A joust spot within sight of a village, which brings a few out to watch.
const VILLAGE_SHARE := 0.3

## How the weather steps, a stop at a time, by season: from each weather, the odds of the next
## (docs/DESIGN.md "Weather moves in fronts": clear, then rain, then storm, then back; in winter,
## into snow).
const FRONTS := {
	&"summer": {&"clear": {&"clear": 70, &"rain": 30}, &"rain": {&"clear": 40, &"rain": 35, &"storm": 25},
		&"storm": {&"clear": 40, &"rain": 60}},
	&"autumn": {&"clear": {&"clear": 55, &"rain": 45}, &"rain": {&"clear": 30, &"rain": 40, &"storm": 30},
		&"storm": {&"clear": 20, &"rain": 60, &"storm": 20}},
	&"winter": {&"clear": {&"clear": 55, &"snow": 45}, &"snow": {&"clear": 45, &"snow": 55}},
	&"spring": {&"clear": {&"clear": 60, &"rain": 40}, &"rain": {&"clear": 50, &"rain": 40, &"storm": 10},
		&"storm": {&"clear": 30, &"rain": 70}},
}


## One place to stop on the road: a joust, a shop, an inn, a town.
class Stop extends RefCounted:
	## "stretch.step.option": "2.3.1".
	var key := ""
	var stretch := 0
	var step := 0
	var option := 0
	var kind: StringName = Road.JOUST
	## A joust's tier as a rank on [constant BotDifficulty.ORDER], and its riders' style.
	var rank := 0
	var style := BotStyle.Style.PLAIN
	## Round wins that take it: 1, 2 or 3.
	var wins := 2
	## A bout against road folk (M22): a toll keeper, a trap's highwaymen.
	var folk := false

	func is_joust() -> bool:
		return Road.JOUSTS.has(kind)

	func is_folk() -> bool:
		return kind == Road.SKIRMISH or folk


## A stretch: its steps, and the town (or the capital) at its end.
class Stretch extends RefCounted:
	var index := 0
	## Each step's options: an Array of [Stop].
	var steps: Array = []
	## Where on the whole road its first step is.
	var first_g := 0
	## The town at its end, or the capital's name for the last; empty in the ride-on.
	var town := ""

	func is_ride_on() -> bool:
		return index >= Road.STRETCHES


var config := RoadConfig.new()
## 32 bits: what the code carries.
var seed := 0
var code := ""
## In a 2v2, the knight who rides beside you, or stands in for the couch player when they leave.
var partner_id := ""
var capital := ""

var _stretches := {}
var _lands: Array[StringName] = []
var _fronts: Array = []


# --- Rolling one ---

static func roll(p_config: RoadConfig, p_seed: int) -> Road:
	var r := Road.new()
	r.config = p_config.copy()
	r.config.settle()
	r.seed = p_seed & (RoadCode.SEED_RANGE - 1)
	r.code = RoadCode.encode(r.config, r.seed)
	r.partner_id = r._roll_partner()
	r.capital = r._place_name("capital", "", "road_places.capital")
	return r


static func from_code(p_code: String) -> Road:
	var read := RoadCode.decode(p_code)
	if read.is_empty():
		return null
	return roll(read[0] as RoadConfig, int(read[1]))


static func fresh_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi() & (RoadCode.SEED_RANGE - 1)


## A generator for one purpose: the same seed and name always give the same numbers, whatever was
## asked before (the tourney's rule).
func rng_for(purpose: String, key: String = "") -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var bytes := ("road|%d|%s|%s" % [seed, purpose, key]).sha256_buffer()
	rng.seed = bytes.decode_s64(0)
	rng.state = bytes.decode_s64(8)
	return rng


func _roll_partner() -> String:
	if not config.is_teams():
		return ""
	if Roster.has(config.partner):
		return config.partner
	var all := Roster.all()
	if all.is_empty():
		return ""
	return all[rng_for("partner").randi_range(0, all.size() - 1)].id


func _place_name(purpose: String, key: String, shapes_path: String) -> String:
	var rng := rng_for(purpose, key)
	var words := Lines.list("venues.words")
	var shapes := Lines.list(shapes_path)
	if shapes.is_empty():
		shapes = Lines.list("venues.shapes")
	if words.is_empty() or shapes.is_empty():
		return "Ashvale"
	var word := words[rng.randi_range(0, words.size() - 1)]
	var shape := shapes[rng.randi_range(0, shapes.size() - 1)]
	return shape % word if shape.contains("%s") else "%s %s" % [word, shape]


# --- The stretches ---

## Stretch [param s], rolled once and kept. Ride-on stretches past the capital roll the same way.
func stretch(s: int) -> Stretch:
	if _stretches.has(s):
		return _stretches[s]
	var st := Stretch.new()
	st.index = s
	if s > 0:
		var before := stretch(s - 1)
		st.first_g = before.first_g + before.steps.size()
	var rng := rng_for("stretch", str(s))
	var ride_on := s >= STRETCHES
	var n := RIDE_ON_STEPS if ride_on else rng.randi_range(STEPS_MIN, STEPS_MAX)
	# The stops before the gate: four or five jousts, one shop or inn, and the rest events.
	var m := n if ride_on else n - 1
	var jousts := 4 if m <= 5 else (5 if m >= 7 else rng.randi_range(4, 5))
	var kinds: Array[StringName] = []
	for _i in jousts - 1:
		kinds.append(JOUST)
	kinds.append(INN if rng.randf() < 0.5 else SHOP)
	for _i in m - jousts - 1:
		kinds.append(EVENT if rng.randf() < 0.7 else DEN)
	_shuffle(kinds, rng)
	# You leave a town and meet somebody: the first stop is always a joust.
	kinds.push_front(JOUST)
	# Which steps fork: the first at the second or third stop, then every two or three.
	var forks := {}
	var at := rng.randi_range(1, 2)
	while at < m:
		forks[at] = 3 if rng.randf() < 0.2 else 2
		at += rng.randi_range(2, 3)
	for i in m:
		var main := _stop(s, i, 0, kinds[i], rng)
		var options: Array = [main]
		var seen: Array[StringName] = [main.kind]
		for o in range(1, int(forks.get(i, 1))):
			var alt := _alternative(main.kind, seen, rng)
			seen.append(alt)
			options.append(_stop(s, i, o, alt, rng))
		st.steps.append(options)
	if not ride_on:
		st.steps.append([_stop(s, m, 0, CAPITAL if s == CAPITAL_STRETCH else GATE, rng)])
		st.town = capital if s == CAPITAL_STRETCH else _place_name("town", str(s), "road_places.towns")
	_stretches[s] = st
	return st


## What else a fork offers beside [param main]: a different icon where one can be had.
func _alternative(main: StringName, seen: Array[StringName], rng: RandomNumberGenerator) -> StringName:
	var odds: Dictionary
	if main == JOUST or main == SKIRMISH:
		odds = {OFFER: 35, INN: 15, SHOP: 15, EVENT: 20, DEN: 15}
	else:
		odds = {JOUST: 55, OFFER: 20, INN: 8, SHOP: 7, EVENT: 6, DEN: 4}
	for _try in 12:
		var total := 0
		for k: StringName in odds:
			total += int(odds[k])
		var roll := rng.randi_range(0, total - 1)
		var pick: StringName = odds.keys()[0]
		for k: StringName in odds:
			roll -= int(odds[k])
			if roll < 0:
				pick = k
				break
		if not seen.has(pick):
			return pick
	return OFFER if not seen.has(OFFER) else JOUST


func _stop(s: int, step: int, option: int, kind: StringName, rng: RandomNumberGenerator) -> Stop:
	var stop := Stop.new()
	stop.key = "%d.%d.%d" % [s, step, option]
	stop.stretch = s
	stop.step = step
	stop.option = option
	stop.kind = kind
	if not JOUSTS.has(kind):
		return stop
	var own := rng_for("tier", stop.key)
	var band := band_of(s)
	match kind:
		GATE:
			stop.rank = clampi(roundi(float(band[2])) + 1, 0, BotDifficulty.ORDER.size() - 1)
			stop.wins = 3
		CAPITAL:
			stop.rank = BotDifficulty.ORDER.size() - 1
			stop.wins = 3
		_:
			stop.rank = rank_at(s, own)
			# A plain joust may be a road folk's skirmish, more often early on.
			if kind == JOUST and own.randf() < skirmish_share(s):
				stop.kind = SKIRMISH
			if stop.kind == OFFER:
				stop.rank = mini(stop.rank + 1, BotDifficulty.ORDER.size() - 1)
			stop.wins = 1 if stop.kind == SKIRMISH else 2
	if stop.kind == SKIRMISH:
		stop.style = BotStyle.Style.PLAIN
	else:
		var styles: Array = styles_of(s)
		stop.style = styles[own.randi_range(0, styles.size() - 1)]
	return stop


## [lo, hi, centre] for stretch [param s] on this road's grade. The ride-on climbs on from the
## last stretch's centre toward all Champions.
func band_of(s: int) -> Array:
	var ramp: Array = RAMPS.get(config.grade, RAMPS[&"drover"])
	if s < ramp.size():
		return ramp[s]
	var last: Array = ramp[ramp.size() - 1]
	var top := BotDifficulty.ORDER.size() - 1
	var centre := minf(float(top), float(last[2]) + RIDE_ON_CLIMB * float(s - ramp.size() + 1))
	return [maxi(int(last[0]), top - 1), top, centre]


## A stop's tier on stretch [param s]: a spread about the centre, kept in the band, and now and
## then one step outside it.
func rank_at(s: int, rng: RandomNumberGenerator) -> int:
	var band := band_of(s)
	var lo := int(band[0])
	var hi := int(band[1])
	var rank := clampi(roundi(float(band[2]) + rng.randfn(0.0, SPREAD)), lo, hi)
	if rng.randf() < OUTSIDE:
		var below := lo > 0
		# Never up into a Champion where the band holds none: the grades table says when they come.
		var above := hi < BotDifficulty.ORDER.size() - 2
		if above and (not below or s * 2 < STRETCHES):
			rank = hi + 1
		elif below:
			rank = lo - 1
	return rank


func skirmish_share(s: int) -> float:
	return SKIRMISH_SHARE[mini(s, SKIRMISH_SHARE.size() - 1)]


func styles_of(s: int) -> Array:
	return STYLE_PHASES[mini(s, STYLE_PHASES.size() - 1)]


static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = list[i]
		list[i] = list[j]
		list[j] = t


## The stop called [param key] ("2.3.1"), or null.
func stop(key: String) -> Stop:
	var parts := key.split(".")
	if parts.size() != 3:
		return null
	var s := parts[0].to_int()
	var i := parts[1].to_int()
	var o := parts[2].to_int()
	if s < 0 or s > 999:
		return null
	var st := stretch(s)
	if i < 0 or i >= st.steps.size():
		return null
	var options: Array = st.steps[i]
	return options[o] if o >= 0 and o < options.size() else null


## Where step [param i] of stretch [param s] sits on the whole road.
func g_of(s: int, i: int) -> int:
	return stretch(s).first_g + i


## The stretch and step at [param g]: [s, i].
func at_g(g: int) -> Array:
	var s := 0
	while stretch(s).first_g + stretch(s).steps.size() <= g:
		s += 1
	return [s, g - stretch(s).first_g]


# --- The world ---

func season_of(s: int) -> StringName:
	@warning_ignore("integer_division")
	return SEASONS[(s / 2) % SEASONS.size()]


## The land each stretch heads from: stretch [param s] goes from land [param s] toward land
## [code]s + 1[/code] and blends across it (docs/DESIGN.md "The lands drift"), and never stays put.
func land(s: int) -> StringName:
	while _lands.size() <= s:
		var rng := rng_for("land", str(_lands.size()))
		var choices: Array[StringName] = WorldPick.LANDSCAPES.duplicate()
		if not _lands.is_empty():
			choices.erase(_lands[_lands.size() - 1])
		_lands.append(choices[rng.randi_range(0, choices.size() - 1)])
	return _lands[s]


## How far along stretch [param s]'s blend step [param i] stands: 0 at its first stop, nearly 1 at
## its gate, where the next land meets it.
func blend_at(s: int, i: int) -> float:
	var n := stretch(s).steps.size()
	return (float(i) + 0.5) / float(n)


## The weather and how hard it falls at [param g]: one front, stepped a stop at a time from the
## road's start, weighted by the season. [weather, intensity].
func front_at(g: int) -> Array:
	while _fronts.size() <= g:
		var here := _fronts.size()
		var season := season_of(int(at_g(here)[0]))
		var rng := rng_for("front", str(here))
		var was: StringName = &"clear" if _fronts.is_empty() else (_fronts[here - 1] as Array)[0]
		# Into winter, rain becomes snow; out of it, snow becomes rain.
		if season == &"winter" and (was == &"rain" or was == &"storm"):
			was = &"snow"
		elif season != &"winter" and was == &"snow":
			was = &"rain"
		var odds: Dictionary = (FRONTS[season] as Dictionary).get(was, {&"clear": 1})
		var total := 0
		for k: StringName in odds:
			total += int(odds[k])
		var roll := rng.randi_range(0, total - 1)
		var next: StringName = &"clear"
		for k: StringName in odds:
			roll -= int(odds[k])
			if roll < 0:
				next = k
				break
		var intensity := 1.0 if next == &"storm" else \
			WorldPick.INTENSITIES[rng.randi_range(0, WorldPick.INTENSITIES.size() - 1)]
		_fronts.append([next, intensity])
	return _fronts[g]


## How many hours the clock moves arriving at the stop at [param g].
func hours_for(g: int) -> int:
	return rng_for("clock", str(g)).randi_range(HOURS_MIN, HOURS_MAX)


## The hour a joust at clock hour [param h] (0-24) is lit at: the nearest held hour, and night
## from 20:00 to dawn, so nothing is ever ridden in the sun-to-moon change.
static func joust_hour(h: float) -> float:
	h = fposmod(h, 24.0)
	if h >= 20.0 or h < 4.5:
		return NIGHT
	var best := DAWN
	for held: float in JOUST_HOURS:
		if held != NIGHT and absf(held - h) < absf(best - h):
			best = held
	return best


## The world the stop at [param g] is ridden in, at clock hour [param hour]. Every option at a
## step shares it.
func pick_for(g: int, hour: float) -> WorldPick:
	var where := at_g(g)
	var s := int(where[0])
	var i := int(where[1])
	var st := stretch(s)
	var rng := rng_for("spot", str(g))
	var pick := WorldPick.new()
	pick.seed = (rng.randi() & 0x7FFFFFFF) | 1
	pick.landscape = land(s)
	pick.land_b = land(s + 1)
	pick.blend = blend_at(s, i)
	pick.terrain = WorldPick.TERRAINS[rng.randi_range(0, WorldPick.TERRAINS.size() - 1)]
	var front := front_at(g)
	pick.weather = front[0]
	pick.intensity = float(front[1])
	pick.hour = joust_hour(hour)
	pick.season = season_of(s)
	pick.road = true
	pick.sky = (rng.randi() & 0x7FFFFFFF) | 1
	var last := i == st.steps.size() - 1 and not st.is_ride_on()
	if last:
		pick.place = &"capital" if s == CAPITAL_STRETCH else &"town"
		# The capital is a walled city on a hill (decided at Start M21).
		if s == CAPITAL_STRETCH:
			pick.terrain = &"hills"
	elif rng.randf() < VILLAGE_SHARE:
		pick.place = &"village"
	return pick


## A bot partner's tier after [param towns] towns: the grade's start, a tier a town, to Champion.
func partner_rank(towns: int) -> int:
	return mini(int(PARTNER_START.get(config.grade, 0)) + towns, BotDifficulty.ORDER.size() - 1)


func describe() -> String:
	return "%s · %s" % [code, config.describe()]


## A fingerprint of the road ahead: every stop of the seven stretches with its kind, tier and
## style, the lands, the towns, the first front and the partner. Two processes with one code agree.
func digest() -> String:
	var parts := PackedStringArray([code, partner_id, capital])
	for s in STRETCHES + 1:
		parts.append(String(land(s)))
	for s in STRETCHES:
		var st := stretch(s)
		parts.append(st.town)
		for options: Array in st.steps:
			for stop: Stop in options:
				parts.append("%s:%s:%d:%d:%d" % [stop.key, stop.kind, stop.rank, stop.style, stop.wins])
	for g in 12:
		parts.append(JSON.stringify(front_at(g)))
	return "|".join(parts).sha256_text().left(12)
