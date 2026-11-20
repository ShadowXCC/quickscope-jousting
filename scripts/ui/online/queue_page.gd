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
##
## [b]2v2 (M28, settled at Start M28):[/b] a Size row (1v1, 2v2, or either at once for a solo) and a
## Seat row for a solo (PRIMARY, SECOND or EITHER). Under "Your partner": INVITE A PARTNER (a party
## under a code, sent by Steam), a party code to join a friend's, SWAP and LEAVE PARTY once paired -
## and in casual, a second pad's A seats a couch partner beside you ([DeviceRoster]). A casual solo
## waiting alone reads "No partner yet. A knight rides second in 0:20."

const TAB_QUEUE := "Queue"
const TAB_TOP := "Top 100"
const TAB_HISTORY := "History"

## "casual" or "ranked".
var mode := "casual"

## Per page, for the session: 1 (1v1), 2 (2v2) or 3 (both at once, settled at Start M28).
static var sizes := {"casual": 1, "ranked": 1}

var _shape := ""
var _knight: Label
## The couch's claims (M28), kept across the tab's rebuilds: the roster is made new each time.
var _couch_devices: Array = []
var _roster: DeviceRoster
var _party_code := ""
## INVITE A PARTNER pressed before the party had a code: the friends page opens once it has.
var _invite_pending := false
var _top_team := 1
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
	return "%d|%s|%s|%s|%s|%s|%s|%s|%s|%s|%d" % [Online.link, Online.greeted, Online.link_error, ",".join(Online.queued), Online.can_queue,
		JSON.stringify(Online.switches.get(mode, {})), String(Online.me.get("label", "")), String(Online.me.get("label_2v2", "")),
		sizes.get(mode, 1), _party_shape(), _couch_count()]


func _party_shape() -> String:
	var out := String(Online.party.get("code", ""))
	for m: Variant in Online.party.get("members", []):
		if m is Dictionary:
			out += "|%s:%s:%s" % [(m as Dictionary).get("steam_id", ""), (m as Dictionary).get("seat", ""), (m as Dictionary).get("connected", true)]
	return out


func _on_changed() -> void:
	if _invite_pending and String(Online.party.get("code", "")) != "" and is_inside_tree():
		_invite_pending = false
		_open_friends()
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
	_knight = null
	_roster = null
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
	# The ladder and record of the size picked (M28): 2v2's own, or 1v1's.
	var two := team() == 2
	var label := String(Online.me.get("label_2v2", Online.standing_2v2.get("label", ""))) if two \
		else String(Online.me.get("label", Online.standing.get("label", "")))
	var suffix := "_2v2" if two else ""
	if mode == "ranked":
		var tier := add_text(label if label != "" else Lines.line("online", "unranked", "Unranked"), &"Title")
		tier.name = "Standing"
		var r: Dictionary = Online.me.get("ranked" + suffix, {})
		if not r.is_empty():
			add_text(Lines.line("online", "record", "%d W · %d L") % [int(r.get("wins", 0)), int(r.get("losses", 0))], &"Crumb").name = "Record"
		if size() == 3 and String(Online.me.get("label_2v2", "")) != "":
			add_text(Lines.line("online", "top_2v2", "2v2: %s") % String(Online.me.label_2v2), &"Crumb").name = "Standing2v2"
	else:
		var c: Dictionary = Online.me.get("casual" + suffix, {})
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
	var mine := queued_here()
	if why != "" and not mine:
		_status.text = why
	if mine:
		var go := UiKit.button(Lines.line("online", "cancel", "CANCEL"), func() -> void:
			Online.cancel(PackedStringArray([mode, Online.queue_of(mode, 2)])), Lines.line("online", "cancel_help", "Leave the queue"))
		go.name = "Cancel"
		add_row(go)
		_wait = add_text("", &"Strong")
		_wait.name = "Wait"
		_knight = add_text("", &"Crumb")
		_knight.name = "Knight"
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
		_size_rows()
	_partner_rows(mine)
	var other := "casual" if mode == "ranked" else "ranked"
	if Online.is_queued(other) or Online.is_queued(Online.queue_of(other, 2)):
		add_text(Lines.line("online", "also_queued", "Also in the %s queue.") % other, &"Crumb").name = "Also"
	_tick_labels()


