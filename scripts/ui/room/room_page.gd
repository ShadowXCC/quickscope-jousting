extends MenuPage
class_name RoomPage
## The Pavilion (M15, docs/UI_FLOW.md §4.9): the lobby room, a page over the arena it starts.
##
## [b]What is on it.[/b] Your riders and the chair each is in; the chairs, with who is sitting in
## them; the people in the room and where they are (ready, reading the scroll, on the bench); the
## rules; the chat down the right. The action bar is READY for everybody and START for the host,
## who also steps the rules, puts a bot of any tier in any empty chair and shows people the door.
##
## [b]A view of the room and the sim, rebuilt when either changes[/b], never a second copy of
## either: the chairs and readiness are the sim's ([MatchSim]), the people and the countdown the
## room's ([Room]). A rebuild keeps the focus on the row of the same name, so a pad stepping a rule
## spinner is not thrown to the top of the page by the change it just made.

## Leave (a player) or close (the host) the room: the arena takes it from here.
signal leave_requested()
## A local player said they are ready (the music drops on it, docs/UI_FLOW.md §2.3).
signal readied()

var room: Room
var sim: MatchSim

var _dirty := false
var _status: Label
var _ready_button: Button
var _start_button: Button
var _shown_count := -2


func _init() -> void:
	back_text = "Leave"
	back_hint = "Leave the room"
	# Leave asks first and then really leaves, as B does (v0.26.1). The button used to close only the
	# page: on a dedicated server the player stayed seated and unready, riding an open room where no
	# pass forms - endless ammo, shots that never land - until the ready cap started the match.
	back_button_asks = true
	dim = 0.55


func _ready() -> void:
	super._ready()
	room.changed.connect(_mark)
	sim.seat_assigned.connect(func(_t: int, _p: int) -> void: _mark())
	sim.ready_changed.connect(func(_r: Dictionary) -> void: _mark())
	sim.rules_published.connect(func(_r: MatchRules) -> void: _mark())
	sim.local_rider_assigned.connect(func(_r: Rider, _s: int) -> void: _mark())
	# The lobby code arrives a moment after the room opens, once Steam has made the lobby (M23).
	SteamLink.changed.connect(_mark)


func _build() -> void:
	_status = UiKit.label("", &"Heading")
	_status.name = "Status"
	add_header(_status)
	_rows_for_room()
	var labels := Lines.label("ready")
	_ready_button = UiKit.button(labels[0], _toggle_ready, labels[1])
	_ready_button.name = "Ready"
	_ready_button.set_meta(&"big", true)
	add_action(_ready_button)
	if room.hosting:
		var go := Lines.label("start")
		_start_button = UiKit.button(go[0], _start, go[1])
		_start_button.name = "Start"
		_start_button.set_meta(&"big", true)
		add_action(_start_button)
	if not room.local:
		set_pane(ChatLog.new(room, 14))
	_refresh_actions()


