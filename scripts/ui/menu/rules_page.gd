extends MenuPage
class_name RulesPage
## A page of match rules and a button to ride under them (M14, docs/UI_FLOW.md §4.3-§4.4):
## Training Yard › Custom, Same Couch's rules, and Host a Joust. The rows are the old lobby's,
## as spinners a pad can step, and they say what a choice means while there is still time to
## change it, as the lobby did.
##
## Which rows show is [member rows]; the page hands back a [MatchRules] (and the roster's
## devices, and the port) through [member on_go] and starts nothing itself.

## Row ids, in order: "team", "wins", "ammo", "rounds", "bots", "style" (M19), "fill", "range", "free_ammo",
## "landscape", "terrain" (M17), "weather", "time" (M18), "carrier" (M23), "port", "announce", "roster",
## "lan".
var rows := PackedStringArray()
var rules := MatchRules.new()
## The main action's label id in lines.json ("ride", "host_go").
var go_id := "ride"
## Called with this page when the main action is pressed.
var on_go := Callable()
## Team row wording: "couch" says where the pair sit.
var team_words := "online"
## Empty chairs filled with bots (the "fill" row).
var fill := false
var port := NetTransport.DEFAULT_PORT
## Whether a host announces its room on the LAN (the "announce" row, M15).
var announce := true
## What a host rides over (the "carrier" row, M23): "steam" or "enet". Steam's rows are the lobby's;
## the port and the addresses are LAN & IP's, and hide while Steam is picked.
var carrier := "steam"
var _lan_only: Array[Control] = []
var roster: DeviceRoster
## Seat these on the roster when it is built (a route coming back, --pads).
var roster_specs: Array = []

var _rounds_row: Control
var _port_field: LineEdit


func _build() -> void:
	for id in rows:
		match id:
			"team":
				var words := [[1, "1v1 — a couch duel"], [2, "2v2 — the pair on one horse"]] \
					if team_words == "couch" else [[1, "1v1 — the duel"], [2, "2v2 — a second on each horse"]]
				add_row(UiKit.spinner("Teams", words, rules.team_size, func(v: int) -> void:
					rules.team_size = v
					_tick()
					say("2v2: two riders a horse. Claim a chair on the line with 1-4." if v > 1 and team_words != "couch" else ""),
					"The duel, or a rider and a second on each horse"))
			"wins":
				var wins := [[1, "1"], [2, "2"], [3, "3"], [5, "5"], [7, "7"], [10, "10"], [99, "No end"]]
				if not wins.any(func(w: Array) -> bool: return w[0] == rules.rounds_to_win):
					wins.append([rules.rounds_to_win, str(rules.rounds_to_win)])
				add_row(UiKit.spinner("First to", wins, rules.rounds_to_win, func(v: int) -> void:
					rules.rounds_to_win = v
					_tick(), "Round wins that take the match"))
			"ammo":
				var modes := []
				for mode: int in [MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.AmmoMode.DRIP_CARRY,
						MatchRules.AmmoMode.DRIP_STRICT]:
					modes.append([mode, MatchRules.mode_name(mode)])
				add_row(UiKit.spinner("Ammo", modes, int(rules.ammo_mode), func(v: int) -> void:
					rules.ammo_mode = v as MatchRules.AmmoMode
					_tick()
					_dim_rounds(), "How rounds reach the chamber"))
			"rounds":
				var counts := []
				for n in range(1, MatchRules.ROUNDS_MAX + 1):
					counts.append([n, str(n)])
				_rounds_row = add_row(UiKit.spinner("Rounds a pass", counts, rules.rounds_per_pass,
					func(v: int) -> void:
						rules.rounds_per_pass = v
						_tick(), "Under the fixed rule only; the drips hand rounds out by distance"))
				_dim_rounds()
			"bots":
				var kinds := []
				for key: String in ["dummy", "mobile"] + Array(BotDifficulty.DUEL_KEYS):
					kinds.append([key, _bot_label(key)])
				add_row(UiKit.spinner("Empty chairs", kinds, rules.bot_key, func(v: String) -> void:
					rules.bot_key = v
					_tick()
					say("Empty chairs ride and never fire." if v in ["dummy", "mobile"] \
						else "Named knights of that tier shoot back."), "What rides a chair nobody is in"))
			"style":
				# How the knights in the empty chairs ride (M19): rolled per chair, or one style.
				add_row(UiKit.spinner("Knights ride", style_items(), rules.bot_style,
					func(v: String) -> void:
						rules.bot_style = v
						_tick(), "Each knight's style: rolled, or one for all"))
			"fill":
				add_row(UiKit.spinner("Fill with bots", [[false, "No — wait for riders"], [true, "Yes"]],
					fill, func(v: bool) -> void:
						fill = v
						_tick(), "Put a bot in every chair nobody takes"))
			"range":
				add_row(UiKit.check("Range dummies", rules.practice_range, func(on: bool) -> void:
					rules.practice_range = on
					say("Dummies stand off the rails at each pass range." if on else ""),
					"Standing dummies at each pass range"))
			"free_ammo":
				add_row(UiKit.check("Free ammo", rules.free_ammunition, func(on: bool) -> void:
					rules.free_ammunition = on
					say("The trigger never comes up empty. The supply rule is ignored." if on else ""),
					"The trigger never comes up empty"))
			"landscape":
				add_row(UiKit.spinner("Landscape", world_items(WorldPick.LANDSCAPES), rules.landscape,
					func(v: String) -> void:
						rules.landscape = v
						_tick(), "Where the lists stand: rolled each match, or pinned"))
			"terrain":
				add_row(UiKit.spinner("Terrain", world_items(WorldPick.TERRAINS), rules.terrain,
					func(v: String) -> void:
						rules.terrain = v
						_tick(), "The land around the field: rolled each match, or pinned"))
			"weather":
				add_row(UiKit.spinner("Weather", world_items(WorldPick.WEATHERS), rules.weather,
					func(v: String) -> void:
						rules.weather = v
						_tick(), "Rolled each match, or pinned. Looks and sounds only"))
			"time":
				add_row(UiKit.spinner("Time", world_items(WorldPick.TIMES), rules.time_of_day,
					func(v: String) -> void:
						rules.time_of_day = v
						_tick(), "Rolled each match, or pinned. Night is moonlit"))
			"carrier":
				_carrier_row()
			"port":
				var row := UiKit.text_field("Port", str(port), func(t: String) -> void:
					if t.is_valid_int():
						port = clampi(int(t), 1, 65535), 5, "The UDP port to listen on", Callable(), "47910")
				_port_field = UiKit.field_of(row)
				_port_field.set_meta(&"keys", "digits")
				add_row(row)
				_lan_only.append(row)
			"announce":
				add_row(UiKit.check("Show on the LAN", announce, func(on: bool) -> void:
					announce = on
					say("" if on else "Unlisted: share the address by hand."),
					"Let Join pages on this network list the room"))
			"roster":
				add_heading("On this machine")
				roster = DeviceRoster.new()
				add_row(roster)
				if not roster_specs.is_empty():
					roster.seat.call_deferred(roster_specs)
			"lan":
				_lan_only.append(add_heading("This machine on the LAN"))
				for line in lan_addresses():
					_lan_only.append(add_text(line, &"Strong"))
	_show_carrier()
	var labels := Lines.label(go_id)
	var go := UiKit.button(labels[0], func() -> void:
		if on_go.is_valid():
			on_go.call(self), labels[1])
	go.name = "Go"
	go.set_meta(&"big", true)
	add_action(go)


