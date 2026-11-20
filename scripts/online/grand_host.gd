extends DedicatedHost
class_name GrandHost
## The GRAND TOURNEY's server (M27, docs/DESIGN.md "Online play"): one server holds the whole
## tourney, and one match rides at a time while everyone watches (decided at planning).
##
## [b]What it adds to a joust's server ([DedicatedHost])[/b], whose tickets, report and lifetime it
## keeps:
## [br]- [b]The draw[/b], made again from the orders: the same [Tourney] every client drew from the
##   service's seed while this server started (settled at Start M27).
## [br]- [b]The cycle[/b]: everyone arrives (or the join window ends), then for each match the
##   bracket - its riders seated, its knights in their chairs, its sky eased in - a ready-up capped
##   at 30 s, the match, the Reckoning for [constant GrandDirector.RESULTS_SEC], and the next. Knights'
##   own matches are rolled, as in single player.
## [br]- [b]A dropout[/b] has 60 s to come back - riding absent, and hittable, if their match is on -
##   then a knight of the tourney's grade rides their place for the rest. They keep the placing they
##   had reached and earn nothing further (decided at planning). A no-show is a dropout from the
##   start, and only a tourney nobody arrives at is void (settled at Start M27).
## [br]- [b]One report, at the end[/b], with every person's placing (settled at Start M27).

## The tourney, as this server rides it.
var tourney: Tourney
var director: GrandDirector
var phase := TourneyDirector.Phase.DRAW
## The match riding now, or the next one between matches.
var key := ""
## Matches ridden, and knights who took somebody's place: for the log and the checks.
var rides := 0
## account -> the knight riding their place.
var replaced := {}

## peer -> seat token, from each ticket that checked out.
var _peer_token := {}
## account -> when they went (msec), while they may still come back.
var _gone := {}
var _phase_msec := 0


func _ready() -> void:
	super._ready()


## Wire the server up. Called once the session is listening and before anybody can sit down.
func setup(p_sim: MatchSim, p_room: Room, p_orders: ServerOrders) -> void:
	sim = p_sim
	room = p_room
	orders = p_orders
	build = String(ProjectSettings.get_setting("application/config/version", ""))
	_start_msec = Time.get_ticks_msec()
	_phase_msec = _start_msec
	sim.matchmade = true
	sim.hold_start = true
	sim.ticket_gate = _gate
	sim.peer_replaced.connect(func(old: int) -> void:
		room.refuse(old, Lines.line("online", "elsewhere", "Signed in elsewhere.")))
	sim.shot_resolved.connect(_on_shot)
	room.results_ready.connect(_on_results)
	NetClock.peer_left.connect(_on_peer_left)
	room.mode = "grand"
	current_match = orders.match_id
	room.service_match = current_match
	report = MatchReport.new()
	report.name = "MatchReport"
	report.url = orders.report_url
	report.key = orders.report_key
	report.match_id = orders.match_id
	add_child(report)
	tourney = Tourney.draw_grand(orders.grand_config, orders.grand_seed, orders.entrants)
	for e: Dictionary in orders.entrants:
		var token := JoinTicket.seat_token(orders.match_id, String(e.account))
		_token_of[String(e.account)] = token
		_account_of[token] = String(e.account)
		# A couch pair's second player (M28), named by the orders.
		if String(e.get("guest", "")) != "":
			room.verified_guests[token] = String(e.guest)
	director.serve()
	director.tourney = tourney
	print("[dedicated] up: %s, build %s" % [orders.describe(), build])
	print("[grand] %s · digest %s" % [tourney.describe(), tourney.digest()])
	print("[grand] rules %s" % JSON.stringify(tourney.config.to_dict()))
	_publish()
	_say_ready()


# --- Tickets, arrivals and goodbyes ---

func _gate(ticket: String, peer: int) -> String:
	var token := super._gate(ticket, peer)
	if token == "":
		return ""
	_peer_token[peer] = token
	var account := String(_account_of.get(token, ""))
	if _gone.has(account):
		_gone.erase(account)
		if not ended:
			print("[grand] %s is back" % account)
			room.say_as_room(Lines.line("online", "back", "%s is back.") % _name_of(account))
	# Told the tourney as it stands, once its room has said hello (a moment after the chair).
	_tell_later(peer)
	return token


func _tell_later(peer: int) -> void:
	await get_tree().create_timer(0.5).timeout
	if is_inside_tree():
		_publish()
		director.publish_to(peer)


