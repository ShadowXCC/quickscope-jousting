extends MenuPage
class_name GrandLobbyPage
## A GRAND TOURNEY lobby (M27, docs/UI_FLOW.md §4.13): one column, as the Pavilion (settled at Start
## M27) - the eight places, then the rules, then the status line and READY.
##
## [b]A place[/b] is a person with their ready mark and their tier, or "A knight rides here". A
## private leader may show a person the door from their place, and steps the single-player setup's
## rows in place; everyone else reads them. [b]The draw starts once everyone is ready[/b] (2+ people):
## a public lobby removes anyone still unready 60 s after the rest ("Ready in 0:42 or be removed").
## [b]Then the draw[/b], over this page, while the server starts (settled at Start M27), and the ride.
##
## Everything it shows is [member Online.lobby], the service's word; leaving the page leaves the
## lobby, and a lobby that goes (removed, kicked, closed) takes the page with it.

var _shape := ""
var _status: Label
var _ready_button: Button
var _drawn := false
## A couch partner's claim (M28), kept across the rows' rebuilds.
var _couch_devices: Array = []
var _roster: DeviceRoster


func _init() -> void:
	title = Lines.title("grand_lobby")
	crumbs = PackedStringArray(["Multiplayer", "Online", "Grand Tourney", "Lobby"])
	back_text = "Leave"
	back_hint = "Leave the lobby"
	dim = 0.62


func _build() -> void:
	_status = UiKit.label("", &"Heading")
	_status.name = "Status"
	add_header(_status)
	_place_rows()
	var labels := Lines.label("grand_ready")
	_ready_button = UiKit.button(labels[0], toggle_ready, labels[1])
	_ready_button.name = "Ready"
	_ready_button.set_meta(&"big", true)
	add_action(_ready_button)
	if String(Online.lobby.get("kind", "")) == "private" and SteamLink.up:
		var inv := Lines.label("invite_friend")
		var b := UiKit.button(inv[0], _invite, inv[1])
		b.name = "Invite"
		add_action(b)
	Online.changed.connect(_on_changed)
	Online.drawn.connect(_on_drawn)
	Online.enter()
	_refresh()


func _exit_tree() -> void:
	super._exit_tree()
	if Online.changed.is_connected(_on_changed):
		Online.changed.disconnect(_on_changed)
		Online.drawn.disconnect(_on_drawn)
		Online.exit()


## What the rows are made of: rebuilt when it changes, never otherwise.
func _shape_now() -> String:
	return JSON.stringify([Online.lobby.get("members", []).map(func(m: Variant) -> Variant:
		return [m.get("steam_id"), m.get("ready"), m.get("leader"), m.get("deadline", 0) > 0, m.get("role", ""), m.get("couch", "")] if m is Dictionary else m),
		Online.lobby.get("rules", {}), Online.lobby.get("state", ""), Online.lobby.get("lead", false),
		Online.lobby.get("team", 1), Online.lobby.get("teams", []), Online.in_party(), _couch_devices.size()])


func _on_changed() -> void:
	if Online.lobby.is_empty() and Online.grand_draw.is_empty():
		# Gone: removed, kicked or closed (the line is said where the page lands), or left.
		if is_inside_tree() and not is_queued_for_deletion():
			closed.emit()
		return
	_refresh()


func _refresh() -> void:
	if not is_inside_tree() or Online.lobby.is_empty():
		return
	var now := _shape_now()
	if now != _shape:
		var focused := UiKit.focus_owner(self)
		var keep := String(focused.name) if focused != null and body.is_ancestor_of(focused) else ""
		rebuild_rows(_place_rows, func() -> Control:
			return row_named(keep) if keep != "" else UiKit.focus_owner(self))
	var mine := Online.lobby_me()
	if _ready_button != null:
		var ready := bool(mine.get("ready", false))
		_ready_button.text = Lines.label("grand_unready")[0] if ready else Lines.label("grand_ready")[0]
		_ready_button.disabled = String(Online.lobby.get("state", "")) != "open"
	discord = Online.lobby_line()


