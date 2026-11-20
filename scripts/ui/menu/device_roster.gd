extends VBoxContainer
class_name DeviceRoster
## Who is at this machine (M14, docs/UI_FLOW.md §4.3): the "Squire up" claims, and the "On this
## machine" roster on Host and Join. Moved here from the old lobby, which it was the heart of.
##
## [b]A device is the question here, so it is polled[/b], not read off the input events: an
## event has already been flattened into the action map, which is exactly what cannot tell two
## pads apart. See [InputDevice].
##
## [b]Slot 0 starts as whoever is driving the menus[/b] (MenuMemory.menu_device) rather than the
## keyboard. The old lobby always seated the keyboard first, which left a pad-only player riding
## splitscreen beside an empty keyboard chair the moment their own pad pressed A. Anyone else
## presses a pad button to take the next chair; P frees the keyboard; a pad's Back frees it.
##
## [b]Each seat picks its profile here (M16, settled at Start M16)[/b]: a spinner beside every
## claimed seat, over every profile on the machine, remembered per seat in the save. Two seats
## never share one - picking the other seat's profile swaps them - because one record credited
## twice is the bug that would follow. The spinners join the page's focus chain through
## [method focus_rows].

signal changed()

## Keep a seated pad that is not plugged in (M28): for the checks and the pictures, which seat a couch
## partner's pad on a machine with none. Never set by the game.
static var keep_unplugged := false

var _devices: Array[InputDevice] = []
var _offered: Array[InputDevice] = []
var _lines: Array[Label] = []
## One profile spinner per seat (M16), shown while the seat is claimed.
var _pickers: Array[Button] = []
## Said under the roster, briefly: "Two players a machine…".
var _note: Label


func _ready() -> void:
	name = "Roster"
	for slot in Hitboxes.SEATS_PER_MOUNT:
		# The picker under its device rather than beside it: side by side, both the device and the
		# knight's name were cut short in a shot.
		var row := VBoxContainer.new()
		row.name = "Seat%d" % (slot + 1)
		add_child(row)
		var line := UiKit.label("", &"Strong")
		line.name = "Slot%d" % (slot + 1)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(line)
		_lines.append(line)
		var picker := _picker(slot)
		if picker != null:
			row.add_child(picker)
			_pickers.append(picker)
	_note = UiKit.label("", &"Crumb")
	add_child(_note)
	for device: InputDevice in InputDevice.available():
		_keep(device)
	if _devices.is_empty():
		seat([MenuMemory.menu_device])
	_refresh()


## Seat exactly `specs`, in order (Boot's --pads, or a route coming back).
func seat(specs: Array) -> void:
	_devices.clear()
	for spec: Dictionary in specs:
		var wanted := InputDevice.from_spec(spec)
		var offered := _offer(wanted)
		if not _devices.any(func(d: InputDevice) -> bool: return d.same_as(offered)):
			_devices.append(offered)
	_refresh()
	_rechain.call_deferred()


func _keep(device: InputDevice) -> void:
	add_child(device)
	_offered.append(device)


func _offer(wanted: InputDevice) -> InputDevice:
	for device: InputDevice in _offered:
		if device.same_as(wanted):
			wanted.free()
			return device
	_keep(wanted)
	return wanted


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var moved := false
	for device: InputDevice in _offered:
		if device.kind == InputDevice.Kind.PAD and not device.is_connected_device() and not keep_unplugged:
			moved = _release(device) or moved
			continue
		var seated := _seat_of(device) >= 0
		if seated and device.wants_out() and _devices.size() > 1:
			moved = _release(device) or moved
		elif not seated and device.wants_in():
			moved = _claim(device) or moved
	if moved:
		_refresh()
		changed.emit()
		_rechain()


func _seat_of(device: InputDevice) -> int:
	for slot in _devices.size():
		if _devices[slot].same_as(device):
			return slot
	return -1


