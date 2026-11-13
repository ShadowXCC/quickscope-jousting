extends MenuPage
class_name JoinPage
## Join a Joust (M14, docs/UI_FLOW.md §4.3): an address, a port, the starred hosts, the recent
## ones newest first, and who at this machine is riding. Pressing a starred or recent host joins
## it; the star button (Y) stars a recent one or unstars a favourite. A join that fails comes
## back here with the reason (Boot, MenuMemory) - it no longer strands anybody in the arena.

var address := "127.0.0.1"
var port := NetTransport.DEFAULT_PORT
var roster: DeviceRoster

var _address_field: LineEdit
var _port_field: LineEdit


func _init() -> void:
	prompts = [["favourite", "Star"]]


func _build() -> void:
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
	MenuPages._ride({"mode": "join", "address": to, "port": at, "devices": roster.devices()})


func _star_typed() -> void:
	var prefs := MenuPages.prefs()
	if prefs == null or address == "":
		return
	var keyboard := KeyboardPage.new()
	keyboard.title = "Name this host"
	keyboard.text = address
	keyboard.done.connect(func(name: String) -> void:
		prefs.star(name, address, port)
		_rebuild())
	open_over(keyboard)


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
