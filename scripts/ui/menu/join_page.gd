extends MenuPage
class_name JoinPage
## Join a Joust (M14, docs/UI_FLOW.md §4.3): an address, a port, the starred hosts, the recent
## ones newest first, and who at this machine is riding. Pressing a starred or recent host joins
## it; the star button (Y) stars a recent one or unstars a favourite. A join that fails comes
## back here with the reason (Boot, MenuMemory) - it no longer strands anybody in the arena.
##
## [b]And the rooms on the LAN (M15, docs/UI_FLOW.md §4.9)[/b], heard by a [LanScout] while this
## page is up and listed first, because a room somebody on the same network just opened is the
## likeliest thing to want. Every join from here is ready to be shown a lobby room.
##
## [b]And a lobby code (M23, docs/UI_FLOW.md §4.3)[/b], above the address: a room hosted over Steam
## is joined by its code, through Steam's relay. A Steam room heard on the LAN is joined the same
## way. Without Steam the field is greyed and says why; everything else works.

var address := "127.0.0.1"
var port := NetTransport.DEFAULT_PORT
## The lobby code being typed (M23).
var code := ""
var _code_field: LineEdit
var roster: DeviceRoster

var _address_field: LineEdit
var _port_field: LineEdit
var scout: LanScout
var _lan_box: VBoxContainer
var _lan_heard := PackedStringArray()


func _init() -> void:
	prompts = [["favourite", "Star"]]


func _build() -> void:
	_code_rows()
	scout = LanScout.new()
	add_child(scout)
	scout.changed.connect(_refresh_lan)
	add_heading(Lines.line("misc", "on_the_lan"))
	_lan_box = VBoxContainer.new()
	_lan_box.name = "Lan"
	add_row(_lan_box)
	_fill_lan()
	var prefs := MenuPages.prefs()
	if prefs != null:
		port = prefs.join_port
		if not prefs.recent.is_empty():
			address = String(prefs.recent[0].address)
			port = int(prefs.recent[0].port)
	var a := UiKit.text_field("Address", address, func(t: String) -> void: address = t.strip_edges(),
		64, "The host's address: an IP or a name", Callable(), "127.0.0.1")
	_address_field = UiKit.field_of(a)
	_address_field.set_meta(&"keys", "address")
	_address_field.text_submitted.connect(func(_t: String) -> void: _join(address, port))
	add_row(a)
	var p := UiKit.text_field("Port", str(port), _on_port, 5, "The host's UDP port", Callable(), "47910")
	_port_field = UiKit.field_of(p)
	_port_field.set_meta(&"keys", "digits")
	add_row(p)
	var star := UiKit.button("★ STAR THIS HOST", _star_typed, "Keep this address in your favourites")
	star.name = "Star"
	add_row(star)
	if prefs != null and not prefs.favourites.is_empty():
		add_heading("Favourites")
		for f: Dictionary in prefs.favourites:
			var b := UiKit.button("★ %s" % f.name, _join.bind(String(f.address), int(f.port)),
				"%s:%d — Y to unstar" % [f.address, f.port])
			b.name = "Favourite%d" % prefs.favourites.find(f)
			b.set_meta(&"host", f)
			b.set_meta(&"starred", true)
			add_row(b)
	if prefs != null and not prefs.recent.is_empty():
		add_heading("Recent")
		for r: Dictionary in prefs.recent:
			var b := UiKit.button("%s:%d" % [r.address, r.port], _join.bind(String(r.address), int(r.port)),
				"Joined lately — Y to star")
			b.name = "Recent%d" % prefs.recent.find(r)
			b.set_meta(&"host", r)
			add_row(b)
	add_heading("On this machine")
	roster = DeviceRoster.new()
	add_row(roster)
	if not MenuMemory.last_devices.is_empty():
		roster.seat.call_deferred(MenuMemory.last_devices)
	var labels := Lines.label("join_go")
	var go := UiKit.button(labels[0], func() -> void: _join(address, port), labels[1])
	go.name = "Go"
	go.set_meta(&"big", true)
	add_action(go)


## The lobby code and its button (M23), greyed with the reason when Steam cannot carry a join.
func _code_rows() -> void:
	var steam := SteamTransport.available()
	var row := UiKit.text_field(Lines.line("steam", "code", "Lobby code"), code, func(t: String) -> void:
		code = t.strip_edges(), 20, Lines.line("steam", "code_help"),
		func(_t: String) -> void: join_code(code), "K7QM-2XA9")
	_code_field = UiKit.field_of(row)
	_code_field.name = "Field"
	row.name = "Code"
	_code_field.set_meta(&"keys", "address")
	add_row(row)
	var labels := Lines.label("code_go")
	var go := UiKit.button(labels[0], func() -> void: join_code(code), labels[1])
	go.name = "CodeGo"
	add_row(go)
	if not steam:
		_code_field.editable = false
		_code_field.focus_mode = Control.FOCUS_NONE
		row.modulate.a = 0.5
		go.disabled = true
		go.focus_mode = Control.FOCUS_NONE
		var off := add_text(SteamLink.off_reason, &"Crumb")
		off.name = "SteamOff"


