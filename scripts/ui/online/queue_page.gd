extends TabbedPage
class_name QueuePage
## CASUAL JOUST and RANKED JOUST (M26, docs/UI_FLOW.md §4.13): FIND A JOUST, then time in queue,
## people searching and your ping. Ranked shows your tier ("Knight II", "Unranked · 3/5"), and has
## the TOP 100 and your HISTORY; casual has its history too.
##
## Leaving the page does not leave the queue: it runs in the background, and the banner says so on
## every other page ([QueueBanner]). CANCEL here leaves this page's queue; the other keeps running
## (settled at Start M26: both queues at once).
##
## Everything it shows is [Online]'s, read every frame; the rows are rebuilt only when what they are
## changes (signed in, queued, refused), so the focus never jumps under a pad.

const TAB_QUEUE := "Queue"
const TAB_TOP := "Top 100"
const TAB_HISTORY := "History"

## "casual" or "ranked".
var mode := "casual"

var _shape := ""
var _status: Label
var _wait: Label
var _ping: Label
var _top := {}
var _history := {}
var _loading := {}


func _init() -> void:
	super._init()
	prompts = [["tabs", "Tabs"]]


func _build() -> void:
	tabs = PackedStringArray([TAB_QUEUE, TAB_TOP, TAB_HISTORY]) if mode == "ranked" else PackedStringArray([TAB_QUEUE, TAB_HISTORY])
	# Online first: entering can settle the link at once (no Steam: failed, and why), and the rows
	# are built from it. Built first, the page read "Waking the lists…" for ever (menu_check).
	Online.changed.connect(_on_changed)
	Online.enter()
	super._build()
	if Online.link != Online.Link.FAILED:
		_load_me()


## Gone from the stack (closed, or the stack cleared for a ride): one exit, whichever way.
func _exit_tree() -> void:
	super._exit_tree()
	if Online.changed.is_connected(_on_changed):
		Online.changed.disconnect(_on_changed)
		Online.exit()


func _can_reset(_name: String) -> bool:
	return false


func _load_me() -> void:
	if not Online.available() or not SteamLink.up:
		return
	await Online.fetch_me()
	if is_inside_tree() and tab_name() == TAB_QUEUE:
		_refresh_shape(true)


## What the queue tab's rows are made of: rebuilt when it changes, never otherwise.
func _shape_now() -> String:
	return "%d|%s|%s|%s|%s|%s|%s" % [Online.link, Online.greeted, Online.link_error, ",".join(Online.queued), Online.can_queue,
		JSON.stringify(Online.switches.get(mode, {})), String(Online.me.get("label", ""))]


func _on_changed() -> void:
	_refresh_shape(false)


func _refresh_shape(force: bool) -> void:
	# Before the tabs exist (Online answering during the page's own build), there is nothing to redo.
	if not is_inside_tree() or tab_row == null or tab_name() != TAB_QUEUE:
		return
	var now := _shape_now()
	if force or now != _shape:
		var focused := UiKit.focus_owner(self)
		show_tab(tab, String(focused.name) if focused != null and is_ancestor_of(focused) else "first")


func _build_tab(which: String) -> void:
	_status = null
	_wait = null
	_ping = null
	match which:
		TAB_QUEUE:
			_queue_tab()
		TAB_TOP:
			_top_tab()
		TAB_HISTORY:
			_history_tab()


# --- The queue ---

func _queue_tab() -> void:
	_shape = _shape_now()
	var label := String(Online.me.get("label", Online.standing.get("label", "")))
	if mode == "ranked":
		var tier := add_text(label if label != "" else Lines.line("online", "unranked", "Unranked"), &"Title")
		tier.name = "Standing"
		var r: Dictionary = Online.me.get("ranked", {})
		if not r.is_empty():
			add_text(Lines.line("online", "record", "%d W · %d L") % [int(r.get("wins", 0)), int(r.get("losses", 0))], &"Crumb").name = "Record"
	else:
		var c: Dictionary = Online.me.get("casual", {})
		if not c.is_empty():
			add_text(Lines.line("online", "record", "%d W · %d L") % [int(c.get("wins", 0)), int(c.get("losses", 0))], &"Crumb").name = "Record"
	_status = add_text("", &"Strong")
	_status.name = "Status"
	var why := _why_not()
	if Online.link == Online.Link.FAILED:
		_status.text = Online.link_error
		if Online.unavailable_reason() == "":
			var retry := UiKit.button(Lines.line("online", "retry", "RETRY"), func() -> void:
				Online.retry()
				_refresh_shape(true), Lines.line("online", "retry_help", "Try the lists again"))
			retry.name = "Retry"
			add_row(retry)
		return
	# Online, but not yet told whether this build may queue: still waking, not "Update the game." (M27).
	if Online.link != Online.Link.ONLINE or not (Online.greeted or Online.staged):
		_status.text = Lines.line("online", "waking", "Waking the lists…")
		add_text(Lines.line("online", "waking_help", "The first visit of the day can take a minute or two."), &"Crumb").name = "WakingHelp"
		return
	var mine := Online.is_queued(mode)
	if why != "" and not mine:
		_status.text = why
	if mine:
		var go := UiKit.button(Lines.line("online", "cancel", "CANCEL"), func() -> void:
			Online.cancel(PackedStringArray([mode])), Lines.line("online", "cancel_help", "Leave the queue"))
		go.name = "Cancel"
		add_row(go)
		_wait = add_text("", &"Strong")
		_wait.name = "Wait"
		_ping = add_text("", &"Crumb")
		_ping.name = "Ping"
	else:
		var labels := Lines.label("find_joust")
		var go := UiKit.button(labels[0], func() -> void: find(), labels[1])
		go.name = "Find"
		go.set_meta(&"big", true)
		if why != "":
			go.disabled = true
			go.focus_mode = Control.FOCUS_NONE
		add_row(go)
	var other := "casual" if mode == "ranked" else "ranked"
	if Online.is_queued(other):
		add_text(Lines.line("online", "also_queued", "Also in the %s queue.") % other, &"Crumb").name = "Also"
	_tick_labels()