# --- 2v2 (M28) ---

## 1, 2 or 3 (both), as picked on this page.
func size() -> int:
	return int(sizes.get(mode, 1))


## The size this page queues for now: a pair - a party of two, or a couch pair - rides 2v2 only.
func team() -> int:
	if Online.in_party() or _couch_count() >= 2:
		return 2
	return mini(size(), 2)


## Whether this page's queues are running (1v1, 2v2 or both).
func queued_here() -> bool:
	return Online.is_queued(mode) or Online.is_queued(Online.queue_of(mode, 2))


## The couch's players (M28): 2 once a second pad has claimed a seat, casual 2v2 only.
func _couch_count() -> int:
	if mode != "casual" or Online.in_party() or size() != 2:
		return 1
	return _couch_devices.size()


## Size and Seat, before FIND A JOUST: a pair has no Size to pick, and a pair or a couch no Seat.
func _size_rows() -> void:
	var paired := Online.in_party() or _couch_count() >= 2
	if not paired:
		var items := [[1, "1v1"], [2, "2v2"], [3, Lines.line("online", "size_both", "Either")]]
		var s := UiKit.spinner(Lines.line("online", "size", "Size"), items, size(), func(v: Variant) -> void:
			pick_size(int(v)), Lines.line("online", "size_help", "1v1, 2v2, or either"))
		s.name = "Size"
		add_row(s)
	if team() == 2 and not paired or size() == 3 and not paired:
		var roles := [["either", Lines.line("online", "seat_either", "Either")], ["primary", Lines.line("online", "seat_primary", "Primary")],
			["second", Lines.line("online", "seat_second", "Second")]]
		var r := UiKit.spinner(Lines.line("online", "seat", "Seat"), roles, Online.role, func(v: Variant) -> void:
			Online.role = String(v), Lines.line("online", "seat_help", "Where you'd rather ride in 2v2"))
		r.name = "Role"
		add_row(r)


## Pick 1v1, 2v2 or both. Public for the checks.
func pick_size(v: int) -> void:
	sizes[mode] = clampi(v, 1, 3)
	_top = {}
	_refresh_shape(true)


## Your partner: the party (INVITE A PARTNER, a code, SWAP, LEAVE PARTY), or a couch partner in casual.
func _partner_rows(mine: bool) -> void:
	var partyless := not Online.in_party() and String(Online.party.get("code", "")) == ""
	if partyless and size() == 1:
		return
	# Queued alone: nothing to say under the heading, so no heading (a picture found it bare).
	if partyless and mine and Online.couch.is_empty():
		return
	add_heading(Lines.line("online", "partner", "Your partner"))
	if Online.in_party():
		var mate := Online.party_partner()
		var seat := Online.party_seat()
		add_text(Lines.line("online", "party_with", "With %s · you ride %s") % [String(mate.get("name", "?")),
			Lines.line("online", "seat_" + seat, seat.capitalize()).to_lower()], &"Strong").name = "Party"
		if not mine:
			var sw := Lines.label("party_swap")
			var b := UiKit.button(sw[0], func() -> void: Online.party_swap(), sw[1])
			b.name = "Swap"
			add_row(b)
		var lv := Lines.label("party_leave")
		var leave := UiKit.button(lv[0], func() -> void: Online.party_leave(), lv[1])
		leave.name = "LeaveParty"
		add_row(leave)
		return
	if String(Online.party.get("code", "")) != "":
		add_text(Lines.line("online", "party_waiting", "Party %s · waiting for a partner") % String(Online.party.code), &"Strong").name = "Party"
	if mine:
		if not Online.couch.is_empty():
			add_text(Lines.line("online", "couch_with", "%s rides second, on this couch.") % String(Online.couch.get("name", "")),
				&"Strong").name = "Couch"
		return
	# A couch pair seated (a picture offered it a party besides): who rides second, and the roster to
	# free the seat again. A pair has no party to make.
	if _couch_count() >= 2 and String(Online.party.get("code", "")) == "":
		add_text(Lines.line("online", "couch_with", "%s rides second, on this couch.") % _guest_name(), &"Strong").name = "Couch"
		_couch_roster()
		return
	var inv := Lines.label("invite_partner")
	var invite := UiKit.button(inv[0], _invite, inv[1])
	invite.name = "InvitePartner"
	if not SteamLink.up:
		invite.disabled = true
		invite.focus_mode = Control.FOCUS_NONE
	add_row(invite)
	if String(Online.party.get("code", "")) != "":
		var lv := Lines.label("party_leave")
		var leave := UiKit.button(lv[0], func() -> void: Online.party_leave(), lv[1])
		leave.name = "LeaveParty"
		add_row(leave)
		return
	var row := UiKit.text_field(Lines.line("online", "party_code", "Party code"), _party_code, func(t: String) -> void:
		_party_code = t.strip_edges(), 20, Lines.line("online", "party_code_help", "The code your friend's party shows"),
		func(_t: String) -> void: join_party(_party_code), "K7QM-2XA9")
	row.name = "PartyCode"
	var field := UiKit.field_of(row)
	field.name = "Field"
	field.set_meta(&"keys", "address")
	add_row(row)
	var go := Lines.label("party_code_go")
	var join := UiKit.button(go[0], func() -> void: join_party(_party_code), go[1])
	join.name = "PartyCodeGo"
	add_row(join)
	# A couch partner (settled at Start M28): casual 2v2, a second pad's A, as the in-match join.
	if mode == "casual" and size() == 2:
		add_text(Lines.line("online", "party_couch", "Or a second pad: press A to ride as your second."), &"Crumb").name = "CouchHelp"
		_couch_roster()


