extends Node
class_name Room
## The lobby room (M15, docs/UI_FLOW.md §4.9): who is here, what they are called, who is still
## reading the last results, the chat, the kick list, and the countdown to START - over the arena,
## where the match it starts is already standing.
##
## [b]Over the arena rather than in the menus (decided at Start M15).[/b] The plan had the session
## start on the menu screen and cross into the arena and back each match; that is a load handshake
## both ways, because netfox addresses state by node path, and a second session for the attract
## joust. Instead the room is a page over the arena the session already lives in: no scene changes
## between room and match, a rematch with nothing to load, and a late joiner who is a spectator by
## construction. The tests/net harnesses build a [MatchSim] of their own and never meet this node.
##
## [b]The host decides and sends the whole room[/b], exactly as [MatchSim] sends its seat mapping
## and for the same three reasons: idempotent, no catch-up path for a late joiner, and a migrated
## host can republish what it holds. Chairs, readiness and rules stay where they always were, in
## the sim; what this adds is people, words, and the moment a match starts.
##
## [b]Always in the arena, dormant until there is a room.[/b] A peer cannot know whether the host
## it is dialling runs one, and an RPC to a node the far end lacks is an error there - so every
## arena has this node at the same path, the host's comes alive when the session was asked for as a
## room ([member NetClock.requested_room]), and a client's when the first state arrives.
##
## [b]Results come from here too, room or not.[/b] Every peer counts the match ([MatchTally]); a
## room's host publishes its count so everybody reads the same page, and a Duel, a practice or a
## command-line session reads its own.

## The room as this peer holds it changed: a member, a phase, the countdown, a reading flag.
signal changed()
## A line of chat landed (and was kept in [member chat]).
signal chat_said(entry: Dictionary)
## The results of the match just ridden, the host's in a room and this peer's own otherwise.
signal results_ready(results: Dictionary)
## The host showed this peer the door. [param barred]: it was already barred and tried again.
signal kicked(barred: bool)
## The session went out from under an open room: the host fled, or the link died.
signal closed(reason: String)
## A dedicated server's word to everybody (M24): the match is void, and why. The page says it and
## sends everyone home.
signal noticed(line: String)
## A dedicated server turned this peer away (M24): a ticket that did not check out.
signal refused(line: String)
## Somebody pressed REMATCH, or took it back (M26). The server's: [DedicatedHost] counts.
signal rematch_voted()

enum Phase { DORMANT, OPEN, COUNTDOWN, RIDING }

## START's countdown, in seconds (docs/UI_FLOW.md §4.9: "a short countdown").
const COUNTDOWN_SEC := 3.0
## Seconds after the match-end phase lands before the results go out: the final kill's killcam has
## started by then, and the results wait for it on each screen (see TournamentGrounds).
const RESULTS_AFTER_SEC := 1.5
## A profile's 24 characters and an honorific (M16: "Dame " is five more).
const NAME_MAX := 30
## A knight's title, as lines.json writes them (M16).
const TITLE_MAX := 32
const CHAT_MAX := 120
## Lines of chat each peer keeps.
const CHAT_KEEP := 40
## The quickest a peer may speak again, so one held key is not a wall of text.
const CHAT_GAP_MSEC := 350
## How long a kicked peer is given to leave on its own before the host closes the link.
const KICK_GRACE_SEC := 0.6
const TOKEN_MAX := 64

var sim: MatchSim
## This peer is in a room: the host's since [method begin], a client's since the first state.
var active := false
var hosting := false
## Same Couch's room: closed, one machine, no chat, nobody to kick, nothing on the LAN.
var local := false
var phase := Phase.DORMANT
## The tick START's countdown ends on, or -1.
var countdown_tick := -1
## In join order: {token, peer, names: Array[String], host: bool, reading: bool}.
var members: Array[Dictionary] = []
## Tokens the host has shown the door, for the life of the room (decided at Start M15).
var banned: Array[String] = []
## The accounts behind those tokens, on a carrier that vouches for accounts (M23: SteamIDs). A token
## is minted per process, so restarting the game got round a bar; an account does not.
var banned_accounts: Array[String] = []
## {name, text, quick}, oldest first.
var chat: Array[Dictionary] = []
## The last match's results, as [method build_results] made them; empty before the first.
var results := {}
var tally := MatchTally.new()
var beacon: LanBeacon
## A dedicated server's room (M24, docs/DESIGN.md "Online play"): nobody hosts it from a chair, it
## starts itself once everybody is ready (or the server's ready cap says so), a dropped player keeps
## their place in it, and it rides one match. Every peer, from the room's state.
var matchmade := false
## "casual" or "ranked", for the pages (M24).
var mode := ""
## The one match has been ridden and its results sent (M24): nothing starts again.
var concluded := false
## What the server adds to the results (M24): why the match ended and a line saying so.
var outcome := {}
## Seat token -> the Steam name a ticket vouched for (M24). The server's, from [DedicatedHost].
var verified_names := {}
## A couch pair's second player's name (M28), by seat token: the orders', since that player has no
## Steam account of their own. Their chair is the account's slot 1.
var verified_guests := {}
## Casual's REMATCH on a dedicated server (M26): the seat tokens that pressed it, and whether the
## server will take one now. Both people must press it; the same server rides the next match.
var rematch_votes: Array[String] = []
var rematch_open := false
## The service's id for the match riding now (M26): the first leg's, then "m-...-2" for a rematch. In
## the results, so a client can ask the service how the match moved its rating.
var service_match := ""
## Matches concluded in this room, for the results' number and the checks.
var matches := 0
## Times a barred rider came back and was turned away, for the checks.
var barred_knocks := 0

