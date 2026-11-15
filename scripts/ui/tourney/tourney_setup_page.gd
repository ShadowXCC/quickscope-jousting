extends TabbedPage
class_name TourneySetupPage
## Setting a tourney up (M20, docs/UI_FLOW.md §4.11): one page in three tabs, as the Tinkerer is
## laid out, with RIDE on every tab and the last setup remembered.
##
## - The Field: teams, entrants, grade, partner (2v2), the couch, the final, third place.
## - Conditions: season, weather, time, landscape, terrain. A pinned weather sets its season.
## - Rules: the ammo rule and rounds a pass (the Duel's standard by default), and the tourney code.
##   A friend's code fills every row and rides the very same draw.

const TABS := ["The Field", "Conditions", "Rules"]

var config := TourneyConfig.new()
## A code typed in, or empty for a fresh draw. Valid or empty: an invalid one is said and kept off.
var code := ""
## Called with this page when RIDE is pressed.
var on_go := Callable()
var roster: DeviceRoster
var profile: Profile

var _devices: Array = []


func _init() -> void:
	super._init()
	tabs = PackedStringArray(TABS)
	title = Lines.title("tourney")
	crumbs = PackedStringArray(["Single player", "Tourney"])


func _build() -> void:
	super._build()
	var labels := Lines.label("tourney_ride")
	var go := UiKit.button(labels[0], func() -> void:
		if on_go.is_valid():
			on_go.call(self), labels[1])
	go.name = "Go"
	go.set_meta(&"big", true)
	add_action(go)


func _build_tab(which: String) -> void:
	match which:
		"The Field":
			_field()
		"Conditions":
			_conditions()
		"Rules":
			_rules()


func _field() -> void:
	add_row(UiKit.spinner("Teams", [[1, "1v1 — you alone"], [2, "2v2 — you and a partner"]],
		config.teams, func(v: int) -> void:
			config.teams = v
			_changed(true), "Every entrant a rider, or a rider and a second"))
	var sizes := []
	for n: int in TourneyConfig.SIZES:
		sizes.append([n, "%d — %d matches to win it" % [n, TourneyConfig.round_count_of(n)]])
	add_row(UiKit.spinner("Entrants", sizes, config.size, func(v: int) -> void:
		config.size = v
		_changed(), "How big the draw is"))
	var grades := []
	for g: StringName in TourneyConfig.GRADES:
		grades.append([String(g), "%s — %s" % [TourneyConfig.grade_name(g),
			Lines.line("tourney_grade_help", String(g), "")]])
	add_row(UiKit.spinner("Grade", grades, String(config.grade), func(v: String) -> void:
		config.grade = StringName(v)
		_changed(), "Who rides: the whole field's tiers shift with it"))
	if config.is_teams():
		add_row(UiKit.spinner("Partner", _partner_items(), config.partner, func(v: String) -> void:
			if v == "choose":
				_choose_partner()
				return
			config.partner = v
			_changed(), "Who rides as your second"))
	add_row(UiKit.spinner("Final", [[false, "Best of 3"], [true, "Best of 5"]], config.final_bo5,
		func(v: bool) -> void:
			config.final_bo5 = v
			_changed(), "Every match is best of 3; the final can be longer"))
	add_row(UiKit.spinner("Third place", [[false, "Off"], [true, "On"]], config.third_place,
		func(v: bool) -> void:
			config.third_place = v
			_changed(), "The two beaten semi-finalists ride for third"))
	add_heading(Lines.line("tourney", "couch_heading", "A second player"))
	roster = DeviceRoster.new()
	add_row(roster)
	roster.changed.connect(_on_roster)
	if not _devices.is_empty():
		roster.seat.call_deferred(_devices)
	if config.is_teams() and _devices.size() >= 2:
		add_row(UiKit.spinner("They ride", [[false, "As your second"], [true, "Their own entry"]],
			config.couch, func(v: bool) -> void:
				config.couch = v
				if v and config.partner == TourneyConfig.PARTNER_COUCH:
					config.partner = "knight"
				elif not v:
					config.partner = TourneyConfig.PARTNER_COUCH
				_changed(true), "Beside you on your horse, or drawn in on their own with a knight"))


func _partner_items() -> Array:
	var out := [[TourneyConfig.PARTNER_ROLLED, "Rolled — a tier from the grade"]]
	for key: String in BotDifficulty.DUEL_KEYS:
		out.append([key, "A %s" % Knight.tier_word(BotDifficulty.KEYS[key][1])])
	if Roster.has(config.partner):
		out.append([config.partner, Roster.name_of(config.partner)])
	out.append(["choose", Lines.label("choose_knight")[0]])
	if _devices.size() >= 2:
		out.append([TourneyConfig.PARTNER_COUCH, "The second player"])
	return out


