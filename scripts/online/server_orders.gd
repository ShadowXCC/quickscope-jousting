extends RefCounted
class_name ServerOrders
## What a dedicated server is told when it starts (M24): which match, who may sit where, where to
## send the result, and how long everything may take.
##
## [b]Where they come from.[/b] On Azure (M25) the service creates a Container Instances group per
## match and writes these into its environment: [code]QSJ_ORDERS[/code] holds the JSON below, and
## the two secrets ride as secure variables of their own, [code]QSJ_TICKET_KEY[/code] and
## [code]QSJ_REPORT_KEY[/code] (base64url), so they never sit in a file or a log. On this machine
## [code]--orders=PATH[/code] reads the same JSON from a file, which may carry the two keys as
## [code]ticket_key[/code] and [code]report_key[/code] for a local run; the environment wins.
##
## [codeblock]
## {
##   "match": "m-0001",                 the match id, in every ticket and the report
##   "mode": "casual" | "ranked",
##   "team": 1,                          riders a side
##   "seats": [{"account": "7656...", "target": 0, "tier": "squire"}, ...],   who sits where
##                                       (Hitboxes target ids); the tier (M26) is the knight who
##                                       takes that chair in casual if its player never comes back
##   "fill_tier": "knight",              casual: the tier for a seat that names none
##   "report_url": "https://.../matches/m-0001/result",
##   "ready_url": "https://.../servers/m-0001/ready",   told once the server listens (M25)
##   "port": 47910,
##   "join_sec": 90,      everybody in by then, or the match is void (a no-show)
##   "ready_sec": 30,     once everybody is seated, the first round rides this long after at most
##   "return_sec": 60,    a dropped rider's time to come back
##   "lifetime_sec": 5400,  the most a server may live; then it voids and quits
##   "linger_sec": 30,    after the result, how long it waits for people to leave
##   "rematch_url": "https://.../servers/m-0001/rematch",   casual (M26): where both pressing
##                        REMATCH asks for the next match on this server; absent, no rematch
##   "wins": 3            round wins that take the match: 3 casual, 5 ranked (M26)
##   "knights": [{"target": 3, "tier": "squire"}]   a 2v2's knight seconds (M28): chairs no person
##                        sits in, ridden for the whole match by a knight of that tier
##   (a seat's "slot": 1 and "name": "Bo" (M28) is a couch pair's second player: the same account's
##    second chair, on the same ticket, under that player's own name)
##   "entrants": [{"account": "7656...", "name": "Ann", "tier": "knight"}, ...]   a Grand Tourney's
##                        people (M27), in the service's order: each is player i of the draw. Its
##                        "seats" are empty - the bracket seats each match. In a 2v2 (M28) each
##                        also names its "team" (index), "seat" (primary or second) and a couch
##                        pair's "guest"
##   "tourney": {"config": {TourneyConfig.to_dict}, "seed": 1234}   the Grand Tourney's draw (M27)
## }
## [/codeblock]
##
## Defaults are the plan's (docs/DESIGN.md, settled at Start M24): 90 s to arrive, 30 s to ready,
## 60 s to come back, 90 minutes a joust.

const MODES := ["casual", "ranked", "grand"]
const DEFAULT_PORT := 47910

var match_id := ""
var mode := "casual"
var team := 1
## {account: String, target: int, tier: String, slot: int, name: String}, in the order given. A
## couch pair's account (M28) has two: slot 0 and slot 1, side by side.
var seats: Array[Dictionary] = []
## A 2v2's knight seconds (M28): {target: int, tier: String}.
var knights: Array[Dictionary] = []
var fill_tier := "knight"
var report_url := ""
## Where the server says it is listening (M25): the service hands out its address only after that,
## since a client dials for 10 s and a container can be running long before Godot listens.
var ready_url := ""
## Casual's rematch (M26): a signed POST here asks the service for the next match on this server.
var rematch_url := ""
var port := DEFAULT_PORT
var join_sec := 90.0
var ready_sec := 30.0
var return_sec := 60.0
var lifetime_sec := 5400.0
var linger_sec := 30.0
## The seed the first world is rolled from, or 0 for a random one. Harness only; the service
## leaves it out, because conditions are random everywhere.
var world_seed := 0
## Round wins that take the match, or 0 for the standard: the service sends 3 casual, 5 ranked (M26).
var wins := 0
## A Grand Tourney's people (M27): {account, name, tier}, in the draw's order.
var entrants: Array[Dictionary] = []
## A Grand Tourney's rules and seed (M27): what every client drew the same bracket from.
var grand_config: TourneyConfig
var grand_seed := 0
var ticket_key := PackedByteArray()
var report_key := PackedByteArray()
## Why these orders cannot be ridden, or empty.
var why := ""