func _process(_delta: float) -> void:
	if _status == null or Online.lobby.is_empty():
		return
	var members: Array = Online.lobby.get("members", [])
	var kind := String(Online.lobby.get("kind", "public"))
	# A 2v2's places are its teams (M28).
	var two := int(Online.lobby.get("team", 1)) == 2
	var places := (Online.lobby.get("teams", []) as Array).size() if two and Online.lobby.get("teams") is Array else members.size()
	var text := "%s%s · %d/%d" % [Lines.line("grand", kind, kind.capitalize()), " · 2v2" if two else "", places, int(Online.lobby.get("max", 8))]
	if kind == "private":
		text += " · %s" % String(Online.lobby.get("code", ""))
	# What happens next, in the header where it is always in view (the places below can scroll; a
	# picture found the countdown under the fold).
	var left := Online.lobby_deadline(Online.lobby_me())
	var line := ""
	if String(Online.lobby.get("state", "")) == "starting":
		line = Lines.line("grand", "starting", "Drawing the tourney…")
	elif left >= 0:
		line = Lines.line("grand", "ready_or_removed", "Ready in %s or be removed") % Online.clock_text(left)
	elif members.size() < 2:
		line = Lines.line("grand", "need_two", "The draw needs two people.")
	if line != "":
		text += "  ·  " + line
	if _status.text != text:
		_status.text = text


func _place_rows() -> void:
	_shape = _shape_now()
	var members: Array = Online.lobby.get("members", [])
	var lead := bool(Online.lobby.get("lead", false))
	add_heading(Lines.line("grand", "places", "The places"))
	if int(Online.lobby.get("team", 1)) == 2:
		_team_rows(members, lead)
	for i in (0 if int(Online.lobby.get("team", 1)) == 2 else int(Online.lobby.get("max", 8))):
		if i < members.size() and members[i] is Dictionary:
			var m: Dictionary = members[i]
			if lead and not bool(m.get("you", false)):
				# A leader shows a person the door from their place.
				add_row(_place(i, m, lead))
			else:
				var l := add_text(_place_text(m), &"Strong")
				l.name = "Place%d" % i
				if bool(m.get("ready", false)):
					l.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.35))
		else:
			# A line, not a row: nothing to press, and eight rows pushed the rules out of sight.
			var empty := add_text(Lines.line("grand", "knight_here", "A knight rides here"), &"Note")
			empty.name = "Place%d" % i
			empty.add_theme_color_override(&"font_color", UiKit.PARCHMENT.darkened(0.35))
	add_heading(Lines.line("grand", "rules", "The rules"))
	var rules: Dictionary = Online.lobby.get("rules", {})
	if lead and String(Online.lobby.get("state", "")) == "open":
		_rule_spinners(rules)
	else:
		for line in rule_lines(rules):
			add_text(line, &"Strong")


## A 2v2 lobby's places (M28): a line a team as the service would pair them now - "Ann & Bo — Ready",
## "Cy & a knight — Not ready" - then a solo's Seat, and the couch's second pad.
func _team_rows(members: Array, lead: bool) -> void:
	var by_id := {}
	for m: Variant in members:
		if m is Dictionary:
			by_id[String((m as Dictionary).get("steam_id", ""))] = m
	var teams: Array = Online.lobby.get("teams", []) if Online.lobby.get("teams") is Array else []
	for i in int(Online.lobby.get("max", 8)):
		if i >= teams.size():
			var empty := add_text(Lines.line("grand", "knight_here", "A knight rides here"), &"Note")
			empty.name = "Place%d" % i
			empty.add_theme_color_override(&"font_color", UiKit.PARCHMENT.darkened(0.35))
			continue
		var t: Dictionary = teams[i]
		var a: Dictionary = by_id.get(String(t.get("primary", "")), {})
		var b: Dictionary = by_id.get(String(t.get("second", "")), {})
		var guest := String(t.get("guest", ""))
		var knight := Lines.line("grand", "team_knight", "a knight")
		var first := String(a.get("name", knight)) if not a.is_empty() else knight
		var second := guest if guest != "" else (String(b.get("name", knight)) if not b.is_empty() else knight)
		var people := [a, b].filter(func(x: Dictionary) -> bool: return not x.is_empty())
		var ready := people.filter(func(x: Dictionary) -> bool: return bool(x.get("ready", false))).size()
		var mark := Lines.line("grand", "ready_mark", "Ready") if ready == people.size() \
			else ("%d/%d %s" % [ready, people.size(), Lines.line("grand", "ready_mark", "Ready").to_lower()] if ready > 0
				else Lines.line("grand", "not_ready_mark", "Not ready"))
		var text := "%s — %s" % [Lines.line("grand", "team_line", "%s & %s") % [first, second], mark]
		var other: Dictionary = {}
		for x: Dictionary in people:
			if not bool(x.get("you", false)):
				other = x
				break
		if lead and not other.is_empty() and people.all(func(x: Dictionary) -> bool: return not bool(x.get("you", false))):
			var row := _place(i, other, lead)
			row.text = text
			add_row(row)
			continue
		var l := add_text(text, &"Strong")
		l.name = "Place%d" % i
		if ready == people.size():
			l.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.35))
	if String(Online.lobby.get("state", "")) != "open" or Online.in_party():
		return
	var me := Online.lobby_me()
	if String(me.get("couch", "")) == "":
		var roles := [["either", Lines.line("online", "seat_either", "Either")], ["primary", Lines.line("online", "seat_primary", "Primary")],
			["second", Lines.line("online", "seat_second", "Second")]]
		var r := UiKit.spinner(Lines.line("online", "seat", "Seat"), roles, String(me.get("role", Online.role)), func(v: Variant) -> void:
			Online.grand_role(String(v)), Lines.line("online", "seat_help", "Where you'd rather ride in 2v2"))
		r.name = "Role"
		add_row(r)
	# A couch partner (settled at Start M28): a second pad's A makes this account a team of its own.
	add_text(Lines.line("online", "party_couch", "Or a second pad: press A to ride as your second."), &"Crumb").name = "CouchHelp"
	_roster = DeviceRoster.new()
	add_row(_roster)
	if not _couch_devices.is_empty():
		_roster.seat(_couch_devices)
	_roster.changed.connect(func() -> void:
		_couch_devices = _roster.devices()
		if _roster.count() >= 2:
			Online.grand_couch(_guest_name(), _couch_devices)
		else:
			Online.grand_couch(""))


