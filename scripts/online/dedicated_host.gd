extends Node
class_name DedicatedHost
## A dedicated server's director (M24, docs/DESIGN.md "Online play"): one match, nobody in a chair,
## run by its [ServerOrders].
##
## [b]What it decides, and the rule for each (settled at planning and at Start M24):[/b]
## [br]- [b]Who sits down.[/b] A join ticket ([JoinTicket]) signed with this match's key, for this
##   match, for an account in the orders, on this build. Fresh to sit, good to return: a ticket must
##   be unexpired to take a chair the first time, and once it has seated its account, the same
##   ticket brings that account back while the server lives. A forged ticket gets no chair.
## [br]- [b]Nobody arrives.[/b] Everyone has [member ServerOrders.join_sec] (90 s) to arrive, or the
##   match is void and the report names who never came, so the queue can cool them down (M26).
## [br]- [b]The start.[/b] Players ready up as in every mode; [member ServerOrders.ready_sec] (30 s)
##   after everyone is seated, anyone still unready rides anyway.
## [br]- [b]A player drops.[/b] Their rider rides on, neutral, and can still be hit
##   ([constant MatchSim.ABSENT_PEER_ID]). They have [member ServerOrders.return_sec] (60 s) to come
##   back to the same chair. After that, ranked is a forfeit and a loss; casual puts a knight of the
##   orders' tier in the chair so the other player can finish - and the knight makes way if they do
##   come back.
## [br]- [b]The end.[/b] The result is POSTed, signed ([MatchReport]), and the server lingers
##   ([member ServerOrders.linger_sec]) for people to leave, then quits.
## [br]- [b]A casual rematch (M26).[/b] Inside that linger, both people pressing REMATCH asks the
##   service for the next match on this server (a signed note to the orders' rematch URL); once it
##   answers, the room rides again with the same pair, and that match is reported as its own.
##   Ranked never rematches (decided at planning), so ratings cannot be farmed.
## [br]- [b]Every server has a maximum lifetime[/b] ([member ServerOrders.lifetime_sec]): past it,
##   the match is void and the server quits, whatever is happening.
##
## The server dying is the one void it cannot report: the service sees a server that ended without
## a result (M25), and each client says "Server lost. Match void." once it gives up dialling.

## Seconds a report may take before the server quits without it: its eight tries (M25), with room.
const REPORT_GRACE_SEC := 150.0

## The orders [Boot] read for this process, for the arena to hand over when it comes up.
static var pending_orders: ServerOrders = null

var orders: ServerOrders
var sim: MatchSim
var room: Room
var report: MatchReport
## The note that tells the service this server listens (M25).
var ready_note: MatchReport
var build := ""

## Accounts that have sat down at least once.
var arrived := {}
## account -> seat token, and back.
var _token_of := {}
var _account_of := {}
## Ticket nonce -> the account it seated: the return rule.
var _used := {}
## Absent chairs: target -> the tick they went.
var _away := {}
## Accounts whose time ran out (ranked: forfeit; casual: a knight rode for them).
var left: Array[String] = []
var stood_in := {}
## The match is decided - complete, forfeit or void - and the report is on its way.
var ended := false
var reason := ""
var cause := ""
var tickets_refused := 0
## The service's match riding now (M26): the orders' for the first, then each rematch's.
var current_match := ""
var leg := 1
## A rematch asked of the service and not yet answered: the linger waits for it.
var _rematching := false
var rematch_note: MatchReport
## Shots that struck a rider while their player was away (M24: "can still be hit"), for the checks.
var absent_hits := 0
var _start_msec := 0
var _all_in_msec := -1
var _ended_msec := -1
var _quitting := false


func _ready() -> void:
	name = "DedicatedHost"


