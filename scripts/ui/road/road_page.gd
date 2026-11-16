extends TourneyPage
class_name RoadPage
## What the Long Road's pages over the arena share (M21, docs/UI_FLOW.md §4.12): the run, the
## people's names, one way on, and the run's numbers along the top. Built on the tourney's page, so
## the layout rules it paid for (margins from the page's own width, a body row that takes the height
## left) hold here too.

var run: RoadRun


## "Day 4 · dusk · Autumn · the Moor · Rain", and under it the run's numbers.
func add_road_head() -> void:
	var where := add_text(run.conditions_line(), &"Heading")
	where.name = "Conditions"
	var numbers := add_text(numbers_line(run), &"Crumb")
	numbers.name = "Numbers"


## "LIVES 3 · FALL-BACKS 1 · RENOWN 120 · WOUNDED · HORSE −20%".
static func numbers_line(r: RoadRun) -> String:
	var parts := PackedStringArray([Lines.line("road", "lives", "LIVES %d") % r.lives,
		Lines.line("road", "fallbacks", "FALL-BACKS %d") % r.fallbacks if not r.is_ride_on() \
			else Lines.line("road", "no_checkpoints", "NO CHECKPOINTS"),
		Lines.line("road", "renown", "RENOWN %d") % r.renown, r.pack.crowns_line()])
	var wounds := int(r.wounds[RoadRun.PRIMARY]) + int(r.wounds[RoadRun.SECOND])
	if wounds > 0:
		parts.append("WOUNDED" if wounds == 1 else "WOUNDED ×%d" % wounds)
	if r.horse > 0:
		var lame := Gear.horse_mods(r.pack.horse_ids()).lame
		parts.append("HORSE %d%%" % roundi((RiderTuning.new().speed_scale(0, r.horse, lame) - 1.0) * 100.0))
	if r.pack.is_cursed():
		parts.append(Lines.line("road", "cursed_tag", "CURSED"))
	return " · ".join(parts)


## A rider's name as the pages say it: a knight's or a road folk's short name.
static func who(id: String) -> String:
	var k := Roster.knight(id)
	return k.short_name() if k != null else id


## "Ser N0sc0pe & Dame Lagspike".
static func who_all(ids: Array) -> String:
	var names := PackedStringArray()
	for id: Variant in ids:
		names.append(who(String(id)))
	return " & ".join(names)


## "Squire · Rusher", the stop's tier and style as the map's card says them.
static func tier_line(stop: Road.Stop) -> String:
	var tier := Knight.tier_word(BotDifficulty.ORDER[clampi(stop.rank, 0, 5)])
	return tier if stop.style == BotStyle.Style.PLAIN else "%s · %s" % [tier,
		BotStyle.name_of(stop.style).capitalize()]


## What a stop is called on the map: "JOUST", "THE GATE", "AN OFFER".
static func kind_word(kind: StringName) -> String:
	return Lines.line("road_kinds", String(kind), String(kind).to_upper())


## Back does nothing on a page that decides something - a rematch, a fall-back, riding on past the
## capital, leaving a town - so a stray press never decides it. The read-only pages (a stop, the end,
## the spoils) go on, as the tourney's end pages do.
func back() -> void:
	pass