func _rows_for_room() -> void:
	# --- Your riders ---
	add_heading(Lines.line("room", "your_riders"))
	for slot in range(sim.local_players):
		# A dedicated server's chairs are its orders' (M24): shown, not offered.
		if room.matchmade:
			_seat_line(slot)
		else:
			add_row(_seat_spinner(slot))
	# --- On Steam (M23): the code and the invites, near the top, where they are looked for ---
	if not room.local and NetClock.is_steam():
		_steam_rows()
	# --- The chairs ---
	add_heading(Lines.line("room", "the_chairs"))
	for target: int in SeatTable.TARGETS:
		if not SeatTable.is_offered(target, sim.rules.team_size):
			continue
		var occupant := sim.seats.peer_of(target)
		if room.hosting and (occupant == SeatTable.NOBODY or occupant == MatchSim.BOT_PEER_ID):
			add_row(_bot_spinner(target))
		else:
			var l := add_text("%s — %s" % [chair_name(target), _occupant_text(target)], &"Strong")
			l.name = "Chair%d" % target
	if room.hosting and _empty_chairs() > 0:
		var fill := Lines.label("fill_bots")
		var b := UiKit.button(fill[0], func() -> void:
			room.fill_chairs(sim.rules.bot_key), fill[1])
		b.name = "Fill"
		add_row(b)
	if room.hosting and _bot_chairs().size() > 0:
		# A knight by name, for a rivalry (M19): one this machine's seat 1 has met.
		var choose := Lines.label("choose_chair")
		var c := UiKit.button(choose[0], _choose_knight, choose[1])
		c.name = "ChooseKnight"
		add_row(c)
	# --- The people ---
	add_heading(Lines.line("room", "in_the_room"))
	for m: Dictionary in room.members:
		var shown: Array = []
		var titles: Array = m.get("titles", [])
		for i in (m.names as Array).size():
			shown.append(Room.styled(String(m.names[i]), String(titles[i]) if i < titles.size() else ""))
		var text := "%s%s — %s" % [" · ".join(shown), " (host)" if bool(m.host) else "", room.status_of(m)]
		if room.hosting and not bool(m.host) and not room.local:
			var b := UiKit.button(text, _ask_kick.bind(String(m.token), String(m.names[0])),
				"Show them the door")
			b.name = "Member%d" % room.members.find(m)
			add_row(b)
		else:
			var l := add_text(text)
			l.name = "Member%d" % room.members.find(m)
	# --- Talking ---
	if not room.local:
		var chat := Lines.label("chat")
		var c := UiKit.button(chat[0], _open_chat, chat[1])
		c.name = "Chat"
		add_row(c)
	# --- The rules ---
	add_heading(Lines.line("room", "rules"))
	if room.hosting:
		_rule_rows()
	else:
		add_text(sim.rules.describe(), &"Strong")
	if room.hosting and not room.local and not NetClock.is_steam():
		add_heading(Lines.line("room", "lan"))
		for line in RulesPage.lan_addresses():
			add_text("%s : %d" % [line, NetClock.session_port()], &"Strong")


## A room over Steam (M23, docs/UI_FLOW.md §4.3): its lobby code for everybody in it, since anyone
## with the code may come (decided at Start M23), and the two ways to invite - the game's own list
## of friends, and Steam's overlay where it is drawing.
func _steam_rows() -> void:
	add_heading(Lines.line("steam", "on_steam", "On Steam"))
	var code := SteamLink.lobby_code()
	var shown := "%s  %s" % [Lines.line("steam", "code", "Lobby code"), code] if code != "" \
		else Lines.line("steam", "code_wait", "Opening the lobby…")
	var l := add_text(shown, &"Strong")
	l.name = "LobbyCode"
	if code == "":
		return
	var invite := Lines.label("invite_friend")
	var b := UiKit.button(invite[0], _open_friends, invite[1])
	b.name = "Invite"
	add_row(b)
	if SteamLink.overlay_up():
		var overlay := Lines.label("steam_overlay")
		var o := UiKit.button(overlay[0], SteamLink.overlay_invite, overlay[1])
		o.name = "Overlay"
		add_row(o)


func _open_friends() -> void:
	var page := FriendsPage.new()
	page.title = Lines.title("friends")
	page.discord = Lines.discord("friends")
	open_over(page)


## "Lane A · shooter".
static func chair_name(target: int) -> String:
	return "Lane %s · %s" % [RailsPath.lane_name(Hitboxes.lane_of_target(target)),
		Hitboxes.seat_name(Hitboxes.seat_of_target(target))]


func _occupant_text(target: int) -> String:
	var peer := sim.seats.peer_of(target)
	if peer == SeatTable.NOBODY:
		return Lines.line("room", "empty_chair")
	var who := room.name_of(target)
	if peer == MatchSim.BOT_PEER_ID:
		return who
	# A tick for ready, and nothing for not yet: "· not ready" wrapped every chair onto two lines
	# at 1280x800 (seen in a shot). The people below still say it in words.
	return "%s ✓" % who if sim.is_ready(target) else who


