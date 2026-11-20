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
## The keys: ride_alone, duel, lists, casual, ranked (M26), couch, open_field, host, join, yard, spar,
## custom, armory, tinkerer, bindings (M16). (Same Couch's rules page went at M15: the rules are the lobby room's.)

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
	"long_road": Color(0.44, 0.52, 0.30), "resume_road": Color(0.44, 0.52, 0.30),
	"new_road": Color(0.52, 0.38, 0.30),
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
			# The Long Road goes live at M21 ("Ride till you die'd"), and STORY takes its place as the
			# locked tile (decided at planning).
			page = _tiles([{"id": "duel", "go": _open.bind("duel")},
				{"id": "long_road", "go": _open.bind("long_road")},
				{"id": "tourney", "go": _open.bind("tourney")}, {"id": "story", "locked": true}])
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
			# Matchmaking first, as shooters lead with it (v0.16.1), live from M26. Opening the page
			# starts a replica of the service, so CASUAL or RANKED signs in quicker (settled at Start
			# M26: wake early, in two steps).
			Online.wake()
			# The GRAND TOURNEY sits third, after the two jousts (M27, docs/UI_FLOW.md §4.3).
			page = _tiles([{"id": "casual", "go": _open.bind("casual")}, {"id": "ranked", "go": _open.bind("ranked")},
				{"id": "grand", "go": _open.bind("grand")},
				{"id": "open_field", "go": _open.bind("open_field")},
				{"id": "couch", "go": _open.bind("couch")}])
		"casual", "ranked":
			var qp := QueuePage.new()
			qp.mode = key
			page = qp
		"grand":
			page = GrandPage.new()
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
			hp.rows = PackedStringArray(["carrier", "port", "announce", "roster", "lan"])
			hp.rules = prefs().room() if prefs() else MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight")
			hp.go_id = "host_go"
			hp.port = prefs().host_port if prefs() else NetTransport.DEFAULT_PORT
			hp.announce = prefs().host_lan if prefs() else true
			hp.carrier = prefs().host_carrier if prefs() else "steam"
			hp.roster_specs = MenuMemory.last_devices
			hp.on_go = func(p: RulesPage) -> void:
				var carrier := p.carrier if SteamTransport.available() else "enet"
				if prefs() != null:
					prefs().host_port = p.port
					prefs().host_lan = p.announce
					if SteamTransport.available():
						prefs().host_carrier = carrier
				_ride({"mode": "host", "rules": p.rules, "room": true, "lan": p.announce,
					"port": p.port, "devices": p.devices(), "carrier": carrier})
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
		"long_road":
			# One run in progress per profile (decided at planning): RESUME or NEW ROAD, else the setup.
			var run := road_draft()
			if run != null:
				page = _tiles([{"id": "resume_road", "go": func() -> void: resume_road(run)},
					{"id": "new_road", "go": ask_new_road.bind(run)}])
			else:
				page = road_setup()
		"long_road_setup":
			page = road_setup()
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
		"long_road", "long_road_setup":
			return PackedStringArray(["Single player", "The Long Road"])
		"lists":
			return PackedStringArray(["Multiplayer"])
		"couch":
			return PackedStringArray(["Multiplayer", "Local"])
		"casual":
			return PackedStringArray(["Multiplayer", "Online", "Casual"])
		"ranked":
			return PackedStringArray(["Multiplayer", "Online", "Ranked"])
		"grand":
			return PackedStringArray(["Multiplayer", "Online", "Grand Tourney"])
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


# --- The Long Road (M21) ---

## The runs beside the record, where a run in progress is kept.
static func road_saves() -> RoadStore:
	return RoadStore.beside(store.path if store != null else LocalProgressionStore.FILE)


## The run this machine's players have in progress, or null.
static func road_draft() -> RoadRun:
	if store == null:
		return null
	store.seated(0)
	var found := road_saves().find(store)
	return found[1] as RoadRun if not found.is_empty() else null