## The machine's roster, for a couch partner's seat: kept across the tab's rebuilds.
func _couch_roster() -> void:
	_roster = DeviceRoster.new()
	add_row(_roster)
	if not _couch_devices.is_empty():
		_roster.seat(_couch_devices)
	else:
		_couch_devices = _roster.devices()
	_roster.changed.connect(func() -> void:
		_couch_devices = _roster.devices()
		_refresh_shape(false))


## Seat a couch pair's two devices as the roster would claim them (M28). Public for the checks: a
## headless run has no pad to press A on.
func seat_couch(specs: Array) -> void:
	_couch_devices = specs.duplicate()
	_refresh_shape(true)


## JOIN BY CODE for a friend's party. Public for the checks.
func join_party(text: String) -> void:
	var raw := LobbyCode.normalize(text)
	if raw.length() != LobbyCode.LENGTH or not LobbyCode.is_valid(raw):
		say(Lines.line("steam", "bad_code", "That code has a typo."))
		return
	Online.party_join(raw)


## INVITE A PARTNER: a party first, then Steam's friends with its code.
func _invite() -> void:
	if String(Online.party.get("code", "")) == "":
		_invite_pending = true
		Online.party_open()
		return
	_open_friends()


func _open_friends() -> void:
	var page := FriendsPage.new()
	page.invite_with = func(friend: int) -> bool:
		return SteamLink.invite_to_party(friend, String(Online.party.get("code", "")))
	open_over(page)


## The couch partner's name: the profile seat 2 rides as.
func _guest_name() -> String:
	var store := MenuPages.store
	if store == null:
		return "Rider 2"
	var p := store.seated(1)
	return p.display_name() if p != null else "Rider 2"


## Why FIND A JOUST would not take, in a line, or empty.
func _why_not() -> String:
	if not Online.can_queue:
		return Online.why_not if Online.why_not != "" else Lines.line("online", "update_game", "Update the game.")
	var sw: Dictionary = Online.switches.get(mode, {})
	if not bool(sw.get("open", false)):
		var m := String(sw.get("message", ""))
		return m if m != "" else Lines.line("online", "closed", "Not open yet.")
	return ""