func _choose_partner() -> void:
	var page := KnightBrowserPage.new()
	page.profile = profile
	page.title = Lines.title("choose_knight")
	page.on_pick = func(k: Knight) -> void:
		config.partner = k.id
		page.closed.emit()
		show_tab(0, "Partner")
	open_over(page)


func _on_roster() -> void:
	var had := _devices.size()
	_devices = roster.devices()
	if had < 2 and _devices.size() >= 2:
		# A second player claimed a device: in 1v1 they are a second entrant, in 2v2 your second
		# until they choose their own entry.
		if config.is_teams():
			config.partner = TourneyConfig.PARTNER_COUCH
			config.couch = false
		else:
			config.couch = true
		_changed(true)
	elif had >= 2 and _devices.size() < 2:
		config.couch = false
		if config.partner == TourneyConfig.PARTNER_COUCH:
			config.partner = "knight"
		_changed(true)


func _conditions() -> void:
	add_row(UiKit.spinner("Season", _items(TourneyConfig.SEASONS), String(config.season),
		func(v: String) -> void:
			config.season = StringName(v)
			if config.season_for_weather() != config.season and config.weather != &"clear":
				config.weather = &"random"
			_changed(true), "Winter rolls clear or snow; summer clear, rain or storm"))
	add_row(UiKit.spinner("Weather", _items(TourneyConfig.WEATHERS), String(config.weather),
		func(v: String) -> void:
			config.weather = StringName(v)
			_changed(true), "Rolled per match within the season, or pinned"))
	var times := []
	for t: StringName in TourneyConfig.TIMES:
		times.append([String(t), "Through the day" if t == &"day" else WorldPick.name_of(t)])
	add_row(UiKit.spinner("Time", times, String(config.time), func(v: String) -> void:
		config.time = StringName(v)
		_changed(), "Through the day goes dawn to the final under the torches"))
	add_row(UiKit.spinner("Landscape", _items(TourneyConfig.LANDSCAPES), String(config.landscape),
		func(v: String) -> void:
			config.landscape = StringName(v)
			_changed(), "One venue for the whole tourney"))
	add_row(UiKit.spinner("Terrain", _items(TourneyConfig.TERRAINS), String(config.terrain),
		func(v: String) -> void:
			config.terrain = StringName(v)
			_changed(), "The land around the field, for every match"))


func _rules() -> void:
	var modes := []
	for mode: int in TourneyConfig.AMMOS:
		modes.append([mode, MatchRules.mode_name(mode)])
	add_row(UiKit.spinner("Ammo", modes, config.ammo, func(v: int) -> void:
		config.ammo = v
		_changed(), "How rounds reach the chamber"))
	var counts := []
	for n in range(TourneyConfig.ROUNDS_MIN, TourneyConfig.ROUNDS_MAX + 1):
		counts.append([n, str(n)])
	add_row(UiKit.spinner("Rounds a pass", counts, config.rounds, func(v: int) -> void:
		config.rounds = v
		_changed(), "Under the fixed rule only"))
	var row := UiKit.text_field("Tourney code", code, func(t: String) -> void:
		_take_code(t), 16, "A friend's code rides the very same draw", Callable(), "7K2Q-9XFA-3MEW")
	add_row(row)
	if code != "":
		add_text(Lines.line("tourney", "code_set", "Riding code %s: the rows are the code's.") %
			TourneyCode.pretty(code), &"Crumb")


## A code typed: every row follows it, and RIDE rides it.
func _take_code(text: String) -> void:
	var clean := TourneyCode.normalise(text)
	if clean == "":
		code = ""
		say("")
		return
	var read := TourneyCode.decode(clean)
	if read.is_empty():
		say(Lines.line("tourney", "bad_code", "That code does not read. Check it and try again."))
		return
	code = clean
	config = (read[0] as TourneyConfig)
	say(Lines.line("tourney", "good_code", "Code read: %s.") % config.describe())


func _items(keys: Array[StringName]) -> Array:
	var out := []
	for k: StringName in keys:
		out.append([String(k), WorldPick.name_of(k)])
	return out


## A row moved: settle the rows that follow from it, and rebuild if one appeared or went.
func _changed(rebuild := false) -> void:
	config.settle()
	# A row changed by hand is a new draw, not the code's.
	code = ""
	var s := stack()
	if s != null:
		s.sound.move()
	if rebuild:
		show_tab.call_deferred(tab, "")


func _can_reset(_which: String) -> bool:
	return true


func _reset(which: String) -> void:
	var fresh := TourneyConfig.new()
	match which:
		"The Field":
			for f: String in ["teams", "size", "grade", "partner", "couch", "final_bo5", "third_place"]:
				config.set(f, fresh.get(f))
		"Conditions":
			for f: String in ["season", "weather", "time", "landscape", "terrain"]:
				config.set(f, fresh.get(f))
		"Rules":
			config.ammo = fresh.ammo
			config.rounds = fresh.rounds
			code = ""


func devices() -> Array:
	return _devices if not _devices.is_empty() else [MenuMemory.menu_device]
