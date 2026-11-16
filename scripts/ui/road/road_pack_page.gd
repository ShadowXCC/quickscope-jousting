extends RoadPage
class_name RoadPackPage
## The pack (M22, docs/UI_FLOW.md §4.12 "The pack"): gear per seat, the horse and the team's, the
## one-use items each with a hold-back toggle, the trinkets, and any curse. Opened from the map; Back
## returns to it.
##
## [b]Items fire on their own when they apply[/b] (decided at planning); HOLD keeps one back. Bribe and
## Lucky charm are buttons where they apply, so they have nothing to hold (decided at Start M22).

var on_toggle := Callable()


func _init() -> void:
	super._init()
	title = Lines.title("road_pack")
	crumbs = PackedStringArray(["Single player", "The Long Road", "The pack"])
	back_text = Lines.line("road", "back_to_map", "The map")


func _build() -> void:
	refresh_header()
	_body()


func _body() -> void:
	add_road_head()
	var p := run.pack
	add_text(p.crowns_line() + " · " + Lines.line("road", "kit_line", "Kit: %s") % RoadUnlocks.kit_name(p.kit),
		&"Strong").name = "Purse"
	add_heading(Lines.line("road", "pack_gear", "Gear"))
	for seat: String in [RoadPack.PRIMARY, RoadPack.SECOND]:
		if seat == RoadPack.SECOND and run.teams() < 2:
			continue
		var names := PackedStringArray()
		for id: Variant in p.gear_of(seat):
			names.append(RoadGoods.name_of(id))
		var who := Lines.line("road", "seat_" + seat, seat.capitalize())
		add_text("%s: %s" % [who, ", ".join(names) if not names.is_empty() else "—"], &"Note").name = "Gear_" + seat
	var team := PackedStringArray()
	if p.horse != "":
		team.append(RoadGoods.name_of(p.horse))
	for id: String in p.team:
		team.append(RoadGoods.name_of(id))
	if not team.is_empty():
		add_text(Lines.line("road", "pack_team", "The team: %s") % ", ".join(team), &"Note").name = "Team"
	add_heading(Lines.line("road", "pack_items", "Items"))
	if p.items.is_empty():
		add_text("—", &"Note")
	for id: Variant in p.items:
		var key := StringName(str(id))
		var line := "%s ×%d" % [RoadGoods.name_of(key), p.count(key)]
		if RoadGoods.BUTTONS.has(key):
			add_text(line + " · " + Lines.line("road", "item_button", "pressed where it applies"), &"Note")
			continue
		var held := bool(p.held.get(String(key), false))
		var b := UiKit.check(line, not held, func(on: bool) -> void:
			if on_toggle.is_valid():
				on_toggle.call(key)
			elif on == held:
				p.toggle_hold(key), RoadGoods.help_of(key) + " · " + Lines.line("road", "hold_help",
					"Off holds it back"))
		b.name = "Item_%s" % key
		add_row(b)
	if not p.trinkets.is_empty():
		add_heading(Lines.line("road", "pack_trinkets", "Trinkets"))
		for id: String in p.trinkets:
			add_text("%s · %s" % [RoadGoods.name_of(id), RoadGoods.help_of(id)], &"Note")
	if p.is_cursed():
		add_heading(Lines.line("road", "pack_curses", "Cursed"))
		for id: String in p.curses:
			var c := add_text("%s · %s" % [RoadGoods.name_of(id), RoadGoods.help_of(id)], &"Note")
			c.add_theme_color_override(&"font_color", UiKit.SPLASH.lerp(UiKit.PARCHMENT, 0.3))


## Back to the map: this page decides nothing, so Back simply closes it (found in a purse shot: the road
## pages' Back does nothing by design, and this one inherited it).
func back() -> void:
	closed.emit()
