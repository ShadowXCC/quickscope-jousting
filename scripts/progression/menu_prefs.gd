extends RefCounted
class_name MenuPrefs
## What the menus remember for this machine between runs (M14, docs/UI_FLOW.md §4.3-§4.4): the
## addresses joined lately, the starred ones, the last Custom practice, the last tiers picked,
## and the port a host last listened on.
##
## [b]In the settings file, beside the settings[/b] ([LocalSettingsStore], "menu"), because it is
## the same kind of thing - this machine's, never sent, written atomically - and a second file
## would be a second atomic dance for a dozen lines of JSON. It is not a setting, so it has no
## tab and nothing resets it.

## How many recent addresses are kept, newest first.
const RECENT_MAX := 8
const FAVOURITES_MAX := 16
const NAME_MAX := 24

## {"address", "port"}, newest first.
var recent: Array[Dictionary] = []
## {"name", "address", "port"}, in the order they were starred.
var favourites: Array[Dictionary] = []
## The last Custom practice, as [method MatchRules.to_dict]; empty for none yet.
var custom_rules := {}
var duel_tier := "knight"
var spar_tier := "knight"
## The style row's last pick on each bot pick (M19): "random" or a [BotStyle] name.
var duel_style := "random"
var spar_style := "random"
var host_port := NetTransport.DEFAULT_PORT
var join_port := NetTransport.DEFAULT_PORT
## The rules a host's lobby room last rode, and a couch room's, as [method MatchRules.to_dict]:
## what the next room opens on (M15, decided at Start M15). Empty for none yet.
var room_rules := {}
var couch_rules := {}
## Whether an Open Field host announces itself on the LAN (M15, a toggle on the Host page).
var host_lan := true
## What an Open Field host rides over (M23, decided at Start M23: the host picks one): "steam", or
## "enet" for LAN & IP. Steam by default; a machine without it is offered LAN & IP only.
var host_carrier := "steam"
## The last tourney setup (M20, docs/UI_FLOW.md §4.11: "the last setup is remembered").
var tourney := {}
## The last Long Road setup (M21, docs/UI_FLOW.md §4.12), likewise.
var road := {}

## The standard rounds a pass before v0.20.2. Prefs written then have no "standard_rounds" beside
## them, and every saved 3 in them is read as 5 (decided at Start v0.20.2: once, on first launch).
## The marker is written from then on, so a 3 picked afterwards stays 3.
const OLD_STANDARD_ROUNDS := 3


## Put `address`:`port` at the head of the recent list.
func remember(address: String, port: int) -> void:
	address = address.strip_edges()
	if address == "":
		return
	recent = recent.filter(func(r: Dictionary) -> bool:
		return not (String(r.get("address", "")) == address and int(r.get("port", 0)) == port))
	recent.push_front({"address": address, "port": port})
	while recent.size() > RECENT_MAX:
		recent.pop_back()


func favourite_index(address: String, port: int) -> int:
	for i in favourites.size():
		if String(favourites[i].get("address", "")) == address and int(favourites[i].get("port", 0)) == port:
			return i
	return -1


## Star `address`:`port` as `name`, or rename it if it is already starred.
func star(name: String, address: String, port: int) -> void:
	address = address.strip_edges()
	if address == "":
		return
	name = name.strip_edges().left(NAME_MAX)
	if name == "":
		name = address
	var i := favourite_index(address, port)
	if i >= 0:
		favourites[i]["name"] = name
		return
	if favourites.size() >= FAVOURITES_MAX:
		favourites.pop_front()
	favourites.append({"name": name, "address": address, "port": port})


func unstar(address: String, port: int) -> void:
	var i := favourite_index(address, port)
	if i >= 0:
		favourites.remove_at(i)


## Custom starts in Clear at Noon (decided at v0.16.3), so night shots are practised on purpose:
## a page saved before M17, with no weather or time in it, rides in fair weather too.
func custom() -> MatchRules:
	if custom_rules.is_empty():
		return with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight").in_fair_weather())
	var rules := with_knights(MatchRules.from_dict(custom_rules))
	if not custom_rules.has("weather"):
		rules.weather = "clear"
	if not custom_rules.has("time"):
		rules.time_of_day = "noon"
	return rules


## The rules a new room opens on: the last ones it rode, else the standard duel.
func room() -> MatchRules:
	return _rules_or_standard(room_rules)


func couch() -> MatchRules:
	return _rules_or_standard(couch_rules)


