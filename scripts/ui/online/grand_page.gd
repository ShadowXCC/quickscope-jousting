extends TabbedPage
class_name GrandPage
## GRAND TOURNEY (M27, docs/UI_FLOW.md §4.13): an online tourney of 8, people and knights.
##
## [b]TOURNEY:[/b] FIND A TOURNEY joins a public lobby, OPEN A LOBBY makes a private one, and a lobby
## code joins a friend's. Either way the lobby page comes up ([GrandLobbyPage]). A lobby and the joust
## queues don't mix: queued, the player is asked first ("Leave the queue?").
## [b]RECORD:[/b] the Grand Tourney's own online record - entries, wins and the best placing - and the
## Grand Crown. [b]HISTORY:[/b] the tourneys ridden, with their placings.

const TAB_TOURNEY := "Tourney"
const TAB_RECORD := "Record"
const TAB_HISTORY := "History"

var code := ""
## 1v1 or 2v2 (M28), for FIND A TOURNEY: each its own public lobbies. Kept for the session.
static var team := 1

var _shape := ""
var _status: Label
var _history := {}
var _loading := false
var _opened := false


func _init() -> void:
	super._init()
	prompts = [["tabs", "Tabs"]]


func _build() -> void:
	tabs = PackedStringArray([TAB_TOURNEY, TAB_RECORD, TAB_HISTORY])
	Online.changed.connect(_on_changed)
	Online.enter()
	super._build()
	if Online.link != Online.Link.FAILED:
		_load_me()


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
	if is_inside_tree() and tab_name() != TAB_HISTORY:
		_refresh_shape(true)


func _shape_now() -> String:
	return "%d|%s|%s|%s|%s|%s|%d|%s" % [Online.link, Online.greeted, Online.link_error, Online.can_queue,
		JSON.stringify(Online.switches.get("grand", {})), JSON.stringify(Online.me.get("grand", {})), team, Online.in_party()]


func _on_changed() -> void:
	# A lobby the service seated us in: its page, once.
	if Online.in_lobby() and not _opened and is_inside_tree() and stack() != null and stack().top() == self:
		_opened = true
		var lobby := GrandLobbyPage.new()
		lobby.closed.connect(func() -> void: _opened = false)
		open_over(lobby)
		return
	_refresh_shape(false)


func _refresh_shape(force: bool) -> void:
	if not is_inside_tree() or tab_row == null or tab_name() == TAB_HISTORY:
		return
	var now := _shape_now()
	if force or now != _shape:
		var focused := UiKit.focus_owner(self)
		show_tab(tab, String(focused.name) if focused != null and is_ancestor_of(focused) else "first")


func _build_tab(which: String) -> void:
	_status = null
	match which:
		TAB_TOURNEY:
			_tourney_tab()
		TAB_RECORD:
			_record_tab()
		TAB_HISTORY:
			_history_tab()


# --- The tourney ---

func _tourney_tab() -> void:
	_shape = _shape_now()
	var two := team == 2 or Online.in_party()
	add_text(Lines.line("grand", "blurb_2v2", "Eight teams ride: duos, couch pairs, solos paired, knights in every gap.") if two
		else Lines.line("grand", "blurb", "Eight ride: people, and knights in every empty place."), &"Note").name = "Blurb"
	_status = add_text("", &"Strong")
	_status.name = "Status"
	if Online.link == Online.Link.FAILED:
		_status.text = Online.link_error
		if Online.unavailable_reason() == "":
			var retry := UiKit.button(Lines.line("online", "retry", "RETRY"), func() -> void:
				Online.retry()
				_refresh_shape(true), Lines.line("online", "retry_help", "Try the lists again"))
			retry.name = "Retry"
			add_row(retry)
		return
	# Online, but not yet told whether this build may queue: still waking, not refused.
	if Online.link != Online.Link.ONLINE or not (Online.greeted or Online.staged):
		_status.text = Lines.line("online", "waking", "Waking the lists…")
		add_text(Lines.line("online", "waking_help", "The first visit of the day can take a minute or two."), &"Crumb").name = "WakingHelp"
		return
	var why := _why_not()
	_status.text = why
	# 1v1 or 2v2 (M28): a pair rides 2v2, so it has nothing to pick.
	if not Online.in_party():
		var size := UiKit.spinner(Lines.line("online", "size", "Size"), [[1, "1v1"], [2, "2v2"]], team, func(v: Variant) -> void:
			team = int(v)
			_refresh_shape(true), Lines.line("online", "size_help", "1v1, 2v2, or either"))
		size.name = "Size"
		add_row(size)
	var find_l := Lines.label("find_tourney")
	var go := UiKit.button(find_l[0], func() -> void: find(), find_l[1])
	go.name = "Find"
	go.set_meta(&"big", true)
	var open_l := Lines.label("open_lobby")
	var open := UiKit.button(open_l[0], func() -> void: open_lobby(), open_l[1])
	open.name = "Open"
	for b: Button in [go, open]:
		if why != "":
			b.disabled = true
			b.focus_mode = Control.FOCUS_NONE
		add_row(b)
	add_heading(Lines.line("grand", "by_code", "A friend's lobby"))
	var row := UiKit.text_field(Lines.line("steam", "code", "Lobby code"), code, func(t: String) -> void:
		code = t.strip_edges(), 20, Lines.line("grand", "code_help", "The code your friend's lobby shows"),
		func(_t: String) -> void: join_code(code), "K7QM-2XA9")
	row.name = "Code"
	var field := UiKit.field_of(row)
	field.name = "Field"
	field.set_meta(&"keys", "address")
	add_row(row)
	var join_l := Lines.label("code_go")
	var join := UiKit.button(join_l[0], func() -> void: join_code(code), join_l[1])
	join.name = "CodeGo"
	if why != "":
		join.disabled = true
		field.editable = false
	add_row(join)


