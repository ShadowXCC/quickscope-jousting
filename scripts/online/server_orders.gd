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
##   "seats": [{"account": "7656...", "target": 0}, ...],   who sits where (Hitboxes target ids)
##   "fill_tier": "knight",              casual: the tier of the knight that takes a leaver's chair
##   "report_url": "https://.../matches/m-0001/result",
##   "ready_url": "https://.../servers/m-0001/ready",   told once the server listens (M25)
##   "port": 47910,
##   "join_sec": 90,      everybody in by then, or the match is void (a no-show)
##   "ready_sec": 30,     once everybody is seated, the first round rides this long after at most
##   "return_sec": 60,    a dropped rider's time to come back
##   "lifetime_sec": 5400,  the most a server may live; then it voids and quits
##   "linger_sec": 30     after the result, how long it waits for people to leave
## }
## [/codeblock]
##
## Defaults are the plan's (docs/DESIGN.md, settled at Start M24): 90 s to arrive, 30 s to ready,
## 60 s to come back, 90 minutes a joust.

const MODES := ["casual", "ranked"]
const DEFAULT_PORT := 47910

var match_id := ""
var mode := "casual"
var team := 1
## {account: String, target: int}, in the order given.
var seats: Array[Dictionary] = []
var fill_tier := "knight"
var report_url := ""
## Where the server says it is listening (M25): the service hands out its address only after that,
## since a client dials for 10 s and a container can be running long before Godot listens.
var ready_url := ""
var port := DEFAULT_PORT
var join_sec := 90.0
var ready_sec := 30.0
var return_sec := 60.0
var lifetime_sec := 5400.0
var linger_sec := 30.0
## The seed the first world is rolled from, or 0 for a random one. Harness only; the service
## leaves it out, because conditions are random everywhere.
var world_seed := 0
## Round wins that take the match, or 0 for the standard. Harness only.
var wins := 0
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
			if account == "" or not SeatTable.TARGETS.has(target) or taken.has(target) \
					or not SeatTable.is_offered(target, o.team):
				continue
			if o.seats.any(func(s: Dictionary) -> bool: return String(s.account) == account):
				continue
			taken[target] = true
			o.seats.append({"account": account, "target": target})
	if o.match_id == "":
		o.why = "the orders name no match"
	elif not MODES.has(o.mode):
		o.why = "unknown mode %s" % o.mode
	elif o.seats.is_empty():
		o.why = "the orders seat nobody"
	return o


func ok() -> bool:
	return why == ""


func is_ranked() -> bool:
	return mode == "ranked"


func has_account(account: String) -> bool:
	return target_of(account) >= 0


func target_of(account: String) -> int:
	for s: Dictionary in seats:
		if String(s.account) == account:
			return int(s.target)
	return -1


func accounts() -> PackedStringArray:
	var out := PackedStringArray()
	for s: Dictionary in seats:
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
	return "%s %s, %dv%d, %d seat(s), join %ds, ready %ds, return %ds, life %ds%s" % [
		match_id, mode, team, team, seats.size(), int(join_sec), int(ready_sec), int(return_sec),
		int(lifetime_sec), ", reports to %s" % report_url if report_url != "" else ", no report URL"]


static func _str(v: Variant, fallback: String) -> String:
	return v as String if v is String else fallback


static func _num(v: Variant, fallback: float) -> float:
	return float(v) if v is float or v is int else fallback