## Wire the server up. Called once the session is listening and before anybody can sit down.
func setup(p_sim: MatchSim, p_room: Room, p_orders: ServerOrders) -> void:
	sim = p_sim
	room = p_room
	orders = p_orders
	build = String(ProjectSettings.get_setting("application/config/version", ""))
	_start_msec = Time.get_ticks_msec()
	sim.matchmade = true
	sim.ticket_gate = _gate
	sim.rider_absent.connect(_on_absent)
	sim.rider_returned.connect(_on_returned)
	sim.peer_replaced.connect(func(old: int) -> void:
		room.refuse(old, Lines.line("online", "elsewhere", "Signed in elsewhere.")))
	room.results_ready.connect(_on_results)
	room.rematch_voted.connect(_on_rematch_voted)
	sim.shot_resolved.connect(_on_shot)
	room.mode = orders.mode
	current_match = orders.match_id
	room.service_match = current_match
	report = MatchReport.new()
	report.name = "MatchReport"
	report.url = orders.report_url
	report.key = orders.report_key
	report.match_id = orders.match_id
	add_child(report)
	var table := {}
	for account in orders.accounts():
		var token := JoinTicket.seat_token(orders.match_id, account)
		_token_of[account] = token
		_account_of[token] = account
		# A couch pair's two chairs (M28), slot by slot, on one ticket; its second under its own name.
		table[token] = orders.targets_of(account)
		if orders.guest_of(account) != "":
			room.verified_guests[token] = orders.guest_of(account)
	sim.seat_people(table)
	# A 2v2's knight seconds (M28): a knight of each one's tier, for the whole match.
	for k: Dictionary in orders.knights:
		if not sim.seat_bot(int(k.target), String(k.tier)):
			print("[dedicated] no knight could take lane %s %s" % [RailsPath.lane_name(Hitboxes.lane_of_target(int(k.target))),
				Hitboxes.seat_name(Hitboxes.seat_of_target(int(k.target)))])
	print("[dedicated] up: %s, build %s" % [orders.describe(), build])
	print("[dedicated] seats: %s" % sim.seats.describe())
	_say_ready()


## Tell the service this server listens, so it can hand out the address (M25). Signed like the report.
func _say_ready() -> void:
	ready_note = MatchReport.new()
	ready_note.name = "ReadyNote"
	ready_note.tag = "ready"
	ready_note.url = orders.ready_url
	ready_note.key = orders.report_key
	ready_note.match_id = orders.match_id
	add_child(ready_note)
	if orders.ready_url == "":
		return
	ready_note.send({"match": orders.match_id, "build": build, "port": orders.port,
		"sent_at": int(Time.get_unix_time_from_system())})


# --- Tickets ---

## The ticket gate [MatchSim] asks: the seat token for [param ticket], or "" with the peer turned
## away.
func _gate(ticket: String, peer: int) -> String:
	var now := int(Time.get_unix_time_from_system())
	var read := JoinTicket.read(ticket, orders.ticket_key, now)
	var c: Dictionary = read.claims
	var why := ""
	var line := Lines.line("online", "ticket_refused", "Ticket refused.")
	if not bool(read.ok) and not bool(read.expired):
		why = String(read.why)
	elif String(c.mid) != orders.match_id or not orders.has_account(String(c.sub)):
		why = "for %s, not this match" % ("another match" if String(c.mid) != orders.match_id else "an account not in it")
		line = Lines.line("online", "wrong_server", "Wrong server.")
	elif String(c.bld) != build:
		why = "build %s; this server is %s" % [c.bld, build]
		line = Lines.line("online", "update_game", "Update the game.")
	elif bool(read.expired) and String(_used.get(String(c.jti), "")) != String(c.sub):
		why = "expired, and never seated anybody"
		line = Lines.line("online", "ticket_expired", "Ticket expired.")
	if why != "":
		tickets_refused += 1
		print("[dedicated] ticket refused from peer %d: %s" % [peer, why])
		room.refuse(peer, line)
		return ""
	var account := String(c.sub)
	_used[String(c.jti)] = account
	var token := String(_token_of[account])
	var persona := String(c.get("name", "")) if c.get("name", "") is String else ""
	if persona != "":
		room.verified_names[token] = persona
	print("[dedicated] %s %s on a %s ticket (peer %d)" % [account,
		"is back" if arrived.has(account) else "arrives",
		"returning" if bool(read.expired) else "fresh", peer])
	arrived[account] = true
	return token


# --- The clock ---