## Which chair player [param slot] at this machine is in, and where else they could go: their own,
## every free one, and every bot's (a bot makes way, decided at Start M15).
func _seat_spinner(slot: int) -> Button:
	var mine := sim.local_riders[slot].target_id() if slot < sim.local_riders.size() else -1
	var items: Array = []
	if mine < 0:
		items.append([-1, Lines.line("room", "no_chair", "on the bench")])
	for target: int in SeatTable.TARGETS:
		if not SeatTable.is_offered(target, sim.rules.team_size):
			continue
		var peer := sim.seats.peer_of(target)
		if target == mine or peer == SeatTable.NOBODY or peer == MatchSim.BOT_PEER_ID:
			var extra := ""
			if peer == MatchSim.BOT_PEER_ID:
				extra = " (%s)" % room.name_of(target)
			items.append([target, chair_name(target) + extra])
	var who := String(room.local_names()[slot]) if slot < room.local_names().size() else "P%d" % (slot + 1)
	var ready := mine >= 0 and sim.is_ready(mine)
	var b := UiKit.spinner("P%d · %s%s" % [slot + 1, who, "  ✓" if ready else ""], items, mine,
		func(target: int) -> void:
			if target >= 0:
				sim.request_seat(target, slot),
		"The chair this player rides in")
	b.name = "Seat%d" % slot
	return b


## A player's chair on a dedicated server (M24): where the orders put them, and whether they are
## ready. Text, because the server refuses a move.
func _seat_line(slot: int) -> void:
	var mine := sim.local_riders[slot].target_id() if slot < sim.local_riders.size() else -1
	var who := String(room.local_names()[slot]) if slot < room.local_names().size() else "P%d" % (slot + 1)
	var ready := mine >= 0 and sim.is_ready(mine)
	# One line in the body's own size: the chairs below say the rest (the first picture wrapped it).
	var l := add_text("%s — %s%s" % [who,
		chair_name(mine) if mine >= 0 else Lines.line("room", "no_chair", "on the bench"),
		"  ✓" if ready else ""])
	l.name = "Seat%d" % slot


## The host's hand on an empty or bot-filled chair: nobody, a knight of any tier, or a target.
##
## [b]A tier draws a named knight (M19)[/b], of the room's "Knights ride" style, and the chair then
## shows that knight's name on its tier's step - so stepping on draws the next tier's knight, and
## stepping back draws a fresh one of the tier before.
func _bot_spinner(target: int) -> Button:
	var current := sim.rules.bot_key_for(target) if sim.seats.peer_of(target) == MatchSim.BOT_PEER_ID else ""
	var sitting := Roster.knight(current)
	if sitting != null:
		current = sitting.tier_key()
	var items: Array = [["", Lines.line("room", "empty_chair")]]
	for key: String in Array(BotDifficulty.DUEL_KEYS) + ["mobile", "dummy"]:
		var words := Room.bot_label(key) if not MatchRules.is_duel_tier(key) or sim.rules.bot_style == "" \
			else "Any %s" % key.capitalize()
		if sitting != null and key == current:
			words = sitting.full_name()
		items.append([key, words])
	var b := UiKit.spinner(chair_name(target), items, current, func(key: String) -> void:
		if key == "":
			room.clear_chair(target)
		else:
			room.seat_bot(target, key), "Nobody, a knight of any tier, or a target")
	b.name = "Chair%d" % target
	return b


## Chairs a host may put a knight in: empty or holding a bot.
func _bot_chairs() -> Array[int]:
	var out: Array[int] = []
	for target: int in SeatTable.TARGETS:
		if not SeatTable.is_offered(target, sim.rules.team_size):
			continue
		var peer := sim.seats.peer_of(target)
		if peer == SeatTable.NOBODY or peer == MatchSim.BOT_PEER_ID:
			out.append(target)
	return out


