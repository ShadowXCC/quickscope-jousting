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

signal changed()

var _devices: Array[InputDevice] = []
var _offered: Array[InputDevice] = []
var _lines: Array[Label] = []
## Said under the roster, briefly: "Two players a machine…".
var _note: Label


func _ready() -> void:
	name = "Roster"
	for slot in Hitboxes.SEATS_PER_MOUNT:
		var line := UiKit.label("", &"Strong")
		line.name = "Slot%d" % (slot + 1)
		add_child(line)
		_lines.append(line)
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
		if device.kind == InputDevice.Kind.PAD and not device.is_connected_device():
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
