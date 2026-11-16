extends MenuPage
class_name RoadSetupPage
## Setting a Long Road off (M21, docs/UI_FLOW.md §4.12): one page, laid out like the tourney's, with
## RIDE on it and the last setup remembered.
##
## Team, the partner in a 2v2 (rolled, CHOOSE KNIGHT, or the couch), the grade with a note saying
## where it starts and how soon Champions come, the ammo rule and rounds a pass, and a road code. A
## code sets every row and rolls the same road. A second player claims a device here and rides as
## your second.
##
## [b]The kit (M22)[/b]: Plain, and any kit this profile has unlocked, each with its line. It is the
## rider's own pick and not the code's (decided at Start M22), so a typed code leaves it as it was.

var config := RoadConfig.new()
## A code typed in, or empty for a fresh road.
var code := ""
## Called with this page when RIDE is pressed.
var on_go := Callable()
var roster: DeviceRoster
var profile: Profile

var _devices: Array = []


func _init() -> void:
	title = Lines.title("long_road")
	crumbs = PackedStringArray(["Single player", "The Long Road"])


func _build() -> void:
	_setup_rows()
	var labels := Lines.label("road_ride_off")
	var go := UiKit.button(labels[0], func() -> void:
		if on_go.is_valid():
			on_go.call(self), labels[1])
	go.name = "Go"
	go.set_meta(&"big", true)
	add_action(go)
	say(RoadConfig.grade_help(config.grade))


func _setup_rows() -> void:
	add_row(UiKit.spinner("Team", [[1, "1v1 — you alone"], [2, "2v2 — you and a partner"]],
		config.teams, func(v: int) -> void:
			config.teams = v
			_changed(true), "Ride alone, or with a second behind you"))
	if config.is_teams():
		add_row(UiKit.spinner("Partner", _partner_items(), config.partner, func(v: String) -> void:
			if v == "choose":
				_choose_partner()
				return
			config.partner = v
			_changed(), "A knight starts low and climbs a tier a town"))
	var grades := []
	for g: StringName in RoadConfig.GRADES:
		grades.append([String(g), RoadConfig.grade_name(g)])
	add_row(UiKit.spinner("Grade", grades, String(config.grade), func(v: String) -> void:
		config.grade = StringName(v)
		say(RoadConfig.grade_help(config.grade))
		_changed(), "Where the road starts, and how soon Champions come"))
	_kit_row()
	var modes := []
	for mode: int in RoadConfig.AMMOS:
		modes.append([mode, MatchRules.mode_name(mode)])
	add_row(UiKit.spinner("Ammo", modes, config.ammo, func(v: int) -> void:
		config.ammo = v
		_changed(), "How rounds reach the chamber"))
	var counts := []
	for n in range(RoadConfig.ROUNDS_MIN, RoadConfig.ROUNDS_MAX + 1):
		counts.append([n, str(n)])
	add_row(UiKit.spinner("Rounds a pass", counts, config.rounds, func(v: int) -> void:
		config.rounds = v
		_changed(), "Under the fixed rule only"))
	add_row(UiKit.text_field("Road code", code, func(t: String) -> void:
		_take_code(t), 16, "A friend's code rides the very same road", Callable(), "7K2Q-9XFA-3MEW"))
	if code != "":
		add_text(Lines.line("road", "code_set", "Riding code %s: the rows are the code's.") %
			TourneyCode.pretty(code), &"Crumb")
	add_heading(Lines.line("tourney", "couch_heading", "A second player"))
	roster = DeviceRoster.new()
	add_row(roster)
	roster.changed.connect(_on_roster)
	if not _devices.is_empty():
		roster.seat.call_deferred(_devices)


## The kits this profile may set off with (M22), and a line for a locked one's way in.
func _kit_row() -> void:
	var sheet := profile.stats if profile != null else StatSheet.new()
	var have := RoadUnlocks.kits_for(sheet)
	if not have.has(config.kit):
		config.kit = RoadUnlocks.PLAIN
	var items := []
	for k: StringName in have:
		items.append([String(k), RoadUnlocks.kit_name(k)])
	var row := UiKit.spinner("Kit", items, String(config.kit), func(v: String) -> void:
		config.kit = StringName(v)
		say(RoadUnlocks.kit_help(config.kit))
		var st := stack()
		if st != null:
			st.sound.move(), "What you set off with")
	row.name = "Kit"
	add_row(row)
	if have.size() < RoadConfig.KITS.size():
		add_text(Lines.line("road", "kits_locked", "%d of %d kits · more unlock as you ride") % [
			have.size(), RoadConfig.KITS.size()], &"Crumb").name = "KitsLocked"


func _partner_items() -> Array:
	var out := [[RoadConfig.PARTNER_ROLLED, "A rolled knight"]]
	if Roster.has(config.partner):
		out.append([config.partner, Roster.name_of(config.partner)])
	out.append(["choose", Lines.label("choose_knight")[0]])
	if _devices.size() >= 2:
		out.append([RoadConfig.PARTNER_COUCH, "The second player"])
	return out


func _choose_partner() -> void:
	var page := KnightBrowserPage.new()
	page.profile = profile
	page.title = Lines.title("choose_knight")
	page.on_pick = func(k: Knight) -> void:
		config.partner = k.id
		page.closed.emit()
		_changed(true)
	open_over(page)


func _on_roster() -> void:
	var had := _devices.size()
	_devices = roster.devices()
	if had < 2 and _devices.size() >= 2:
		# A second player claimed a device: they ride as your second.
		config.teams = 2
		config.partner = RoadConfig.PARTNER_COUCH
		_changed(true)
	elif had >= 2 and _devices.size() < 2 and config.partner == RoadConfig.PARTNER_COUCH:
		config.partner = RoadConfig.PARTNER_ROLLED
		_changed(true)


func _take_code(text: String) -> void:
	var clean := TourneyCode.normalise(text)
	if clean == "":
		code = ""
		say("")
		return
	var read := RoadCode.decode(clean)
	if read.is_empty():
		say(Lines.line("tourney", "bad_code", "That code does not read. Check it and try again."))
		return
	code = clean
	var kit := config.kit
	config = read[0] as RoadConfig
	config.kit = kit
	say(Lines.line("tourney", "good_code", "Code read: %s.") % config.describe())


func _changed(rebuild := false) -> void:
	config.settle()
	code = ""
	var s := stack()
	if s != null:
		s.sound.move()
	if rebuild:
		rebuild_rows.call_deferred(_setup_rows)


func devices() -> Array:
	return _devices if not _devices.is_empty() else [MenuMemory.menu_device]
