extends TourneyPage
class_name TourneyBracketPage
## The bracket between matches (M20, docs/UI_FLOW.md §4.11, "The bracket page").
##
## [b]The round animates in[/b]: winners' lines draw forward match by match, your own first and your
## next opponent last, and any press skips to the end. An upset gets a stamp, the airhorn and a
## sparkle. [b]Any entrant can be scouted[/b]: focus a box to read its card - device, tier and style
## (shown, not hidden), results this tourney, and your record against it.
##
## NEXT MATCH starts the next one, and Back asks whether to WITHDRAW. When the tourney is over this
## is the finished bracket, with the champion at its centre, and the way on is ONWARD.

const STEP_SEC := 0.32

var view: BracketView
## How many results were already up last time: the rest animate in.
var reveal_from := 0
## Whether this is the end: ONWARD instead of NEXT MATCH, and no withdrawing.
var finished := false
var on_withdraw := Callable()
## Each local player's profile, for "your record against them".
var profiles: Array = []

var _queue: PackedStringArray = []
var _left := 0.0
var _scout: Label
var _scout_icon: Control
var _scout_row: HBoxContainer


func _init() -> void:
	super._init()
	wide = true
	back_text = ""
	title = Lines.title("tourney_bracket")
	crumbs = PackedStringArray(["Single player", "Tourney", "The bracket"])
	prompts = [["tabs", "Zoom"]]


func _build() -> void:
	if finished:
		title = Lines.title("tourney_final_bracket")
		refresh_header()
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
	view.scouted.connect(_scouted)
	view.revealed.connect(_on_revealed)
	_scout_row = HBoxContainer.new()
	_scout_row.name = "Scout"
	_scout_row.add_theme_constant_override(&"separation", UiKit.px(10))
	_scout_row.custom_minimum_size.y = UiKit.px(54)
	body.add_child(_scout_row)
	_scout = UiKit.label("", &"Note")
	_scout.name = "Card"
	_scout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scout_row.add_child(_scout)
	var keys: Array = tourney.results.keys()
	for i in keys.size():
		if i < reveal_from:
			view.shown[keys[i]] = true
	view.refresh()
	_queue = _reveal_order(keys.slice(reveal_from))
	view.start_zoom()
	_add_actions()
	_left = 0.4
	_scouted(maxi(tourney.entrant_of(me), tourney.stood_in_for(me)))


## NEXT MATCH and WITHDRAW, or ONWARD at the end. A Grand Tourney's page has its own (M27).
func _add_actions() -> void:
	if finished:
		TourneyPage.action("onward", func() -> void: press_on(), self)
	else:
		TourneyPage.action("next_match", func() -> void: press_on(), self)
		var w := Lines.label("withdraw")
		var b := UiKit.button(w[0], _ask_withdraw, w[1])
		b.name = "Withdraw"
		add_action(b)


## Your own match first, then the rest of the round, then whichever match decided who you ride
## next (decided at planning: "your next opponent is revealed last").
func _reveal_order(fresh: Array) -> PackedStringArray:
	var mine: Array = []
	var rest: Array = []
	var decider := ""
	var next := tourney.next_ride()
	if next != "" and next != Tourney.THIRD:
		var r := Tourney.round_of(next, tourney.round_count())
		var m := Tourney.match_of(next)
		if r > 0:
			for feeder: String in [Tourney.key_of(r - 1, 2 * m), Tourney.key_of(r - 1, 2 * m + 1)]:
				var sides := tourney.sides_of(feeder)
				if not tourney.is_person(sides[0]) and not tourney.is_person(sides[1]):
					decider = feeder
	for key: Variant in fresh:
		var k := String(key)
		if k == decider:
			continue
		if tourney.is_ridden(k):
			mine.append(k)
		else:
			rest.append(k)
	var out := PackedStringArray()
	for k: Variant in mine + rest:
		out.append(String(k))
	if decider != "" and fresh.has(decider):
		out.append(decider)
	return out