## Steam or LAN & IP (M23, decided at Start M23: the host picks one). Without Steam there is one
## choice, and the page says why.
func _carrier_row() -> void:
	var steam := SteamTransport.available()
	if not steam:
		carrier = "enet"
	var items: Array = [["enet", Lines.line("steam", "carrier_lan")]]
	if steam:
		items.push_front(["steam", Lines.line("steam", "carrier_steam")])
	var b := UiKit.spinner(Lines.line("steam", "carrier", "Over"), items, carrier, func(v: String) -> void:
		carrier = v
		_show_carrier()
		chain(false), Lines.line("steam", "carrier_help"))
	b.name = "Carrier"
	add_row(b)
	if not steam:
		var off := add_text(SteamLink.off_reason, &"Crumb")
		off.name = "SteamOff"


func _show_carrier() -> void:
	if not rows.has("carrier"):
		return
	for c in _lan_only:
		if is_instance_valid(c):
			c.visible = carrier != "steam"


## A world row's choices (M17): Random first, then each key by its short name.
static func world_items(keys: Array[StringName]) -> Array:
	var out := [[String(WorldPick.RANDOM), WorldPick.name_of(WorldPick.RANDOM)]]
	for key: StringName in keys:
		out.append([String(key), WorldPick.name_of(key)])
	return out


## This machine's LAN addresses, never an outside lookup (docs/UI_FLOW.md §4.3).
static func lan_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.contains(":") or address.begins_with("127.") or address.begins_with("169.254."):
			continue
		out.append(address)
	if out.is_empty():
		out.append(Lines.line("misc", "no_lan"))
	return out


func devices() -> Array:
	return roster.devices() if roster != null else [MenuMemory.menu_device]


func _dim_rounds() -> void:
	if _rounds_row != null:
		_rounds_row.modulate.a = 1.0 if rules.ammo_mode == MatchRules.AmmoMode.FIXED_PER_PASS else 0.45


func _tick() -> void:
	var s := stack()
	if s != null:
		s.sound.move()


static func _bot_label(key: String) -> String:
	match key:
		"dummy":
			return "Dummies — ride, nothing else"
		"mobile":
			return "Mobile — weave, no rifle"
	var words := Lines.label(key)
	return "%s — %s" % [words[0].capitalize(), words[1].to_lower()]


## The style row's choices (M19): Random, then the four.
static func style_items() -> Array:
	var items := [["random", "Random — rolled per knight"]]
	for style: int in BotStyle.PICKS:
		var key := BotStyle.name_of(style)
		items.append([key, "%s — %s" % [key.capitalize(), Lines.label(key)[1].to_lower()]])
	return items