func _on_peer_left(peer: int) -> void:
	var token := String(_peer_token.get(peer, ""))
	_peer_token.erase(peer)
	if token == "" or ended:
		return
	# A newer connection for the same account took over: that is not a goodbye.
	if _peer_token.values().has(token):
		return
	var account := String(_account_of.get(token, ""))
	if account == "" or replaced.has(account) or not _still_in(account):
		print("[grand] %s left, out of it already" % account)
		return
	_gone[account] = Time.get_ticks_msec()
	print("[dedicated] %s dropped; %d s to return" % [account, int(orders.return_sec)])
	room.say_as_room(Lines.line("online", "dropped", "%s dropped. %d s to return.") % [_name_of(account),
		int(orders.return_sec)])


func _still_in(account: String) -> bool:
	var player := tourney.player_of(account)
	return player >= 0 and not tourney.is_finished(player)


func _name_of(account: String) -> String:
	for e: Dictionary in orders.entrants:
		if String(e.account) == account and String(e.name) != "":
			return String(e.name)
	return "A rider"


## The peer an account is connected on now, or 0.
func _peer_of_account(account: String) -> int:
	var token := String(_token_of.get(account, ""))
	for peer: int in _peer_token:
		if String(_peer_token[peer]) == token:
			return peer
	return 0


# --- The clock ---

func _process(_delta: float) -> void:
	if orders == null or tourney == null:
		return
	var now := Time.get_ticks_msec()
	var age := (now - _start_msec) / 1000.0
	if age > orders.lifetime_sec and not ended:
		_void("lifetime", Lines.line("online", "lifetime", "Server time limit. Match void."))
	if age > orders.lifetime_sec + REPORT_GRACE_SEC:
		_quit("lifetime reached")
		return
	if ended:
		_linger(now)
		return
	match phase:
		TourneyDirector.Phase.DRAW:
			var everyone := arrived.size() >= orders.entrants.size()
			if everyone or age > orders.join_sec:
				if arrived.is_empty():
					print("[dedicated] no-show: everybody")
					_void("no_show", Lines.line("online", "no_show_grand", "Nobody arrived. Tourney void."),
						orders.accounts())
					return
				for account in orders.accounts():
					if not arrived.has(account):
						print("[dedicated] no-show: %s" % account)
						_replace(account)
				print("[grand] %s after %.1f s" % ["everyone is in" if everyone else "the join window closed", age])
				_next()
		TourneyDirector.Phase.BRACKET:
			# The ready cap: whoever is still unready rides anyway.
			if (now - _phase_msec) / 1000.0 >= orders.ready_sec and room.phase == Room.Phase.OPEN:
				print("[dedicated] the ready cap: riding anyway")
				sim.ready_everyone()
				_phase_msec = now + 3600000
			if room.phase == Room.Phase.RIDING:
				phase = TourneyDirector.Phase.RIDING
				rides += 1
				print("[grand] riding %s (%s)" % [key, tourney.round_name(key)])
				_publish()
		TourneyDirector.Phase.RESULTS:
			if (now - _phase_msec) / 1000.0 >= GrandDirector.RESULTS_SEC:
				_next()
	# Gone longer than the server holds a place: a knight rides it from here.
	var ticks := orders.return_sec * 1000.0
	for account: String in _gone.keys():
		if now - int(_gone[account]) >= ticks:
			_gone.erase(account)
			_replace(account)
			if ended:
				return


# --- The cycle ---

## The next match behind the bracket, or the end.
func _next() -> void:
	if not _anyone_still_in():
		# Nobody left to ride for: the rest is rolled to the end, as single player does.
		tourney.roll_open(-1)
	else:
		# A match a knight's stand-in left to two knights is rolled, as theirs always are.
		tourney.roll_before(tourney.next_ride())
	key = tourney.next_ride()
	if key == "" or tourney.is_done():
		_end()
		return
	_prepare(key)
	phase = TourneyDirector.Phase.BRACKET
	_phase_msec = Time.get_ticks_msec()
	_publish()