var _lan := false
var _last_said := {}
var _pending := {}
var _pending_left := 0.0


func _ready() -> void:
	name = "Room"


# --- Bringing it up ---

## Wire to the arena's sim once the session is up. [param as_room]: this peer hosts a room. A
## client always listens - it becomes a room when the host says so.
func begin(p_sim: MatchSim, as_room: bool, p_local := false, p_lan := false) -> void:
	sim = p_sim
	sim.shot_resolved.connect(_on_shot_resolved)
	sim.match_ended.connect(_on_match_ended)
	sim.match_reset.connect(_on_match_reset)
	sim.reform_ended.connect(_on_reform_ended)
	if sim.migration != null:
		sim.migration.migration_finished.connect(_on_migration_finished)
	NetClock.peer_left.connect(_on_peer_left)
	NetClock.session_failed.connect(_on_session_failed)
	if as_room and NetClock.is_server and NetClock.dedicated:
		# A dedicated server's room (M24): open, with nobody in it until tickets come in.
		hosting = true
		matchmade = true
		_activate()
		phase = Phase.OPEN
		print("[room] open on a dedicated server (%s)" % mode)
		_publish()
	elif as_room and NetClock.is_server:
		hosting = true
		local = p_local
		_lan = p_lan and not p_local and not NetClock.is_closed()
		_activate()
		phase = Phase.OPEN
		_admit(NetClock.player_token, _own_id(), local_names(), true, local_titles())
		if _lan:
			beacon = LanBeacon.new()
			beacon.describe = beacon_info
			add_child(beacon)
		print("[room] open%s%s" % [" (local)" if local else "", ", on the LAN" if _lan else ""])
		_publish()
	elif not NetClock.is_server:
		_rpc_hello.rpc_id(1, NetClock.player_token, local_names(), local_titles())


func _exit_tree() -> void:
	for pair: Array in [[NetClock.peer_left, _on_peer_left], [NetClock.session_failed, _on_session_failed]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])
	if active:
		NetClock.migration_held = false


## Hand the sim the room's three switches. Every peer, because any peer may become the host.
func _activate() -> void:
	active = true
	sim.hold_start = true
	sim.bots_yield = true


## What this machine's players are called, in slot order.
func local_names() -> Array:
	var out: Array = []
	for slot in range(maxi(1, sim.local_players if sim != null else 1)):
		var named := String(NetClock.requested_names[slot]) if slot < NetClock.requested_names.size() else ""
		out.append(clean_name(named) if named.strip_edges() != "" else "Rider %d" % (slot + 1))
	return out


## What this machine's players wear as titles, in slot order (M16): "Noscope Paladin", or empty
## for a player named on the command line.
func local_titles() -> Array:
	var out: Array = []
	for slot in range(maxi(1, sim.local_players if sim != null else 1)):
		var title := String(NetClock.requested_titles[slot]) if slot < NetClock.requested_titles.size() else ""
		out.append(clean_title(title))
	return out


## "Sir Aldric, Noscope Paladin": a name with its title, for the roster (M16).
static func styled(name: String, title: String) -> String:
	return "%s, %s" % [name, title] if title != "" else name


# --- Members ---

func _admit(token: String, peer: int, names: Array, is_host: bool, titles: Array = []) -> void:
	var found := member_by_token(token)
	if found.is_empty():
		members.append({"token": token, "peer": peer, "names": names, "titles": titles, "host": is_host,
			"reading": false})
		print("[room] %s %s" % [", ".join(names), "opens the room" if is_host else "comes in"])
		return
	found["peer"] = peer
	found["names"] = names
	found["titles"] = titles
	found["host"] = is_host


func member_by_token(token: String) -> Dictionary:
	for m: Dictionary in members:
		if String(m.token) == token:
			return m
	return {}


func member_by_peer(peer: int) -> Dictionary:
	if peer <= 0:
		return {}
	for m: Dictionary in members:
		if int(m.peer) == peer:
			return m
	return {}


## This peer's own entry.
func me() -> Dictionary:
	return member_by_token(NetClock.player_token)


func host_name() -> String:
	for m: Dictionary in members:
		if bool(m.host) and not (m.names as Array).is_empty():
			return String(m.names[0])
	return "The host"


## How many people are in the room: every player at every machine.
func people() -> int:
	var count := 0
	for m: Dictionary in members:
		count += (m.names as Array).size()
	return count