static func _rules_or_standard(d: Dictionary) -> MatchRules:
	if d.is_empty():
		return with_knights(MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, 3, 1, "knight"))
	var rules := MatchRules.from_dict(d)
	rules.chair_bots.clear()
	return with_knights(rules)


## A bot in a menu's match is always a named knight (M19, docs/UI_FLOW.md §4.2-§4.9): rules a page
## saved before M19, with no style, draw knights with their styles rolled.
## The tourney setup page's rows, as last ridden, or the defaults.
func tourney_config() -> TourneyConfig:
	return TourneyConfig.from_dict(tourney) if not tourney.is_empty() else TourneyConfig.new()


## The Long Road setup page's rows, as last ridden, or the defaults (M21).
func road_config() -> RoadConfig:
	return RoadConfig.from_dict(road) if not road.is_empty() else RoadConfig.new()


static func with_knights(rules: MatchRules) -> MatchRules:
	if rules.bot_style == "":
		rules.bot_style = "random"
	return rules


func to_dict() -> Dictionary:
	return {"recent": recent, "favourites": favourites, "custom_rules": custom_rules,
		"duel_tier": duel_tier, "spar_tier": spar_tier, "duel_style": duel_style,
		"spar_style": spar_style, "host_port": host_port, "join_port": join_port,
		"room_rules": room_rules, "couch_rules": couch_rules, "host_lan": host_lan,
		"host_carrier": host_carrier, "standard_rounds": MatchRules.STANDARD_ROUNDS}.merged(
			{"tourney": tourney} if not tourney.is_empty() else {}).merged(
			{"road": road} if not road.is_empty() else {})


## Anything malformed is dropped rather than trusted: an address list is something a person
## might edit by hand.
static func from_dict(d: Dictionary) -> MenuPrefs:
	var out := MenuPrefs.new()
	for entry: Variant in d.get("recent", []) if d.get("recent") is Array else []:
		if entry is Dictionary and String((entry as Dictionary).get("address", "")) != "":
			out.recent.append({"address": String(entry["address"]), "port": _port(entry)})
	for entry: Variant in d.get("favourites", []) if d.get("favourites") is Array else []:
		if entry is Dictionary and String((entry as Dictionary).get("address", "")) != "":
			out.favourites.append({"name": String(entry.get("name", entry["address"])).left(NAME_MAX),
				"address": String(entry["address"]), "port": _port(entry)})
	out.recent = out.recent.slice(0, RECENT_MAX)
	var moves := not d.has("standard_rounds")
	if d.get("custom_rules") is Dictionary:
		out.custom_rules = _moved(d["custom_rules"], moves)
	for field: String in ["room_rules", "couch_rules"]:
		if d.get(field) is Dictionary:
			out.set(field, _moved(d[field], moves))
	if d.get("host_lan") is bool:
		out.host_lan = d["host_lan"]
	if d.get("host_carrier") in ["steam", "enet"]:
		out.host_carrier = d["host_carrier"]
	if d.get("tourney") is Dictionary:
		out.tourney = TourneyConfig.from_dict(_moved(d["tourney"], moves)).to_dict()
	if d.get("road") is Dictionary:
		out.road = RoadConfig.from_dict(d["road"] as Dictionary).to_dict()
	for field: String in ["duel_tier", "spar_tier"]:
		var tier := String(d.get(field, "knight"))
		out.set(field, tier if BotDifficulty.DUEL_KEYS.has(tier) else "knight")
	for field: String in ["duel_style", "spar_style"]:
		var style := String(d.get(field, "random"))
		out.set(field, style if style == "random" or BotStyle.PICKS.has(BotStyle.from_name(style)) \
			else "random")
	out.host_port = _port({"port": d.get("host_port", NetTransport.DEFAULT_PORT)})
	out.join_port = _port({"port": d.get("join_port", NetTransport.DEFAULT_PORT)})
	return out


## [param rules] (a [method MatchRules.to_dict] or a [method TourneyConfig.to_dict]) with a saved 3
## a pass read as the standard, when [param moves]: written before v0.20.2, when 3 was the standard.
static func _moved(rules: Dictionary, moves: bool) -> Dictionary:
	var rounds: Variant = rules.get("rounds")
	if not moves or not (rounds is int or rounds is float) or int(rounds) != OLD_STANDARD_ROUNDS:
		return rules
	var out := rules.duplicate()
	out["rounds"] = MatchRules.STANDARD_ROUNDS
	return out


static func _port(entry: Dictionary) -> int:
	var p: Variant = entry.get("port", NetTransport.DEFAULT_PORT)
	if p is float or p is int:
		return clampi(int(p), 1, 65535)
	return NetTransport.DEFAULT_PORT
