extends RoadPage
class_name RoadPrizePage
## A boss's spoils (M22, docs/DESIGN.md "Upgrades come from four places: ... boss spoils (one of three,
## free)"): after a gate falls, or your rival. Choose one; a Lucky charm rolls the three again.

var place_key := ""
## Called with (id, seat) when one is taken.
var on_take := Callable()
var on_reroll := Callable()
var _seat := RoadPack.PRIMARY
var _taken := ""


func _init() -> void:
	super._init()
	back_text = ""
	title = Lines.title("road_prize")
	crumbs = PackedStringArray(["Single player", "The Long Road", "The spoils"])


func _build() -> void:
	refresh_header()
	_body()
	TourneyPage.action("road_onward", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	if _taken != "":
		var t := add_text(Lines.line("road", "prize_taken", "Taken: %s.") % RoadGoods.name_of(_taken), &"Strong")
		t.name = "Taken"
		t.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.2))
		return
	add_text(Lines.line("road", "prize_line", "Take one. It is yours for the road."), &"Strong")
	if run.teams() > 1:
		add_row(UiKit.spinner("For", [[RoadPack.PRIMARY, "You, the primary"],
			[RoadPack.SECOND, RoadPage.who(run.partner_id()) if run.seat == "knight" else "Your second"]],
			_seat, func(v: String) -> void:
				_seat = v
				rebuild_rows(_body), "Rider gear is a seat's"))
	var offer := run.spoils_offer(place_key)
	if offer.is_empty():
		add_text(Lines.line("road", "prize_none", "Nothing you do not have."), &"Note")
	for id: StringName in offer:
		var b := UiKit.button(RoadGoods.name_of(id), func() -> void: _take(id), RoadGoods.help_of(id))
		b.name = "Take_%s" % id
		b.set_meta(&"big", true)
		add_row(b)
	if run.pack.count(RoadGoods.LUCKY_CHARM) > 0 and not offer.is_empty():
		var labels := Lines.label("road_reroll")
		var r := UiKit.button("%s (%d)" % [labels[0], run.pack.count(RoadGoods.LUCKY_CHARM)], func() -> void:
			if on_reroll.is_valid():
				on_reroll.call()
			rebuild_rows(_body), labels[1])
		r.name = "Reroll"
		add_row(r)


func _take(id: StringName) -> void:
	if _taken != "":
		return
	_taken = String(id)
	if on_take.is_valid():
		on_take.call(id, _seat)
	var s := stack()
	if s != null:
		s.sound.big()
	rebuild_rows(_body)


## Unattended: the first of the three.
func press_on() -> void:
	if _taken == "" and auto:
		var offer := run.spoils_offer(place_key)
		if not offer.is_empty():
			_take(offer[0])
		auto = false
		return
	super.press_on()


var auto := false


func back() -> void:
	press_on()