## The setup page, on the last setup ridden.
static func road_setup() -> RoadSetupPage:
	var page := RoadSetupPage.new()
	page.config = prefs().road_config() if prefs() != null else RoadConfig.new()
	page.profile = store.seated(0) if store != null else null
	page.on_go = func(p: RoadSetupPage) -> void:
		var config := p.config.copy()
		config.settle()
		if prefs() != null:
			prefs().road = config.to_dict()
		var r: Road = null
		if p.code != "":
			r = Road.from_code(p.code)
		if r == null:
			r = Road.roll(config, Road.fresh_seed())
		# The kit is the rider's own pick (decided at Start M22: the code does not carry it), and the
		# pool is what their record has unlocked, frozen for the run.
		var sheet := store.sheet_for(store.seated(0).id) if store != null else StatSheet.new()
		var kit := config.kit if RoadUnlocks.kits_for(sheet).has(config.kit) else RoadUnlocks.PLAIN
		var run := RoadRun.start(r, kit, Array(RoadUnlocks.unlocked(sheet)))
		if run.people() > p.devices().size():
			p.say(Lines.line("road", "needs_second", "This road has a second player. Claim a device to ride on."))
			return
		start_road(run, p.devices())
	page.key = &"long_road"
	return page


## Ride [param run]: saved at once, so a run that dies before its first stop still resumes.
static func start_road(run: RoadRun, devices: Array) -> void:
	RoadDirector.pending = run
	if store != null and run.profiles.is_empty():
		for player in run.people():
			run.profiles.append(store.seated(player).id)
	if store != null:
		road_saves().put(run.profiles[0] if not run.profiles.is_empty() else store.seated(0).id, run)
	print("[menu] road %s" % run.describe())
	_ride({"mode": "road", "practice": true, "closed": true, "devices": devices,
		"rules": RoadDirector.first_rules(run)})


## RESUME: the stop where you left off. A couch run asks for the second player's device.
static func resume_road(run: RoadRun) -> void:
	if run.people() > 1 and MenuMemory.last_devices.size() < 2:
		var tree := Engine.get_main_loop() as SceneTree
		var boot := tree.get_first_node_in_group(&"boot") as Boot if tree else null
		if boot != null:
			var page := SquireUpPage.new()
			page.title = Lines.label("resume_road")[0]
			page.on_next = func(devices: Array) -> void: start_road(run, devices)
			boot.stack().push(page)
		return
	var devices: Array = MenuMemory.last_devices if run.people() > 1 else [MenuMemory.menu_device]
	start_road(run, devices)


## NEW ROAD: end the old run after a confirm with "Keep riding" focused (docs/UI_FLOW.md §4.12).
static func ask_new_road(run: RoadRun) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var boot := tree.get_first_node_in_group(&"boot") as Boot if tree else null
	if boot == null:
		return
	var confirm := ConfirmPage.new()
	confirm.title = Lines.title("road_new")
	confirm.detail = Lines.line("road", "new_road_detail")
	confirm.no_text = Lines.line("tourney", "keep_riding", "Keep riding")
	confirm.yes_text = Lines.label("new_road")[0]
	confirm.crumbs = PackedStringArray(["Single player", "The Long Road", "New road"])
	confirm.confirmed.connect(func() -> void:
		abandon_road(run)
		confirm.closed.emit()
		var setup := road_setup()
		setup.title = Lines.title("long_road")
		setup.crumbs = crumbs_for("long_road")
		boot.stack().push(setup))
	boot.stack().push(confirm)


## Give [param run] up from the tile: it ends where it stands, and the record says how far it got.
static func abandon_road(run: RoadRun) -> void:
	run.end("abandoned")
	if store != null:
		if not run.noted:
			run.noted = true
			for player in run.profiles.size():
				RoadRecord.note_finish(store.sheet_for(run.profiles[player]), run.road.config.grade,
					run.towns_reached, run.capital_won, run.renown)
		store.flush()
		var saves := road_saves()
		var found := saves.find(store)
		saves.clear(String(found[0]) if not found.is_empty() else store.seated(0).id)
	print("[menu] road %s given up" % run.road.code)
