extends RefCounted
class_name DayPlan
## Where and when each match of a tourney is ridden (M20): one venue, a season, and a day that goes
## by.
##
## [b]One venue for the whole tourney[/b] (decided at planning): the landscape, the terrain and the
## world's seed are rolled once, so the same ground stands for every match and [WorldSwap] never
## computes a second world. Only the sky changes: the weather, how hard it falls, the hour, and the
## sky's own seed - so two storm matches on the same ground do not share one bolt timetable.
##
## [b]Through the day[/b] (the default): the rounds spread from dawn to night and the final rides
## under the torches. The hours between the four stops are morning, early and late afternoon and
## evening, kept clear of the sun-to-moon change at 19:42-20:30, and each is held to the 500 m read
## by tools/weather_check.sh like the stops are. An hour that fails the read is dropped, not relit.
##
## [b]Every value is a function of the tourney's seed and the match's place in the bracket[/b], each
## from its own generator ([method Tourney.rng_for]), so a code reproduces the plan whatever order
## the matches are asked about in.

## The hours a day is ridden at, by how many rounds the bracket has. Dawn first, night last.
const THROUGH := {
	1: [23.0],
	2: [6.5, 23.0],
	3: [6.5, 14.0, 23.0],
	4: [6.5, 12.0, 16.5, 23.0],
	5: [6.5, 9.0, 14.0, 19.25, 23.0],
}
## The hours between the stops, which M20 measured. See [constant THROUGH].
const BETWEEN: Array[float] = [9.0, 14.0, 16.5, 19.25]
## How likely a Random season is to be winter.
const WINTER_CHANCE := 0.25
## Each season's weather, as weights from [constant WorldPick.WEATHER_ODDS].
const SEASON_WEATHERS := {&"summer": [&"clear", &"rain", &"storm"], &"winter": [&"clear", &"snow"]}


## The season [param t] is ridden in: the row's, the pinned weather's, or rolled.
static func season_of(t: Tourney) -> StringName:
	var pinned := t.config.season_for_weather()
	if pinned != &"random":
		return pinned
	return &"winter" if t.rng_for("season").randf() < WINTER_CHANCE else &"summer"


## The world every match stands in, before its sky: the seed, the landscape and the terrain.
static func venue_pick(t: Tourney) -> WorldPick:
	var rng := t.rng_for("venue")
	var pick := WorldPick.resolve(StringName(t.config.landscape), StringName(t.config.terrain),
		&"clear", &"noon", rng)
	return pick


## The world match [param key] is ridden in: the venue's ground under this match's sky.
static func pick_for(t: Tourney, key: String) -> WorldPick:
	var pick := venue_pick(t)
	var sky := t.rng_for("sky", key)
	var season := season_of(t)
	if t.config.weather != &"random":
		pick.weather = t.config.weather
	else:
		var keys: Array = SEASON_WEATHERS.get(season, SEASON_WEATHERS[&"summer"])
		var total := 0
		for w: StringName in keys:
			total += int(WorldPick.WEATHER_ODDS[w])
		var roll := sky.randi_range(0, total - 1)
		for w: StringName in keys:
			roll -= int(WorldPick.WEATHER_ODDS[w])
			if roll < 0:
				pick.weather = w
				break
	pick.intensity = WorldPick.INTENSITIES[sky.randi_range(0, WorldPick.INTENSITIES.size() - 1)]
	pick.hour = hour_for(t, key, sky)
	pick.sky = (sky.randi() & 0x7FFFFFFF) | 1
	return pick


## The hour match [param key] rides at.
static func hour_for(t: Tourney, key: String, rng: RandomNumberGenerator) -> float:
	match t.config.time:
		&"day":
			var rounds := t.config.round_count()
			var hours: Array = THROUGH.get(rounds, THROUGH[5])
			return float(hours[clampi(Tourney.round_of(key, rounds), 0, hours.size() - 1)])
		&"random":
			var total := 0
			for k: StringName in WorldPick.TIMES:
				total += int(WorldPick.TIME_ODDS[k])
			var roll := rng.randi_range(0, total - 1)
			for k: StringName in WorldPick.TIMES:
				roll -= int(WorldPick.TIME_ODDS[k])
				if roll < 0:
					return float(WorldPick.HOURS[k])
			return 12.0
	return float(WorldPick.HOURS.get(t.config.time, 12.0))