## CHOOSE KNIGHT (M19): the browser of knights already met, then which chair.
func _choose_knight() -> void:
	var page := KnightBrowserPage.new()
	page.only_met = true
	page.profile = MenuPages.store.seated(0) if MenuPages.store != null else null
	page.title = Lines.title("choose")
	page.discord = Lines.discord("choose")
	page.on_pick = func(k: Knight) -> void:
		var chairs := TilePage.new()
		chairs.title = Lines.title("which_chair")
		chairs.discord = Lines.discord("which_chair")
		for target: int in _bot_chairs():
			chairs.tiles.append({"id": "chair%d" % target, "go": func() -> void:
				room.seat_bot(target, k.id)
				var st := stack()
				if st != null:
					st.pop()
					st.pop()})
		page.open_over(chairs)
		for target: int in _bot_chairs():
			var t := chairs.tile("chair%d" % target)
			if t != null:
				(t.get_node(^"Text/Name") as Label).text = chair_name(target)
				(t.get_node(^"Text/Subtitle") as Label).text = _occupant_text(target)
	open_over(page)


func _empty_chairs() -> int:
	var n := 0
	for target: int in SeatTable.TARGETS:
		if SeatTable.is_offered(target, sim.rules.team_size) and sim.seats.is_free(target):
			n += 1
	return n


## The rules as spinners, live: every step goes out at once and un-readies everyone.
func _rule_rows() -> void:
	var r := sim.rules
	var team_words := [[1, "1v1 — the duel"], [2, "2v2 — a second on each horse"]]
	if room.local:
		team_words = [[1, "1v1 — a couch duel"], [2, "2v2 — two to a horse"]]
	add_row(_rule("Teams", team_words, r.team_size, func(rules: MatchRules, v: int) -> void: rules.team_size = v))
	var wins := [[1, "1"], [2, "2"], [3, "3"], [5, "5"], [7, "7"], [10, "10"]]
	if not wins.any(func(w: Array) -> bool: return w[0] == r.rounds_to_win):
		wins.append([r.rounds_to_win, str(r.rounds_to_win)])
	add_row(_rule("First to", wins, r.rounds_to_win, func(rules: MatchRules, v: int) -> void: rules.rounds_to_win = v))
	var modes := []
	for mode: int in [MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.AmmoMode.DRIP_CARRY,
			MatchRules.AmmoMode.DRIP_STRICT]:
		modes.append([mode, MatchRules.mode_name(mode)])
	add_row(_rule("Ammo", modes, int(r.ammo_mode), func(rules: MatchRules, v: int) -> void:
		rules.ammo_mode = v as MatchRules.AmmoMode))
	if r.ammo_mode == MatchRules.AmmoMode.FIXED_PER_PASS:
		var counts := []
		for n in range(1, MatchRules.ROUNDS_MAX + 1):
			counts.append([n, str(n)])
		add_row(_rule("Rounds a pass", counts, r.rounds_per_pass, func(rules: MatchRules, v: int) -> void:
			rules.rounds_per_pass = v))
	# How the knights the chairs draw ride (M19): rolled per knight, or one style for all.
	add_row(_rule("Knights ride", RulesPage.style_items(), r.bot_style,
		func(rules: MatchRules, v: String) -> void: rules.bot_style = v))
	add_row(_rule("Range dummies", [[false, "Off"], [true, "On"]], r.practice_range,
		func(rules: MatchRules, v: bool) -> void: rules.practice_range = v))
	add_row(_rule("Free ammo", [[false, "Off"], [true, "On"]], r.free_ammunition,
		func(rules: MatchRules, v: bool) -> void: rules.free_ammunition = v))
	# The world (M17): Random by default, and the roll is the host's when the match begins.
	add_row(_rule("Landscape", RulesPage.world_items(WorldPick.LANDSCAPES), r.landscape,
		func(rules: MatchRules, v: String) -> void: rules.landscape = v))
	add_row(_rule("Terrain", RulesPage.world_items(WorldPick.TERRAINS), r.terrain,
		func(rules: MatchRules, v: String) -> void: rules.terrain = v))
	# The weather and the hour (M18), on the same terms.
	add_row(_rule("Weather", RulesPage.world_items(WorldPick.WEATHERS), r.weather,
		func(rules: MatchRules, v: String) -> void: rules.weather = v))
	add_row(_rule("Time", RulesPage.world_items(WorldPick.TIMES), r.time_of_day,
		func(rules: MatchRules, v: String) -> void: rules.time_of_day = v))