func _process(_delta: float) -> void:
	if orders == null:
		return
	var now := Time.get_ticks_msec()
	var age := (now - _start_msec) / 1000.0
	if age > orders.lifetime_sec and not ended:
		_void("lifetime", Lines.line("online", "lifetime", "Server time limit. Match void."))
	# The cap is hard: the report and the goodbyes get a grace, and then the server goes regardless.
	if age > orders.lifetime_sec + REPORT_GRACE_SEC:
		_quit("lifetime reached")
		return
	if ended:
		_linger(now)
		return
	# By account: a couch pair (M28) is one account in two seats, and arrives once.
	if arrived.size() < orders.accounts().size():
		if age > orders.join_sec:
			var missing := PackedStringArray()
			for account in orders.accounts():
				if not arrived.has(account):
					missing.append(account)
			print("[dedicated] no-show: %s" % ", ".join(missing))
			_void("no_show", Lines.line("online", "no_show", "A rider didn't arrive. Match void."), missing)
		return
	if _all_in_msec < 0:
		_all_in_msec = now
		print("[dedicated] everyone is in after %.1f s" % age)
	# The ready cap: whoever is still unready rides anyway.
	if (now - _all_in_msec) / 1000.0 >= orders.ready_sec and room.phase == Room.Phase.OPEN and not room.concluded:
		if not _everyone_ready():
			print("[dedicated] the ready cap: riding anyway")
			sim.ready_everyone()
	var ticks := roundi(orders.return_sec * NetworkTime.tickrate)
	for target: int in _away.keys():
		if NetworkTime.tick - int(_away[target]) >= ticks:
			_expire(target)
			if ended:
				return


func _everyone_ready() -> bool:
	for target: int in SeatTable.TARGETS:
		if not sim.seats.is_free(target) and not sim.is_ready(target):
			return false
	return true


# --- Away and back ---

func _on_absent(target: int, token: String) -> void:
	if ended:
		# Gone after the result: no rematch without them (M26).
		room.set_rematch_open(false)
		return
	_away[target] = NetworkTime.tick
	var who := room.name_of(target)
	print("[dedicated] %s dropped; %d s to return" % [_account_of.get(token, token), int(orders.return_sec)])
	room.say_as_room(Lines.line("online", "dropped", "%s dropped. %d s to return.") % [who, int(orders.return_sec)])


func _on_returned(target: int, token: String) -> void:
	_away.erase(target)
	var account := String(_account_of.get(token, token))
	# Back in time to ride it out: whatever a knight rode for them stays in the report, but they did
	# not leave the match.
	left.erase(account)
	if ended:
		return
	print("[dedicated] %s is back in the saddle" % account)
	room.say_as_room(Lines.line("online", "back", "%s is back.") % room.name_of(target))


## A shot landed. Noted when it struck a rider whose player is away: the proof they can still be hit.
func _on_shot(shot: Dictionary) -> void:
	var zone := int(shot.get("zone", Hitboxes.ZONE_NONE))
	# A dummy is an index, -1 for none: bool(-1) is true, which hid every hit at first.
	if zone in [Hitboxes.ZONE_NONE, Hitboxes.ZONE_WORLD] or int(shot.get("dummy", -1)) >= 0:
		return
	var target := Hitboxes.target_id(int(shot.get("target", -1)), int(shot.get("seat", 0)))
	if sim.seats.peer_of(target) != MatchSim.ABSENT_PEER_ID:
		return
	absent_hits += 1
	print("[dedicated] the absent rider in lane %s %s is hit: %s" % [
		RailsPath.lane_name(Hitboxes.lane_of_target(target)), Hitboxes.seat_name(Hitboxes.seat_of_target(target)),
		Hitboxes.ZONE_NAMES.get(zone, str(zone))])