## Why FIND A JOUST would not take, in a line, or empty.
func _why_not() -> String:
	if not Online.can_queue:
		return Online.why_not if Online.why_not != "" else Lines.line("online", "update_game", "Update the game.")
	var sw: Dictionary = Online.switches.get(mode, {})
	if not bool(sw.get("open", false)):
		var m := String(sw.get("message", ""))
		return m if m != "" else Lines.line("online", "closed", "Not open yet.")
	return ""


## FIND A JOUST. Public for the checks.
func find() -> void:
	if _why_not() != "" or Online.link != Online.Link.ONLINE:
		return
	Online.queue(PackedStringArray([mode]))


func _process(_delta: float) -> void:
	_tick_labels()


func _tick_labels() -> void:
	if _wait != null and is_instance_valid(_wait):
		_wait.text = Lines.line("online", "in_queue", "In queue %s · %d searching") % [
			Online.clock_text(Online.waited()), int(Online.searching.get(mode, 0))]
		if Online.servers_busy:
			_wait.text += " · " + Lines.line("online", "servers_busy", "Servers busy. Waiting…")
	if _ping != null and is_instance_valid(_ping):
		_ping.text = (Lines.line("online", "ping", "Ping %d ms") % Online.ping_ms) if Online.ping_ms >= 0 else ""
		if Online.high_ping():
			_ping.text += " · " + Lines.line("online", "high_ping", "High ping. Shots may land late.")
	if _status != null and is_instance_valid(_status) and Online.link == Online.Link.SIGNING_IN:
		pass


# --- The top 100 (ranked) ---

func _top_tab() -> void:
	if _top.is_empty():
		_loading_line("top", func() -> void: _top = await Online.fetch_top())
		return
	var rows: Array = _top.get("top", [])
	if rows.is_empty():
		add_text(Lines.line("online", "nobody_ranked", "Nobody is ranked yet."), &"Strong")
		return
	for r: Dictionary in rows:
		add_row(_board_row(r))
	var me_row: Variant = _top.get("me")
	if me_row is Dictionary and int(me_row.get("place", 0)) > rows.size():
		add_heading(Lines.line("online", "your_place", "Your place"))
		add_row(_board_row(me_row))


func _board_row(r: Dictionary) -> Control:
	var b := UiKit.button("%d. %s — %s" % [int(r.get("place", 0)), String(r.get("persona", "?")), String(r.get("label", ""))],
		func() -> void: pass, Lines.line("online", "board_help", "%d W · %d L") % [int(r.get("wins", 0)), int(r.get("losses", 0))])
	b.name = "Place%d" % int(r.get("place", 0))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if String(r.get("persona", "")) == Online.persona and Online.persona != "":
		b.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.35))
	return b


# --- History ---

func _history_tab() -> void:
	if _history.is_empty():
		_loading_line("history", func() -> void: _history = await Online.fetch_history(mode))
		return
	var rows: Array = _history.get("matches", [])
	if rows.is_empty():
		add_text(Lines.line("online", "no_history", "No matches yet."), &"Strong")
		return
	for i in rows.size():
		var m: Dictionary = rows[i]
		var score: Array = m.get("score", [0, 0])
		var opponents: Array = m.get("opponents", [])
		var outcome := String(m.get("outcome", ""))
		var said := Lines.line("online_outcomes", outcome, outcome.capitalize())
		var line := "vs %s · %s — %s · %s" % [", ".join(opponents) if not opponents.is_empty() else "?",
			_n(score[0]), _n(score[1]), said]
		var rating: Variant = m.get("rating")
		if rating is Dictionary:
			line += " · %s %s" % [String(rating.get("after", "")), "↑" if bool(rating.get("up", true)) else "↓"]
		var b := UiKit.button(line, func() -> void: pass, String(m.get("at", "")).left(16).replace("T", " "))
		b.name = "Match%d" % i
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_row(b)


static func _n(v: Variant) -> String:
	return str(int(v)) if v is float or v is int else "–"


## "Reading the rolls…" while a list loads, then the tab again.
func _loading_line(what: String, load: Callable) -> void:
	add_text(Lines.line("online", "loading", "Reading the rolls…"), &"Strong").name = "Loading"
	if not Online.available() or not SteamLink.up:
		return
	if _loading.get(what, false):
		return
	_loading[what] = true
	await load.call()
	_loading[what] = false
	if is_inside_tree() and (tab_name() == TAB_TOP and what == "top" or tab_name() == TAB_HISTORY and what == "history"):
		var got: Dictionary = _top if what == "top" else _history
		if got.is_empty():
			# Nothing came back: say so rather than loading for ever.
			if what == "top":
				_top = {"top": []}
			else:
				_history = {"matches": []}
		show_tab(tab, "")
