extends RoadPage
class_name RoadStopPage
## A stop on the road that is not a joust (M21, docs/UI_FLOW.md §4.12). An inn rests you, free
## until M22 prices it (decided at Start M21). Shops, events and dens are shut until M22: they show
## on the map so the road is the same road once they open, and only pass time.

var stop: Road.Stop
## REST at an inn: every wound and the horse mended, and a sleep to morning.
var on_rest := Callable()
var _rested := false


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road"])


func _build() -> void:
	title = Lines.line("road_stop_titles", String(stop.kind), RoadPage.kind_word(stop.kind))
	refresh_header()
	_body()
	TourneyPage.action("road_onward", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	if stop.kind != Road.INN:
		add_text(Lines.line("road_shut", String(stop.kind), "Shut."), &"Strong")
		return
	add_text(Lines.line("road", "inn_line", "A fire, a bed, a farrier."), &"Strong")
	if _rested:
		add_text(Lines.line("road", "rested", "Mended and rested."), &"Note")
		return
	var rest := UiKit.button(Lines.label("rest")[0], func() -> void:
		if on_rest.is_valid():
			on_rest.call()
		_rested = true
		rebuild_rows(_body), Lines.label("rest")[1])
	rest.name = "Rest"
	add_row(rest)


func back() -> void:
	press_on()
