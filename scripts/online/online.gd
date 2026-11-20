extends Node
## The service's client (M26, docs/DESIGN.md "Online play"): autoload "Online", after NetClock and
## SteamLink. Who this player is to the service, the queue's WebSocket, the queues they sit in, the
## accept prompt, and the ladder's pages' reads. The banner ([QueueBanner]) is its child, so it
## outlives every scene change, and the queue runs in the background while the player browses.
##
## [b]When it talks to Azure (settled at Start M26: early, in two steps).[/b] Opening Multiplayer
## pings the service ([method wake]): a replica starts, the database stays paused. Opening CASUAL or
## RANKED signs in ([method enter]), which wakes the database: a first visitor of the day waits about
## 75 s, read as "Waking the lists…", never as a failure. The socket is open only while an online
## page is up, a queue is running or a prompt is out, and an open socket keeps the replica up.
##
## [b]Identity is Steam's.[/b] A Web API ticket for [constant IDENTITY], verified by the service
## against Steam (M23 proved app 480's verify), buys an hour's token. The checks' stand-in Steam
## ([code]--fake-steam=N:NAME[/code]) signs in as "fake:STEAMID:NAME", which only a local service
## believes.
##
## [b]Where.[/b] Prod, unless [code]--service=URL[/code] names another (Compose, dev). A harness or a
## headless run with no [code]--service[/code] has no service at all, so no check ever wakes Azure.

signal changed()
## A match was found: the accept prompt should open, wherever the player is.
signal found(mode: String)
## Both accepted and the server listens: ride there. {"mode": "join", "address", "port", "ticket",
## "matchmade": casual|ranked, "devices"}.
signal ride(intent: Dictionary)
## A line worth saying once: "Removed from queue.", "Opponent didn't accept. Back in queue."
signal said(line: String)
## The Grand Tourney's lobby started (M27): the draw is in [member grand_draw], to show while the
## server starts.
signal drawn()

const PROD_URL := "https://ca-qsj-prod-eus2.calmbay-88952f59.eastus2.azurecontainerapps.io"
## Must match the service's Steam:Identity.
const IDENTITY := "qsj"
## The joust queues: 1v1 (M26) and 2v2 (M28).
const QUEUES: PackedStringArray = ["casual", "ranked", "casual_2v2", "ranked_2v2"]
## A 2v2 solo's pick of seat (M28): PRIMARY, SECOND or EITHER.
const ROLES: PackedStringArray = ["either", "primary", "second"]
const PING_SEC := 5.0
const RECONNECT_SEC := 3.0
## Over this, the queue warns that shots may land late (decided at planning). Nobody is blocked.
const HIGH_PING_MS := 150
## The cold start, with room: about 2 min 15 s from fully idle at M25.
const SIGN_IN_TIMEOUT_SEC := 170.0
const REST_TIMEOUT_SEC := 150.0
## How long the socket stays up after the last online page closes, with nothing queued.
const LINGER_SEC := 20.0
## Re-sign before the token's hour runs out.
const RENEW_SEC := 300

enum Link { OFF, SIGNING_IN, CONNECTING, ONLINE, FAILED }