## The couch partner's name: the profile seat 2 rides as.
func _guest_name() -> String:
	var store := MenuPages.store
	if store == null:
		return "Rider 2"
	var p := store.seated(1)
	return p.display_name() if p != null else "Rider 2"


## "Ser N0sc0pe (leader) — Ready · Knight II".
static func _place_text(m: Dictionary) -> String:
	var mark := Lines.line("grand", "ready_mark", "Ready") if bool(m.get("ready", false)) \
		else Lines.line("grand", "not_ready_mark", "Not ready")
	var text := "%s%s — %s" % [String(m.get("name", "?")), " (%s)" % Lines.line("grand", "leader", "leader")
		if bool(m.get("leader", false)) else "", mark]
	var standing := String(m.get("standing", ""))
	return text + (" · %s" % standing if standing != "" else "")


func _place(i: int, m: Dictionary, lead: bool) -> Button:
	var text := _place_text(m)
	var help := Lines.line("grand", "kick_help", "Show them the door")
	var b := UiKit.button(text, func() -> void:
		if lead and not bool(m.get("you", false)):
			_ask_kick(m), help)
	b.name = "Place%d" % i
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if bool(m.get("ready", false)):
		b.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.35))
	return b


## The rules as lines, for everyone but a private leader: "Grade — County Tourney".
static func rule_lines(rules: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var c := TourneyConfig.from_dict(rules)
	if c.teams == 2:
		out.append("%s — 2v2" % Lines.line("grand", "row_teams", "Teams"))
	out.append("%s — %s" % [Lines.line("grand", "row_grade", "Grade"), TourneyConfig.grade_name(c.grade)])
	out.append("%s — %s" % [Lines.line("grand", "row_final", "Final"), "Best of 5" if c.final_bo5 else "Best of 3"])
	out.append("%s — %s" % [Lines.line("grand", "row_third", "Third place"), "On" if c.third_place else "Off"])
	out.append("%s — %s, %s" % [Lines.line("grand", "row_sky", "Sky"), _word(c.season), _word(c.weather)])
	out.append("%s — %s" % [Lines.line("grand", "row_time", "Time"), "Through the day" if c.time == &"day" else WorldPick.name_of(c.time)])
	out.append("%s — %s, %s" % [Lines.line("grand", "row_venue", "Venue"), _word(c.landscape), _word(c.terrain)])
	out.append("%s — %s · %d a pass" % [Lines.line("grand", "row_ammo", "Ammo"), MatchRules.mode_name(c.ammo), c.rounds])
	return out


static func _word(v: StringName) -> String:
	return String(v).capitalize()


## A private leader's rows: the single-player setup's that fit eight 1v1 entrants (settled at Start
## M27). Each change goes to the service, which says it back to everyone and unreadies them.
func _rule_spinners(rules: Dictionary) -> void:
	var c := TourneyConfig.from_dict(rules)
	# 1v1 or 2v2 (M28): a lobby with a pair in it stays 2v2, which the service says if asked.
	_spin("Teams", [[1, "1v1"], [2, "2v2"]], c.teams, "teams", "Eight people, or eight teams of two")
	var grades := []
	for g: StringName in TourneyConfig.GRADES:
		grades.append([String(g), TourneyConfig.grade_name(g)])
	_spin("Grade", grades, String(c.grade), "grade", "Who rides: the knights' tiers shift with it")
	_spin("Final", [[false, "Best of 3"], [true, "Best of 5"]], c.final_bo5, "final_bo5", "Every match is best of 3; the final can be longer")
	_spin("Third place", [[false, "Off"], [true, "On"]], c.third_place, "third", "The two beaten semi-finalists ride for third")
	_spin("Season", _items(TourneyConfig.SEASONS), String(c.season), "season", "Winter rolls clear or snow; summer clear, rain or storm")
	_spin("Weather", _items(TourneyConfig.WEATHERS), String(c.weather), "weather", "Rolled per match within the season, or pinned")
	var times := []
	for t: StringName in TourneyConfig.TIMES:
		times.append([String(t), "Through the day" if t == &"day" else WorldPick.name_of(t)])
	_spin("Time", times, String(c.time), "time", "Through the day goes dawn to the final under the torches")
	_spin("Landscape", _items(TourneyConfig.LANDSCAPES), String(c.landscape), "landscape", "One venue for the whole tourney")
	_spin("Terrain", _items(TourneyConfig.TERRAINS), String(c.terrain), "terrain", "The land around the field")
	var modes := []
	for mode: int in TourneyConfig.AMMOS:
		modes.append([mode, MatchRules.mode_name(mode)])
	_spin("Ammo", modes, c.ammo, "ammo", "How rounds reach the chamber")
	var counts := []
	for n in range(TourneyConfig.ROUNDS_MIN, TourneyConfig.ROUNDS_MAX + 1):
		counts.append([n, str(n)])
	_spin("Rounds a pass", counts, c.rounds, "rounds", "Under the fixed rule only")


func _spin(label: String, items: Array, value: Variant, key: String, help: String) -> void:
	add_row(UiKit.spinner(label, items, value, func(v: Variant) -> void: Online.grand_rules({key: v}), help))


static func _items(list: Array[StringName]) -> Array:
	var out := []
	for v: StringName in list:
		out.append([String(v), String(v).capitalize()])
	return out


## READY, or take it back. Public for the checks.
func toggle_ready() -> void:
	if String(Online.lobby.get("state", "")) != "open":
		return
	Online.grand_ready(not bool(Online.lobby_me().get("ready", false)))


func _ask_kick(m: Dictionary) -> void:
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("kick")
	confirm.detail = Lines.line("grand", "kick_detail", "%s leaves the lobby.") % String(m.get("name", "?"))
	confirm.no_text = Lines.line("grand", "stay", "Stay")
	confirm.yes_text = Lines.label("kick")[0] if Lines.label("kick").size() > 0 else "SHOW THE DOOR"
	confirm.confirmed.connect(func() -> void:
		confirm.closed.emit()
		Online.grand_kick(String(m.get("steam_id", ""))))
	open_over(confirm)


## INVITE A FRIEND: Steam's game invite, carrying the code (settled at Start M27).
func _invite() -> void:
	var page := FriendsPage.new()
	page.invite_with = func(friend: int) -> bool:
		return SteamLink.invite_to_grand(friend, String(Online.lobby.get("code", "")))
	open_over(page)


## The lobby started: the draw, over this page, while the server starts (settled at Start M27).
func _on_drawn() -> void:
	if _drawn or not is_inside_tree():
		return
	var t := Online.grand_tourney()
	if t == null:
		return
	_drawn = true
	var page := TourneyDrawPage.new()
	page.tourney = t
	page.me = maxi(0, Online.grand_player(t))
	page.crumbs = PackedStringArray(["Online", "Grand Tourney", "The draw"])
	page.discord = Lines.line("discord", "grand_draw", "Drawing a Grand Tourney")
	open_over(page)
	page.say(Lines.line("grand", "preparing", "Preparing the lists…"))
	print("[grand] the draw: %s · digest %s" % [t.describe(), t.digest()])


## Leaving the page leaves the lobby.
func back() -> void:
	Online.grand_leave()
	closed.emit()
