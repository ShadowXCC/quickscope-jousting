extends MenuPage
class_name ResultsPage
## The Reckoning (M15, docs/UI_FLOW.md §4.8): the final score, every rider's kills, headshots,
## no-scopes and horse hits, and the callouts - "Most no-scopes", "Horse's least favourite". It
## replaces the HUD's "THE MATCH IS YOURS … R — RIDE AGAIN" banner.
##
## [b]A room's results are the host's[/b], one dictionary sent to everybody, so every screen reads
## the same page ([Room]). From a room it goes back to the room when its reader is done (decided at
## Start M15: each continues alone); a Duel or a practice offers Ride again / Change setup / Main
## menu, as docs/UI_FLOW.md §4.2 promised.

signal to_room()
signal ride_again()
signal change_setup()
signal main_menu()
## A command-line client with no room: roll the scroll up and keep watching.
signal watch()
## A matchmade match's ways on (M26): the same queue again, or The Lists.
signal requeue()
signal to_lists()

var results := {}
## Lanes this machine's players rode, to say whose match it was.
var mine: Array[int] = []
## In a room, or on its own.
var in_room := false
## A dedicated server's one match (M24): its note ("Ann forfeits.") under the score, and the way out.
var matchmade := false
## Whether this machine may ride again: the host of a session that is not a room.
var may_rematch := true
## The room, for its chat on the right.
var room: Room
## What this machine's players earned this match (M16): "Sir Aldric earned Woodland". Local to
## this screen - every peer announces its own - and announced with the airhorn and a sparkle.
var spoils: PackedStringArray = []
## A tourney's one way on (M20): TO THE BRACKET, whether the match was won or lost (decided at
## planning: the Reckoning, then the bracket). Unset everywhere else.
var onward := Callable()
var onward_labels := PackedStringArray()
## The ranked line under the score (M26): "Knight II ↑", "Promoted: Knight I", "Placement 4/5".
var _rating: Label
var _rematch: Button


func _init() -> void:
	back_text = ""
	dim = 0.7


func _build() -> void:
	var winner := int(results.get("winner", -1))
	if mine.is_empty():
		title = Lines.line("results", "watched") % RailsPath.lane_name(winner) if winner >= 0 else Lines.title("results")
	else:
		title = Lines.line("results", "won" if mine.has(winner) else "lost")
	refresh_header()
	var score: Array = results.get("score", [0, 0])
	var big := add_text("Lane A  %d — %d  Lane B" % [int(score[0]), int(score[1])], &"Title")
	big.name = "Score"
	# One small line naming the conditions (M18, docs/UI_FLOW.md §4.8).
	var note := String(results.get("note", "")) if results.get("note", "") is String else ""
	if note != "":
		add_text(note, &"Strong").name = "Outcome"
	if matchmade and room != null and room.mode == "ranked":
		_rating = add_text(Lines.line("online", "rating_wait", "Weighing the ranks…"), &"Strong")
		_rating.name = "Rating"
		_rating.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.2))
	var world := String(results.get("world", ""))
	if world != "":
		add_text(world, &"Crumb").name = "Conditions"
	add_text(String(results.get("rules", "")), &"Crumb")
	body.add_child(_table())
	if not spoils.is_empty():
		add_heading(Lines.line("results", "spoils"))
		for i in spoils.size():
			var won := add_text(spoils[i], &"Strong")
			won.name = "Spoil%d" % i
			won.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.2))
		_announce.call_deferred()
	var callouts: Dictionary = results.get("callouts", {})
	if not callouts.is_empty():
		add_heading(Lines.line("results", "callouts"))
		for id: String in callouts:
			var target := int(callouts[id])
			add_text("%s — %s" % [Lines.line("callouts", id, id), _name_of(target)], &"Strong")
	if onward.is_valid():
		_action(onward_labels if onward_labels.size() >= 2 else Lines.label("to_bracket"), "Onward",
			func() -> void: onward.call())
	elif matchmade:
		# REQUEUE, REMATCH (casual only, lit when both press it) and BACK TO THE LISTS (M26). Ranked
		# never rematches, so ratings cannot be farmed.
		_action(Lines.label("requeue"), "Requeue", func() -> void: requeue.emit())
		if room != null and room.mode == "casual":
			var labels := Lines.label("rematch")
			_rematch = UiKit.button(labels[0], func() -> void:
				if room != null:
					room.ask_rematch(not room.rematch_votes.has(NetClock.player_token)), labels[1])
			_rematch.name = "Rematch"
			add_action(_rematch)
		_action(Lines.label("to_lists"), "ToLists", func() -> void: to_lists.emit())
	elif in_room:
		var back := Lines.label("to_room")
		_action(back, "ToRoom", func() -> void: to_room.emit())
		if room != null and not room.local:
			set_pane(ChatLog.new(room, 12))
	elif may_rematch:
		_action(Lines.label("ride_again"), "RideAgain", func() -> void: ride_again.emit())
		_action(Lines.label("change_setup"), "ChangeSetup", func() -> void: change_setup.emit())
		_action(Lines.label("main_menu"), "MainMenu", func() -> void: main_menu.emit())
	else:
		_action(Lines.label("watch"), "Watch", func() -> void: watch.emit())
		_action(Lines.label("main_menu"), "MainMenu", func() -> void: main_menu.emit())


