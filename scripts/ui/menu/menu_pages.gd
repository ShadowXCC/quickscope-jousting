extends RefCounted
class_name MenuPages
## Every page behind the main menu, built by its key (M14, docs/UI_FLOW.md §4) - so a route
## MenuMemory kept across a match can be rebuilt page by page, and so the checks and the
## screenshots open a page the same way a press does.
##
## [b]Pages decide; Boot acts.[/b] A page that rides hands an intent to [member launch] (Boot's)
## and starts nothing itself, the rule the old lobby kept too: the arena is what starts a
## session, because netfox addresses state by node path.
##
## The keys: ride_alone, duel, lists, couch, open_field, host, join, yard, spar, custom, armory,
## tinkerer, bindings (M16). (Same Couch's rules page went at M15: the rules are the lobby room's.)

const TINTS := {
	"duel": Color(0.72, 0.30, 0.28), "couch": Color(0.62, 0.48, 0.30),
	"open_field": Color(0.34, 0.56, 0.32), "host": Color(0.30, 0.44, 0.72),
	"join": Color(0.70, 0.36, 0.30), "pell": Color(0.70, 0.60, 0.36),
	"moving": Color(0.30, 0.58, 0.58), "spar": Color(0.72, 0.30, 0.28),
	"custom": Color(0.52, 0.38, 0.66), "squire": Color(0.40, 0.60, 0.34),
	"knight": Color(0.34, 0.46, 0.72), "champion": Color(0.78, 0.56, 0.22),
	"page": Color(0.46, 0.54, 0.40), "hedge_knight": Color(0.36, 0.54, 0.52),
	"banneret": Color(0.58, 0.40, 0.62),
	"tourney": Color(0.70, 0.56, 0.24), "resume_tourney": Color(0.70, 0.56, 0.24),
	"new_draw": Color(0.52, 0.38, 0.30),
}

## Called with an intent: {"mode", "rules", "devices", "practice", "closed", "fill", "port",
## "address", "room", "lan"}. Boot sets it; nothing here rides without it.
static var launch := Callable()
## The settings file, for the Tinkerer and the menus' memory.
static var settings: LocalSettingsStore = null
## The record and the paint, for the Armory.
static var store: LocalProgressionStore = null