## Chairs the rules offer: two in a duel, four in a 2v2.
func chairs() -> int:
	return 2 * (sim.rules.team_size if sim != null and sim.rules != null else 1)


## Whether [param peer] has a chair.
func is_seated(peer: int) -> bool:
	return sim != null and not sim.seats.seats_of(peer).is_empty()


## Who is sitting in [param target]: a member's name, a bot's tier, or empty.
func name_of(target: int) -> String:
	if sim == null:
		return ""
	var peer := sim.seats.peer_of(target)
	if peer == MatchSim.BOT_PEER_ID:
		return bot_label(sim.rules.bot_key_for(target))
	if peer == SeatTable.NOBODY:
		return ""
	var m := member_by_peer(peer)
	# An absent rider (M24) is known by the token on its chair.
	if peer == MatchSim.ABSENT_PEER_ID:
		m = member_by_token(sim.seats.token_of(target))
	var slot := sim.seats.slot_of(target)
	if not m.is_empty() and slot < (m.names as Array).size():
		return String(m.names[slot])
	# A session with no room - a Duel, a practice - has no members, but its own players still have
	# names (M16: the knight belongs on the results page, which said "Rider" until then).
	if peer == _own_id() and slot < local_names().size():
		return String(local_names()[slot])
	return "Rider"


## The title of whoever sits in [param target] (M16), or empty: a bot, an empty chair and a player
## named on the command line have none.
func title_of(target: int) -> String:
	if sim == null:
		return ""
	var peer := sim.seats.peer_of(target)
	if peer == MatchSim.BOT_PEER_ID:
		# A knight's tier and style sit where a person's title goes (M19): "Knight · Rusher".
		var k := sim.rules.knight_for(target)
		return k.label() if k != null else ""
	if peer == SeatTable.NOBODY:
		return ""
	var m := member_by_peer(peer)
	if peer == MatchSim.ABSENT_PEER_ID:
		m = member_by_token(sim.seats.token_of(target))
	var slot := sim.seats.slot_of(target)
	if m.is_empty() and peer == _own_id():
		var mine := local_titles()
		return String(mine[slot]) if slot < mine.size() else ""
	var titles: Array = m.get("titles", [])
	return String(titles[slot]) if slot < titles.size() else ""


## What a bot's chair is called: a knight's full name (M19), or "Knight (bot)" for a plain bot.
static func bot_label(key: String) -> String:
	var named := Roster.name_of(key)
	if named != "":
		return named
	return "%s (bot)" % key.capitalize()


## Where [param m] is, for the roster: riding, on the bench, reading the scroll.
func status_of(m: Dictionary) -> String:
	var peer := int(m.peer)
	if bool(m.reading):
		return "reading the scroll"
	if peer <= 0:
		return "finding their way back"
	if not is_seated(peer):
		return "watching" if phase == Phase.RIDING else "on the bench"
	if phase == Phase.RIDING:
		return "riding"
	var ready := true
	for target: int in sim.seats.seats_of(peer):
		ready = ready and sim.is_ready(target)
	return "ready" if ready else "not ready"


# --- The host's hands ---

## Whether START would take: the sim can form a round, and nobody seated is still reading.
func can_start() -> bool:
	if sim == null or phase != Phase.OPEN or not sim.can_start():
		return false
	for m: Dictionary in members:
		if bool(m.reading) and is_seated(int(m.peer)):
			return false
	return true


## Why START would not take, in a line for the page.
func why_not() -> String:
	if sim == null:
		return ""
	if phase == Phase.COUNTDOWN:
		return Lines.line("room", "counting", "Already counting down.")
	if phase == Phase.RIDING:
		return ""
	for lane: int in MatchSim.LANES:
		if sim.occupants_of(lane) == 0:
			return Lines.line("room", "need_both", "Both sides of the tilt need a rider.")
	for m: Dictionary in members:
		if bool(m.reading) and is_seated(int(m.peer)):
			return Lines.line("room", "still_reading", "%s is still reading the scroll.") % String(m.names[0])
	return Lines.line("room", "not_ready", "Not everyone is ready.")


## START: a countdown, then the match. Host only.
func start() -> bool:
	if not hosting or not can_start():
		return false
	phase = Phase.COUNTDOWN
	countdown_tick = NetworkTime.tick + NetworkTime.seconds_to_ticks(COUNTDOWN_SEC)
	print("[room] START: riding at tick %d" % countdown_tick)
	_publish()
	return true


func cancel_countdown(why := "") -> void:
	if not hosting or phase != Phase.COUNTDOWN:
		return
	phase = Phase.OPEN
	countdown_tick = -1
	print("[room] the countdown stops%s" % (": " + why if why != "" else ""))
	_publish()


## Seconds left on the countdown, or -1.
func countdown_left() -> float:
	if phase != Phase.COUNTDOWN or countdown_tick < 0:
		return -1.0
	return maxf(0.0, NetworkTime.ticks_to_seconds(countdown_tick - NetworkTime.tick))