func _action(labels: PackedStringArray, id: String, go: Callable) -> void:
	var b := UiKit.button(labels[0], go, labels[1])
	b.name = id
	b.set_meta(&"big", id in ["ToRoom", "RideAgain", "Onward"])
	add_action(b)


## The ranked line arrived from the service (M26); empty hides it.
func show_rating(text: String) -> void:
	if _rating == null or not is_instance_valid(_rating):
		return
	_rating.text = text
	_rating.visible = text != ""


func _process(_delta: float) -> void:
	if _rematch == null or not is_instance_valid(_rematch) or room == null:
		return
	# "REMATCH 1/2", lit while the server will take one; "Opponent left." once it won't.
	var count := room.rematch_count()
	var mine := room.rematch_votes.has(NetClock.player_token)
	var labels := Lines.label("rematch")
	_rematch.disabled = not room.rematch_open
	if not room.rematch_open:
		_rematch.text = Lines.line("online", "no_rematch", "No rematch.") if room.concluded else labels[0]
	else:
		_rematch.text = "%s %d/%d" % [labels[0], count.x, maxi(count.y, 2)]
	_rematch.set_meta(&"big", mine)


## Every rider's count as a table: a wrapped line of dots never lined up under its heading, which
## the first shot of this page showed. Read-only, so nothing in it takes the focus.
func _table() -> GridContainer:
	var grid := GridContainer.new()
	grid.name = "Table"
	grid.columns = 6
	grid.add_theme_constant_override(&"h_separation", UiKit.px(10))
	var heads := ["Lane", "Rider"] + Array(Lines.line("results", "columns").split(" · "))
	for i in heads.size():
		var h := UiKit.label(String(heads[i]), &"Heading")
		if i >= 2:
			h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(h)
	for rider: Dictionary in results.get("riders", []):
		var s: Dictionary = rider.get("stats", {})
		# The lane, not the chair: a results page is about which side won, and "A · primary" in a
		# column of its own left the names no room (seen in a shot).
		var cells := [RailsPath.lane_name(int(rider.get("lane", 0))), String(rider.get("name", "?")),
			str(int(s.get("kills", 0))), str(int(s.get("headshots", 0))),
			str(int(s.get("noscopes", 0))), str(int(s.get("horse_hits", 0)))]
		for i in cells.size():
			var c := UiKit.label(cells[i], &"Note" if i == 0 else &"Strong")
			c.name = "Rider%d_%d" % [int(rider.target), i]
			if i != 1:
				c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			else:
				# Only the name may be cut short, and never below a width a name can be read at: a
				# trimmed label has no minimum of its own, and the grid squeezes it to nothing.
				c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				c.custom_minimum_size.x = UiKit.px(260)
				c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if mine.has(int(rider.lane)):
				c.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.35))
			if i == 1 and String(rider.get("title", "")) != "":
				grid.add_child(_with_title(c, String(rider.title)))
			else:
				grid.add_child(c)
	return grid


## A name over its title (M16), one cell of the table.
func _with_title(name_label: Label, title_text: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = "%sBox" % name_label.name
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override(&"separation", 0)
	box.add_child(name_label)
	var t := UiKit.label(title_text, &"Crumb")
	t.name = "%sTitle" % name_label.name
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(t)
	return box


## The airhorn and a sparkle over the spoils (M16, settled at Start M16). The sparkle follows
## Reduced flashing, as every effect does (UiFx).
func _announce() -> void:
	var s := stack()
	if s == null or not is_inside_tree():
		return
	s.sound.big()
	if s.fx != null:
		for i in spoils.size():
			var won := body.get_node_or_null("Spoil%d" % i) as Control
			if won != null:
				s.fx.flash(won)


## "A · shooter  Alice   2 · 1 · 0 · 1": one rider's count as a line, for logs.
static func rider_line(rider: Dictionary) -> String:
	var s: Dictionary = rider.get("stats", {})
	return "%s · %s   %s   %d · %d · %d · %d" % [
		RailsPath.lane_name(int(rider.get("lane", 0))),
		Hitboxes.seat_name(int(rider.get("seat", 0))),
		String(rider.get("name", "?")),
		int(s.get("kills", 0)), int(s.get("headshots", 0)),
		int(s.get("noscopes", 0)), int(s.get("horse_hits", 0))]


func _name_of(target: int) -> String:
	for rider: Dictionary in results.get("riders", []):
		if int(rider.target) == target:
			return String(rider.name)
	return "?"


## Cancel is the gentlest way out: back to the room, or back where the ride was picked.
func back() -> void:
	if onward.is_valid():
		onward.call()
	elif matchmade:
		to_lists.emit()
	elif in_room:
		to_room.emit()
	elif may_rematch:
		change_setup.emit()
	else:
		watch.emit()


## Focus the main action first: "one more" is one press (docs/UI_FLOW.md §4.2).
func focus_first() -> void:
	for id: String in ["Onward", "ToRoom", "RideAgain", "Watch", "Requeue"]:
		var b := _actions.get_node_or_null(id) as Control
		if b != null and b.is_visible_in_tree():
			b.grab_focus()
			return
	super.focus_first()


## The tourney's way on, pressed for an unattended run.
func press_onward() -> void:
	if onward.is_valid():
		onward.call()
