extends TabbedPage
class_name ArmoryPage
## The Armory (docs/UI_FLOW.md §4.5): moved onto a page at M14, reworked at M16.
##
## [b]M16[/b] (settled at Start M16):
## - **The rider showcase** ([ArmoryShowcase]) on the right, in place of M8's two previews. It
##   closes in on the rifle while the Rifle picker has the focus.
## - **Unlocks are on.** A locked camo or title stays in its picker with its progress
##   ("Woodland · 12/25 headshots vs people"); stepping onto one tries it on the showcase and
##   buzzes, and what is worn does not change. A camo worn when unlocks came in is kept until it
##   is taken off. Something earned and not yet looked at is marked "new" until it is.
## - **Knighthood:** a name, an honorific (none until chosen) and a title picked from the earned
##   ones, shown as "Sir Aldric, Noscope Paladin".
## - **Profiles:** up to eight. The Profile row picks which one the page shows; on the Knight tab
##   NEW KNIGHT makes one, STRIKE OUT deletes one (asked first, never the last), and RIDE AS THIS
##   makes it seat 1's - the main menu's badge. A second player picks theirs on Squire Up. They are
##   rows there rather than in the action bar because four buttons in the bar left the showcase a
##   third of the screen, and the horse did not fit in it (seen in a shot).
##
## [b]It writes the save and nothing else[/b], flushed on every change, as the old screen did:
## a player who picks a camo and then kills the process should not lose it.

const TABS := ["Paint", "Knight", "Record", "The Roll", "The Shelf"]

var store: LocalProgressionStore
var showcase: ArmoryShowcase

## The profile shown, by id.
var _id := ""
var _split := StatSheet.COMBINED
var _note: Label
var _reads: Label
## THE ROLL's line about the focused knight (M19).
var _roll_note: Label
var _cells := {}


func _init() -> void:
	super._init()
	tabs = PackedStringArray(TABS)


func _build() -> void:
	if store != null:
		_id = store.seat_id(0)
	showcase = ArmoryShowcase.new()
	super._build()
	set_pane(showcase)
	_repaint()


func _can_reset(_name: String) -> bool:
	return false


## The profile the page is showing.
func shown() -> Profile:
	return store.profile(_id) if store != null else null


func _build_tab(name: String) -> void:
	if store == null or shown() == null:
		add_text("No record on this machine.")
		return
	var people := []
	for p: Profile in store.profiles():
		var where := ""
		if p.id == store.seat_id(0):
			where = " · " + Lines.line("misc", "seat_one")
		elif p.id == store.seat_id(1):
			where = " · " + Lines.line("misc", "seat_two")
		people.append([p.id, p.display_name() + where])
	var pick := UiKit.spinner("Profile", people, _id, func(v: String) -> void:
		_id = v
		_tick()
		_repaint()
		# Deferred: rebuilding inside the spinner's own input handler frees the button the d-pad
		# press is still being delivered to, and the press then moved the focus off the new one
		# (found by tools/knight_check.sh - a direct call in a unit test never sees it).
		show_tab.call_deferred(tab, "Profile"), "Whose paint, name and record")
	pick.name = "Profile"
	add_row(pick)
	if showcase != null:
		showcase.showing = name != "Record"
		showcase.frame_on(ArmoryShowcase.Frame.WHOLE)
		if name == "The Shelf":
			showcase.show_shelf(TourneyRecord.cups(shown().stats) + RoadRecord.keys(shown().stats) \
				+ (PackedStringArray([ArmoryShowcase.GRAND_KEY]) if GrandRecord.crowned(shown().stats) else PackedStringArray()) \
				if shown() != null else PackedStringArray())
		else:
			showcase.hide_shelf()
		# The profile's own rider, unless THE ROLL puts a knight on the stand (M19).
		showcase.show_rider(null)
	# What is worn, not what was last tried on, and no stale "not earned" from another tab.
	_repaint()
	say("")
	match name:
		"Paint":
			add_row(_picker(CamoDefinition.Slot.HORSE, "Horse"))
			add_row(_picker(CamoDefinition.Slot.RIFLE, "Rifle"))
			_note = add_text("")
			_note.name = "Wearing"
			_refresh_note()
		"Knight":
			_knight_rows()
		"Record":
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
		"The Roll":
			_roll_rows()
		"The Shelf":
			_shelf_rows()