## Why the buttons would not take, in a line, or empty.
func _why_not() -> String:
	if not Online.can_queue:
		return Online.why_not if Online.why_not != "" else Lines.line("online", "update_game", "Update the game.")
	var sw: Dictionary = Online.switches.get("grand", {})
	if not bool(sw.get("open", false)):
		var m := String(sw.get("message", ""))
		return m if m != "" else Lines.line("online", "closed", "Not open yet.")
	return ""


## Whether FIND A TOURNEY and the rest would take a press now.
func ready_to_go() -> bool:
	return Online.link == Online.Link.ONLINE and (Online.greeted or Online.staged) and _why_not() == ""


## FIND A TOURNEY. Public for the checks.
func find() -> void:
	var t := 2 if Online.in_party() else team
	_go(func() -> void: Online.grand_find(t))


## OPEN A LOBBY. Public for the checks.
func open_lobby() -> void:
	_go(func() -> void: Online.grand_open())


## JOIN BY CODE. Public for the checks.
func join_code(text: String) -> void:
	var raw := LobbyCode.normalize(text)
	if raw.length() != LobbyCode.LENGTH or not LobbyCode.is_valid(raw):
		say(Lines.line("steam", "bad_code", "That code has a typo."))
		return
	_go(func() -> void: Online.grand_join(raw))


## Queued for a joust? Asked first: a lobby and the queues don't mix (settled at Start M27).
func _go(then: Callable) -> void:
	if not ready_to_go():
		return
	if not Online.is_queued():
		then.call()
		return
	var confirm := ConfirmPage.new()
	confirm.title = Lines.line("online", "leave_queue_title", "Leave the queue?")
	confirm.crumbs = PackedStringArray(["Online", "Grand Tourney"])
	confirm.detail = Lines.line("grand", "leave_queue", "A lobby and the queue don't mix.")
	confirm.no_text = Lines.line("online", "stay_queued", "Stay queued")
	confirm.yes_text = Lines.line("online", "leave_queue", "Leave queue")
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		Online.cancel()
		then.call())
	open_over(confirm)


# --- The record ---

func _record_tab() -> void:
	var g: Dictionary = Online.me.get("grand", {})
	var sheet := _sheet()
	add_heading(Lines.line("grand", "online_record", "Online record"))
	if g.is_empty():
		add_text(Lines.line("online", "loading", "Reading the rolls…"), &"Crumb").name = "Loading"
	else:
		add_text(Lines.line("grand", "record", "%d entered · %d won · best %s") % [int(g.get("entered", 0)),
			int(g.get("won", 0)), GrandRecord.placing_text(int(g.get("best", 0)))], &"Strong").name = "Online"
	if sheet != null:
		add_heading(Lines.line("grand", "this_machine", "On this machine"))
		add_text(Lines.line("grand", "record", "%d entered · %d won · best %s") % [GrandRecord.entered(sheet),
			GrandRecord.won(sheet), GrandRecord.placing_text(GrandRecord.best(sheet))], &"Strong").name = "Local"
		add_text(Lines.line("grand", "crown_won", "The Grand Crown is on your shelf.") if GrandRecord.crowned(sheet)
			else Lines.line("grand", "crown_not", "Win one for the Grand Crown."), &"Crumb").name = "Crown"


func _sheet() -> StatSheet:
	var store := MenuPages.store
	if store == null:
		return null
	var p := store.seated(0)
	return store.sheet_for(p.id) if p != null else null


# --- History ---

func _history_tab() -> void:
	if _history.is_empty():
		add_text(Lines.line("online", "loading", "Reading the rolls…"), &"Strong").name = "Loading"
		if _loading or not Online.available() or not SteamLink.up:
			return
		_loading = true
		_history = await Online.fetch_history("grand")
		_loading = false
		if _history.is_empty():
			_history = {"matches": []}
		if is_inside_tree() and tab_name() == TAB_HISTORY:
			show_tab(tab, "")
		return
	var rows: Array = _history.get("matches", [])
	if rows.is_empty():
		add_text(Lines.line("grand", "no_history", "No tourneys yet."), &"Strong")
		return
	for i in rows.size():
		var m: Dictionary = rows[i]
		var placing := int(m.get("placing", 0)) if m.get("placing") is float or m.get("placing") is int else 0
		var outcome := String(m.get("outcome", ""))
		var line := GrandRecord.placing_text(placing) if placing > 0 else Lines.line("online_outcomes", outcome, outcome.capitalize())
		var b := UiKit.button(Lines.line("grand", "history_line", "Grand Tourney · %s") % line, func() -> void: pass,
			String(m.get("at", "")).left(16).replace("T", " "))
		b.name = "Tourney%d" % i
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		add_row(b)