## Set match [param match_key] up: its rules and sky, its people in their chairs (absent if they are
## away), its knights in theirs, and the room open for the riders' ready-up.
func _prepare(match_key: String) -> void:
	var rules := tourney.rules_for(match_key)
	var bots := rules.chair_bots.duplicate()
	sim.hold_start = true
	sim.set_rules(rules)
	# A match of people only has no knights; the last match's must not linger in the rules.
	sim.rules.chair_bots = bots
	var table := {}
	var present := {}
	var lineup := tourney.lineup_for(match_key)
	var targets := tourney.targets_for(match_key)
	for i in lineup.size():
		var account := tourney.account_of(lineup[i])
		var token := String(_token_of.get(account, ""))
		if token == "":
			continue
		table[token] = targets[i]
		# A couch pair (M28): the account's second player sits behind it, on the same ticket.
		var e := tourney.entrant_of(lineup[i])
		if e >= 0 and str(tourney.entrants[e].get("guest", "")) != "":
			var lane := Hitboxes.lane_of_target(targets[i])
			table[token] = [targets[i], Hitboxes.target_id(lane, Hitboxes.SEAT_SECOND)]
		var peer := _peer_of_account(account)
		if peer > 0:
			present[token] = peer
	sim.seat_tourney(table, present)
	sim.fill_bot_seats()
	sim.restart_match()
	room.begin_next()
	print("[grand] match %s · %s · %s · plan %s" % [match_key, tourney.round_name(match_key),
		_versus(match_key), JSON.stringify(tourney.pick_for(match_key).to_dict())])
	print("[dedicated] seats: %s" % sim.seats.describe())


func _versus(match_key: String) -> String:
	var sides := tourney.sides_of(match_key)
	var home := tourney.home_side(match_key)
	return "%s vs %s" % [tourney.name_of(sides[home]), tourney.name_of(sides[1 - home])]


## The room concluded a match: into the bracket, the rest of its round rolled, and the Reckoning.
func _on_results(data: Dictionary) -> void:
	if ended or key == "" or phase != TourneyDirector.Phase.RIDING:
		return
	var played := key
	var home := tourney.home_side(played)
	var winner_lane := int(data.get("winner", RailsPath.LANE_A))
	var winner_side := home if winner_lane == RailsPath.LANE_A else 1 - home
	var wins := [int(sim.round_wins[RailsPath.LANE_A]), int(sim.round_wins[RailsPath.LANE_B])]
	var score := [0, 0]
	score[home] = wins[0]
	score[1 - home] = wins[1]
	var lines := {}
	for player in tourney.lineup_for(played):
		var line := {"world": sim.world_pick.conditions() if sim.world_pick != null else ""}
		var target := sim.seats.seat_of_token(String(_token_of.get(tourney.account_of(player), "")))
		var row: Dictionary = room.tally.chairs.get(target, {}) if target >= 0 else {}
		line["kills"] = int(row.get(StatSheet.KILLS, 0))
		line["headshots"] = int(row.get(StatSheet.HEADSHOTS, 0))
		line["noscopes"] = int(row.get(StatSheet.NOSCOPES, 0))
		lines[player] = line
	var rolled := tourney.record_ride(played, winner_side, score, lines)
	print("[grand] result %s · %d-%d · rolled %d · digest %s" % [played, score[0], score[1], rolled.size(),
		tourney.digest()])
	room.hold()
	phase = TourneyDirector.Phase.RESULTS
	_phase_msec = Time.get_ticks_msec()
	key = tourney.next_ride()
	_publish()


## The match riding has nobody in it now - two knights - so it is rolled, as knights' matches always
## are, rather than watched to its end: its round is rolled with it, and the bracket comes up soon.
func _roll_riding() -> void:
	var played := key
	tourney.roll_match(played)
	tourney.roll_open(Tourney.round_of(played, tourney.round_count()))
	print("[grand] %s is two knights now: rolled · digest %s" % [played, tourney.digest()])
	sim.hold_start = true
	sim.restart_match()
	room.hold()
	phase = TourneyDirector.Phase.RESULTS
	# A short Reckoning-free pause, then the bracket.
	_phase_msec = Time.get_ticks_msec() - int((GrandDirector.RESULTS_SEC - 3.0) * 1000.0)
	key = tourney.next_ride()
	_publish()


func _anyone_still_in() -> bool:
	for player in tourney.config.person_entrants():
		if not tourney.is_finished(player):
			return true
	return false


## Every match has a result: the end pages on every client, the report, and the linger.
func _end() -> void:
	if ended:
		return
	ended = true
	reason = "complete"
	_ended_msec = Time.get_ticks_msec()
	phase = TourneyDirector.Phase.END
	key = ""
	sim.hold_start = true
	room.hold()
	var champion := tourney.champion()
	print("[grand] over · champion %s · ridden %d · digest %s" % [tourney.name_of(champion), rides, tourney.digest()])
	for player in tourney.config.person_entrants():
		print("[grand] %s finishes: %s" % [tourney.account_of(player), tourney.placing_text_of_player(player)])
	_publish()
	report.send(_report_for({}))


