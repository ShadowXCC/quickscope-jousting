extends MenuPage
class_name FoundPage
## "Match found" (M26, docs/UI_FLOW.md §4.13): ACCEPT within 15 s, over whatever is on screen - the
## menus' stack, the room screen's, or the pause menu's during a local match, which the arena opens
## first so the riders' hands come off. One prompt at a time, on whichever stack is showing.
##
## It reads [member Online.prompt] every frame and closes itself once the prompt is gone: declined,
## timed out, turned down by the other, or answered with a server - when [signal Online.ride] takes
## over.

var mode := "casual"
var _clock: Label
var _status: Label
var _accept: Button
var _decline: Button
var _done := false


func _init() -> void:
	back_text = ""
	dim = 0.78


func _build() -> void:
	title = Lines.line("online", "found", "Match found")
	refresh_header()
	var p: Dictionary = Online.prompt
	var two := int(p.get("team", 1)) == 2
	add_text(Lines.label(mode)[0] + (" · 2v2" if two else ""), &"Title").name = "Mode"
	# A 2v2's (M28): who rides beside you, and where.
	if two and String(p.get("partner", "")) != "":
		var seat := String(p.get("seat", "primary"))
		var line := Lines.line("online", "found_pair", "With %s · on this couch") % String(p.partner) if seat == "pair" \
			else Lines.line("online", "found_with", "With %s · you ride %s") % [String(p.partner),
				Lines.line("online", "seat_" + seat, seat.capitalize()).to_lower()]
		add_text(line, &"Strong").name = "Partner"
	_clock = add_text("", &"Title")
	_clock.name = "Clock"
	_status = add_text("", &"Strong")
	_status.name = "Status"
	var yes := Lines.label("accept")
	_accept = UiKit.button(yes[0], accept, yes[1])
	_accept.name = "Accept"
	_accept.set_meta(&"big", true)
	add_action(_accept)
	var no := Lines.label("decline")
	_decline = UiKit.button(no[0], decline, no[1])
	_decline.name = "Decline"
	add_action(_decline)
	_tick()


## ACCEPT. Public for the checks.
func accept() -> void:
	Online.accept()
	_accept.disabled = true
	_accept.focus_mode = Control.FOCUS_NONE
	_decline.grab_focus()
	_tick()


func decline() -> void:
	Online.decline()
	_close()


func _close() -> void:
	if not _done:
		_done = true
		closed.emit()


func back() -> void:
	decline()


func focus_first() -> void:
	if _accept != null and not _accept.disabled:
		_accept.grab_focus()
	elif _decline != null:
		_decline.grab_focus()


func _process(_delta: float) -> void:
	_tick()


func _tick() -> void:
	if _clock == null:
		return
	var p: Dictionary = Online.prompt
	if p.is_empty():
		_close()
		return
	var mine := bool(p.get("you", false))
	_clock.text = Online.clock_text(Online.prompt_left()) if not mine else ""
	_clock.visible = not mine
	if not mine:
		_status.text = ""
	elif bool(p.get("busy", false)):
		_status.text = Lines.line("online", "servers_busy", "Servers busy. Waiting…")
	elif int(p.get("count", 0)) >= int(p.get("of", 2)):
		_status.text = Lines.line("online", "preparing", "Preparing the lists…")
	elif int(p.get("of", 2)) > 2:
		_status.text = Lines.line("online", "waiting_others", "Waiting for the others…")
	else:
		_status.text = Lines.line("online", "waiting_other", "Waiting for your opponent…")
	if mine and not _accept.disabled:
		_accept.disabled = true
		_accept.focus_mode = Control.FOCUS_NONE
