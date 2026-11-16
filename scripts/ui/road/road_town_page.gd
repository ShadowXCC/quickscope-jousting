extends RoadPage
class_name RoadTownPage
## A town (M21, docs/UI_FLOW.md §4.12): its name and a sting as the checkpoint is kept, then its
## places, a row each, THE SECOND SEAT in a 2v2, and ONWARD to the map.
##
## - [b]SMITH[/b] and [b]STABLE[/b] (M22): rider and rifle gear; horse gear, Farrier and Pardon.
## - [b]INN[/b]: mend and sleep to morning, free; a life and a lifted curse at the stretch's price (M22).
## - [b]TAVERN[/b] (M22): a game of chance.
## - [b]THE SECOND SEAT[/b] (decided at planning, from a plan comment): swap the couch pair, hand the
##   seat from a couch player back to the knight waiting at the inn, or from the knight to a couch
##   player, who claims a device here as on setup.

## Whether the run has just arrived (the checkpoint line and the sting), or came back to it.
var arriving := false
## How many devices this session was launched with: a second player already here can take the
## seat at once; otherwise the arena is ridden again with theirs.
var devices := 1
var on_rest := Callable()
## Called with "swap" or "knight".
var on_seat := Callable()
## Called with the claimed devices when a second player takes the seat.
var on_take_seat := Callable()
## Called with "smith", "stable", "inn" or "tavern" (M22).
var on_place := Callable()
var roster: DeviceRoster


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road", "A town"])


func _build() -> void:
	title = run.current().town
	refresh_header()
	_body()
	TourneyPage.action("onward_town", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	if arriving:
		add_text(Lines.line("road", "checkpoint", "Checkpoint kept."), &"Strong").name = "Checkpoint"
	add_heading(Lines.line("road", "town_places", "In town"))
	for place: String in ["smith", "stable", "inn", "tavern"]:
		var b := UiKit.button(Lines.line("road_places_town", place, place.to_upper()),
			func() -> void:
				if on_place.is_valid():
					on_place.call(place), Lines.line("road_town_help", place, ""))
		b.name = place.capitalize()
		add_row(b)
	if run.teams() > 1:
		_second_seat()


func _second_seat() -> void:
	add_heading(Lines.line("road", "second_seat", "The second seat"))
	if run.seat == "couch":
		var swap := UiKit.button(Lines.label("swap_seats")[0], func() -> void:
			_seat("swap"), Lines.label("swap_seats")[1])
		swap.name = "Swap"
		add_row(swap)
		var hand := UiKit.button(Lines.label("hand_seat")[0] % RoadPage.who(run.partner_id()),
			func() -> void: _seat("knight"), Lines.label("hand_seat")[1])
		hand.name = "HandSeat"
		add_row(hand)
		return
	add_text(Lines.line("road", "knight_rides", "%s rides second.") % RoadPage.who(run.partner_key()),
		&"Note")
	if devices >= 2:
		var take := UiKit.button(Lines.label("take_seat")[0], func() -> void:
			if on_take_seat.is_valid():
				on_take_seat.call([])
			rebuild_rows(_body), Lines.label("take_seat")[1])
		take.name = "TakeSeat"
		add_row(take)
		return
	roster = DeviceRoster.new()
	add_row(roster)
	roster.changed.connect(_on_roster)


func _on_roster() -> void:
	if roster == null or roster.devices().size() < 2:
		return
	var take := UiKit.button(Lines.label("take_seat")[0], func() -> void:
		if on_take_seat.is_valid():
			on_take_seat.call(roster.devices()), Lines.label("take_seat")[1])
	take.name = "TakeSeat"
	add_row(take)


func _seat(how: String) -> void:
	if on_seat.is_valid():
		on_seat.call(how)
	rebuild_rows(_body)