## The rules, live (docs/UI_FLOW.md §4.9): everyone sees the change and everyone is un-readied.
func set_rules(rules: MatchRules) -> void:
	if not hosting or phase == Phase.RIDING:
		return
	if phase == Phase.COUNTDOWN:
		cancel_countdown("the rules changed")
	sim.set_rules(rules)
	print("[room] rules: %s" % rules.describe())
	_publish()


func seat_bot(target: int, key: String) -> bool:
	if not hosting or phase == Phase.RIDING:
		return false
	return sim.seat_bot(target, key)


func clear_chair(target: int) -> bool:
	if not hosting or phase == Phase.RIDING:
		return false
	return sim.clear_chair(target)


## A bot in every chair nobody is in, at [param key] (Same Couch's 2v2 needs one horse of them).
func fill_chairs(key: String) -> int:
	if not hosting or phase == Phase.RIDING:
		return 0
	var filled := 0
	for target: int in SeatTable.TARGETS:
		if SeatTable.is_offered(target, sim.rules.team_size) and sim.seats.is_free(target):
			if sim.seat_bot(target, key):
				filled += 1
	return filled


## Show [param token] the door, for the life of the room (decided at Start M15). Host only.
func kick(token: String) -> bool:
	if not hosting or local:
		return false
	var m := member_by_token(token)
	if m.is_empty() or bool(m.host):
		return false
	if not banned.has(token):
		banned.append(token)
	var peer := int(m.peer)
	var account := _account_of(peer)
	if account != "" and not banned_accounts.has(account):
		banned_accounts.append(account)
	members.erase(m)
	print("[room] %s is shown the door" % String(m.names[0]))
	if peer > 0:
		_rpc_kicked.rpc_id(peer, false)
		_force_out_later(peer)
	_say_as_room(Lines.line("room", "kicked_line", "%s was shown the door.") % String(m.names[0]))
	_publish()
	return true


## The account [param peer] connected as, or empty where the carrier cannot vouch for one.
func _account_of(peer: int) -> String:
	var t := NetClock.transport
	if peer <= 0 or t == null or not t.verifies_accounts():
		return ""
	return t.address_of(peer)


func _force_out_later(peer: int) -> void:
	get_tree().create_timer(KICK_GRACE_SEC).timeout.connect(func() -> void:
		if multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer):
			multiplayer.multiplayer_peer.disconnect_peer(peer))


# --- Everybody's hands ---

## Back from the results (or still on them). Everyone, host included.
func set_reading(value: bool) -> void:
	if not active:
		return
	if hosting:
		_set_reading(_own_id(), value)
	else:
		_rpc_reading.rpc_id(1, value)


func say(text: String) -> void:
	if not active or local:
		return
	if hosting:
		_accept_chat(_own_id(), text, false)
	else:
		_rpc_say.rpc_id(1, text)


## A canned line by its index in lines.json's quick-chat list.
func quick(index: int) -> void:
	if not active or local:
		return
	if hosting:
		_accept_chat(_own_id(), quick_line(index), true)
	else:
		_rpc_quick.rpc_id(1, index)


static func quick_lines() -> PackedStringArray:
	return Lines.list("quick_chat")


static func quick_line(index: int) -> String:
	var all := quick_lines()
	return all[index] if index >= 0 and index < all.size() else ""


# --- The wire: client to host ---

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(token: Variant, names: Variant, titles: Variant) -> void:
	if not hosting:
		return
	var peer := multiplayer.get_remote_sender_id()
	if token is not String or (token as String).is_empty() or (token as String).length() > TOKEN_MAX:
		return
	if matchmade:
		_hello_matchmade(peer, names, titles)
		return
	# Over Steam a token is the account's that first claimed it (M23): another account saying it is
	# somebody already in the room comes in as itself instead.
	if sim != null and sim.migration != null:
		token = sim.migration.claim(token as String, peer)
	if banned.has(token as String) or banned_accounts.has(_account_of(peer)):
		barred_knocks += 1
		print("[room] a barred rider knocks; the door stays shut")
		_rpc_kicked.rpc_id(peer, true)
		_force_out_later(peer)
		return
	var cleaned: Array = []
	if names is Array:
		for entry: Variant in (names as Array).slice(0, Hitboxes.SEATS_PER_MOUNT):
			cleaned.append(clean_name(str(entry)))
	if cleaned.is_empty():
		cleaned.append("Rider")
	_admit(token as String, peer, cleaned, false, _titles_off(titles, cleaned.size()))
	_publish()
	# What was said before they came in, so a room's chat reads the same to everybody in it.
	if not chat.is_empty():
		_rpc_chat_history.rpc_id(peer, chat.duplicate(true))


