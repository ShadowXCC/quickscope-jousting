extends MenuPage
class_name SquireUpPage
## Same Couch's first step (M14, docs/UI_FLOW.md §4.3): who is on the sofa. Whoever is driving
## the menus holds the first chair; a pad press takes the next; P frees the keyboard. Then the
## rules. In M15 this becomes the local lobby room.

var roster: DeviceRoster


func _build() -> void:
	add_text("Press a pad button to take a chair. P frees the keyboard; a pad's Back frees the pad.")
	roster = DeviceRoster.new()
	add_row(roster)
	if not MenuMemory.couch_devices.is_empty():
		roster.seat.call_deferred(MenuMemory.couch_devices)
	var labels := Lines.label("couch_next")
	var next := UiKit.button(labels[0], func() -> void:
		MenuMemory.couch_devices = roster.devices()
		var s := stack()
		if s != null:
			MenuPages._open("couch_rules"), labels[1])
	next.name = "Next"
	add_action(next)
