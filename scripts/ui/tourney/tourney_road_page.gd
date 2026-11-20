extends TourneyPage
class_name TourneyRoadPage
## YOUR ROAD (M20, docs/UI_FLOW.md §4.11, "The end"): your placing ("Top 4 of 32") and every match
## you rode, with its opponent, score, conditions, and your kills, headshots and no-scopes. Both
## people's roads when two entered from the couch.


func _init() -> void:
	super._init()
	back_text = ""
	title = Lines.title("tourney_road")
	crumbs = PackedStringArray(["Single player", "Tourney", "Your road"])


## One player's road only, or -1 for every person's: a Grand Tourney shows each machine its own (M27).
var only := -1


func _build() -> void:
	add_venue()
	for player in tourney.config.person_entrants():
		if only >= 0 and player != only:
			continue
		var head := add_heading("%s — %s" % [people[player] if player < people.size() else "?",
			tourney.placing_text_of_player(player)])
		head.name = "Placing%d" % player
		var road: Array = tourney.road.get(player, [])
		if road.is_empty():
			add_text(Lines.line("tourney", "no_road", "No match ridden."))
		for i in road.size():
			var line: Dictionary = road[i]
			var row := add_text(road_line(line), &"Strong")
			row.name = "Road%d_%d" % [player, i]
			if bool(line.won):
				row.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.35))
			var detail := detail_line(line)
			if detail != "":
				add_text(detail, &"Crumb").name = "Detail%d_%d" % [player, i]
	TourneyPage.action("onward", func() -> void: press_on(), self)


## "Quarter-final — Ser N0sc0pe — won 2-1": a match on one line.
func road_line(line: Dictionary) -> String:
	var score: Array = line.score
	var how := Lines.line("tourney", "yielded", "Yielded") if bool(line.get("yield", false)) \
		else "%s %d-%d" % [Lines.line("tourney", "won" if bool(line.won) else "lost",
			"Won" if bool(line.won) else "Lost"), int(score[0]), int(score[1])]
	var k := tourney.knight_of(int(line.opponent))
	var who := k.short_name() if k != null else tourney.name_of(int(line.opponent), people)
	return "%s — %s — %s" % [tourney.round_name(String(line.key)), who, how]


## "Rain, dusk · 3 kills, 1 headshot, 0 no-scopes": under it, smaller.
func detail_line(line: Dictionary) -> String:
	var parts := PackedStringArray()
	if String(line.get("world", "")) != "":
		parts.append(String(line.world))
	if line.has("kills"):
		parts.append(Lines.line("tourney", "tally", "%d kills, %d headshots, %d no-scopes") % [
			int(line.kills), int(line.get("headshots", 0)), int(line.get("noscopes", 0))])
	return " · ".join(parts)


func back() -> void:
	press_on()