## The service's base URL, or empty for none (a harness, a headless run).
var url := ""
var disabled := false
## tools/queue_shots.gd only: hold whatever state it was given, and talk to nobody.
var staged := false
var link := Link.OFF
## Why the link is down, as a page says it.
var link_error := ""
var token := ""
var token_until := 0
var steam_id := ""
var persona := ""
## Whether this build may queue, and why not.
var can_queue := false
var why_not := ""
## The queues' switches: {queue: {open, message}}.
var switches := {}
## The ranked standing as the service last said: {tier, division, step, placements, of, label}.
var standing := {}
## The ranked page's read: {label, place, of, ranked: {games, wins, losses}, casual: {wins, losses}}.
var me := {}
var queued := PackedStringArray()
## Local ticks when the current wait began.
var since_msec := 0
var searching := {}
var servers_busy := false
var ping_ms := -1
## The accept prompt: {id, mode, deadline_msec, count, of, you, busy}; empty when none is out.
var prompt := {}
## REQUEUE from a Reckoning: the queues to join again once the queue page is back.
var requeue_after := PackedStringArray()
## The queues the player was in when the last match was found: what REQUEUE joins.
var last_queues := PackedStringArray()
## The matchmade mode riding now, "casual" or "ranked", for Discord; empty otherwise.
var riding := ""
## 1 or 2: the matchmade match riding now (M28).
var riding_team := 1
## The party this player is in (M28): the service's {code, members: [{steam_id, name, seat, you,
## connected}]}, primary first; empty for none.
var party := {}
## A 2v2 solo's pick of seat (M28), sent with every join.
var role := "either"
## A couch pair queued from this machine (M28): {name: the second player's, devices: [two specs]}.
var couch := {}
## The 2v2 ladder's standing (M28), as [member standing] is the 1v1's.
var standing_2v2 := {}
## How long a casual 2v2 solo waits before a knight rides second (M28; the service says).
var knight_sec := 60
## The Grand Tourney's lobby this player sits in (M27), as the service last said it: {id, kind, code,
## lead, state, max, now, members: [{steam_id, name, ready, standing, leader, you, deadline}],
## rules}. Empty when in none.
var lobby := {}
## Whether the service's hello has come on this connection: until it does, whether this build may
## queue is not known, and a page says "Waking the lists…" rather than refusing (found at M27).
var greeted := false
## The lobby's draw, once it started: {seed, config, entrants}. Every client draws the same bracket
## from it while the server starts (settled at Start M27).
var grand_draw := {}
## This machine's clock minus the service's, from the lobby's "now", for its deadlines.
var _lobby_skew_msec := 0
## Online pages open now; the socket stays up while any is.
var pages := 0
var banner: QueueBanner
## Matches already ridden this session: the service says "ready" again to a client that reconnects
## soon after, and a player back on the queue page must never be sent to a server they have left.
var _ridden := {}

var _ws: WebSocketPeer
var _ws_state := WebSocketPeer.STATE_CLOSED
var _want := false
var _signing := false
var _next_ping := 0.0
var _reconnect_at := -1.0
var _idle_since := -1.0
var _woken_msec := -100000000
var _build := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build = String(ProjectSettings.get_setting("application/config/version", ""))
	var args := OS.get_cmdline_user_args()
	disabled = "--dedicated" in args or OS.has_feature("dedicated_server")
	if disabled:
		return
	var named := ""
	for arg in args:
		if arg.begins_with("--service="):
			named = arg.get_slice("=", 1).strip_edges().trim_suffix("/")
	if named == "" and OS.get_environment("QSJ_SERVICE") != "":
		named = OS.get_environment("QSJ_SERVICE").strip_edges().trim_suffix("/")
	var harness := DisplayServer.get_name() == "headless" or SteamLink._harness()
	url = named if named != "" else ("" if harness else PROD_URL)
	if named == "off":
		url = ""
	banner = QueueBanner.new()
	banner.online = self
	add_child(banner)
	said.connect(banner.say)


# --- Waking and signing in ---

