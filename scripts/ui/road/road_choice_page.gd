extends RoadPage
class_name RoadChoicePage
## After a lost joust (M21, docs/UI_FLOW.md §4.12): REMATCH, the same joust again (decided at
## Start M21), or RIDE PAST and give up the purse - and a knight who beat you may become your
## rival. A gate and the capital cannot be ridden past (decided at Start M21).

var on_rematch := Callable()
var on_ride_past := Callable()


func _init() -> void:
	super._init()
	back_text = ""
	title = Lines.title("road_beaten")
	crumbs = PackedStringArray(["Single player", "The Long Road", "Beaten"])


func _build() -> void:
	add_road_head()
	var stop := run.here_stop()
	var last: Dictionary = run.log[run.log.size() - 1] if not run.log.is_empty() else {}
	var score: Array = last.get("score", [0, 0])
	add_text(Lines.line("road", "beaten_line", "%s took it %d-%d.") % [
		RoadPage.who_all(run.opponents(stop.key) if stop != null else []), int(score[1]), int(score[0])],
		&"Strong")
	TourneyPage.action("rematch", func() -> void:
		if on_rematch.is_valid():
			on_rematch.call(), self)
	if run.may_ride_past():
		TourneyPage.action("ride_past", func() -> void:
			if on_ride_past.is_valid():
				on_ride_past.call(), self)
	else:
		add_text(Lines.line("road", "gate_holds", "The gate is the only way on."), &"Note")


## An unattended run rides past where it can, and rides a gate again.
func press_on() -> void:
	if run.may_ride_past() and on_ride_past.is_valid():
		on_ride_past.call()
	elif on_rematch.is_valid():
		on_rematch.call()