## A matchmade peer said hello (M24). Who it is was settled by its ticket, when it asked for a
## chair: the token is the one the ticket seated, and the name is the one Steam vouched for, with
## the honorific the player chose in front of it ("Ser ShadowXCC"). A peer with no seat token has no
## ticket that checked out, and is not let in.
func _hello_matchmade(peer: int, names: Variant, titles: Variant) -> void:
	var token := sim.migration.token_of_peer(peer) if sim != null and sim.migration != null else ""
	if token.is_empty():
		return
	var said := clean_name(str((names as Array)[0])) if names is Array and not (names as Array).is_empty() else ""
	var persona := clean_name(String(verified_names.get(token, ""))) if verified_names.has(token) else said
	var shown := persona
	var honorific := said.get_slice(" ", 0) if said.contains(" ") else ""
	if honorific != "" and Profile.HONORIFICS.has(honorific) and said.ends_with(" " + persona):
		shown = "%s %s" % [honorific, persona]
	var list: Array = [clean_name(shown)]
	if verified_guests.has(token):
		list.append(clean_name(String(verified_guests[token])))
	_admit(token, peer, list, false, _titles_off(titles, list.size()))
	_publish()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_say(text: Variant) -> void:
	# Between strangers, quick-chat only (docs/DESIGN.md, M26): a dedicated server takes no free text.
	if hosting and matchmade:
		return
	if hosting and text is String:
		_accept_chat(multiplayer.get_remote_sender_id(), text as String, false)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_quick(index: Variant) -> void:
	if hosting and (index is int):
		_accept_chat(multiplayer.get_remote_sender_id(), quick_line(index as int), true)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_reading(value: Variant) -> void:
	if hosting and value is bool:
		_set_reading(multiplayer.get_remote_sender_id(), value as bool)


func _set_reading(peer: int, value: bool) -> void:
	var m := member_by_peer(peer)
	if m.is_empty() or bool(m.reading) == value:
		return
	m["reading"] = value
	_publish()


func _accept_chat(peer: int, text: String, is_quick: bool) -> void:
	var m := member_by_peer(peer)
	if m.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_said.get(peer, -100000)) < CHAT_GAP_MSEC:
		return
	var line := clean_chat(text)
	if line.is_empty():
		return
	_last_said[peer] = now
	var entry := {"name": String(m.names[0]), "text": line, "quick": is_quick}
	_rpc_chat.rpc(entry)
	_apply_chat(entry)


## A line from the room itself: somebody shown the door, the host fled.
func _say_as_room(text: String) -> void:
	var entry := {"name": "", "text": text, "quick": true}
	if hosting:
		_rpc_chat.rpc(entry)
	_apply_chat(entry)


# --- The wire: host to everyone ---

func _publish() -> void:
	if not hosting:
		return
	var state := to_state()
	_rpc_state.rpc(state)
	_apply_state(state)


func to_state() -> Dictionary:
	var wire: Array = []
	for m: Dictionary in members:
		wire.append({"token": m.token, "peer": m.peer, "names": m.names, "titles": m.get("titles", []),
			"host": m.host, "reading": m.reading})
	return {"phase": int(phase), "countdown": countdown_tick, "local": local, "members": wire,
		"banned": banned.duplicate(), "matchmade": matchmade, "mode": mode, "concluded": concluded,
		"rematch": rematch_votes.duplicate(), "rematch_open": rematch_open}


@rpc("authority", "call_remote", "reliable")
func _rpc_state(state: Dictionary) -> void:
	_apply_state(state)


## The room, whole. Nothing off the wire is trusted: an entry of the wrong shape is skipped.
func _apply_state(state: Dictionary) -> void:
	if sim == null:
		return
	if not hosting:
		if not active:
			_activate()
			print("[room] in %s's room" % "the host")
		phase = clampi(int(state.get("phase", Phase.OPEN)), Phase.OPEN, Phase.RIDING) as Phase
		countdown_tick = int(state.get("countdown", -1))
		local = bool(state.get("local", false))
		matchmade = bool(state.get("matchmade", false))
		mode = String(state.get("mode", "")) if state.get("mode", "") is String else ""
		concluded = bool(state.get("concluded", false))
		rematch_open = bool(state.get("rematch_open", false))
		var votes: Array[String] = []
		var wire_votes: Variant = state.get("rematch", [])
		if wire_votes is Array:
			for v: Variant in wire_votes:
				if v is String and votes.size() < SeatTable.TARGETS.size():
					votes.append(v as String)
		rematch_votes = votes
		var read: Array[Dictionary] = []
		var wire: Variant = state.get("members", [])
		if wire is Array:
			for item: Variant in wire:
				if item is not Dictionary:
					continue
				var d: Dictionary = item
				if d.get("token", null) is not String or d.get("names", null) is not Array:
					continue
				var names: Array = []
				for n: Variant in (d.names as Array).slice(0, Hitboxes.SEATS_PER_MOUNT):
					names.append(clean_name(str(n)))
				if names.is_empty():
					names.append("Rider")
				read.append({"token": d.token, "peer": int(d.get("peer", 0)), "names": names,
					"titles": _titles_off(d.get("titles", []), names.size()),
					"host": bool(d.get("host", false)), "reading": bool(d.get("reading", false))})
		members = read
		var bans: Array[String] = []
		var wire_bans: Variant = state.get("banned", [])
		if wire_bans is Array:
			for b: Variant in wire_bans:
				if b is String:
					bans.append(b as String)
		banned = bans
	# Every peer: a host lost while the doors are open closes the room; while a match rides it is
	# handed over, as it always was (settled at Start M15).
	NetClock.migration_held = phase != Phase.RIDING
	sim.seating_open = phase != Phase.RIDING
	changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_chat(entry: Dictionary) -> void:
	_apply_chat(entry)