# --- Paint ---

## A spinner over every camo that fits `slot`, in the library's order, bare last. Locked ones are
## there with their progress; new ones are marked.
func _picker(slot: CamoDefinition.Slot, label: String) -> Button:
	var p := shown()
	var items := []
	for camo in CamoLibrary.for_slot(slot):
		items.append([camo.id, _camo_label(p, camo)])
	items.append([Loadout.BARE, "Bare — no paint"])
	var current := p.loadout.id_for(slot)
	var b := UiKit.spinner(label, items, current, func(id: StringName) -> void: _choose(slot, id),
		"What the %s wears" % label.to_lower())
	b.name = label
	# The camera follows the picker (settled at Start M16).
	var close := slot == CamoDefinition.Slot.RIFLE
	b.focus_entered.connect(func() -> void:
		if showcase != null:
			showcase.frame_on(ArmoryShowcase.Frame.RIFLE if close else ArmoryShowcase.Frame.WHOLE))
	return b


## "Woodland · 12/25 headshots" (docs/UI_FLOW.md §4.5): the column it counts in is said in full
## when the locked one is stepped onto, since a spinner has no room for it.
func _camo_label(p: Profile, camo: CamoDefinition) -> String:
	if not store.may_wear(p, camo.id):
		var short := store.unlocks.requirement_of(camo, p.stats).trim_suffix(" vs people").trim_suffix(" in practice")
		return "%s · %s" % [camo.display_name, short]
	if store.is_new(p, camo.id):
		return "%s · %s" % [camo.display_name, Lines.line("misc", "new_mark")]
	return camo.display_name


func _choose(slot: CamoDefinition.Slot, id: StringName) -> void:
	var p := shown()
	if p == null:
		return
	if not store.may_wear(p, id):
		# Tried on, not worn: the showcase shows it, the save does not change.
		_deny(Lines.line("misc", "not_earned") % store.unlocks.requirement_of(CamoLibrary.by_id(id), p.stats))
		if showcase != null:
			showcase.paint(p.loadout.with(slot, id))
		_refresh_note()
		return
	_tick()
	# An owned one after a locked one: the locked one's "Not earned yet" goes (found by a picture, M27).
	say("")
	store.set_profile_loadout(p.id, p.loadout.with(slot, id))
	store.mark_seen(p.id, id)
	_repaint()
	_refresh_note()
	_save()


func _refresh_note() -> void:
	if _note == null or store == null or shown() == null:
		return
	var worn := shown().loadout
	_note.text = "Wearing %s on the horse, %s on the rifle." % [_display_of(worn.horse),
		_display_of(worn.rifle)]


static func _display_of(id: StringName) -> String:
	if id == Loadout.BARE:
		return "no paint"
	var camo := CamoLibrary.by_id(id)
	return camo.display_name if camo != null else String(id)


# --- Knight ---

func _knight_rows() -> void:
	var p := shown()
	var row := UiKit.text_field("Name", p.name, func(_t: String) -> void: pass, 24,
		"What the herald calls this knight", _rename)
	var field := UiKit.field_of(row)
	field.focus_exited.connect(func() -> void: _rename(field.text))
	field.text_changed.connect(func(t: String) -> void:
		if not field.has_focus() or not field.is_editing():
			_rename(t))
	row.name = "Name"
	add_row(row)
	var styles := []
	for h: String in Profile.HONORIFICS:
		styles.append([h, h if h != "" else Lines.line("misc", "no_honorific")])
	var honour := UiKit.spinner("Honorific", styles, p.honorific, func(v: String) -> void:
		_tick()
		store.set_honorific(_id, v)
		_save()
		_refresh_reads(), "Sir, Dame, Ser, or none")
	honour.name = "Honorific"
	add_row(honour)
	var items := []
	for id: StringName in TitleBook.ids():
		items.append([id, _title_item(p, id)])
	var title := UiKit.spinner("Title", items, p.title, _wear_title, "Earned from the record")
	title.name = "Title"
	add_row(title)
	_reads = add_text("", &"Strong")
	_reads.name = "Reads"
	_refresh_reads()
	# The profiles themselves (M16).
	add_heading("Profiles")
	for spec: Array in [["new_profile", "New", _new_profile], ["ride_as", "RideAs", _ride_as],
			["delete_profile", "Delete", _ask_delete]]:
		var labels := Lines.label(String(spec[0]))
		var b := UiKit.button(labels[0], spec[2] as Callable, labels[1])
		b.name = String(spec[1])
		add_row(b)