## FIND A JOUST. Public for the checks. 1v1, 2v2 or both (M28); a pair's is 2v2, a couch pair's casual
## 2v2 with the second player's name and both devices.
func find() -> void:
	if _why_not() != "" or Online.link != Online.Link.ONLINE:
		return
	if _couch_count() >= 2:
		Online.queue(PackedStringArray([Online.queue_of(mode, 2)]), _guest_name(), _couch_devices)
		return
	if Online.in_party():
		Online.queue(PackedStringArray([Online.queue_of(mode, 2)]))
		return
	match size():
		2:
			Online.queue(PackedStringArray([Online.queue_of(mode, 2)]))
		3:
			Online.queue(PackedStringArray([mode, Online.queue_of(mode, 2)]))
		_:
			Online.queue(PackedStringArray([mode]))


func _process(_delta: float) -> void:
	_tick_labels()


func _tick_labels() -> void:
	if _wait != null and is_instance_valid(_wait):
		var here := 0
		for q in [mode, Online.queue_of(mode, 2)]:
			if Online.is_queued(q):
				here += int(Online.searching.get(q, 0))
		_wait.text = Lines.line("online", "in_queue", "In queue %s · %d searching") % [Online.clock_text(Online.waited()), here]
		# The size, not the mode, which the page names already: "Ranked + Ranked 2v2 · …" wrapped (a picture).
		if Online.is_queued(Online.queue_of(mode, 2)):
			_wait.text = ("1v1 + 2v2" if Online.is_queued(mode) else "2v2") + " · " + _wait.text
		if Online.servers_busy:
			_wait.text += " · " + Lines.line("online", "servers_busy", "Servers busy. Waiting…")
	# A casual 2v2 solo with nobody yet (decided at planning): a knight rides second in a minute.
	if _knight != null and is_instance_valid(_knight):
		_knight.text = ""
		if mode == "casual" and Online.is_queued("casual_2v2") and not Online.in_party() and Online.couch.is_empty():
			var left := Online.knight_sec - Online.waited()
			_knight.text = Lines.line("online", "no_partner", "No partner yet. A knight rides second in %s.") % Online.clock_text(left) \
				if left > 0 else Lines.line("online", "knight_soon", "No partner yet. A knight rides second.")
		# A line with nothing to say takes no room (a picture found the gap).
		_knight.visible = _knight.text != ""
	if _ping != null and is_instance_valid(_ping):
		_ping.text = (Lines.line("online", "ping", "Ping %d ms") % Online.ping_ms) if Online.ping_ms >= 0 else ""
		if Online.high_ping():
			_ping.text += " · " + Lines.line("online", "high_ping", "High ping. Shots may land late.")
	if _status != null and is_instance_valid(_status) and Online.link == Online.Link.SIGNING_IN:
		pass


# --- The top 100 (ranked) ---

func _top_tab() -> void:
	# The ladder of the size picked (M28): 2v2's has its own top 100.
	if _top_team != team():
		_top = {}
		_top_team = team()
	if _top.is_empty():
		var which := _top_team
		_loading_line("top", func() -> void: _top = await Online.fetch_top(which))
		return
	if _top_team == 2:
		add_text("2v2", &"Crumb").name = "Ladder"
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
		# A 2v2's (M28): its opponents a pair, its partner in the help line, a spared loss said as such.
		# "2v2 · " in front, and "Partner left. No loss." behind, cut the line short (a picture).
		var help := String(m.get("at", "")).left(16).replace("T", " ")
		if int(m.get("team", 1)) == 2:
			if bool(m.get("spared", false)):
				said = Lines.line("online_outcomes", "spared", "Spared")
			line = Lines.line("online", "history_2v2", "vs %s · %s — %s · %s") % [
				" & ".join(opponents) if not opponents.is_empty() else "?", _n(score[0]), _n(score[1]), said]
			var partners: Array = m.get("partners", [])
			var with := ", ".join(partners) if not partners.is_empty() else (Lines.line("online", "this_couch", "this couch")
				if bool(m.get("couch", false)) else "")
			if with != "":
				help = Lines.line("online", "history_with", "With %s · %s") % [with, help]
		var rating: Variant = m.get("rating")
		if rating is Dictionary:
			line += " · %s %s" % [String(rating.get("after", "")), "↑" if bool(rating.get("up", true)) else "↓"]
		var b := UiKit.button(line, func() -> void: pass, help)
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