## The orders this process was started with: the environment, else [param path].
static func load_from(path: String) -> ServerOrders:
	var text := OS.get_environment("QSJ_ORDERS")
	if text.strip_edges().is_empty() and path != "":
		text = FileAccess.get_file_as_string(path)
		if text.is_empty():
			var none := ServerOrders.new()
			none.why = "no orders at %s" % path
			return none
	var parsed: Variant = JSON.parse_string(text) if text.strip_edges() != "" else null
	var orders := from_dict(parsed as Dictionary if parsed is Dictionary else {})
	if parsed is not Dictionary:
		orders.why = "no orders: set QSJ_ORDERS or pass --orders=PATH"
	var env_ticket := OS.get_environment("QSJ_TICKET_KEY")
	if env_ticket != "":
		orders.ticket_key = JoinTicket.key_from(env_ticket)
	var env_report := OS.get_environment("QSJ_REPORT_KEY")
	if env_report != "":
		orders.report_key = JoinTicket.key_from(env_report)
	if orders.why == "" and orders.ticket_key.size() < 16:
		orders.why = "no ticket key (QSJ_TICKET_KEY)"
	return orders


## Orders from their JSON. Nothing is trusted: a field of the wrong shape is its default, and
## [member why] says what makes the whole unusable.
static func from_dict(d: Dictionary) -> ServerOrders:
	var o := ServerOrders.new()
	o.match_id = _str(d.get("match"), "")
	o.mode = _str(d.get("mode"), "casual")
	o.team = clampi(int(_num(d.get("team"), 1)), 1, Hitboxes.SEATS_PER_MOUNT)
	o.fill_tier = _str(d.get("fill_tier"), "knight")
	if not BotDifficulty.KEYS.has(o.fill_tier) or not MatchRules.is_duel_tier(o.fill_tier):
		o.fill_tier = "knight"
	o.report_url = _str(d.get("report_url"), "")
	o.ready_url = _str(d.get("ready_url"), "")
	o.rematch_url = _str(d.get("rematch_url"), "")
	o.port = clampi(int(_num(d.get("port"), DEFAULT_PORT)), 1, 65535)
	o.join_sec = clampf(_num(d.get("join_sec"), o.join_sec), 1.0, 3600.0)
	o.ready_sec = clampf(_num(d.get("ready_sec"), o.ready_sec), 0.0, 600.0)
	o.return_sec = clampf(_num(d.get("return_sec"), o.return_sec), 1.0, 600.0)
	o.lifetime_sec = clampf(_num(d.get("lifetime_sec"), o.lifetime_sec), 10.0, 6.0 * 3600.0)
	o.linger_sec = clampf(_num(d.get("linger_sec"), o.linger_sec), 0.0, 600.0)
	o.world_seed = int(_num(d.get("world_seed"), 0))
	o.wins = clampi(int(_num(d.get("wins"), 0)), 0, 9)
	o.ticket_key = JoinTicket.key_from(_str(d.get("ticket_key"), ""))
	o.report_key = JoinTicket.key_from(_str(d.get("report_key"), ""))
	var taken := {}
	var wire: Variant = d.get("seats", [])
	if wire is Array:
		for entry: Variant in wire:
			if entry is not Dictionary:
				continue
			var account := _str((entry as Dictionary).get("account"), "")
			var target := int(_num((entry as Dictionary).get("target"), -1))
			var slot := clampi(int(_num((entry as Dictionary).get("slot"), 0)), 0, 1)
			if account == "" or not SeatTable.TARGETS.has(target) or taken.has(target) \
					or not SeatTable.is_offered(target, o.team):
				continue
			# An account sits once - or twice side by side, slot 0 and 1, as a couch pair (M28).
			var mine := o.seats.filter(func(s: Dictionary) -> bool: return String(s.account) == account)
			if not mine.is_empty() and (slot == 0 or mine.size() > 1 or int(mine[0].slot) == slot
					or Hitboxes.lane_of_target(int(mine[0].target)) != Hitboxes.lane_of_target(target)):
				continue
			if mine.is_empty() and slot != 0:
				continue
			taken[target] = true
			# The stand-in's tier for this chair (M26): the player's ranked tier, from the service.
			var tier := _str((entry as Dictionary).get("tier"), o.fill_tier)
			if not BotDifficulty.KEYS.has(tier) or not MatchRules.is_duel_tier(tier):
				tier = o.fill_tier
			o.seats.append({"account": account, "target": target, "tier": tier, "slot": slot,
				"name": Room.clean_name(_str((entry as Dictionary).get("name"), "")) if slot == 1 else ""})
	# A 2v2's knight seconds (M28): chairs nobody's, each with its tier.
	var bots: Variant = d.get("knights", [])
	if bots is Array:
		for entry: Variant in bots:
			if entry is not Dictionary:
				continue
			var target := int(_num((entry as Dictionary).get("target"), -1))
			if not SeatTable.TARGETS.has(target) or taken.has(target) or not SeatTable.is_offered(target, o.team):
				continue
			taken[target] = true
			var tier := _str((entry as Dictionary).get("tier"), o.fill_tier)
			o.knights.append({"target": target,
				"tier": tier if BotDifficulty.KEYS.has(tier) and MatchRules.is_duel_tier(tier) else o.fill_tier})
	# A Grand Tourney (M27): its people and its draw, and no seats.
	var people: Variant = d.get("entrants", [])
	if people is Array:
		# A 2v2's entrants are teams (M28): up to two people each.
		for entry: Variant in (people as Array).slice(0, TourneyConfig.GRAND_SIZE * o.team):
			if entry is not Dictionary:
				continue
			var account := _str((entry as Dictionary).get("account"), "")
			if account == "" or o.entrants.any(func(e: Dictionary) -> bool: return String(e.account) == account):
				continue
			var tier := _str((entry as Dictionary).get("tier"), o.fill_tier)
			var person := {"account": account, "name": _str((entry as Dictionary).get("name"), ""),
				"tier": tier if MatchRules.is_duel_tier(tier) else o.fill_tier}
			if o.team == 2:
				person["team"] = clampi(int(_num((entry as Dictionary).get("team"), o.entrants.size())), 0, TourneyConfig.GRAND_SIZE - 1)
				person["seat"] = "second" if _str((entry as Dictionary).get("seat"), "") == "second" else "primary"
				# Only a name: Room.clean_name makes "" into "Rider", which would draw a couch pair.
				var guest := _str((entry as Dictionary).get("guest"), "").strip_edges()
				person["guest"] = Room.clean_name(guest) if guest != "" else ""
			o.entrants.append(person)
	var draw: Variant = d.get("tourney", null)
	if draw is Dictionary:
		var c: Variant = (draw as Dictionary).get("config", {})
		o.grand_config = TourneyConfig.from_dict(c as Dictionary if c is Dictionary else {})
		o.grand_seed = int(_num((draw as Dictionary).get("seed"), 0))
	if o.match_id == "":
		o.why = "the orders name no match"
	elif not MODES.has(o.mode):
		o.why = "unknown mode %s" % o.mode
	elif o.is_grand() and o.entrants.is_empty():
		o.why = "the tourney has nobody in it"
	elif o.is_grand() and o.grand_config == null:
		o.why = "the tourney has no draw"
	elif not o.is_grand() and o.seats.is_empty():
		o.why = "the orders seat nobody"
	return o