func _title_item(p: Profile, id: StringName) -> String:
	var text := TitleBook.text(id)
	if not TitleBook.owns(id, p.stats):
		var short := TitleBook.requirement_of(id, p.stats).trim_suffix(" vs people").trim_suffix(" in practice")
		return "%s · %s" % [text, short]
	if store.is_new(p, id):
		return "%s · %s" % [text, Lines.line("misc", "new_mark")]
	return text


func _wear_title(id: StringName) -> void:
	var p := shown()
	if p == null:
		return
	if not store.set_title(p.id, id):
		_deny(Lines.line("misc", "not_earned") % TitleBook.requirement_of(id, p.stats))
		return
	_tick()
	store.mark_seen(p.id, id)
	_save()
	_refresh_reads()


func _rename(text: String) -> void:
	if store == null or shown() == null or text.strip_edges() == "" or text.strip_edges() == shown().name:
		return
	store.rename(_id, text)
	_save()
	_refresh_reads()


## "Sir Aldric, Noscope Paladin": how the knight reads in the room, the results and the badge.
func _refresh_reads() -> void:
	if _reads != null and shown() != null:
		_reads.text = Room.styled(shown().display_name(), shown().title_text())


# --- Record ---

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
	if store == null or shown() == null:
		return
	var sheet := shown().stats
	for bucket: StringName in StatSheet.BUCKETS:
		for key: StringName in StatSheet.KEYS:
			var cell: Label = _cells.get("%s/%s" % [bucket, key], null)
			if cell != null:
				cell.text = str(sheet.value(bucket, _split, key))


# --- Profiles ---

func _new_profile() -> void:
	if store == null:
		return
	var made := store.create()
	if made == null:
		_deny(Lines.line("misc", "profile_cap"))
		return
	_id = made.id
	_save()
	_repaint()
	show_tab(TABS.find("Knight"), "Name")


func _ask_delete() -> void:
	if store == null or shown() == null:
		return
	if store.count() <= 1:
		_deny(Lines.line("misc", "last_profile"))
		return
	var who := shown().display_name()
	var gone := _id
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("delete_profile")
	confirm.crumbs = crumbs + PackedStringArray([who])
	confirm.detail = Lines.line("misc", "delete_detail") % who
	confirm.no_text = "Keep it"
	confirm.yes_text = "Delete"
	confirm.confirmed.connect(func() -> void:
		store.remove(gone)
		_id = store.seat_id(0)
		_save()
		confirm.closed.emit()
		_repaint()
		show_tab(tab, "Profile")
		say(Lines.line("misc", "struck_out") % who))
	open_over(confirm)


func _ride_as() -> void:
	if store == null or shown() == null:
		return
	store.set_seat(0, _id)
	_save()
	show_tab(tab, "RideAs")
	say(Lines.line("misc", "rides_as") % shown().display_name())


# --- The Shelf (M20) ---

