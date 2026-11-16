extends RoadPage
class_name RoadEndPage
## The end of a run (M21, docs/UI_FLOW.md §4.12): the epitaph ("FELLED BY SER N0SC0PE · DAY 9 · THE
## MOOR", or "RESTS IN THE CAPITAL"), then YOUR ROAD: the grade, the towns reached, the gate bosses,
## the rival, your best kill, and the renown it all came to.


func _init() -> void:
	super._init()
	back_text = ""
	title = Lines.title("road_end")
	crumbs = PackedStringArray(["Single player", "The Long Road", "Your road"])


func _build() -> void:
	var epitaph := add_text(run.epitaph(), &"Heading")
	epitaph.name = "Epitaph"
	epitaph.add_theme_color_override(&"font_color", UiKit.SPLASH.lerp(UiKit.PARCHMENT, 0.35))
	add_text("%s · %s" % [RoadConfig.grade_name(run.road.config.grade), run.road.code], &"Crumb")
	for line in road_lines(run):
		add_text(line, &"Strong" if line == road_lines(run)[0] else &"Note")
	TourneyPage.action("road_onward", func() -> void: press_on(), self)


## The road's lines: towns, bosses, the rival, the best kill, renown. Static for the check.
static func road_lines(r: RoadRun) -> PackedStringArray:
	var out := PackedStringArray()
	out.append(Lines.line("road", "renown_total", "%d renown") % r.renown)
	var towns := mini(r.towns_reached, Road.STRETCHES - 1)
	out.append(Lines.line("road", "towns_line", "Towns reached: %d of %d") % [towns, Road.STRETCHES - 1]
		+ (" · " + Lines.line("road", "capital_reached", "the capital") if r.capital_won else ""))
	var bosses := PackedStringArray()
	var jousts := 0
	var won := 0
	for entry: Dictionary in r.log:
		if not entry.has("opponents"):
			continue
		jousts += 1
		if bool(entry.won):
			won += 1
			if String(entry.kind) == "gate" or String(entry.kind) == "capital":
				bosses.append(RoadPage.who_all(entry.opponents as Array))
	out.append(Lines.line("road", "jousts_line", "Jousts: %d won of %d") % [won, jousts])
	if not bosses.is_empty():
		out.append(Lines.line("road", "bosses_line", "Bosses: %s") % ", ".join(bosses))
	if not r.rival.is_empty():
		out.append(Lines.line("road", "rival_line", "Your rival: %s") % RoadPage.who(String(r.rival.id)))
	if not r.best_kill.is_empty():
		out.append(Lines.line("road", "best_kill_line", "Best kill: %s") % String(r.best_kill.line))
	if r.falls > 0:
		out.append(Lines.line("road", "falls_line", "Fell back %d time(s)") % r.falls)
	return out


func back() -> void:
	press_on()