func _apply_chat(entry: Dictionary) -> void:
	if entry.get("name", null) is not String or entry.get("text", null) is not String:
		return
	var kept := {"name": clean_name(entry.name) if entry.name != "" else "",
		"text": clean_chat(entry.text), "quick": bool(entry.get("quick", false))}
	if kept.text == "":
		return
	chat.append(kept)
	while chat.size() > CHAT_KEEP:
		chat.pop_front()
	print("[chat] %s%s" % ["%s: " % kept.name if kept.name != "" else "", kept.text])
	chat_said.emit(kept)


@rpc("authority", "call_remote", "reliable")
func _rpc_chat_history(lines: Array) -> void:
	chat.clear()
	for entry: Variant in lines.slice(maxi(0, lines.size() - CHAT_KEEP)):
		if entry is Dictionary:
			_apply_chat(entry as Dictionary)


@rpc("authority", "call_remote", "reliable")
func _rpc_kicked(barred: bool) -> void:
	print("[room] %s" % ("barred from this room" if barred else "kicked by the host"))
	kicked.emit(barred)


## Tell everybody the match is over without results (M24): void, and why. Server only.
func notice(line: String) -> void:
	if not hosting:
		return
	_rpc_notice.rpc(line)
	print("[room] notice: %s" % line)


@rpc("authority", "call_remote", "reliable")
func _rpc_notice(line: Variant) -> void:
	if line is not String:
		return
	print("[room] notice: %s" % line)
	noticed.emit(clean_chat(line as String))


## Turn [param peer] away with [param line] (M24): a ticket that did not check out. Server only.
func refuse(peer: int, line: String) -> void:
	if not hosting or peer <= 0:
		return
	_rpc_refused.rpc_id(peer, line)
	_force_out_later(peer)


@rpc("authority", "call_remote", "reliable")
func _rpc_refused(line: Variant) -> void:
	if line is not String:
		return
	print("[room] refused: %s" % line)
	refused.emit(clean_chat(line as String))


# --- Casual's rematch on a dedicated server (M26) ---

## Press REMATCH, or take it back. Any peer; the server counts.
func ask_rematch(want := true) -> void:
	if hosting:
		return
	_rpc_rematch.rpc_id(1, want)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_rematch(want: Variant) -> void:
	if not hosting or not matchmade:
		return
	var m := member_by_peer(multiplayer.get_remote_sender_id())
	if m.is_empty() or not rematch_open or not is_seated(int(m.peer)):
		return
	var token := String(m.token)
	if bool(want) and not rematch_votes.has(token):
		rematch_votes.append(token)
	elif not bool(want):
		rematch_votes.erase(token)
	print("[room] rematch: %d pressed" % rematch_votes.size())
	_publish()
	rematch_voted.emit()


## The server opens REMATCH under the results, or closes it (M26).
func set_rematch_open(value: bool) -> void:
	if not hosting or rematch_open == value:
		return
	rematch_open = value
	if not value:
		rematch_votes.clear()
	_publish()


## How many have pressed REMATCH, of how many people are seated.
func rematch_count() -> Vector2i:
	var people := 0
	for target: int in SeatTable.TARGETS:
		if sim != null and sim.seats.peer_of(target) > 0:
			people += 1
	return Vector2i(rematch_votes.size(), people)


## The server rides the same pair again (M26): the score back to nothing, everyone ready - pressing
## REMATCH was the ready - and the room counts down as for the first.
func begin_rematch(next_match: String) -> void:
	if not hosting or not matchmade:
		return
	service_match = next_match
	rematch_votes.clear()
	rematch_open = false
	concluded = false
	outcome = {}
	_pending = {}
	for m: Dictionary in members:
		m["reading"] = false
	sim.restart_match()
	sim.ready_everyone()
	phase = Phase.OPEN
	countdown_tick = -1
	sim.seating_open = true
	print("[room] rematch: %s" % next_match)
	_publish()


## A Grand Tourney's next match is set up behind the bracket (M27): the room opens again for its
## riders' ready-up, which starts it as the first one was started. Server only.
func begin_next() -> void:
	if not hosting or not matchmade:
		return
	rematch_votes.clear()
	rematch_open = false
	concluded = false
	outcome = {}
	_pending = {}
	for m: Dictionary in members:
		m["reading"] = false
	phase = Phase.OPEN
	countdown_tick = -1
	sim.seating_open = true
	_publish()


## A Grand Tourney between matches (M27): nothing starts until the next match is set up. Server only.
func hold() -> void:
	if not hosting:
		return
	concluded = true
	phase = Phase.OPEN
	countdown_tick = -1
	_publish()


## A line from the room to everybody's feed (M24: who dropped, who is back). Server only.
func say_as_room(text: String) -> void:
	if hosting:
		_say_as_room(text)


