extends MenuPage
class_name SquireUpPage
## Same Couch's first step (M14, docs/UI_FLOW.md §4.3): who is on the sofa. Whoever is driving
## the menus holds the first chair; a pad press takes the next; P frees the keyboard. Then the
## Pavilion - Same Couch's lobby room from M15, closed like every couch session - where the chairs,
## the rules, the bots and readiness are settled over the arena itself.

var roster: DeviceRoster
## Where Next goes instead of Same Couch's room, with the devices claimed: a couch tourney's RESUME
## asks who is on the sofa this way (M20).
var on_next := Callable()


func _build() -> void:
	add_text("Press a pad button to take a chair. P frees the keyboard; a pad's Back frees the pad.")
	roster = DeviceRoster.new()
	add_row(roster)
	if not MenuMemory.couch_devices.is_empty():
		roster.seat.call_deferred(MenuMemory.couch_devices)
	var labels := Lines.label("couch_next")
	var next := UiKit.button(labels[0], func() -> void:
		MenuMemory.couch_devices = roster.devices()
		if on_next.is_valid():
			on_next.call(roster.devices())
			return
		var prefs := MenuPages.prefs()
		MenuPages._ride({"mode": "couch", "room": true, "closed": true, "devices": roster.devices(),
			"rules": prefs.couch() if prefs != null else MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight")}),
		labels[1])
	next.set_meta(&"big", true)
	next.name = "Next"
	add_action(next)