## [param target]'s rider has been gone longer than the server holds a chair.
func _expire(target: int) -> void:
	_away.erase(target)
	var token := sim.seats.token_of(target)
	var account := String(_account_of.get(token, token))
	var who := room.name_of(target)
	if not left.has(account):
		left.append(account)
	var lane := Hitboxes.lane_of_target(target)
	if orders.is_ranked():
		if _lane_has_people(lane, target):
			# A partner still riding (M28's 2v2): the side rides a rider short.
			print("[dedicated] %s is out; lane %s rides short" % [account, RailsPath.lane_name(lane)])
			room.say_as_room(Lines.line("online", "out", "%s is out.") % who)
			sim.drop_absent(target)
			return
		print("[dedicated] %s forfeits" % account)
		# The score as ridden, not the one the forfeit writes to end the match: "0 — 0, Odo forfeits."
		# rather than a 3 — 0 nobody rode (found by a picture).
		room.outcome = {"reason": "forfeit", "note": Lines.line("online", "forfeits", "%s forfeits.") % who,
			"score": [int(sim.round_wins[RailsPath.LANE_A]), int(sim.round_wins[RailsPath.LANE_B])]}
		room.say_as_room(room.outcome.note)
		# Already decided is fine: its own results are on their way.
		sim.forfeit(lane)
		return
	# Casual: a knight takes the chair so the other player can finish - at the leaver's ranked tier,
	# Knight for the unranked (M26, from the orders).
	var key := _draw_knight(orders.tier_of(account))
	if key == "" or not sim.stand_in(target, key):
		print("[dedicated] no knight could ride for %s" % account)
		return
	stood_in[account] = key
	print("[dedicated] %s rides for %s" % [key, account])
	room.say_as_room(Lines.line("online", "knight_rides", "A knight rides for %s.") % who)
	if not _anyone_left():
		print("[dedicated] nobody is left to ride against")
		_void("nobody_left", Lines.line("online", "void", "Match void."))


## Whether [param lane] has anybody riding it besides [param except]: a person, or a knight.
func _lane_has_people(lane: int, except: int) -> bool:
	for seat: int in Hitboxes.SEATS:
		var target := Hitboxes.target_id(lane, seat)
		if target != except and sim.seats.peer_of(target) > 0:
			return true
	return false


## Whether any person is still in the match, here or on their way back.
func _anyone_left() -> bool:
	for target: int in SeatTable.TARGETS:
		var peer := sim.seats.peer_of(target)
		if peer > 0 or peer == MatchSim.ABSENT_PEER_ID:
			return true
	return false


## A random knight of [param tier_key], not one already riding.
func _draw_knight(tier_key: String) -> String:
	if not BotDifficulty.KEYS.has(tier_key):
		tier_key = orders.fill_tier
	var tier: int = (BotDifficulty.KEYS[tier_key] as Array)[1]
	var riding: Array = sim.rules.chair_bots.values()
	var k := Roster.draw(tier, -1, null, Callable(), riding)
	return k.id if k != null else tier_key


# --- The end ---

## The server's own results, after the room concluded the match.
func _on_results(data: Dictionary) -> void:
	if ended:
		return
	ended = true
	reason = String(data.get("reason", "complete"))
	_ended_msec = Time.get_ticks_msec()
	report.send(_report_for(data))
	# Casual's REMATCH (M26): offered while both people are still here and nobody rode for anyone.
	if not orders.is_ranked() and orders.rematch_url != "" and stood_in.is_empty() and left.is_empty():
		room.set_rematch_open(true)
	print("[dedicated] result: %s" % JSON.stringify(_report_for(data).players))


# --- Casual's rematch (M26) ---

## Somebody pressed REMATCH. Once every person in the orders has, and is here, ask the service.
func _on_rematch_voted() -> void:
	if _rematching or not ended or reason == "void" or not room.rematch_open:
		return
	for account in orders.accounts():
		var token := String(_token_of[account])
		var target := orders.target_of(account)
		if not room.rematch_votes.has(token) or sim.seats.peer_of(target) <= 0:
			return
	_rematching = true
	print("[dedicated] both pressed REMATCH; asking for leg %d" % (leg + 1))
	if rematch_note != null:
		rematch_note.queue_free()
	rematch_note = MatchReport.new()
	rematch_note.name = "RematchNote"
	rematch_note.tag = "rematch"
	rematch_note.tries = 3
	rematch_note.url = orders.rematch_url
	rematch_note.key = orders.report_key
	rematch_note.match_id = orders.match_id
	add_child(rematch_note)
	rematch_note.finished.connect(_on_rematch_answered, CONNECT_ONE_SHOT)
	rematch_note.send({"match": orders.match_id, "leg": leg + 1, "sent_at": int(Time.get_unix_time_from_system())})