## Multiplayer opened: start a replica without touching the database. At most once in four minutes.
func wake() -> void:
	if url == "" or disabled or staged or not SteamLink.up:
		return
	if Time.get_ticks_msec() - _woken_msec < 240000:
		return
	_woken_msec = Time.get_ticks_msec()
	var http := HTTPRequest.new()
	http.timeout = 90.0
	add_child(http)
	http.request_completed.connect(func(_r: int, _c: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		http.queue_free())
	if http.request(url + "/healthz") != OK:
		http.queue_free()


## An online page opened: sign in if need be, and keep the socket up while it is.
func enter() -> void:
	pages += 1
	_want = true
	_idle_since = -1.0
	_ensure()


## An online page closed. The socket goes a little later if nothing is queued.
func exit() -> void:
	pages = maxi(0, pages - 1)


## Try again after a failure (the page's RETRY).
func retry() -> void:
	if link == Link.FAILED:
		link = Link.OFF
		link_error = ""
	_want = true
	_ensure()


func available() -> bool:
	return url != "" and not disabled


## Why nothing online can happen here, or empty.
func unavailable_reason() -> String:
	if not SteamLink.up:
		return SteamLink.off_reason
	if url == "" or disabled:
		return Lines.line("online", "no_service", "Online play is off in this build.")
	return ""


func _ensure() -> void:
	if staged:
		changed.emit()
		return
	if unavailable_reason() != "":
		link = Link.FAILED
		link_error = unavailable_reason()
		changed.emit()
		return
	if _signing:
		return
	if token == "" or token_until - int(Time.get_unix_time_from_system()) < RENEW_SEC:
		_sign_in()
		return
	_connect()


func _sign_in() -> void:
	_signing = true
	link = Link.SIGNING_IN
	link_error = ""
	changed.emit()
	var ticket := ""
	if SteamLink.fake:
		ticket = "fake:%d:%s" % [SteamLink.steam_id, SteamLink.persona]
	else:
		ticket = await SteamLink.web_ticket(IDENTITY)
	if ticket == "":
		_fail(Lines.line("online", "steam_ticket", "Steam sign-in failed."))
		return
	var got := await request("POST", "/v1/auth/steam", {"ticket": ticket, "build": _build}, SIGN_IN_TIMEOUT_SEC, false)
	_signing = false
	var code := int(got.code)
	var body: Dictionary = got.body
	if code == 200 and body.get("token", "") is String:
		token = String(body.token)
		token_until = _unix_of(String(body.get("expires_at", "")))
		steam_id = String(body.get("steam_id", ""))
		persona = String(body.get("persona", ""))
		print("[online] signed in as %s" % steam_id)
		if _want:
			_connect()
		return
	if code == 426:
		_fail(Lines.line("online", "update_game", "Update the game."))
	elif code == 403:
		_fail(String(body.get("message", "Banned.")))
	elif code == 401:
		_fail(Lines.line("online", "steam_ticket", "Steam sign-in failed."))
	else:
		_fail(Lines.line("online", "unreachable", "The lists aren't answering."))


func _fail(line: String) -> void:
	_signing = false
	link = Link.FAILED
	link_error = line
	_want = false
	# Off the line for good (refused, banned): no queue is running for this player any more.
	queued = PackedStringArray()
	prompt = {}
	print("[online] %s" % line)
	changed.emit()


## Seconds since the epoch of an ISO time the service wrote; an hour from now if unreadable.
static func _unix_of(iso: String) -> int:
	var t := iso.split(".")[0].replace("Z", "").split("+")[0]
	var unix := Time.get_unix_time_from_datetime_string(t) if t != "" else 0
	return unix if unix > 0 else int(Time.get_unix_time_from_system()) + 3600


# --- The socket ---

func _connect() -> void:
	if _ws != null and _ws_state in [WebSocketPeer.STATE_OPEN, WebSocketPeer.STATE_CONNECTING]:
		return
	_ws = WebSocketPeer.new()
	_ws.handshake_headers = PackedStringArray(["Authorization: Bearer %s" % token])
	_ws.inbound_buffer_size = 256 * 1024
	var ws_url := url.replace("https://", "wss://").replace("http://", "ws://") + "/v1/queue?build=" + _build.uri_encode()
	var err := _ws.connect_to_url(ws_url, TLSOptions.client() if ws_url.begins_with("wss://") else null)
	if err != OK:
		_fail(Lines.line("online", "unreachable", "The lists aren't answering."))
		return
	link = Link.CONNECTING
	_ws_state = WebSocketPeer.STATE_CONNECTING
	changed.emit()


func _close_socket() -> void:
	greeted = false
	if _ws != null:
		_ws.close()
	_ws = null
	_ws_state = WebSocketPeer.STATE_CLOSED
	if link in [Link.ONLINE, Link.CONNECTING]:
		link = Link.OFF
	changed.emit()


func _process(delta: float) -> void:
	if disabled or staged:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _ws != null:
		_ws.poll()
		var state := _ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN and _ws_state != WebSocketPeer.STATE_OPEN:
			link = Link.ONLINE
			greeted = false
			_next_ping = 0.0
			print("[online] queue connected")
		# Read whatever came, whatever the state: a last word ("closed", a ban's reason) can arrive in
		# the same poll as the close that follows it, and is the one message that matters most.
		while _ws != null and _ws.get_available_packet_count() > 0:
			var parsed: Variant = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
			if parsed is Dictionary:
				_on_message(parsed)
		if _ws == null:
			return
		if state == WebSocketPeer.STATE_OPEN:
			if now >= _next_ping:
				_next_ping = now + PING_SEC
				_send({"op": "ping", "t": Time.get_ticks_msec()})
		elif state == WebSocketPeer.STATE_CLOSED and _ws_state != WebSocketPeer.STATE_CLOSED:
			print("[online] queue connection closed: %d %s" % [_ws.get_close_code(), _ws.get_close_reason()])
			# Never opened: most likely the token was refused (its key rotated, or it ran out), so the
			# next try signs in afresh rather than presenting it again for ever.
			if _ws_state == WebSocketPeer.STATE_CONNECTING:
				token = ""
			_ws = null
			if link != Link.FAILED:
				link = Link.OFF
				if _want:
					_reconnect_at = now + RECONNECT_SEC
			changed.emit()
		_ws_state = state if _ws != null else WebSocketPeer.STATE_CLOSED
	if _reconnect_at > 0.0 and now >= _reconnect_at:
		_reconnect_at = -1.0
		if _want:
			_ensure()
	# Nobody on an online page, nothing queued, no prompt: let the service sleep.
	# A party (M28) keeps the line open too: the service holds it only while its people are connected.
	var needed := pages > 0 or not queued.is_empty() or not prompt.is_empty() or not requeue_after.is_empty() \
		or not lobby.is_empty() or not grand_draw.is_empty() or not party.is_empty()
	if needed:
		_idle_since = -1.0
	elif _want:
		if _idle_since < 0.0:
			_idle_since = now
		elif now - _idle_since >= LINGER_SEC:
			_want = false
			_close_socket()
	if not prompt.is_empty() and Time.get_ticks_msec() > int(prompt.deadline_msec) + 3000 and not bool(prompt.get("you", false)):
		# The service will have taken it away; tidy up if its word was lost.
		prompt = {}
		changed.emit()


func _send(message: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(message))


func _on_message(m: Dictionary) -> void:
	var op := String(m.get("op", ""))
	match op:
		"hello":
			greeted = true
			steam_id = String(m.get("steam_id", steam_id))
			can_queue = bool(m.get("can_queue", false))
			why_not = String(m.get("why", "")) if m.get("why") is String else ""
			standing = m.get("standing", {}) if m.get("standing") is Dictionary else {}
			standing_2v2 = m.get("standing_2v2", {}) if m.get("standing_2v2") is Dictionary else {}
			knight_sec = int(m.get("knight_sec", knight_sec))
			switches = m.get("queues", {}) if m.get("queues") is Dictionary else {}
			if not requeue_after.is_empty() and can_queue:
				var again := requeue_after
				requeue_after = PackedStringArray()
				# A couch pair goes back in as the pair it was (M28).
				if Array(again) == ["casual_2v2"] and not couch.is_empty():
					queue(again, String(couch.get("name", "")), couch.get("devices", []))
				else:
					queue(again)
		"status":
			var list := PackedStringArray()
			for q: Variant in m.get("queued", []):
				list.append(String(q))
			if list.is_empty():
				since_msec = 0
			elif queued.is_empty() or since_msec == 0:
				since_msec = Time.get_ticks_msec() - maxi(0, int(m.get("now", 0)) - int(m.get("since", 0)))
			queued = list
			searching = m.get("searching", {}) if m.get("searching") is Dictionary else {}
			servers_busy = bool(m.get("servers_busy", false))
		"found":
			var fresh: bool = prompt.is_empty() or String(prompt.get("id", "")) != String(m.get("id", ""))
			if fresh and not queued.is_empty():
				last_queues = queued
			prompt = {"id": String(m.get("id", "")), "mode": String(m.get("mode", "casual")),
				"deadline_msec": Time.get_ticks_msec() + int(m.get("seconds", 15)) * 1000,
				"count": int(m.get("count", 0)), "of": int(m.get("of", 2)), "you": bool(m.get("you", false)),
				"busy": bool(m.get("busy", false)),
				# A 2v2's (M28): the seat, and who rides beside.
				"team": int(m.get("team", 1)), "seat": String(m.get("seat", "primary")),
				"partner": String(m.get("partner", "")) if m.get("partner") is String else ""}
			queued = PackedStringArray()
			print("[online] match found: %s" % prompt.mode)
			if fresh:
				found.emit(String(prompt.mode))
		"accepted":
			if not prompt.is_empty():
				prompt["count"] = int(m.get("count", 0))
				prompt["you"] = bool(m.get("you", prompt.get("you", false)))
		"busy":
			if not prompt.is_empty():
				prompt["busy"] = true
		"ready":
			var mode := String(m.get("mode", "casual"))
			var address := String(m.get("address", ""))
			var ticket := String(m.get("ticket", ""))
			var match_id := String(m.get("match", ""))
			var players := clampi(int(m.get("players", 1)), 1, 2)
			if _ridden.has(match_id):
				print("[online] %s was ridden already; not again" % match_id)
				return
			prompt = {}
			queued = PackedStringArray()
			if address == "" or ticket == "":
				said.emit(Lines.line("online", "server_failed", "Server failed. Back in queue."))
			else:
				riding = mode
				riding_team = int(m.get("team", 1))
				_ridden[match_id] = true
				print("[online] riding %s %dv%d at %s%s" % [mode, riding_team, riding_team, address,
					" with the couch's second" if players > 1 else ""])
				ride.emit(intent_for(mode, address, ticket, players))
		"requeued":
			# Back at the front of the queues it came from, said at once rather than at the next status.
			prompt = {}
			var back := PackedStringArray()
			for q: Variant in m.get("queues", []):
				back.append(String(q))
			if not back.is_empty():
				queued = back
			said.emit(String(m.get("message", "")))
		"removed":
			prompt = {}
			said.emit(String(m.get("message", "")))
		"error":
			said.emit(String(m.get("message", "")))
		"closed":
			prompt = {}
			queued = PackedStringArray()
			_fail(String(m.get("message", "")))
			_close_socket()
		"pong":
			ping_ms = Time.get_ticks_msec() - int(m.get("t", Time.get_ticks_msec()))
		# 2v2's parties (M28).
		"party":
			party = m.duplicate(true) if String(m.get("code", "")) != "" else {}
			if not party.is_empty():
				couch = {}
		"party_said":
			said.emit(String(m.get("message", "")))
		# The Grand Tourney (M27).
		"grand_lobby":
			lobby = m.duplicate(true)
			_lobby_skew_msec = int(Time.get_unix_time_from_system() * 1000.0) - int(m.get("now", 0))
			if String(lobby.get("state", "")) == "open":
				grand_draw = {}
		"grand_draw":
			grand_draw = m.duplicate(true)
			print("[online] the Grand Tourney's draw: seed %d, %d people" % [int(m.get("seed", 0)),
				(m.get("entrants", []) as Array).size() if m.get("entrants") is Array else 0])
			drawn.emit()
		"grand_said":
			said.emit(String(m.get("message", "")))
		"grand_left":
			lobby = {}
			grand_draw = {}
			var line := String(m.get("message", ""))
			if line != "":
				said.emit(line)
		"grand_ride":
			var at := String(m.get("address", ""))
			var tk := String(m.get("ticket", ""))
			var mid := String(m.get("match", ""))
			if _ridden.has(mid):
				return
			var guest := _grand_guest()
			var team := int(lobby.get("team", 1))
			lobby = {}
			if at != "" and tk != "":
				riding = "grand"
				riding_team = team
				_ridden[mid] = true
				print("[online] riding the Grand Tourney at %s" % at)
				ride.emit(intent_for("grand", at, tk, 2 if guest else 1))
	changed.emit()


## The ride to a matchmade server: one person, at this machine's menu device - or a couch pair's two
## (M28), at the devices they claimed on the queue page.
func intent_for(mode: String, address: String, ticket: String, players := 1) -> Dictionary:
	var host := address
	var port := ServerOrders.DEFAULT_PORT
	var colon := address.rfind(":")
	if colon > 0:
		host = address.left(colon)
		port = int(address.substr(colon + 1))
	var device: Dictionary = MenuMemory.last_devices[0] if not MenuMemory.last_devices.is_empty() else MenuMemory.menu_device
	var devices: Array = [device]
	if players > 1 and (couch.get("devices", []) as Array).size() >= 2:
		devices = (couch.devices as Array).slice(0, 2)
	return {"mode": "join", "address": host, "port": port, "ticket": ticket, "matchmade": mode, "devices": devices}


# --- What a player does ---

# --- The Grand Tourney's lobbies (M27) ---

## FIND A TOURNEY: a public lobby, 1v1 or 2v2 (M28). A lobby and the joust queues don't mix: the
## service takes the player out of them (settled at Start M27), and the page asked first.
func grand_find(team := 1) -> void:
	_lobby_op({"op": "grand_find", "team": team})


## A 2v2 solo's pick of seat in a lobby (M28).
func grand_role(pick: String) -> void:
	if ROLES.has(pick):
		role = pick
		_send({"op": "grand_role", "role": pick})


## A couch pair in a 2v2 lobby (M28): the second player's name and both devices, or "" to go back to one.
func grand_couch(name: String, devices: Array = []) -> void:
	couch = {"name": name, "devices": devices.duplicate()} if name != "" else {}
	_send({"op": "grand_couch", "name": name if name != "" else null})


## Whether this machine rides a 2v2 Grand Tourney as a couch pair (M28): the lobby says so.
func _grand_guest() -> bool:
	var me_in := lobby_me()
	return String(me_in.get("couch", "")) != "" and not couch.is_empty()


## OPEN A LOBBY: a private one, with a code.
func grand_open() -> void:
	_lobby_op({"op": "grand_open"})


## JOIN BY CODE.
func grand_join(code: String) -> void:
	_lobby_op({"op": "grand_join", "code": LobbyCode.normalize(code)})


func grand_ready(ready: bool) -> void:
	_send({"op": "grand_ready", "ready": ready})


## A private leader's rows, as TourneyConfig.to_dict names them.
func grand_rules(rules: Dictionary) -> void:
	_send({"op": "grand_rules", "rules": rules})


func grand_kick(steam_id_of: String) -> void:
	_send({"op": "grand_kick", "steam_id": steam_id_of})


func grand_leave() -> void:
	if lobby.is_empty() and grand_draw.is_empty():
		return
	_send({"op": "grand_leave"})
	lobby = {}
	grand_draw = {}
	changed.emit()


func _lobby_op(m: Dictionary) -> void:
	if staged:
		return
	_want = true
	queued = PackedStringArray()
	_send(m)


func in_lobby() -> bool:
	return not lobby.is_empty()


## The lobby's own entry for this player, or empty.
func lobby_me() -> Dictionary:
	for member: Variant in lobby.get("members", []):
		if member is Dictionary and bool((member as Dictionary).get("you", false)):
			return member as Dictionary
	return {}


## Seconds until [param member] is removed for being unready, or -1 for no deadline.
func lobby_deadline(member: Dictionary) -> int:
	var d := int(member.get("deadline", 0))
	if d <= 0:
		return -1
	var now := int(Time.get_unix_time_from_system() * 1000.0) - _lobby_skew_msec
	return maxi(0, ceili((d - now) / 1000.0))


## The bracket the service's seed draws, as every client and the server draw it (settled at Start
## M27), or null before the lobby starts.
func grand_tourney() -> Tourney:
	if grand_draw.is_empty():
		return null
	var c: Variant = grand_draw.get("config", {})
	var people: Variant = grand_draw.get("entrants", [])
	return Tourney.draw_grand(TourneyConfig.from_dict(c as Dictionary if c is Dictionary else {}),
		int(grand_draw.get("seed", 0)), people as Array if people is Array else [])


## This player's place in a drawn tourney, by player index.
func grand_player(t: Tourney) -> int:
	return t.player_of(steam_id) if t != null else -1


## Join [param modes], on top of any queue already running (settled at Start M26: both at once). In
## 2v2 (M28) a solo's [member role] goes with it; a couch pair names its second player
## ([param couch_name]) and the two devices they ride on.
func queue(modes: PackedStringArray, couch_name := "", couch_devices: Array = []) -> void:
	if staged:
		return
	_want = true
	var m := {"op": "join", "queues": Array(modes), "role": role}
	if couch_name != "":
		m["couch"] = couch_name
		couch = {"name": couch_name, "devices": couch_devices.duplicate()}
	else:
		couch = {}
	_send(m)


# --- 2v2's parties (M28, settled at Start M28) ---

## INVITE A PARTNER's first half: a party under a code, to be sent by Steam or read out.
func party_open() -> void:
	if staged:
		return
	_want = true
	_send({"op": "party_open"})


## JOIN BY CODE: a friend's party, as its second.
func party_join(code: String) -> void:
	if staged:
		return
	_want = true
	_send({"op": "party_join", "code": LobbyCode.normalize(code)})


func party_leave() -> void:
	_send({"op": "party_leave"})
	party = {}
	changed.emit()


## SWAP: who rides primary changes. Either member may press it.
func party_swap() -> void:
	_send({"op": "party_swap"})


## In a party of two: queued, and matched, as one team.
func in_party() -> bool:
	return (party.get("members", []) as Array).size() >= 2


## The other member of the party, or empty.
func party_partner() -> Dictionary:
	for member: Variant in party.get("members", []):
		if member is Dictionary and not bool((member as Dictionary).get("you", false)):
			return member as Dictionary
	return {}


## This player's seat in the party: "primary" or "second".
func party_seat() -> String:
	for member: Variant in party.get("members", []):
		if member is Dictionary and bool((member as Dictionary).get("you", false)):
			return String((member as Dictionary).get("seat", "primary"))
	return "primary"


## Leave [param modes], or every queue.
func cancel(modes := PackedStringArray()) -> void:
	_send({"op": "leave", "queues": Array(modes)})
	if modes.is_empty():
		queued = PackedStringArray()
	changed.emit()


func accept() -> void:
	_send({"op": "accept"})


func decline() -> void:
	_send({"op": "decline"})
	prompt = {}
	changed.emit()


func is_queued(mode := "") -> bool:
	return queued.has(mode) if mode != "" else not queued.is_empty()


## Seconds in the queue so far.
func waited() -> int:
	return 0 if since_msec == 0 else int((Time.get_ticks_msec() - since_msec) / 1000)


## Seconds left on the accept prompt.
func prompt_left() -> int:
	return 0 if prompt.is_empty() else maxi(0, ceili((int(prompt.deadline_msec) - Time.get_ticks_msec()) / 1000.0))


func high_ping() -> bool:
	return ping_ms > HIGH_PING_MS


## "Casual", "Ranked", "Casual + Ranked", "Casual 2v2" (M28).
static func queues_label(list: PackedStringArray) -> String:
	var names := PackedStringArray()
	for q in QUEUES:
		if list.has(q):
			names.append(queue_name(q))
	return " + ".join(names)


## "Casual", "Ranked 2v2".
static func queue_name(q: String) -> String:
	return q.trim_suffix("_2v2").capitalize() + (" 2v2" if q.ends_with("_2v2") else "")


## The queue a page of [param mode] means at [param team]: "casual", "ranked_2v2".
static func queue_of(mode: String, team: int) -> String:
	return mode + ("_2v2" if team == 2 else "")


static func clock_text(seconds: int) -> String:
	return "%d:%02d" % [seconds / 60, seconds % 60]


# --- Discord (settled at Start M26: the player's own tier in ranked) ---

## "In the ranked queue · Knight II", or empty when not queued.
func queue_line() -> String:
	if queued.is_empty():
		return ""
	# 2v2 (settled at Start M28): "In the 2v2 queue", with the 2v2 tier in ranked.
	var two := Array(queued).all(func(q: String) -> bool: return q.ends_with("_2v2"))
	var line := ""
	if two:
		line = Lines.line("discord", "queue_2v2", "In the 2v2 queue")
		if queued.has("ranked_2v2") and String(standing_2v2.get("label", "")) != "":
			line += " · %s" % standing_2v2.label
		return line
	# By mode, not by queue: ranked and ranked 2v2 at once (a solo at Either) is the ranked queue.
	var modes := PackedStringArray()
	for q in queued:
		var m := q.trim_suffix("_2v2")
		if not modes.has(m):
			modes.append(m)
	line = "In the casual and ranked queues" if modes.size() > 1 else "In the %s queue" % modes[0]
	if queued.has("ranked") and String(standing.get("label", "")) != "":
		line += " · %s" % standing.label
	return line


## "In a Grand Tourney lobby (3/8)" (M27), or empty when in none.
func lobby_line() -> String:
	if lobby.is_empty():
		return ""
	# A 2v2's places are teams (M28).
	var places := (lobby.get("teams", []) as Array).size() if int(lobby.get("team", 1)) == 2 and lobby.get("teams") is Array \
		else (lobby.get("members", []) as Array).size()
	return Lines.line("discord", "grand_lobby", "In a Grand Tourney lobby (%d/%d)") % [places, int(lobby.get("max", 8))]


## "Ranked Joust · Knight II · Rain, dusk" or "Casual Joust 1v1 · Rain, dusk".
func match_line(conditions: String) -> String:
	var line := "Ranked Joust · %s" % String(standing.get("label", "Unranked")) if riding == "ranked" else "Casual Joust 1v1"
	# 2v2 (settled at Start M28): "Casual 2v2 · Rain, dusk", "Ranked 2v2 · Knight II · Rain, dusk".
	if riding_team == 2:
		line = "Ranked 2v2 · %s" % String(standing_2v2.get("label", "Unranked")) if riding == "ranked" else "Casual 2v2"
	return line + (" · %s" % conditions if conditions != "" else "")


# --- The ladder's reads ---

## A REST call to the service: {code, body}. A coroutine. [param auth]: with the player's token.
func request(method: String, path: String, body: Variant = null, timeout := REST_TIMEOUT_SEC, auth := true,
		retried := false) -> Dictionary:
	if url == "" or staged:
		return {"code": 0, "body": {}}
	if auth and (token == "" or token_until - int(Time.get_unix_time_from_system()) < 60):
		if not _signing:
			_sign_in()
		while _signing:
			await get_tree().process_frame
		if token == "":
			return {"code": 0, "body": {}}
	var http := HTTPRequest.new()
	http.timeout = timeout
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if auth:
		headers.append("Authorization: Bearer %s" % token)
	var kind := HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET
	var err := http.request(url + path, headers, kind, JSON.stringify(body) if body != null else "")
	if err != OK:
		http.queue_free()
		return {"code": 0, "body": {}}
	var got: Array = await http.request_completed
	http.queue_free()
	var parsed: Variant = JSON.parse_string((got[3] as PackedByteArray).get_string_from_utf8())
	var code := int(got[1]) if int(got[0]) == HTTPRequest.RESULT_SUCCESS else 0
	# A token the service no longer believes (its signing key rotated): sign in again, once.
	if code == 401 and auth and not retried:
		token = ""
		return await request(method, path, body, timeout, auth, true)
	return {"code": code, "body": parsed if parsed is Dictionary else {}}


## The player's ranked standing and records, into [member me] and [member standing].
func fetch_me() -> Dictionary:
	if staged:
		return me
	var got := await request("GET", "/v1/ranked/me")
	if int(got.code) == 200:
		me = got.body
		if me.get("standing") is Dictionary:
			standing = me.standing
			standing["label"] = String(me.get("label", standing.get("label", "")))
		if me.get("standing_2v2") is Dictionary:
			standing_2v2 = me.standing_2v2
			standing_2v2["label"] = String(me.get("label_2v2", standing_2v2.get("label", "")))
		changed.emit()
	return me


## The top 100 of the 1v1 ladder, or the 2v2's ([param team] 2, M28).
func fetch_top(team := 1) -> Dictionary:
	if staged:
		return get_meta(&"staged_top_2v2" if team == 2 and has_meta(&"staged_top_2v2") else &"staged_top", {})
	var got := await request("GET", "/v1/ranked/top" + ("?ladder=2v2" if team == 2 else ""))
	return got.body if int(got.code) == 200 else {}


## A mode's history; [param team] 1 or 2 for one size only (M28), 0 for both.
func fetch_history(mode: String, team := 0) -> Dictionary:
	if staged:
		return get_meta(&"staged_history", {})
	var got := await request("GET", "/v1/history?mode=%s%s" % [mode, "&team=%d" % team if team > 0 else ""])
	return got.body if int(got.code) == 200 else {}


## How a matchmade match moved this player's rating, once the server's result is in: the
## service's "rating" ({before, after, up, promoted, placed, placement, of}), {} for one that moved
## nothing, or {"pending": true} if the result never came in time.
func match_rating(match_id: String) -> Dictionary:
	for i in 30:
		var got := await request("GET", "/v1/matches/%s" % match_id.uri_encode())
		var state := String(got.body.get("state", "")) if int(got.code) == 200 else ""
		if state in ["concluded", "void", "failed"]:
			if got.body.get("rating") is Dictionary:
				return got.body.rating
			# A ranked 2v2's stayer whose partner left (settled at Start M28): no loss.
			if bool(got.body.get("spared", false)):
				return {"spared": true}
			return {}
		if not is_inside_tree():
			return {}
		await get_tree().create_timer(2.0).timeout
	return {"pending": true}


## The line a Reckoning shows under the score: "Knight II ↑", "Promoted: Knight I", "Placement 4/5".
## Arrows, not triangles: the generated pixel face has ↑ and ↓ and no ▲ (a picture showed the boxes).
static func rating_line(r: Dictionary) -> String:
	if r.is_empty() or r.has("pending"):
		return ""
	if bool(r.get("spared", false)):
		return Lines.line("online", "spared", "Partner left. No loss.")
	if bool(r.get("placed", false)):
		return Lines.line("online", "placed", "Placed: %s") % String(r.get("after", ""))
	if r.get("placement") is float or r.get("placement") is int:
		return Lines.line("online", "placement", "Placement %d/%d") % [int(r.placement), int(r.get("of", 5))]
	if bool(r.get("promoted", false)):
		return Lines.line("online", "promoted", "Promoted: %s") % String(r.get("after", ""))
	if bool(r.get("demoted", false)):
		return Lines.line("online", "demoted", "Down to %s") % String(r.get("after", ""))
	return "%s %s" % [String(r.get("after", "")), "↑" if bool(r.get("up", true)) else "↓"]


## Back on the menus after a matchmade ride.
func came_back() -> void:
	riding = ""
	riding_team = 1
	grand_draw = {}
	changed.emit()
