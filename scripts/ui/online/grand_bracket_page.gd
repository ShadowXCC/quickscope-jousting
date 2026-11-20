extends TourneyBracketPage
class_name GrandBracketPage
## The GRAND TOURNEY's bracket between matches (M27, docs/UI_FLOW.md §4.13): the single-player
## bracket, mirrored from the server, with a way on for each part a person plays in it.
##
## [br]- [b]Riding next:[/b] READY. Whoever is still unready rides 30 s later (settled at Start M27).
## [br]- [b]Still in, not riding next:[/b] WATCH, which lifts the page to watch the match.
## [br]- [b]Out:[/b] SPECTATE to the ceremony, or LEAVE with the placing (decided at planning).
##
## Back asks whether to leave: a person still in hears that a knight rides for them.

var director: GrandDirector

var _status: Label
var _ready_button: Button
var _readied := false


func _init() -> void:
	super._init()
	crumbs = PackedStringArray(["Online", "Grand Tourney", "The bracket"])
	title = Lines.title("grand_bracket")


func _build() -> void:
	_status = UiKit.label("", &"Strong")
	_status.name = "Status"
	add_header(_status)
	super._build()
	refresh_status()


func _add_actions() -> void:
	if finished:
		TourneyPage.action("onward", func() -> void: press_on(), self)
		return
	if director.out():
		TourneyPage.action("spectate", func() -> void: lift(), self)
		var l := Lines.label("grand_leave")
		var b := UiKit.button(l[0], director.leave_tourney, l[1])
		b.name = "Leave"
		add_action(b)
		return
	if director.riding_next() and director.phase == TourneyDirector.Phase.BRACKET:
		_ready_button = TourneyPage.action("grand_ready", func() -> void: ready_up(), self)
		return
	TourneyPage.action("watch", func() -> void: lift(), self)


func _process(delta: float) -> void:
	super._process(delta)
	if _status != null and director != null and director.ready_by_msec > 0:
		refresh_status()


## The line over the bracket: what is next, and how long the ready-up has left.
func refresh_status() -> void:
	if _status == null or director == null or director.tourney == null:
		return
	var t := director.tourney
	var text := ""
	if finished:
		var champion := t.champion()
		text = Lines.line("grand", "champion_line", "Champion: %s") % t.name_of(champion) if champion >= 0 else ""
	elif director.phase == TourneyDirector.Phase.DRAW:
		text = Lines.line("grand", "waiting_for", "Waiting for %s") % ", ".join(director.waiting) \
			if not director.waiting.is_empty() else Lines.line("grand", "all_here", "Everyone is here.")
	elif director.key != "" and not finished:
		var sides := t.sides_of(director.key)
		var home := t.home_side(director.key)
		text = Lines.line("grand", "next_line", "%s: %s vs %s") % [t.round_name(director.key),
			t.name_of(sides[home]), t.name_of(sides[1 - home])]
		var left := director.ready_left()
		if director.riding_next():
			if _readied:
				text += "  ·  " + Lines.line("grand", "you_are_ready", "Ready")
			elif left >= 0:
				text += "  ·  " + Lines.line("grand", "ready_in", "Ready in %s") % Online.clock_text(left)
	if director.out() and director.me >= 0 and not finished:
		var placed := Lines.line("grand", "you_placed", "You placed %s") % t.placing_text_of_player(director.me)
		text = placed + ("  ·  " + text if text != "" else "")
	_status.text = text


## READY: this machine's rider is ready for the next match.
func ready_up() -> void:
	if _readied:
		return
	_readied = true
	director.ready_up()
	if _ready_button != null:
		_ready_button.text = Lines.line("grand", "ready_done", "READIED")
		_ready_button.disabled = true
	refresh_status()


## WATCH, SPECTATE: the page lifts and the match is watched.
func lift() -> void:
	skip()
	closed.emit()


func press_on() -> void:
	skip()
	if finished:
		director.after_results()
	elif _ready_button != null and not _readied:
		ready_up()
	else:
		lift()


func back() -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("grand_leave")
	confirm.detail = Lines.line("grand", "leave_out", "You keep your placing.") if director.out() \
		else Lines.line("grand", "leave_in", "A knight rides for you in 60 s.")
	confirm.no_text = Lines.line("grand", "stay", "Stay")
	confirm.yes_text = Lines.label("grand_leave")[0]
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		director.leave_tourney())
	open_over(confirm)