# --- Somebody gone for good ---

## A knight of the tourney's grade rides [param account]'s place from here (decided at planning).
func _replace(account: String) -> void:
	var player := tourney.player_of(account)
	if player < 0 or replaced.has(account) or tourney.is_finished(player):
		return
	var band := tourney.config.band()
	var rng := tourney.rng_for("stand_in", account)
	var used: Array = []
	for e: Dictionary in tourney.entrants:
		used.append_array(e.get("knights", []))
	var k := Roster.draw(BotDifficulty.ORDER[rng.randi_range(int(band[0]), int(band[1]))], -1, null, Callable(), used)
	# A couch pair's two chairs (M28) need two knights.
	var e0 := tourney.entrant_of(player)
	var k2: Knight = null
	if k != null and e0 >= 0 and str(tourney.entrants[e0].get("guest", "")) != "":
		used.append(k.id)
		k2 = Roster.draw(k.tier, -1, null, Callable(), used)
	if k == null or not tourney.stand_in(player, k.id, k2.id if k2 != null else ""):
		print("[grand] no knight could ride for %s" % account)
		return
	replaced[account] = k.id
	if not left.has(account):
		left.append(account)
	print("[grand] %s rides for %s" % [k.id, account])
	room.say_as_room(Lines.line("online", "knight_rides", "A knight rides for %s.") % _name_of(account))
	# Mid-match, the knight takes the chair at once; between matches, the match is set up again
	# (it may now be two knights, and rolled).
	var token := String(_token_of.get(account, ""))
	var target := sim.seats.seat_of_token(token)
	if phase == TourneyDirector.Phase.RIDING and target >= 0:
		# Every chair of theirs: one, or a couch pair's two (M28).
		var ids := [k.id, k2.id if k2 != null else k.id]
		var chairs := sim.seats.seats_of_token(token)
		for i in chairs.size():
			if sim.seats.peer_of(chairs[i]) > 0:
				# Still connected but out of time is not a case: a connected person is never replaced.
				continue
			if not sim.stand_in(chairs[i], String(ids[mini(i, 1)])):
				print("[grand] the knight could not take the chair")
		# For the rest of the tourney (decided at planning): unlike a casual joust's, this knight
		# does not make way if they come back.
		sim.keep_knight(token)
		if not tourney.is_ridden(key):
			_roll_riding()
			return
	elif phase == TourneyDirector.Phase.BRACKET:
		_next()
		return
	_publish()


# --- The word to every client ---

func _publish() -> void:
	if director == null or tourney == null:
		return
	var waiting: Array = []
	if phase == TourneyDirector.Phase.DRAW:
		for e: Dictionary in orders.entrants:
			if not arrived.has(String(e.account)):
				waiting.append(String(e.name))
	var left_ms := 0
	if phase == TourneyDirector.Phase.BRACKET:
		left_ms = maxi(0, int(orders.ready_sec * 1000.0) - (Time.get_ticks_msec() - _phase_msec))
	director.publish({"tourney": tourney.to_dict(), "key": key, "phase": int(phase),
		"ready_left_ms": left_ms, "waiting": waiting})


## What the service is told (settled at Start M27: one report, at the end): every person's placing.
func _report_for(_data: Dictionary, no_show := PackedStringArray()) -> Dictionary:
	var players: Array = []
	for e: Dictionary in orders.entrants:
		var account := String(e.account)
		var player := tourney.player_of(account) if tourney != null else -1
		var outcome := "void"
		var entry := {"account": account, "lane": "", "seat": "entrant"}
		if no_show.has(account):
			outcome = "no_show"
		elif reason != "void" and player >= 0:
			outcome = "left" if replaced.has(account) else "placed"
			entry["placing"] = tourney.placing_of_player(player)
		if replaced.has(account):
			entry["knight"] = replaced[account]
		entry["outcome"] = outcome
		players.append(entry)
	var champion := tourney.champion() if tourney != null else -1
	return {"match": current_match, "leg": 1, "build": build, "mode": "grand", "reason": reason,
		"cause": cause, "winner": "", "score": [], "digest": tourney.digest() if tourney != null else "",
		"champion": tourney.name_of(champion) if champion >= 0 else "", "players": players,
		"rides": rides, "seconds": roundi((Time.get_ticks_msec() - _start_msec) / 1000.0),
		"world": tourney.venue if tourney != null else "", "tickets_refused": tickets_refused,
		"sent_at": int(Time.get_unix_time_from_system())}
