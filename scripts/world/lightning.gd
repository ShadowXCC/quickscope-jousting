extends RefCounted
class_name Lightning
## When and where lightning strikes in a storm (M18), as arithmetic on a seed and a tick.
##
## [b]Keyed to the match seed and [code]NetworkTime.tick[/code], and nothing else[/b] (decided at
## planning, v0.16.3). Every peer already agrees on both: the seed rides in the [WorldPick] the host
## publishes with the rules, and the tick is the one netfox keeps in step. So two peers see the same
## bolt at the same moment without a message about it, and a killcam replaying tick 41,230 shows
## the flash that tick had, because the flash is a function of the tick and not of a clock.
##
## [b]About one a pass[/b] (decided at Start M18: every 20 to 40 seconds, and at any time, the
## charge included - both riders see the same flash). Time is cut into slots of
## [constant SLOT_SECONDS], one strike in each, set off the slot's middle by up to
## [constant JITTER_SECONDS] either way: so two strikes are never closer than 20 s or further apart
## than 40, and asking "what struck near tick T" looks at three slots rather than replaying the
## storm from the start of the session.
##
## [b]Three kinds.[/b] A sheet flash in the cloud; a bolt over the horizon; and now and then a strike
## on a tree or a tower near the field - never on a rider, which nothing here could aim at anyway:
## [Weather] resolves [member Strike.target] to something standing in the near wood or to a tower.
##
## [b]Data, and no rendering[/b], so a headless peer can print the schedule for
## [code]tools/weather_check.sh[/code] to compare.

const SLOT_SECONDS := 30.0
const JITTER_SECONDS := 5.0
## The share of strikes of each kind. The rest are bolts over the horizon.
const SHEET_SHARE := 0.30
const NEAR_SHARE := 0.18
## How far off the bolts over the horizon stand, in metres: beyond the fogged field, inside the
## mountains' haze.
const FAR_MIN_M := 1800.0
const FAR_MAX_M := 5200.0
## How long a flash lasts, in seconds: a first stroke, and a restrike a beat later.
const FLASH_SECONDS := 0.55
const RESTRIKE_AT := 0.12

enum Kind { SHEET, FAR, NEAR }


## One strike.
class Strike extends RefCounted:
	## Which slot of the storm it is, and the tick it lands on.
	var index := 0
	var tick := 0
	var kind := Kind.FAR
	## Radians round the lists, from +z toward +x, and metres out. A near strike's are replaced by
	## where its target stands.
	var bearing := 0.0
	var distance := 3000.0
	## 0 to 1: which tree or tower a near strike hits, resolved by [Weather] against the plan.
	var target := 0.0
	## A number for the bolt's own shape, so two peers draw the same zigzag.
	var shape := 0
	## How bright, 0 to 1.
	var strength := 1.0

	func describe() -> String:
		if kind == Kind.NEAR:
			return "#%d t%d near target %.3f" % [index, tick, target]
		return "#%d t%d %s %.0f° %.0fm" % [index, tick, ["sheet", "far", "near"][kind],
			rad_to_deg(bearing), distance]


## Ticks in one slot at [param rate] ticks a second.
static func slot_ticks(rate: int) -> int:
	return maxi(1, roundi(SLOT_SECONDS * float(rate)))


## The strike in slot [param index] of the storm seeded [param seed].
static func strike(seed: int, index: int, rate: int) -> Strike:
	var s := Strike.new()
	s.index = index
	var slot := slot_ticks(rate)
	var jitter := roundi((_unit(seed, index, 1) * 2.0 - 1.0) * JITTER_SECONDS * float(rate))
	s.tick = index * slot + (slot >> 1) + jitter
	var roll := _unit(seed, index, 2)
	if roll < SHEET_SHARE:
		s.kind = Kind.SHEET
		s.strength = 0.45
	elif roll < SHEET_SHARE + NEAR_SHARE:
		s.kind = Kind.NEAR
		s.strength = 1.0
	else:
		s.kind = Kind.FAR
		s.strength = 0.7
	s.bearing = _unit(seed, index, 3) * TAU
	s.distance = lerpf(FAR_MIN_M, FAR_MAX_M, _unit(seed, index, 4))
	s.target = _unit(seed, index, 5)
	s.shape = int(_unit(seed, index, 6) * 1000000.0)
	return s


## Every strike landing in [param from_tick, to_tick], in order.
static func between(seed: int, from_tick: int, to_tick: int, rate: int) -> Array[Strike]:
	var out: Array[Strike] = []
	if to_tick < from_tick:
		return out
	var slot := slot_ticks(rate)
	var first := maxi(0, floori(float(from_tick) / float(slot)) - 1)
	var last := floori(float(to_tick) / float(slot)) + 1
	for index in range(first, last + 1):
		var s := strike(seed, index, rate)
		if s.tick >= from_tick and s.tick <= to_tick:
			out.append(s)
	return out


## The last strike at or before [param tick], or null before the first.
static func latest(seed: int, tick: int, rate: int) -> Strike:
	var slot := slot_ticks(rate)
	var index := floori(float(tick) / float(slot)) + 1
	while index >= 0:
		var s := strike(seed, index, rate)
		if s.tick <= tick:
			return s
		index -= 1
	return null


## How bright the field is lit by lightning at [param tick], 0 to 1: a first stroke and a restrike,
## over [constant FLASH_SECONDS]. [param soft] is the reduced-flashing setting, which turns every
## flash into a slow glow with no flicker (decided at planning: one switch covers every flash in
## the game).
static func flash_at(seed: int, tick: int, rate: int, soft := false) -> float:
	var s := latest(seed, tick, rate)
	if s == null:
		return 0.0
	var since := float(tick - s.tick) / float(maxi(1, rate))
	return envelope(since, soft) * s.strength


## The flash's shape over time, [param since] seconds after the strike.
static func envelope(since: float, soft := false) -> float:
	if since < 0.0:
		return 0.0
	if soft:
		# A swell and a fade, never above a quarter, with nothing sharp in it.
		var length := FLASH_SECONDS * 2.0
		if since > length:
			return 0.0
		return 0.25 * sin(PI * since / length)
	if since > FLASH_SECONDS:
		return 0.0
	var first := exp(-since / 0.05)
	var again := 0.0
	if since >= RESTRIKE_AT:
		again = 0.75 * exp(-(since - RESTRIKE_AT) / 0.09)
	return clampf(maxf(first, again), 0.0, 1.0)


## The schedule's fingerprint over [param count] slots, for two peers to compare.
static func digest(seed: int, count: int, rate: int) -> String:
	var parts := PackedStringArray()
	for index in count:
		parts.append(strike(seed, index, rate).describe())
	return "%08x" % (" | ".join(parts).hash() & 0xFFFFFFFF)


## A stable number from 0 to 1 for slot [param index], draw [param salt], of [param seed].
static func _unit(seed: int, index: int, salt: int) -> float:
	var h := (seed * 73856093) ^ (index * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / float(0x1000000)
