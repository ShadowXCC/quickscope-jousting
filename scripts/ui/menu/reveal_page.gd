extends MenuPage
class_name RevealPage
## The reveal (M19, decided at Start M19: "a reveal, no redraw"): the knight a tier and a style
## drew, on the showcase with its camo and its banner, its name and what it is, and this profile's
## record against it. RIDE, or Back. There is no second draw.

var knight: Knight
var on_ride := Callable()
var showcase: ArmoryShowcase


func _build() -> void:
	if knight == null:
		add_text("No knight.")
		return
	var head := HBoxContainer.new()
	head.name = "Card"
	head.add_theme_constant_override(&"separation", UiKit.px(14))
	head.add_child(KnightCard.icon(knight.device, 92))
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := UiKit.label(knight.full_name(), &"BigName")
	name_label.name = "Name"
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(name_label)
	var what := UiKit.label(knight.label(), &"Strong")
	what.name = "Label"
	column.add_child(what)
	head.add_child(column)
	add_header(head)
	var explain := add_text(KnightCard.explain(knight))
	explain.name = "Explain"
	explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var profile: Profile = MenuPages.store.seated(0) if MenuPages.store != null else null
	var record := add_text(KnightCard.record_line(profile, knight.id), &"Strong")
	record.name = "Record"
	var device := add_text(Heraldry.describe(knight.device))
	device.name = "Blazon"
	var labels := Lines.label("ride")
	var go := UiKit.button(labels[0], func() -> void:
		if on_ride.is_valid():
			on_ride.call(knight), labels[1])
	go.name = "Ride"
	go.set_meta(&"big", true)
	add_row(go)
	showcase = ArmoryShowcase.new()
	set_pane(showcase)
	if showcase.is_node_ready():
		showcase.show_knight(knight, true)
	else:
		showcase.ready.connect(func() -> void: showcase.show_knight(knight, true), CONNECT_ONE_SHOT)


func focus_first() -> void:
	var go := body.get_node_or_null("Ride") as Control
	if go != null and go.is_visible_in_tree():
		go.grab_focus()
		return
	super.focus_first()