@rpc("authority", "call_remote", "reliable")
func _rpc_results(data: Dictionary) -> void:
	_apply_results(data)


func _apply_results(data: Dictionary) -> void:
	results = data
	print("[room] results %s" % results_digest(data))
	results_ready.emit(data)


# --- The match ---

func _on_shot_resolved(shot: Dictionary) -> void:
	tally.record(shot, sim.rifle_tuning.snap_start_seconds() if sim.rifle_tuning != null else 0.0)


func _on_match_reset() -> void:
	tally.reset()


func _on_match_ended(winner_lane: int, wins: Dictionary) -> void:
	# A room's client waits for the host's word; everybody else concludes from its own count.
	if active and not hosting:
		return
	# [b]A room concludes only a match it is riding (v0.23.1).[/b] Its matches start from START,
	# and a match that ends while the doors are open was never one of them: concluding it would
	# show its results and ride a rematch nobody asked for, which is how a lone survivor's room
	# looped result after result with no page left still enough to leave from.
	# A dedicated server's one match is concluded whenever it ends (M24): a forfeit can land before
	# the countdown has run.
	if active and hosting and phase != Phase.RIDING and not (matchmade and not concluded):
		print("[room] a match ended that the room was not riding; ignored")
		return
	_pending = {"winner": winner_lane, "wins": wins.duplicate()}
	_pending_left = RESULTS_AFTER_SEC


func _process(delta: float) -> void:
	if sim == null:
		return
	# A dedicated server's room starts itself (M24): everybody seated and ready, which the server's
	# ready cap makes true in the end. See DedicatedHost.
	if hosting and matchmade and phase == Phase.OPEN and not concluded and can_start():
		start()
	if hosting and phase == Phase.COUNTDOWN:
		if not can_start_counting():
			cancel_countdown("a rider stood down")
		elif NetworkTime.tick >= countdown_tick:
			if sim.start_held():
				phase = Phase.RIDING
				countdown_tick = -1
				sim.seating_open = false
				print("[room] riding: %s" % sim.rules.describe())
				_publish()
			else:
				cancel_countdown("the arena was not ready")
	if not _pending.is_empty() and sim.flow.phase_at(NetworkTime.tick) == RoundFlow.PHASE_MATCH_END:
		_pending_left -= delta
		if _pending_left <= 0.0:
			var done := _pending
			_pending = {}
			_conclude(int(done.winner), done.wins as Dictionary)


## [method can_start] without the phase: what must stay true while the countdown runs.
func can_start_counting() -> bool:
	if not sim.can_start():
		return false
	for m: Dictionary in members:
		if bool(m.reading) and is_seated(int(m.peer)):
			return false
	return true


## The match is over: say how it went, and - in a room - open the doors again.
func _conclude(winner_lane: int, wins: Dictionary) -> void:
	matches += 1
	var data := build_results(winner_lane, wins)
	if matchmade and hosting:
		# One match, and it stays decided (M24): no rematch under the results. The phase leaves RIDING
		# all the same - a client's screen clears every page while a match rides, the results with it.
		concluded = true
		phase = Phase.OPEN
		countdown_tick = -1
		_rpc_results.rpc(data)
		_apply_results(data)
		_publish()
		return
	if active and hosting:
		_rpc_results.rpc(data)
		_apply_results(data)
		for m: Dictionary in members:
			m["reading"] = true
		# The score goes back to nothing under the results page, and readiness with it: the room
		# asks again. The results are already a dictionary of their own.
		sim.restart_match()
		phase = Phase.OPEN
		countdown_tick = -1
		sim.seating_open = true
		var seated := sim.seat_waiting()
		if seated > 0:
			print("[room] %d chair(s) filled from the bench" % seated)
		_publish()
	else:
		_apply_results(data)


## The results page's dictionary: the score, every seated rider's count, and the callouts. Pure of
## the wire, so the host's and a solo player's are made the same way.
func build_results(winner_lane: int, wins: Dictionary) -> Dictionary:
	var rows := tally.to_dict()
	var riders: Array = []
	var seated: Array = []
	for target: int in SeatTable.TARGETS:
		if sim.seats.peer_of(target) == SeatTable.NOBODY:
			continue
		seated.append(target)
		riders.append({"target": target, "lane": Hitboxes.lane_of_target(target),
			"seat": Hitboxes.seat_of_target(target), "name": name_of(target), "title": title_of(target),
			"bot": sim.seats.peer_of(target) == MatchSim.BOT_PEER_ID,
			"stats": rows.get(target, {})})
	var out := {"match": matches, "winner": winner_lane,
		"score": [int(wins.get(RailsPath.LANE_A, 0)), int(wins.get(RailsPath.LANE_B, 0))],
		"rules": sim.rules.describe(), "riders": riders,
		# The conditions it was ridden in (M18): "Valley · Hills · Storm · Night".
		"world": sim.world_pick.describe() if sim.world_pick != null else "",
		"callouts": MatchTally.callouts(rows, seated)}
	# Why a matchmade match ended, and a line saying so (M24): "Ann forfeits."
	if not outcome.is_empty():
		out.merge(outcome, true)
	# Which of the service's matches this was (M26), for the ranked line on each Reckoning.
	if matchmade and service_match != "":
		out["service_match"] = service_match
	return out


