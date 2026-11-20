extends TourneyPage
class_name TourneyDrawPage
## The draw (M20, docs/UI_FLOW.md §4.11): the bracket builds itself before match one. The names
## slam into their slots with your first opponent last, the venue and the code along the top, then
## RIDE. There is no redraw (decided at planning). Any press skips the slam.

const SLAM_SEC := 0.06
const LAST_HOLD_SEC := 0.45

var view: BracketView
## Called to ride (Boot's director); [member on_next] is the same.
var on_ride := Callable()

var _order: Array[int] = []
var _left := 0.0
var _slamming := false


func _init() -> void:
	super._init()
	wide = true
	back_text = ""
	title = Lines.title("tourney_draw")
	crumbs = PackedStringArray(["Single player", "Tourney", "The draw"])


func _build() -> void:
	on_next = on_ride
	add_venue()
	view = BracketView.new()
	view.name = "Bracket"
	view.tourney = tourney
	view.people = people
	view.me = me
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(0, UiKit.px(300))
	fill = view
	body.add_child(view)
	view.veil_all()
	view.start_zoom()
	if on_ride.is_valid():
		TourneyPage.action("tourney_ride", func() -> void: press_on(), self)
	# Every leaf but the first person's own in a shuffled order, and their first opponent last.
	var home := maxi(0, tourney.slots.find(tourney.entrant_of(me)))
	var opponent := home ^ 1
	var rng := tourney.rng_for("draw_reveal")
	for q in tourney.config.size:
		if q != home and q != opponent:
			_order.append(q)
	for i in range(_order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := _order[i]
		_order[i] = _order[j]
		_order[j] = t
	_order.push_front(home)
	_order.append(opponent)
	_slamming = true
	_left = 0.3


func _process(delta: float) -> void:
	if not _slamming:
		return
	_left -= delta
	if _left > 0.0:
		return
	if _order.is_empty():
		_slamming = false
		return
	var q: int = _order.pop_front()
	view.unveil(q)
	var s := stack()
	if s != null and (_order.size() % 3 == 0 or _order.is_empty()):
		s.sound.slam()
	_left = LAST_HOLD_SEC if _order.size() == 1 else SLAM_SEC
	if _order.is_empty():
		_slamming = false
		_reveal_opponent(q)


func _reveal_opponent(q: int) -> void:
	var s := stack()
	if s != null:
		s.sound.big()
		var b := view.box_of(tourney.slots[q])
		if b != null and s.fx != null:
			s.fx.flash(b)


## Any press while the names slam in puts them all up at once.
func _input(event: InputEvent) -> void:
	if not _slamming or not is_visible_in_tree():
		return
	if (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) \
			and event.is_pressed() and not event.is_echo():
		skip()
		get_viewport().set_input_as_handled()


func skip() -> void:
	_slamming = false
	while not _order.is_empty():
		view.unveil(_order.pop_front())


func press_on() -> void:
	if _slamming:
		skip()
	super.press_on()
