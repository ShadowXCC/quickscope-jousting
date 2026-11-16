extends RoadPage
class_name RoadMapPage
## The map page (M21, docs/UI_FLOW.md §4.12): where you choose the way, and where your run lives.
## Along the top the day, the hour, the season, the land and the weather, and the run's numbers;
## the parchment strip; the focused stop's card; and RIDE ON to it - one button a way at a fork.
## Back asks whether to SAVE & QUIT.

## Harness only: which option an unattended map rides at a fork.
static var auto_option := 0

## Called with the option index to ride.
var on_ride := Callable()
var on_quit := Callable()
var view: RoadMapView
var _card: Label
var _buttons: Array[Button] = []


func _init() -> void:
	super._init()
	title = Lines.title("long_road")
	crumbs = PackedStringArray(["Single player", "The Long Road", "The map"])
	back_text = Lines.line("road", "save_quit_back", "Save & quit")


func _build() -> void:
	add_road_head()
	view = RoadMapView.new()
	view.name = "Map"
	view.run = run
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(0.0, float(UiKit.px(260)))
	body.add_child(view)
	fill = view
	_card = add_text("", &"Strong")
	_card.name = "Card"
	var options := run.options()
	if run.here != "":
		var stop := run.here_stop()
		options = [stop] if stop != null else options
	for o in options.size():
		var stop: Road.Stop = options[o]
		var index := stop.option
		var label := Lines.label("road_ride")[0] if options.size() == 1 else RoadPage.kind_word(stop.kind)
		var b := UiKit.button(label, func() -> void: _ride(index), card_line(stop))
		b.name = "Ride%d" % o
		b.set_meta(&"big", true)
		b.focus_entered.connect(func() -> void: _focus(index, stop))
		add_action(b)
		_buttons.append(b)
	if not options.is_empty():
		_focus((options[0] as Road.Stop).option, options[0] as Road.Stop)


func _focus(option: int, stop: Road.Stop) -> void:
	if view != null:
		view.set_focused(option)
	if _card != null:
		_card.text = card_line(stop)


## What a stop's card says: "JOUST — Ser N0sc0pe the Bold · Squire · Rusher · best of 3".
func card_line(stop: Road.Stop) -> String:
	var parts := PackedStringArray([RoadPage.kind_word(stop.kind)])
	if stop.is_joust():
		var ids := run.opponents(stop.key)
		var names := PackedStringArray()
		for id: Variant in ids:
			var k := Roster.knight(String(id))
			names.append(k.full_name() if k != null else String(id))
		if not names.is_empty():
			parts.append(" & ".join(names))
		parts.append(RoadPage.tier_line(stop))
		parts.append(Lines.line("road", "best_of", "best of %d") % (stop.wins * 2 - 1))
	elif Road.SHUT.has(stop.kind):
		parts.append(Lines.line("road_shut", String(stop.kind), "Shut."))
	else:
		parts.append(Lines.line("road", "inn_card", "Mend, and sleep to morning"))
	return " — ".join(PackedStringArray([parts[0], " · ".join(parts.slice(1))])) \
		if parts.size() > 1 else parts[0]


func _ride(option: int) -> void:
	if on_ride.is_valid():
		on_ride.call(option)


func press_on() -> void:
	var options := run.options()
	_ride(run.here_stop().option if run.here != "" and run.here_stop() != null \
		else clampi(auto_option, 0, maxi(0, options.size() - 1)))


func back() -> void:
	if on_quit.is_valid():
		on_quit.call()