## A short fingerprint of a results dictionary, for the log and the checks: two peers that print
## the same digest read the same page.
static func results_digest(data: Dictionary) -> String:
	return JSON.stringify(data).sha256_text().left(12)


# --- Migration, leaving, and the session going away ---

func _on_migration_finished(as_host: bool) -> void:
	if not active:
		return
	if as_host:
		hosting = true
		var kept: Array[Dictionary] = []
		for m: Dictionary in members:
			if bool(m.host):
				continue
			if String(m.token) == NetClock.player_token:
				m["host"] = true
				m["peer"] = _own_id()
			else:
				# A stale id until they dial in and say hello again.
				m["peer"] = 0
			kept.append(m)
		members = kept
		if not local and NetClock.requested_lan and beacon == null and not NetClock.is_closed():
			_lan = true
			beacon = LanBeacon.new()
			beacon.describe = beacon_info
			add_child(beacon)
		print("[room] this peer keeps the room now")
		_publish()
	else:
		hosting = false
		_rpc_hello.rpc_id(1, NetClock.player_token, local_names(), local_titles())


## A matchmade client is back on its server after a dropped link (M24): say hello again, so the
## room knows which peer it is now.
func rejoined() -> void:
	if not NetClock.is_server:
		_rpc_hello.rpc_id(1, NetClock.player_token, local_names(), local_titles())


func _on_reform_ended(_at_tick: int) -> void:
	if not hosting:
		return
	# Whoever has not said hello by the time the match rides again is not coming back.
	var back: Array[Dictionary] = []
	for m: Dictionary in members:
		if int(m.peer) > 0:
			back.append(m)
	if back.size() != members.size():
		members = back
		_publish()


func _on_peer_left(peer: int) -> void:
	if not hosting:
		return
	var m := member_by_peer(peer)
	if m.is_empty():
		return
	if matchmade:
		# A dropped player keeps their place (M24): "finding their way back" until they do.
		m["peer"] = 0
		if phase == Phase.COUNTDOWN:
			cancel_countdown("a rider dropped")
		_publish()
		return
	members.erase(m)
	print("[room] %s leaves" % String(m.names[0]))
	if phase == Phase.COUNTDOWN:
		cancel_countdown("a rider left")
	_publish()


func _on_session_failed(reason: String) -> void:
	if not active or hosting:
		return
	# A matchmade client dials its server again instead (M24); the arena says when it gives up. And
	# once the match is concluded the server going is expected: the results stay up until read.
	if matchmade and (NetClock.reconnect_armed or concluded):
		return
	print("[room] the room is gone: %s" % reason)
	closed.emit(reason)


# --- The LAN ---

## What [LanBeacon] says about this room.
func beacon_info() -> Dictionary:
	var seated := 0
	for target: int in SeatTable.TARGETS:
		if sim.seats.peer_of(target) > 0:
			seated += 1
	return {"id": NetClock.player_token, "name": host_name(), "port": NetClock.session_port(),
		"people": people(), "seated": seated, "chairs": chairs(), "rules": sim.rules.describe(),
		"phase": "riding" if phase == Phase.RIDING else "room",
		"code": SteamLink.lobby_code() if NetClock.is_steam() else ""}


## "In the lobby (3/4)" (docs/UI_FLOW.md §6): never a name or an address.
func lobby_line() -> String:
	return Lines.discord("room") % [people(), chairs()]


# --- Words off the wire ---

## Titles off the wire, one per name, each cleaned; anything that is not an array of strings is
## no titles at all.
static func _titles_off(value: Variant, count: int) -> Array:
	var out: Array = []
	for i in count:
		var entry: Variant = (value as Array)[i] if value is Array and i < (value as Array).size() else ""
		out.append(clean_title(entry as String) if entry is String else "")
	return out


static func clean_title(text: String) -> String:
	return " ".join(_printable(text).split(" ", false)).strip_edges().left(TITLE_MAX)


static func clean_name(text: String) -> String:
	var out := " ".join(_printable(text).split(" ", false)).strip_edges().left(NAME_MAX)
	return out if out != "" else "Rider"


static func clean_chat(text: String) -> String:
	return " ".join(_printable(text).split(" ", false)).strip_edges().left(CHAT_MAX)


## Control characters and the like out, and a tab or newline is a space.
static func _printable(text: String) -> String:
	var out := ""
	for i in text.length():
		var code := text.unicode_at(i)
		if code == 9 or code == 10 or code == 13:
			out += " "
		elif code >= 32 and code != 127 and not (code >= 0x80 and code < 0xA0) \
				and not (code >= 0x200B and code <= 0x200F) and not (code >= 0x202A and code <= 0x202E):
			out += text[i]
	return out


func _own_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1
