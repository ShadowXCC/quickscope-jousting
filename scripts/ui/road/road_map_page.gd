extends RoadPage
class_name RoadMapPage
## The map page (M21, docs/UI_FLOW.md §4.12): where you choose the way, and where your run lives.
## Along the top the day, the hour, the season, the land and the weather, and the run's numbers;
## the parchment strip; the focused stop's card; and RIDE ON to it - one button a way at a fork.
## Back asks whether to SAVE & QUIT.

## Harness only: which option an unattended map rides at a fork; a list rides one a fork, in order
## (M22, tools/purse_check.sh), and then [member auto_option].
static var auto_option := 0
static var auto_options: Array = []

## Called with the option index to ride.
var on_ride := Callable()
var on_quit := Callable()
## M22: BRIBE a blocker (with the option index), THE PACK, and what the pack's items just did.
var on_bribe := Callable()
var on_pack := Callable()
var notes := PackedStringArray()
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
	_card = add_text("", &"Note")
	_card.name = "Card"
	for i in notes.size():
		var n := add_text(notes[i], &"Crumb")
		n.name = "Note%d" % i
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
	# BRIBE where a blocker stands and a Bribe is in the pack (decided at Start M22: a button).
	for o in options.size():
		var stop: Road.Stop = options[o]
		if not run.can_bribe(stop):
			continue
		var index := stop.option
		var labels := Lines.label("road_bribe")
		var bribe := UiKit.button(labels[0] if options.size() == 1 else "%s · %s" % [labels[0],
			RoadPage.kind_word(stop.kind)], func() -> void:
				if on_bribe.is_valid():
					on_bribe.call(index), labels[1] % run.pack.count(RoadGoods.BRIBE))
		bribe.name = "Bribe%d" % o
		add_action(bribe)
	var pack_labels := Lines.label("road_pack")
	var pack := UiKit.button(pack_labels[0], func() -> void:
		if on_pack.is_valid():
			on_pack.call(), pack_labels[1])
	pack.name = "Pack"
	add_action(pack)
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
		# The perks a boss carries are shown on the map (decided at planning); anyone's, once named.
		if not ids.is_empty():
			var perks := run.perk_names(stop)
			if not perks.is_empty():
				parts.append(", ".join(perks))
		if run.outnumbered(stop):
			parts.append(Lines.line("road", "outnumbered", "two to a horse"))
	else:
		parts.append(Lines.line("road_cards", String(stop.kind), ""))
	return " — ".join(PackedStringArray([parts[0], " · ".join(parts.slice(1))])) \
		if parts.size() > 1 else parts[0]


func _ride(option: int) -> void:
	if on_ride.is_valid():
		on_ride.call(option)


func press_on() -> void:
	var options := run.options()
	var want := auto_option
	if options.size() > 1 and not auto_options.is_empty() and run.here == "":
		want = int(auto_options.pop_front())
	_ride(run.here_stop().option if run.here != "" and run.here_stop() != null \
		else clampi(want, 0, maxi(0, options.size() - 1)))


func back() -> void:
	if on_quit.is_valid():
		on_quit.call()