func _process(delta: float) -> void:
	if _queue.is_empty():
		return
	_left -= delta
	if _left > 0.0:
		return
	var key := _queue[0]
	_queue.remove_at(0)
	view.reveal(key)
	_left = STEP_SEC


func _on_revealed(key: String, upset: bool) -> void:
	var s := stack()
	if s == null:
		return
	s.sound.move()
	if upset:
		print("[tourney] upset: %s" % key)
		s.sound.big()
		var winner := tourney.winner_of(key)
		var b := view.box_of(winner)
		if b != null and s.fx != null:
			s.fx.sparkle(b.get_global_rect().get_center())
			s.fx.flash(b)


func skip() -> void:
	while not _queue.is_empty():
		var key := _queue[0]
		_queue.remove_at(0)
		view.shown[key] = true
	view.show_all()


func animating() -> bool:
	return not _queue.is_empty()


## Any press while the round animates in skips to the end.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_tab_next") or event.is_action_pressed(&"ui_tab_prev"):
		view.toggle_zoom()
		get_viewport().set_input_as_handled()
		return
	if animating() and (event is InputEventKey or event is InputEventJoypadButton) \
			and event.is_pressed() and not event.is_echo():
		skip()
		get_viewport().set_input_as_handled()


func press_on() -> void:
	skip()
	super.press_on()


## Back asks whether to WITHDRAW, with "Keep riding" focused; at the end it just goes on.
func back() -> void:
	if finished:
		press_on()
	else:
		_ask_withdraw()


func _ask_withdraw() -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("tourney_withdraw")
	confirm.detail = Lines.line("tourney", "withdraw_detail",
		"Back to the menus. This match starts again at 0-0 when you resume.")
	confirm.no_text = Lines.line("tourney", "keep_riding", "Keep riding")
	confirm.yes_text = Lines.label("withdraw")[0]
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		if on_withdraw.is_valid():
			on_withdraw.call())
	open_over(confirm)


# --- Scouting ---

## An entrant's card: device, name, tier and style, results this tourney, and your record with them.
func _scouted(e: int) -> void:
	if _scout == null or e < 0:
		return
	if _scout_icon != null:
		_scout_icon.queue_free()
		_scout_icon = null
	var lines := PackedStringArray()
	var k := tourney.knight_of(e)
	if k != null:
		_scout_icon = KnightCard.icon(k.device, 48)
		_scout_row.add_child(_scout_icon)
		_scout_row.move_child(_scout_icon, 0)
		var head := "%s — %s" % [k.full_name(), k.label()]
		var ks: Array = tourney.entrants[e].knights
		if ks.size() > 1:
			var second := Roster.knight(String(ks[1]))
			if second != null:
				head += Lines.line("tourney", "with_second", "  ·  with %s") % second.short_name()
		lines.append(head)
		var p: Profile = profiles[0] if not profiles.is_empty() else null
		lines.append(KnightCard.record_line(p, k.id))
	else:
		lines.append("%s — %s" % [tourney.name_of(e, people), tourney.placing_text(e)])
	lines.append(results_line(e))
	_scout.text = "\n".join(lines)


## "Beat Dame Lagspike 2-1 · Beat Ser Pwn 2-0", or "Yet to ride".
func results_line(e: int) -> String:
	var out := PackedStringArray()
	for key: Variant in tourney.results:
		if not view.shown.has(key):
			continue
		var r: Dictionary = tourney.results[key]
		var sides: Array = r.sides
		if not sides.has(e):
			continue
		var mine := sides.find(e)
		var other := int(sides[1 - mine])
		var score: Array = r.score
		var won := int(r.winner) == e
		out.append("%s %s %d-%d" % [Lines.line("tourney", "beat" if won else "lost_to",
			"Beat" if won else "Lost to"), tourney.name_of(other, people), int(score[mine]),
			int(score[1 - mine])])
	if out.is_empty():
		return Lines.line("tourney", "yet_to_ride", "Yet to ride")
	return " · ".join(out)