## Join the room [param text] names over Steam. Public for the checks.
func join_code(text: String) -> void:
	if not SteamTransport.available():
		say(SteamLink.off_reason)
		return
	var lobby := LobbyCode.decode(text)
	if lobby == 0:
		say(Lines.line("steam", "bad_code", "That code has a typo."))
		return
	MenuPages._ride({"mode": "join", "carrier": "steam", "address": "lobby:%d" % lobby,
		"devices": roster.devices() if roster != null else [MenuMemory.menu_device], "room": true})


func _on_port(t: String) -> void:
	if t.is_valid_int():
		port = clampi(int(t), 1, 65535)


func _join(to: String, at: int) -> void:
	to = to.strip_edges()
	if to == "":
		say("An address first.")
		return
	var prefs := MenuPages.prefs()
	if prefs != null:
		prefs.remember(to, at)
		prefs.join_port = at
	MenuPages._ride({"mode": "join", "address": to, "port": at, "devices": roster.devices(),
		"room": true})


# --- The LAN (M15) ---

## The rooms heard lately, as buttons. Built into a box of its own so the list can change under
## a page somebody is using without rebuilding the rest of it.
func _fill_lan() -> void:
	for old in _lan_box.get_children():
		_lan_box.remove_child(old)
		old.queue_free()
	_lan_heard = PackedStringArray()
	var rooms := scout.listed() if scout != null else []
	if rooms.is_empty():
		_lan_box.add_child(UiKit.label(Lines.line("misc", "none_on_lan"), &"Crumb"))
		return
	for room: Dictionary in rooms:
		var label := Lines.line("misc", "lan_room") % [String(room.name), int(room.seated), int(room.chairs),
			"riding" if String(room.phase) == "riding" else String(room.rules)]
		# A room hosted over Steam says its code, and is joined through Steam (M23).
		var room_code := String(room.get("code", ""))
		var press := join_code.bind(room_code) if room_code != "" \
			else _join.bind(String(room.address), int(room.port))
		var b := UiKit.button(label, press,
			"%s %s" % [Lines.line("steam", "on_steam"), room_code] if room_code != "" \
			else "%s:%d" % [room.address, room.port])
		b.name = "LanRoom%d" % _lan_heard.size()
		b.set_meta(&"lan_room", room)
		_wire(b)
		_lan_box.add_child(b)
		_lan_heard.append("%s:%d" % [room.address, room.port])


func _refresh_lan() -> void:
	if _lan_box == null:
		return
	var focused := UiKit.focus_owner(self)
	var keep := String(focused.name) if focused != null and _lan_box.is_ancestor_of(focused) else ""
	_fill_lan()
	chain(false)
	if keep != "":
		var again := _lan_box.get_node_or_null(keep) as Control
		if again != null:
			again.grab_focus()
		else:
			focus_first()


## Every room button in the focus chain, not just the box's first: the box is one row to the page,
## and a pad has to be able to walk down the list.
func _focus_list() -> Array:
	var list := super._focus_list()
	var at := list.find(_lan_box)
	if at >= 0:
		list.remove_at(at)
		var buttons := _lan_box.get_children().filter(func(c: Node) -> bool: return c is Button)
		for i in buttons.size():
			list.insert(at + i, buttons[i])
	return list


## Rooms the scout lists, for the checks: "address:port" each.
func lan_rooms() -> PackedStringArray:
	return _lan_heard


## The room button for `address`:`port`, or null.
func lan_button(address: String, at: int) -> Button:
	if _lan_box == null:
		return null
	for b in _lan_box.get_children():
		if b is Button and b.has_meta(&"lan_room"):
			var room: Dictionary = b.get_meta(&"lan_room")
			if String(room.address) == address and int(room.port) == at:
				return b
	return null


func _star_typed() -> void:
	var prefs := MenuPages.prefs()
	if prefs == null or address == "":
		return
	open_keyboard("Name this host", address, 64, "full", func(name: String) -> void:
		prefs.star(name, address, port)
		_rebuild())


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"menu_star"):
		var focus := UiKit.focus_owner(self)
		if focus != null and focus.has_meta(&"host"):
			var host: Dictionary = focus.get_meta(&"host")
			var prefs := MenuPages.prefs()
			if prefs != null:
				if focus.get_meta(&"starred", false):
					prefs.unstar(String(host.address), int(host.port))
				else:
					prefs.star(String(host.address), String(host.address), int(host.port))
				get_viewport().set_input_as_handled()
				_rebuild()
				return
	super._unhandled_input(event)


func _rebuild() -> void:
	var s := stack()
	if s == null:
		return
	# The simplest correct rebuild: this page again, in its place.
	var again := MenuPages.make("join")
	s.close(self)
	s.push(again)
