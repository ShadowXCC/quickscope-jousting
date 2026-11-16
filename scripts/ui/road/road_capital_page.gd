extends RoadPage
class_name RoadCapitalPage
## The capital, the King's Champion beaten (M21, docs/UI_FLOW.md §4.12): RIDE ON for score, with
## no more checkpoints from here, or REST HERE, which ends the run at the capital.

var on_ride_on := Callable()
var on_rest := Callable()


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road", "The capital"])


func _build() -> void:
	title = run.road.capital
	refresh_header()
	add_road_head()
	add_text(Lines.line("road", "capital_line", "The King's Champion has fallen."), &"Strong")
	var on := TourneyPage.action("ride_on_capital", func() -> void:
		if on_ride_on.is_valid():
			on_ride_on.call(), self)
	on.name = "RideOn"
	var rest := TourneyPage.action("rest_capital", func() -> void:
		if on_rest.is_valid():
			on_rest.call(), self)
	rest.name = "RestHere"


## An unattended run rests: the capital is the end of what the check measures.
func press_on() -> void:
	if on_rest.is_valid():
		on_rest.call()