func _rule(text: String, items: Array, value: Variant, apply: Callable) -> Button:
	var b := UiKit.spinner(text, items, value, func(v: Variant) -> void:
		var changed := sim.rules.copy()
		apply.call(changed, v)
		room.set_rules(changed)
		_remember_rules(changed), "Everyone sees the change, and everyone is un-readied")
	b.name = "Rule%s" % text.to_pascal_case()
	return b


## The host's last rules, for the next room it opens (decided at Start M15: the room opens on them).
func _remember_rules(rules: MatchRules) -> void:
	var prefs := MenuPages.prefs()
	if prefs == null:
		return
	var kept := rules.copy()
	kept.chair_bots.clear()
	if room.local:
		prefs.couch_rules = kept.to_dict()
	else:
		prefs.room_rules = kept.to_dict()


# --- Keeping up ---

func _mark() -> void:
	_dirty = true


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _dirty:
		_dirty = false
		var focused := UiKit.focus_owner(self)
		var keep := String(focused.name) if focused != null and body.is_ancestor_of(focused) else ""
		rebuild_rows(_rows_for_room, func() -> Control:
			return row_named(keep) if keep != "" else UiKit.focus_owner(self))
		_refresh_actions()
	_refresh_status()


func _refresh_status() -> void:
	var left := room.countdown_left()
	var text := ""
	if left >= 0.0:
		text = Lines.line("room", "countdown") % ceili(left)
	elif room.phase == Room.Phase.OPEN:
		text = "%s · %d/%d" % [sim.rules.describe(), room.people(), room.chairs()]
		# A Steam room's code stays in sight (M23): it is what the room is shared by.
		if not room.local and NetClock.is_steam() and SteamLink.lobby_code() != "":
			text += " · %s" % SteamLink.lobby_code()
	if _status.text != text:
		_status.text = text


func _refresh_actions() -> void:
	if _ready_button == null:
		return
	var labels := Lines.label("unready" if _all_ready() else "ready")
	_ready_button.text = labels[0]
	_ready_button.tooltip_text = labels[1]
	_ready_button.disabled = sim.local_riders.is_empty()
	if _start_button != null:
		_start_button.modulate.a = 1.0 if room.can_start() else 0.55


func _all_ready() -> bool:
	if sim.local_riders.is_empty():
		return false
	for rider: Rider in sim.local_riders:
		if not sim.is_ready(rider.target_id()):
			return false
	return true


func _toggle_ready() -> void:
	var on := not _all_ready()
	for slot in sim.local_riders.size():
		sim.set_local_ready(on, slot)
	if on:
		readied.emit()
	_mark()


func _start() -> void:
	if not room.start():
		say(room.why_not())
		var s := stack()
		if s != null:
			s.sound.denied()


func _open_chat() -> void:
	var page := ChatPage.new()
	page.room = room
	page.title = Lines.title("chat")
	page.discord = Lines.discord("chat")
	open_over(page)


func _ask_kick(token: String, who: String) -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("kick")
	confirm.detail = "%s. %s" % [who, Lines.line("room", "kick_detail")]
	var labels := Lines.label("kick")
	confirm.yes_text = labels[0]
	confirm.no_text = "Let them stay"
	confirm.confirmed.connect(func() -> void:
		room.kick(token)
		confirm.closed.emit())
	open_over(confirm)


## Cancel asks first: a stray Back press must not drop anybody out of a room.
func back() -> void:
	var confirm := ConfirmPage.new()
	var closing := room.hosting and not room.local
	confirm.title = Lines.title("close_room" if closing else "leave_room")
	confirm.detail = Lines.line("room", "close_detail" if closing else "leave_detail")
	if room.matchmade:
		# A dedicated server's chair is the player's (M24): it is held, then forfeit or a knight's.
		confirm.detail = Lines.line("online", "leave_detail", "Your rider rides on without you.")
	var labels := Lines.label("close_room" if closing else "leave_room")
	confirm.yes_text = labels[0]
	confirm.no_text = "Stay"
	confirm.confirmed.connect(func() -> void: leave_requested.emit())
	open_over(confirm)