## A cup for each size and grade won (decided at planning), in rows by grade: what was won, how often,
## and the best placing at each. Focusing a row turns its cup to face.
func _shelf_rows() -> void:
	var sheet := shown().stats
	var cups := TourneyRecord.cups(sheet)
	var count := add_text(Lines.line("tourney", "shelf_count", "%d of %d cups · %d tourneys entered") % [
		cups.size(), TourneyRecord.shelf_keys().size(), TourneyRecord.entered(sheet)], &"Strong")
	count.name = "Cups"
	# The Grand Tourney's crown (M27), on its own row at the top of the shelf, so first here too.
	add_heading(Lines.line("grand", "shelf", "The Grand Crown"))
	var g_line := Lines.line("grand", "record", "%d entered · %d won · best %s") % [GrandRecord.entered(sheet),
		GrandRecord.won(sheet), GrandRecord.placing_text(GrandRecord.best(sheet))] if GrandRecord.entered(sheet) > 0 \
		else Lines.line("grand", "shelf_none", "Win a Grand Tourney for the Grand Crown.")
	var crown := UiKit.button(g_line, func() -> void: pass, Lines.title("grand"))
	crown.name = "GrandCrown"
	crown.set_meta(&"cup", ArmoryShowcase.GRAND_KEY)
	add_row(crown)
	for grade: StringName in TourneyConfig.GRADES:
		add_heading(TourneyConfig.grade_name(grade))
		for size: int in TourneyConfig.SIZES:
			var key := TourneyRecord.key_of(size, grade)
			var won := TourneyRecord.won(sheet, size, grade)
			var best := TourneyRecord.best(sheet, size, grade)
			var line := Lines.line("tourney", "shelf_won", "Won %d") % won if won > 0 \
				else Lines.line("tourney", "shelf_not_won", "Not yet won")
			if best > 1:
				line += " · " + Lines.line("tourney", "shelf_best", "best %s") % _placing_word(best, size)
			var b := UiKit.button("%s %s — %s" % [Lines.line("tourney", "of", "of"), size, line],
				func() -> void: pass, TourneyRecord.cup_name(key))
			b.name = "Cup_" + key.replace("/", "_")
			b.set_meta(&"cup", key)
			add_row(b)
	# The Long Road's keys (M22): one a grade ridden to the capital.
	add_heading(Lines.title("long_road"))
	for grade: StringName in RoadConfig.GRADES:
		var key := "key/%s" % grade
		var rode := RoadRecord.capitals(sheet, grade)
		var line := Lines.line("road", "shelf_key", "The key · ridden %d") % rode if rode > 0 \
			else Lines.line("road", "shelf_no_key", "Not yet ridden to the capital")
		var b := UiKit.button("%s — %s" % [RoadConfig.grade_name(grade), line], func() -> void: pass,
			Lines.line("road", "shelf_key_help", "The key to the capital"))
		b.name = "Key_" + String(grade)
		b.set_meta(&"cup", key)
		add_row(b)


static func _placing_word(placing: int, size: int) -> String:
	match placing:
		2:
			return "runner-up"
		3:
			return "third"
	return "top %d of %d" % [placing, size]


# --- The Roll (M19) ---

## All 128, weakest tier first, with this profile's record against each. A knight not yet met is a
## grey shield and "???" and stands on the showcase as a shadow (decided at Start M19).
func _roll_rows() -> void:
	var p := shown()
	var count := add_text("%d of %d knights met" % [p.knights_met(), Roster.SIZE], &"Strong")
	count.name = "Met"
	_roll_note = add_text(Lines.line("misc", "unmet", "Not yet met"))
	_roll_note.name = "KnightRecord"
	KnightBrowserPage.add_knight_rows(self, p, false, Callable())
	# The road folk (M21), in a section of their own (decided at planning): the Long Road's cast,
	# met as the knights are, never counted among the 128.
	var folk := add_heading(Lines.line("road", "roll_folk", "The road folk · %d of %d met") % [
		p.folk_met(), Roster.folk().size()])
	folk.name = "RoadFolk"
	for k: Knight in Roster.folk():
		add_row(KnightCard.button(k, p.has_met(k.id), Callable()))


func _focused(c: Control) -> void:
	super._focused(c)
	if tab_name() == "The Shelf" and showcase != null and c != null and c.has_meta(&"cup"):
		showcase.focus_cup(String(c.get_meta(&"cup")))
		return
	if tab_name() != "The Roll" or showcase == null or c == null or not c.has_meta(&"knight"):
		return
	var k := Roster.knight(String(c.get_meta(&"knight")))
	if k == null:
		return
	var met := shown().has_met(k.id)
	showcase.show_knight(k, met)
	if _roll_note != null and is_instance_valid(_roll_note):
		_roll_note.text = Lines.line("misc", "unmet", "Not yet met") if not met \
			else "%s · %s" % [KnightCard.record_line(shown(), k.id), Heraldry.describe(k.device)]


# --- Shared ---

func _repaint() -> void:
	if store != null and showcase != null and shown() != null and showcase.knight == null:
		showcase.paint(shown().loadout)


func _deny(text: String) -> void:
	say(text)
	var s := stack()
	if s != null:
		s.sound.denied()


func _save() -> void:
	var err := store.flush()
	if err != OK:
		say("Could not save: error %d" % err)


func _tick() -> void:
	var s := stack()
	if s != null:
		s.sound.move()


## The profile shown, for the checks and the screenshots.
func profile_id() -> String:
	return _id