func is_grand() -> bool:
	return mode == "grand"


func ok() -> bool:
	return why == ""


func is_ranked() -> bool:
	return mode == "ranked"


func has_account(account: String) -> bool:
	if is_grand():
		return entrants.any(func(e: Dictionary) -> bool: return String(e.account) == account)
	return target_of(account) >= 0


## [param account]'s chair: its first, for a couch pair (M28).
func target_of(account: String) -> int:
	for s: Dictionary in seats:
		if String(s.account) == account:
			return int(s.target)
	return -1


## Every chair [param account] sits in, by slot: one, or a couch pair's two (M28).
func targets_of(account: String) -> Array[int]:
	var out: Array[int] = []
	for s: Dictionary in seats:
		if String(s.account) == account:
			out.append(int(s.target))
	return out


## A couch pair's second player's name (M28), or "".
func guest_of(account: String) -> String:
	for s: Dictionary in seats:
		if String(s.account) == account and int(s.get("slot", 0)) == 1:
			return String(s.get("name", ""))
	return ""


## The tier of the knight who rides [param account]'s chair if they never come back (M26).
func tier_of(account: String) -> String:
	for s: Dictionary in seats:
		if String(s.account) == account:
			return String(s.get("tier", fill_tier))
	return fill_tier


## Each account once, in the order given: a couch pair's two chairs are one account (M28).
func accounts() -> PackedStringArray:
	var out := PackedStringArray()
	for s: Dictionary in (entrants if is_grand() else seats):
		if not out.has(String(s.account)):
			out.append(String(s.account))
	return out


## The match's rules: the standard joust at this team size, conditions rolled at random.
func rules() -> MatchRules:
	var r := MatchRules.new()
	r.team_size = team
	if wins > 0:
		r.rounds_to_win = wins
	r.bot_key = fill_tier
	# Named knights: a casual leaver's chair is taken by one of the 128, never a plain tier bot.
	r.bot_style = "random"
	return r


## For the log: never the keys.
func describe() -> String:
	return "%s %s, %dv%d, %d %s%s, join %ds, ready %ds, return %ds, life %ds%s" % [
		match_id, mode, team, team, entrants.size() if is_grand() else seats.size(),
		"entrant(s)" if is_grand() else "seat(s)", ", %d knight(s)" % knights.size() if not knights.is_empty() else "",
		int(join_sec), int(ready_sec), int(return_sec),
		int(lifetime_sec), ", reports to %s" % report_url if report_url != "" else ", no report URL"]


static func _str(v: Variant, fallback: String) -> String:
	return v as String if v is String else fallback


static func _num(v: Variant, fallback: float) -> float:
	return float(v) if v is float or v is int else fallback