func _on_rematch_answered(ok: bool) -> void:
	_rematching = false
	var next := String(rematch_note.answer.get("match", "")) if rematch_note.answer.get("match", "") is String else ""
	var url := String(rematch_note.answer.get("report_url", "")) if rematch_note.answer.get("report_url", "") is String else ""
	if not ok or next == "" or url == "":
		print("[dedicated] no rematch: the service said %s" % JSON.stringify(rematch_note.answer))
		room.set_rematch_open(false)
		room.say_as_room(Lines.line("online", "no_rematch", "No rematch."))
		return
	leg += 1
	current_match = next
	ended = false
	reason = ""
	cause = ""
	_ended_msec = -1
	report.queue_free()
	report = MatchReport.new()
	report.name = "MatchReport%d" % leg
	report.url = url
	report.key = orders.report_key
	report.match_id = current_match
	add_child(report)
	print("[dedicated] rematch: leg %d is %s" % [leg, current_match])
	room.begin_rematch(current_match)


## Void the match, tell everybody, and report it.
func _void(why: String, line: String, no_show := PackedStringArray()) -> void:
	if ended:
		return
	ended = true
	reason = "void"
	cause = why
	_ended_msec = Time.get_ticks_msec()
	print("[dedicated] void: %s" % why)
	room.notice(line)
	report.send(_report_for({}, no_show))


## What the service is told. Every account in the orders appears once, with how it went for them.
func _report_for(data: Dictionary, no_show := PackedStringArray()) -> Dictionary:
	var winner := int(data.get("winner", -1)) if not data.is_empty() else -1
	var players: Array = []
	for s: Dictionary in orders.seats:
		# One line an account: a couch pair's second chair (M28) is the same account's.
		if int(s.get("slot", 0)) != 0:
			continue
		var account := String(s.account)
		var target := int(s.target)
		var lane := Hitboxes.lane_of_target(target)
		var outcome := "void"
		if no_show.has(account):
			outcome = "no_show"
		elif reason != "void":
			outcome = "win" if lane == winner else "loss"
			if left.has(account):
				outcome = "left"
		var entry := {"account": account, "lane": RailsPath.lane_name(lane),
			"seat": "pair" if orders.targets_of(account).size() > 1 else Hitboxes.seat_name(Hitboxes.seat_of_target(target)),
			"outcome": outcome}
		if stood_in.has(account):
			entry["knight"] = stood_in[account]
		players.append(entry)
	var score: Array = data.get("score", [int(sim.round_wins[RailsPath.LANE_A]), int(sim.round_wins[RailsPath.LANE_B])])
	return {"match": current_match, "leg": leg, "build": build, "mode": orders.mode, "reason": reason,
		"cause": cause, "winner": RailsPath.lane_name(winner) if winner >= 0 else "",
		"score": score, "digest": Room.results_digest(data) if not data.is_empty() else "",
		"players": players, "seconds": roundi((Time.get_ticks_msec() - _start_msec) / 1000.0),
		"world": sim.world_pick.describe() if sim.world_pick != null else "",
		"tickets_refused": tickets_refused, "sent_at": int(Time.get_unix_time_from_system())}


## After the end: wait for the report, and for people to leave, then go.
func _linger(now: int) -> void:
	var since := (now - _ended_msec) / 1000.0
	if report.busy and since < REPORT_GRACE_SEC:
		return
	# A rematch being asked for: the service answers in a moment, and the match rides again.
	if _rematching:
		return
	var empty := multiplayer.multiplayer_peer == null or multiplayer.get_peers().is_empty()
	if (empty and since >= 2.0) or since >= orders.linger_sec:
		_quit("everyone has gone" if empty else "lingered %d s" % int(orders.linger_sec))


func _quit(why: String) -> void:
	if _quitting:
		return
	_quitting = true
	print("[dedicated] shutting down: %s (report %s)" % [why,
		"delivered" if report.delivered else "not delivered"])
	NetClock.close()
	get_tree().quit(0)