func _claim(device: InputDevice) -> bool:
	if _devices.size() >= Hitboxes.SEATS_PER_MOUNT:
		_note.text = Lines.line("misc", "two_a_machine")
		return false
	_devices.append(device)
	return true


func _release(device: InputDevice) -> bool:
	var slot := _seat_of(device)
	if slot < 0:
		return false
	_devices.remove_at(slot)
	return true


func _refresh() -> void:
	for slot in _lines.size():
		var line := _lines[slot]
		if slot < _devices.size():
			line.text = "%d  %s" % [slot + 1, _devices[slot].describe()]
			line.modulate.a = 1.0
		elif slot == _devices.size():
			line.text = "%d  %s" % [slot + 1, Lines.line("misc", "empty_slot")]
			line.modulate.a = 0.6
		else:
			line.text = ""
		if slot < _pickers.size():
			_pickers[slot].visible = slot < _devices.size()
			if slot < _devices.size():
				_seat_picker(slot)


# --- Profiles (M16) ---

## Seat `slot`'s profile spinner, or null with no save to pick from.
func _picker(slot: int) -> Button:
	var store := MenuPages.store
	if store == null:
		return null
	var items := []
	for p: Profile in store.profiles():
		items.append([p.id, p.display_name()])
	var b := UiKit.spinner("Rides as", items, store.seat_id(slot), func(id: String) -> void:
		_choose(slot, id), "Which profile this seat rides as: its paint, name and record")
	b.name = "Profile%d" % (slot + 1)
	return b


## A claimed seat rides as somebody: on a machine with one profile, sitting down makes one, and
## the picker is rebuilt to offer it.
func _seat_picker(slot: int) -> void:
	var store := MenuPages.store
	if store == null:
		return
	var id := store.seated(slot).id
	var items: Array = _pickers[slot].get_meta(&"items")
	if items.any(func(i: Array) -> bool: return i[0] == id):
		UiKit.set_spinner_value(_pickers[slot], id)
		return
	var fresh := _picker(slot)
	var old := _pickers[slot]
	old.add_sibling(fresh)
	_pickers[slot] = fresh
	old.queue_free()
	_rechain.call_deferred()


func _choose(slot: int, id: String) -> void:
	var store := MenuPages.store
	if store == null:
		return
	store.set_seat(slot, id)
	var err := store.flush()
	if err != OK:
		push_warning("[menu] could not save the seat's profile: error %d" % err)
	# The other seat may have been swapped onto this one's old profile.
	for other in _pickers.size():
		UiKit.set_spinner_value(_pickers[other], store.seat_id(other))
	changed.emit()


## The profile pickers of the claimed seats, for the page's focus chain (MenuPage._focus_list).
func focus_rows() -> Array:
	var out: Array = []
	for slot in _pickers.size():
		if slot < _devices.size():
			out.append(_pickers[slot])
	return out


## The page around this roster re-links its focus chain when a seat is claimed or freed, so the
## new seat's picker can be reached and a freed one cannot.
func _rechain() -> void:
	var page := get_parent()
	while page != null and not (page is MenuPage):
		page = page.get_parent()
	if page != null and page.is_inside_tree():
		(page as MenuPage).chain(false)
		# A freed seat's picker hides, and a hidden control drops the focus with nowhere to go - an
		# unplugged pad on Squire Up would leave nothing focused at all (found by menu_check's
		# headless walk, where a pad is never "connected").
		if page.is_visible_in_tree() and page.get_viewport().gui_get_focus_owner() == null:
			(page as MenuPage).focus_first()


## The devices seated, in slot order, as specs the arena rebuilds. Never empty.
func devices() -> Array:
	var specs: Array = []
	for device: InputDevice in _devices:
		specs.append(device.to_spec())
	if specs.is_empty():
		specs.append(MenuMemory.menu_device)
	return specs


func count() -> int:
	return maxi(1, _devices.size())