## The page called `key`, built and ready to push; null for a key nobody knows.
static func make(key: String) -> MenuPage:
	var page: MenuPage
	match key:
		"ride_alone":
			page = _tiles([{"id": "duel", "go": _open.bind("duel")},
				{"id": "long_ride", "locked": true}, {"id": "tourney", "go": _open.bind("tourney")}])
		"duel":
			# The bot pick (M19): six tiers, a style, CHOOSE KNIGHT, and always a named knight.
			var dp := BotPickPage.new()
			dp.which = "duel"
			dp.on_ride = func(k: Knight) -> void:
				_ride({"mode": "duel", "practice": true, "closed": true,
					"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, k.id).in_private()})
			dp.set_meta(&"focus", prefs().duel_tier if prefs() else "knight")
			page = dp
		"lists":
			# Matchmaking first, as shooters lead with it, though both are locked until there is a
			# matchmaker (v0.16.1) - so the page opens on the first tile that goes somewhere.
			page = _tiles([{"id": "casual", "locked": true}, {"id": "ranked", "locked": true},
				{"id": "open_field", "go": _open.bind("open_field")},
				{"id": "couch", "go": _open.bind("couch")}])
			page.set_meta(&"focus", "open_field")
		"couch":
			page = SquireUpPage.new()
		"open_field":
			page = _tiles([{"id": "host", "go": _open.bind("host")},
				{"id": "join", "go": _open.bind("join")}])
		"host":
			# The rules moved into the lobby room at M15 (decided at Start M15): the host edits them
			# live there, and the room opens on the last ones it rode. What is left here is how to
			# be found.
			var hp := RulesPage.new()
			hp.rows = PackedStringArray(["port", "announce", "roster", "lan"])
			hp.rules = prefs().room() if prefs() else MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight")
			hp.go_id = "host_go"
			hp.port = prefs().host_port if prefs() else NetTransport.DEFAULT_PORT
			hp.announce = prefs().host_lan if prefs() else true
			hp.roster_specs = MenuMemory.last_devices
			hp.on_go = func(p: RulesPage) -> void:
				if prefs() != null:
					prefs().host_port = p.port
					prefs().host_lan = p.announce
				_ride({"mode": "host", "rules": p.rules, "room": true, "lan": p.announce,
					"port": p.port, "devices": p.devices()})
			page = hp
		"join":
			page = JoinPage.new()
		"yard":
			page = _tiles([
				{"id": "pell", "big": true, "go": func() -> void:
					_ride({"mode": "practice", "practice": true, "closed": true,
						"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "dummy", true, true).in_fair_weather().in_private()})},
				{"id": "moving", "big": true, "go": func() -> void:
					_ride({"mode": "practice", "practice": true, "closed": true,
						"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "mobile", false, true).in_fair_weather().in_private()})},
				{"id": "spar", "go": _open.bind("spar")},
				{"id": "custom", "go": _open.bind("custom")}])
		"spar":
			var sp := BotPickPage.new()
			sp.which = "spar"
			sp.on_ride = func(k: Knight) -> void:
				_ride({"mode": "practice", "practice": true, "closed": true,
					"rules": MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 99, 1, k.id, false, true).in_fair_weather().in_private()})
			sp.set_meta(&"focus", prefs().spar_tier if prefs() else "knight")
			page = sp
		"custom":
			var cp := RulesPage.new()
			cp.rows = PackedStringArray(["team", "wins", "ammo", "rounds", "bots", "style", "range", "free_ammo",
				"landscape", "terrain", "weather", "time"])
			cp.rules = prefs().custom() if prefs() else MatchRules.new()
			cp.on_go = func(p: RulesPage) -> void:
				if prefs() != null:
					prefs().custom_rules = p.rules.to_dict()
				_ride({"mode": "practice", "practice": true, "closed": true, "rules": p.rules.copy().in_private()})
			page = cp
		"tourney":
			# One tourney in progress per profile (decided at planning): RESUME or NEW DRAW, else the
			# setup page itself.
			var draft := tourney_draft()
			if draft != null:
				page = _tiles([{"id": "resume_tourney", "go": func() -> void: resume_tourney(draft)},
					{"id": "new_draw", "go": ask_new_draw.bind(draft)}])
			else:
				page = tourney_setup()
		"tourney_setup":
			page = tourney_setup()
		"armory":
			var ap := ArmoryPage.new()
			ap.store = store
			page = ap
		"tinkerer":
			var tp := TinkererPage.new()
			tp.store = settings
			page = tp
		"bindings":
			var bp := BindingsPage.new()
			bp.store = settings
			page = bp
		_:
			push_warning("[menu] no page called %s" % key)
			return null
	page.key = StringName(key)
	if page.title == "":
		page.title = Lines.title(key)
	if page.discord == "":
		page.discord = Lines.discord(key)
	if page.crumbs.is_empty():
		page.crumbs = crumbs_for(key)
	return page


## The plain names on the way to `key` (docs/UI_FLOW.md §1: "Multiplayer › Private › Host").
## Open Field is "Private" since v0.16.1: "Online casual" is Casual Joust's, the matchmade one.
static func crumbs_for(key: String) -> PackedStringArray:
	match key:
		"ride_alone":
			return PackedStringArray(["Single player"])
		"duel":
			return PackedStringArray(["Single player", "Duel"])
		"tourney", "tourney_setup":
			return PackedStringArray(["Single player", "Tourney"])
		"lists":
			return PackedStringArray(["Multiplayer"])
		"couch":
			return PackedStringArray(["Multiplayer", "Local"])
		"open_field":
			return PackedStringArray(["Multiplayer", "Private"])
		"host":
			return PackedStringArray(["Multiplayer", "Private", "Host"])
		"join":
			return PackedStringArray(["Multiplayer", "Private", "Join"])
		"yard":
			return PackedStringArray(["Practice"])
		"spar":
			return PackedStringArray(["Practice", "Sparring"])
		"custom":
			return PackedStringArray(["Practice", "Custom"])
		"armory":
			return PackedStringArray(["Armory"])
		"tinkerer":
			return PackedStringArray(["Settings"])
		"bindings":
			return PackedStringArray(["Settings", "Controls", "Bindings"])
	return PackedStringArray([key.capitalize()])


static func prefs() -> MenuPrefs:
	return settings.menu if settings != null else null


static func _tiles(specs: Array) -> TilePage:
	var page := TilePage.new()
	for spec: Dictionary in specs:
		if not spec.has("tint"):
			spec["tint"] = TINTS.get(String(spec.id), Color(0.55, 0.42, 0.28))
	page.tiles = specs
	return page


## A knight of [param tier] and [param style] ("random" or a [BotStyle] name) for seat 1 to ride
## against (M19): one it has not met is likelier (decided at Start M19). Null for no such knight.
static func draw_knight(tier: String, style: String) -> Knight:
	var spec: Variant = BotDifficulty.KEYS.get(tier)
	if spec == null:
		return null
	var p: Profile = store.seated(0) if store != null else null
	var met := func(id: String) -> bool: return p != null and p.has_met(id)
	return Roster.draw((spec as Array)[1], BotStyle.from_name(style), null, met)


## Push the page called `key` over whatever is on top.
static func _open(key: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var boot := tree.get_first_node_in_group(&"boot") as Boot if tree else null
	if boot != null:
		boot.open_page(key)


static func _ride(intent: Dictionary) -> void:
	if not intent.has("devices"):
		intent["devices"] = [MenuMemory.menu_device]
	if launch.is_valid():
		launch.call(intent)



# --- The tourney (M20) ---

## The drafts beside the record, where a tourney in progress is kept.
static func tourney_drafts() -> TourneyStore:
	return TourneyStore.beside(store.path if store != null else LocalProgressionStore.FILE)


## The tourney this machine's players have in progress, or null.
static func tourney_draft() -> Tourney:
	if store == null:
		return null
	store.seated(0)
	var found := tourney_drafts().find(store)
	return found[1] as Tourney if not found.is_empty() else null


## The setup page, on the last setup ridden.
static func tourney_setup() -> TourneySetupPage:
	var page := TourneySetupPage.new()
	page.config = prefs().tourney_config() if prefs() != null else TourneyConfig.new()
	page.profile = store.seated(0) if store != null else null
	page.on_go = func(p: TourneySetupPage) -> void:
		var config := p.config.copy()
		config.settle()
		if prefs() != null:
			var kept := config.to_dict()
			prefs().tourney = kept
		var t: Tourney
		if p.code != "":
			t = Tourney.from_code(p.code)
		if t == null:
			t = Tourney.draw(config, Tourney.fresh_seed())
		if t.config.people() > p.devices().size():
			p.say(Lines.line("tourney", "needs_second"))
			return
		start_tourney(t, p.devices())
	page.key = &"tourney"
	return page


## Ride [param t]: saved at once, so a tourney that dies before its first match still resumes.
static func start_tourney(t: Tourney, devices: Array) -> void:
	TourneyDirector.pending = t
	if store != null and t.profiles.is_empty():
		for player in t.config.people():
			t.profiles.append(store.seated(player).id)
	if store != null:
		tourney_drafts().put(t.profiles[0] if not t.profiles.is_empty() else store.seated(0).id, t)
	print("[menu] tourney %s" % t.describe())
	_ride({"mode": "tourney", "practice": true, "closed": true, "devices": devices,
		"rules": TourneyDirector.first_rules(t)})


## RESUME: the bracket, where it was left. A couch tourney asks for the second player's device.
static func resume_tourney(t: Tourney) -> void:
	if t.config.people() > 1 and MenuMemory.last_devices.size() < 2:
		var tree := Engine.get_main_loop() as SceneTree
		var boot := tree.get_first_node_in_group(&"boot") as Boot if tree else null
		if boot != null:
			var page := SquireUpPage.new()
			page.title = Lines.label("resume_tourney")[0]
			page.on_next = func(devices: Array) -> void: start_tourney(t, devices)
			boot.stack().push(page)
		return
	var devices: Array = MenuMemory.last_devices if t.config.people() > 1 else [MenuMemory.menu_device]
	start_tourney(t, devices)


## NEW DRAW: give the old one up, after a confirm with "Keep riding" focused (docs/UI_FLOW.md
## §4.11). Giving it up counts as a yield.
static func ask_new_draw(t: Tourney) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var boot := tree.get_first_node_in_group(&"boot") as Boot if tree else null
	if boot == null:
		return
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("tourney_new_draw")
	confirm.detail = Lines.line("tourney", "new_draw_detail")
	confirm.no_text = Lines.line("tourney", "keep_riding", "Keep riding")
	confirm.yes_text = Lines.label("new_draw")[0]
	confirm.crumbs = PackedStringArray(["Single player", "Tourney", "New draw"])
	confirm.confirmed.connect(func() -> void:
		abandon_tourney(t)
		confirm.closed.emit()
		var setup := tourney_setup()
		setup.title = Lines.title("tourney")
		setup.crumbs = crumbs_for("tourney")
		boot.stack().push(setup))
	boot.stack().push(confirm)


## Give [param t] up from the tile: everyone yields where they stand, and the record says so.
static func abandon_tourney(t: Tourney) -> void:
	t.yield_player(0, true)
	if store != null:
		for player in t.config.person_entrants():
			if t.noted.has(player):
				continue
			t.noted.append(player)
			var id := t.profiles[player] if player < t.profiles.size() else store.seat_id(player)
			TourneyRecord.note_finish(store.sheet_for(id), t.config.size, t.config.grade,
				t.placing(t.entrant_of(player)))
		store.flush()
		var drafts := tourney_drafts()
		var found := drafts.find(store)
		drafts.clear(String(found[0]) if not found.is_empty() else store.seated(0).id)
	print("[menu] tourney %s given up" % t.code)
