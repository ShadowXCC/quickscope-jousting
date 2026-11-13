extends TabbedPage
class_name ArmoryPage
## The Armory on a page (M14, docs/UI_FLOW.md §4.5): today's Armory, restyled and drivable by a
## pad - the profile, its name, a camo per slot with the previews turning beside them, and the
## record. M16 reworks it (the rider showcase, unlocks, knighthood); M14 only moves it.
##
## [b]It writes the save and nothing else[/b], flushed on every change, as the old screen did:
## a player who picks a camo and then kills the process should not lose it.

var store: LocalProgressionStore
var previews: ArmoryPreviews

var _slot := 0
var _split := StatSheet.COMBINED
var _note: Label
var _cells := {}


func _init() -> void:
	super._init()
	tabs = PackedStringArray(["Camo", "Record"])


func _build() -> void:
	previews = ArmoryPreviews.new()
	super._build()
	set_pane(previews)
	_repaint()


func _can_reset(_name: String) -> bool:
	return false


func _build_tab(name: String) -> void:
	if store == null:
		add_text("No record on this machine.")
		return
	var players := []
	for slot in range(ProgressionStore.SLOTS):
		players.append([slot, "P%d · %s" % [slot + 1, store.profile_name(slot)]])
	var profile := UiKit.spinner("Profile", players, _slot, func(v: int) -> void:
		_slot = v
		_tick()
		show_tab(tab, "Profile"), "Whose paint and record")
	profile.name = "Profile"
	add_row(profile)
	if previews != null:
		previews.showing = name == "Camo"
	if name == "Camo":
		var row := UiKit.text_field("Name", store.profile_name(_slot), func(_t: String) -> void: pass,
			24,
			"What the herald calls this player", _rename)
		var field := UiKit.field_of(row)
		field.focus_exited.connect(func() -> void: _rename(field.text))
		field.text_changed.connect(func(t: String) -> void:
			if not field.has_focus() or not field.is_editing():
				_rename(t))
		row.name = "Name"
		add_row(row)
		add_row(_picker(CamoDefinition.Slot.HORSE, "Horse"))
		add_row(_picker(CamoDefinition.Slot.RIFLE, "Rifle"))
		_note = add_text("")
		_refresh_note()
	else:
		var splits := [[StatSheet.COMBINED, "Combined"], [StatSheet.DUEL, "1v1 only"],
			[StatSheet.TEAM, "2v2 only"]]
		var split := UiKit.spinner("Show", splits, _split, func(v: StringName) -> void:
			_split = v
			_tick()
			_refresh_record(), "Which matches the record counts")
		split.name = "Split"
		add_row(split)
		add_row(_record_grid())
		_refresh_record()


## A spinner over every camo that fits `slot`, in the library's order, bare last.
func _picker(slot: CamoDefinition.Slot, label: String) -> Button:
	var items := []
	for camo in CamoLibrary.for_slot(slot):
		items.append([camo.id, camo.display_name])
	items.append([Loadout.BARE, "Bare — no paint"])
	var worn := store.loadout(_slot)
	var current: StringName = worn.horse if slot == CamoDefinition.Slot.HORSE else worn.rifle
	var b := UiKit.spinner(label, items, current, func(id: StringName) -> void: _choose(slot, id),
		"What the %s wears" % label.to_lower())
	b.name = label
	return b


func _record_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.name = "Grid"
	grid.columns = 1 + StatSheet.BUCKETS.size()
	_cells.clear()
	grid.add_child(_cell("", &"Heading"))
	for bucket: StringName in StatSheet.BUCKETS:
		grid.add_child(_cell(StatSheet.bucket_label(bucket), &"Heading", true))
	for key: StringName in StatSheet.KEYS:
		grid.add_child(_cell(StatSheet.label_of(key), &"Note"))
		for bucket: StringName in StatSheet.BUCKETS:
			var value := _cell("0", &"Strong", true)
			grid.add_child(value)
			_cells["%s/%s" % [bucket, key]] = value
	return grid


func _cell(text: String, variation: StringName, right := false) -> Label:
	var l := UiKit.label(text, variation)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if right:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


func _refresh_record() -> void:
	if store == null:
		return
	var sheet := store.stats(_slot)
	for bucket: StringName in StatSheet.BUCKETS:
		for key: StringName in StatSheet.KEYS:
			var cell: Label = _cells.get("%s/%s" % [bucket, key], null)
			if cell != null:
				cell.text = str(sheet.value(bucket, _split, key))


func _choose(slot: CamoDefinition.Slot, id: StringName) -> void:
	if store == null:
		return
	_tick()
	if not store.is_unlocked(_slot, id):
		say("Not earned yet.")
		return
	store.set_loadout(_slot, store.loadout(_slot).with(slot, id))
	_repaint()
	_refresh_note()
	_save()


func _rename(text: String) -> void:
	if store == null or text.strip_edges() == "" or text.strip_edges() == store.profile_name(_slot):
		return
	store.set_profile_name(_slot, text)
	_save()


func _repaint() -> void:
	if store != null and previews != null:
		previews.paint(store.loadout(_slot))


func _refresh_note() -> void:
	if _note == null or store == null:
		return
	var worn := store.loadout(_slot)
	_note.text = "Wearing %s on the horse, %s on the rifle." % [_display_of(worn.horse),
		_display_of(worn.rifle)]


static func _display_of(id: StringName) -> String:
	if id == Loadout.BARE:
		return "no paint"
	var camo := CamoLibrary.by_id(id)
	return camo.display_name if camo != null else String(id)


func _save() -> void:
	var err := store.flush()
	if err != OK:
		say("Could not save: error %d" % err)


func _tick() -> void:
	var s := stack()
	if s != null:
		s.sound.move()


## The profile shown, for the checks and the screenshots.
func slot() -> int:
	return _slot
