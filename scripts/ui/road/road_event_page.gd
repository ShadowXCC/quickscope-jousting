extends RoadPage
class_name RoadEventPage
## An event card (M22, docs/UI_FLOW.md §4.12 "An event card"): a title and a line or two, then two or
## three choices, each with what it costs. A choice that is a joust or a range goes into the arena and
## is played; the rest resolve on the card, and the card says what happened.
##
## A knight seeking to join adds TAKE THE SEAT YOURSELF when a second device is claimed (decided at
## planning, from a plan comment): a device can be claimed here, as on setup.

var stop: Road.Stop
## {"event", "title", "lines", "choices"} from [method RoadEvents.card].
var card := {}
## Called with a choice id (and the claimed devices for take_seat); returns [method RoadEvents.choose]'s
## result.
var on_choose := Callable()
## Lines to show instead of the choices: what happened.
var result := PackedStringArray()
## How many devices this session has: a second player already here can take the seat at once.
var devices := 1
var roster: DeviceRoster
## Harness only: the choice an unattended card makes.
var auto_choice := ""


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road", "On the road"])


func _build() -> void:
	title = String(card.get("title", RoadPage.kind_word(Road.EVENT)))
	refresh_header()
	_body()
	if not result.is_empty():
		TourneyPage.action("road_onward", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	for line: String in card.get("lines", PackedStringArray()):
		if line != "":
			add_text(line, &"Strong")
	if not result.is_empty():
		for i in result.size():
			var said := add_text(result[i], &"Note")
			said.name = "Result%d" % i
			said.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.3))
		return
	var claimed := devices >= 2 or (roster != null and roster.devices().size() >= 2)
	for c: Dictionary in card.get("choices", []):
		var id := String(c.id)
		var enabled := bool(c.get("enabled", true))
		if id == "take_seat" and not claimed:
			continue
		var b := UiKit.button(String(c.label), func() -> void: _choose(id), String(c.get("help", "")))
		b.name = "Choice_%s" % id
		b.disabled = not enabled
		b.set_meta(&"big", true)
		add_row(b)
	if String(card.get("event", "")) == String(RoadEvents.JOINS) and devices < 2:
		add_heading(Lines.line("road", "join_heading", "Or a second player takes the seat"))
		if roster == null:
			roster = DeviceRoster.new()
			roster.changed.connect(func() -> void: rebuild_rows.call_deferred(_body))
		elif roster.get_parent() != null:
			# Kept across a rebuild, so a claimed device stays claimed.
			roster.get_parent().remove_child(roster)
		add_row(roster)


func _choose(id: String) -> void:
	if on_choose.is_valid():
		on_choose.call(id, roster.devices() if roster != null else [])


func press_on() -> void:
	if not result.is_empty():
		super.press_on()
		return
	# Unattended: the harness's choice, else the first one that can be made.
	var want := auto_choice
	# The harness's choice when it can be made; else the first that can.
	for c: Dictionary in card.get("choices", []):
		if String(c.id) == want and not bool(c.get("enabled", true)):
			want = ""
	if want == "":
		for c: Dictionary in card.get("choices", []):
			if bool(c.get("enabled", true)) and String(c.id) != "take_seat":
				want = String(c.id)
				break
	if want != "":
		_choose(want)


func back() -> void:
	if not result.is_empty():
		press_on()
