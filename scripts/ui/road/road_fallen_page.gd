extends RoadPage
class_name RoadFallenPage
## Out of lives (M21, docs/UI_FLOW.md §4.12): "FALLEN", and who did it. Then back to the last town
## as you reached it if a fall-back is left, or on to the end.

var felled_by := ""


func _init() -> void:
	super._init()
	back_text = ""
	title = Lines.title("road_fallen")
	crumbs = PackedStringArray(["Single player", "The Long Road", "Fallen"])


func _build() -> void:
	if felled_by != "":
		add_text(Lines.line("road", "felled_line", "Felled by %s.") % RoadPage.who(felled_by), &"Heading")
	add_text(RoadPage.numbers_line(run), &"Crumb")
	if run.can_fall_back():
		var town := run.road.stretch(int(run.snapshot.get("stretch", 0))).town
		var left := run.fallbacks - 1
		var b := UiKit.button(Lines.line("road", "back_to", "BACK TO %s") % town.to_upper(),
			func() -> void: press_on(), Lines.line("road", "fallbacks_left", "%d fall-back left") % left
			if left == 1 else Lines.line("road", "fallbacks_left_n", "%d fall-backs left") % left)
		b.name = "BackToTown"
		b.set_meta(&"big", true)
		add_action(b)
	else:
		add_text(Lines.line("road", "no_town", "No town to fall back to.") if run.snapshot.is_empty() \
			else Lines.line("road", "no_fallback", "No fall-back left."), &"Note")
		TourneyPage.action("road_the_end", func() -> void: press_on(), self)
