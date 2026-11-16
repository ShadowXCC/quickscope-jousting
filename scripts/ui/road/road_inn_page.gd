extends RoadPage
class_name RoadInnPage
## An inn (M22, docs/DESIGN.md events table: "Rest: mend, sleep to morning, buy a life. Also in every
## town"): REST mends every carried wound and the horse and sleeps to the next dawn, free as at M21;
## A LIFE is bought at the stretch's price; and an inn lifts a curse (decided at planning).

var on_rest := Callable()
## Called with the paying player; return whether it went through.
var on_life := Callable()
var on_lift := Callable()
## Whether this inn is a town's (back to the town) or a stop's (on down the road).
var in_town := false
var _player := 0
var _rested := false
var _said := ""


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road", "An inn"])


func _build() -> void:
	title = Lines.line("road_stop_titles", "inn", "An Inn")
	refresh_header()
	_body()
	TourneyPage.action("road_onward", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	add_text(Lines.line("road", "inn_line", "A fire, a bed, a farrier."), &"Strong")
	if _said != "":
		add_text(_said, &"Note").name = "Said"
	if run.pack.purses.size() > 1:
		var payers := []
		for i in run.pack.purses.size():
			payers.append([i, "%s · %d" % [String(people[i]) if i < people.size() else "Rider %d" % (i + 1),
				run.pack.purse(i)]])
		add_row(UiKit.spinner("Paying", payers, _player, func(v: int) -> void:
			_player = v
			rebuild_rows(_body), "Whose purse"))
	if not _rested:
		var rest := UiKit.button(Lines.label("rest")[0], func() -> void:
			if on_rest.is_valid():
				on_rest.call()
			_rested = true
			_said = Lines.line("road", "rested", "Mended and rested.")
			rebuild_rows(_body), Lines.label("rest")[1])
		rest.name = "Rest"
		add_row(rest)
	var life_labels := Lines.label("road_buy_life")
	var life := UiKit.button("%s — %d" % [life_labels[0], run.life_price()], func() -> void:
		var ok := bool(on_life.call(_player)) if on_life.is_valid() else false
		_said = Lines.line("road", "life_bought", "A life: LIVES %d.") % run.lives if ok else _said
		rebuild_rows(_body), life_labels[1])
	life.name = "Life"
	life.disabled = run.lives >= run.cap or not run.pack.can_pay(_player, run.life_price())
	add_row(life)
	if run.pack.is_cursed():
		var lift_labels := Lines.label("road_lift")
		var lift := UiKit.button("%s — %d" % [lift_labels[0] % RoadGoods.name_of(run.pack.curses[0]).to_upper(),
			run.lift_price()], func() -> void:
				var gone := str(on_lift.call(_player)) if on_lift.is_valid() else ""
				if gone != "":
					_said = Lines.line("road", "curse_lifted", "The curse lifts: %s.") % RoadGoods.name_of(gone)
				rebuild_rows(_body), lift_labels[1])
		lift.name = "Lift"
		lift.disabled = not run.pack.can_pay(_player, run.lift_price())
		add_row(lift)


func back() -> void:
	press_on()
