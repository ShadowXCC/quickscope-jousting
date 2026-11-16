extends RoadPage
class_name RoadGamePage
## A game of chance (M22, docs/UI_FLOW.md §4.12 "The games"): one short animated page at a den stop or
## a town's tavern. Choose a stake (and a face, a call or a cup), and the table plays it. Stakes are
## capped, three plays a visit, and the herald calls a streak.

## Where the table is: a den's stop key, or a town's "town.s.tavern".
var place_key := ""
var game: StringName = RoadGames.CROWN_SCOPE
## Called with (params) for a play, (cup) for Thimblerig's pick: returns [RoadGames]' result.
var on_play := Callable()
var on_pick := Callable()
var view: RoadGameView
var _player := 0
var _stake := RoadPurse.STAKE_MIN
var _face := 0
var _heads := true
var _said := PackedStringArray()
var _wins := 0
var _play_button: Button


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road", "The den"])


func _build() -> void:
	title = RoadGames.name_of(game)
	refresh_header()
	view = RoadGameView.new()
	view.name = "Table"
	view.game = game
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.finished.connect(_on_landed)
	# PLAY in the footer beside ONWARD, so it never scrolls below the table (found in a purse shot).
	_play_button = UiKit.button("", func() -> void: _play(), "")
	_play_button.name = "Play"
	_play_button.set_meta(&"big", true)
	add_action(_play_button)
	_body()
	TourneyPage.action("road_onward", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	add_text(Lines.line("road_game_lines", String(game), ""), &"Strong").name = "Line"
	if view.get_parent() != null:
		view.get_parent().remove_child(view)
	body.add_child(view)
	fill = view
	for i in _said.size():
		var said := add_text(_said[i], &"Note")
		said.name = "Said%d" % i
		said.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.3))
	_play_button.visible = false
	if view.is_playing():
		return
	if view.waiting_pick:
		for cup in 3:
			var c := cup
			var b := UiKit.button(Lines.line("road", "cup", "CUP %d") % (cup + 1), func() -> void: _pick(c),
				Lines.line("road", "cup_help", "The round is under this one"))
			b.name = "Cup%d" % (cup + 1)
			b.set_meta(&"big", true)
			add_row(b)
		return
	var left := RoadGames.plays_left(run, place_key)
	add_text(Lines.line("road", "plays_left", "%d of %d plays left") % [left, RoadPurse.PLAYS], &"Crumb").name = "Plays"
	if left <= 0:
		add_text(Lines.line("road", "table_closed", "The table is closed."), &"Note")
		return
	if run.pack.purses.size() > 1:
		var payers := []
		for i in run.pack.purses.size():
			payers.append([i, "%s · %d" % [String(people[i]) if i < people.size() else "Rider %d" % (i + 1),
				run.pack.purse(i)]])
		add_row(UiKit.spinner("Paying", payers, _player, func(v: int) -> void:
			_player = v
			rebuild_rows(_body), "Whose purse"))
	var cap := RoadPurse.stake_cap(run.stretch)
	match game:
		RoadGames.CROWN_SCOPE, RoadGames.ROTA, RoadGames.THIMBLERIG:
			var stakes := []
			var at := RoadPurse.STAKE_MIN
			while at <= cap:
				stakes.append([at, "%d crowns" % at])
				at += 5 if at < 25 else (10 if at < 60 else 15)
			if stakes.is_empty() or int((stakes[stakes.size() - 1] as Array)[0]) != cap:
				stakes.append([cap, "%d crowns" % cap])
			_stake = clampi(_stake, RoadPurse.STAKE_MIN, cap)
			var have := false
			for st: Array in stakes:
				have = have or int(st[0]) == _stake
			if not have:
				_stake = RoadPurse.STAKE_MIN
			add_row(UiKit.spinner("Stake", stakes, _stake, func(v: int) -> void:
				_stake = v
				_play_button.disabled = not run.pack.can_pay(_player, _stake),
				Lines.line("road", "stake_help", "Up to %d here") % cap))
	if game == RoadGames.CROWN_SCOPE:
		var faces := []
		for i in RoadGames.FACES.size():
			faces.append([i, Lines.line("road_faces", String(RoadGames.FACES[i]), String(RoadGames.FACES[i]).capitalize())])
		add_row(UiKit.spinner("Face", faces, _face, func(v: int) -> void: _face = v, "Paid per die that shows it"))
	if game == RoadGames.HEADS:
		add_row(UiKit.spinner("Call", [[true, "Heads (the crown)"], [false, "Tails (the scope)"]], _heads,
			func(v: bool) -> void: _heads = v, "Right: a life and crowns. Wrong: a headshot"))
	var labels := Lines.label("road_play_" + String(game))
	var text := labels[0]
	if game == RoadGames.RELIQUARY:
		text = "%s — %d" % [text, RoadGames.box_price(run.stretch)]
	var play := _play_button
	play.text = text
	play.tooltip_text = labels[1]
	play.visible = true
	play.disabled = false
	if game == RoadGames.HEADS and not RoadGames.will_toss(run.lives):
		play.disabled = true
		add_text(Lines.line("road", "heads_refuse", "No. You need that one."), &"Note").name = "Refused"
	elif game == RoadGames.RELIQUARY:
		play.disabled = not run.pack.can_pay(_player, RoadGames.box_price(run.stretch))
	elif game != RoadGames.HEADS:
		play.disabled = not run.pack.can_pay(_player, _stake)


func _play() -> void:
	if not on_play.is_valid():
		return
	var result: Dictionary = on_play.call({"stake": _stake, "face": _face, "heads": _heads, "player": _player})
	_show(result)


func _pick(cup: int) -> void:
	if not on_pick.is_valid():
		return
	var result: Dictionary = on_pick.call(cup)
	_show(result)


func _show(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		_said = PackedStringArray(result.get("lines", []))
		rebuild_rows(_body)
		return
	_said = PackedStringArray()
	_pending_lines = PackedStringArray(result.get("lines", []))
	_pending_won = bool(result.get("won", false))
	view.play(game, result)
	rebuild_rows(_body)


var _pending_lines := PackedStringArray()
var _pending_won := false


func _on_landed() -> void:
	_said = _pending_lines
	if not view.waiting_pick:
		_wins = _wins + 1 if _pending_won else 0
		if _wins >= 2:
			_said.append(Lines.line("road", "streak", "%d IN A ROW!") % _wins)
		var s := stack()
		if s != null:
			if _pending_won:
				s.sound.big()
			else:
				s.sound.move()
	rebuild_rows.call_deferred(_body)


## Unattended: one play on the least stake (and the first cup), then on down the road.
func press_on() -> void:
	if auto and RoadGames.plays_left(run, place_key) == RoadPurse.PLAYS and not view.is_playing():
		auto = false
		_play()
		if view.waiting_pick:
			_pick(0)
	super.press_on()


## Set by the director for an unattended run.
var auto := false


func back() -> void:
	if view != null and view.is_playing():
		view.skip()
		return
	press_on()
