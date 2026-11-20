extends Node
## Everything this game asks of Steam (M23; autoload "SteamLink"): who is playing, the lobby an
## Open Field room is found through, invites both ways, the friends to invite, a ticket for the Web
## API, and Steam's keyboard on a Deck. Matchmade play (M24-M28) builds on the same identity.
##
## [b]Optional all the way down, as Discord is.[/b] GodotSteam is fetched by
## tools/setup_steam.sh into a gitignored folder and may simply not be there, so this script never
## names its classes: the [code]Steam[/code] singleton is looked up by name and called dynamically,
## and the transport makes its peer with [method ClassDB.instantiate]. Off - and everything else
## unchanged - when the extension is missing, when Steam is not running, on a headless run or in a
## harness scene unless [code]--steam[/code] asks, and with [code]--no-steam[/code].
##
## [b]App 480 (Spacewar), as one setting[/b] ([constant APP_ID]). Until the game has an App ID of
## its own, Steam shows a player as "playing Spacewar" and its rich presence is not ours to set;
## Discord's is unchanged. A Steam invite opened while the game is not running would launch
## Spacewar, so invites are for a game that is already up.
##
## [b]The stand-in[/b] ([code]--fake-steam=ACCOUNT[:NAME][/code]) is for the checks: up, with a
## made-up SteamID and name, and no Steam at all. [SteamTransport] carries it over ENet on loopback
## with SteamIDs for addresses, and a stand-in lobby's code names its owner (see
## [method LobbyCode.stand_in_lobby]), so a code can be joined with nothing to look up.

## Up, down, a name, a lobby or a lobby code changed: pages showing any of it rebuild.
signal changed()
## A friend invited this player to their room while the game is running (Steam's LobbyInvite).
signal invited(from_id: int, lobby_id: int)
## The player accepted an invite or pressed Join Game in Steam's own UI, or the game was launched
## with [code]+connect_lobby[/code]: they mean to go now.
signal join_asked(lobby_id: int)

## Spacewar, the app id Valve lets anybody test against. One setting, so an App ID of our own is a
## one-line change (docs/DESIGN.md, "Online play").
const APP_ID := 480
## A lobby's key saying it is ours, and which build opened it: app 480 is shared with everyone.
const LOBBY_KEY := "qsj"
## How long a lobby join is waited for before it is called a failure.
const JOIN_TIMEOUT_SEC := 10.0
## Steam's lobby type for an Open Field room: anyone with the code (decided at Start M23), and
## friends through Steam's Join Game. Never searched for: the code is the id.
const LOBBY_PUBLIC := 2
const FRIEND_FLAG_IMMEDIATE := 4
const PERSONA_STATE_OFFLINE := 0
## Steam's join responses (EChatRoomEnterResponse), as the words a joiner reads.
const ENTER_WORDS := {
	2: "No room with that code.",
	3: "Not allowed in that room.",
	4: "That room is full.",
	6: "Barred from that room.",
	10: "Barred from that room.",
	11: "Barred from that room.",
}

## Whether Steam is up for this run (the stand-in counts).
var up := false
## The stand-in for the checks. See the class comment.
var fake := false
## Why Steam is off, as a page says it: "Steam is not running." Empty while up.
var off_reason := "Steam is not running."
## This player's SteamID and Steam name, while up.
var steam_id := 0
var persona := ""
## The lobby this machine is in, or 0, and whether it opened it.
var lobby_id := 0
var lobby_owned := false
## The SteamID of the game's host this machine is attached to (its own while hosting), so the lobby
## can be handed to whoever M9 elects after a migration. Set by [SteamTransport].
var host_id := 0
## A lobby the game was launched to join (+connect_lobby), taken once by Boot.
var launch_lobby := 0
## The last invite not yet answered, {"from", "lobby"}, or empty: a match shows it on its pause
## menu (decided at Start M23: asked first).
var pending_invite := {}
## --steam-log: print what Steam is asked and what it answers.
var log_calls := false

var _steam: Object = null
## The stand-in's friends ([code]--fake-friends=A,B*[/code], a star for one playing app 480): the
## friend list and the invite flow, photographed and checked without Steam.
var _fake_friends: Array = []
## The coroutine waiting on a lobby join, as {"lobby", "done", "result"}.
var _joining := {}
var _opening := false
var _keyboard_done := Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	log_calls = "--steam-log" in args
	for arg in args:
		if arg.begins_with("--fake-steam="):
			_start_stand_in(arg.get_slice("=", 1))
			return
	if "--no-steam" in args:
		print("Steam off: --no-steam")
		_off("Steam is not running.")
		return
	# A headless run or a harness scene has nobody to speak for, and the player's friends would see
	# them "playing Spacewar" for the length of a check. --steam overrides it, for the live check.
	if not "--steam" in args and (DisplayServer.get_name() == "headless" or _harness()):
		print("Steam off: %s run (GodotSteam %s)" % ["headless" if DisplayServer.get_name() == "headless" \
			else "harness", "loaded" if Engine.has_singleton("Steam") else "not installed"])
		_off("Steam is not running.")
		return
	if not Engine.has_singleton("Steam"):
		print("Steam off: GodotSteam is not installed (tools/setup_steam.sh)")
		_off("Steam is not running.")
		return
	_steam = Engine.get_singleton("Steam")
	var result: Dictionary = _steam.call("steamInitEx", APP_ID, false)
	var status := int(result.get("status", 1))
	if status != 0:
		print("Steam off: %s" % String(result.get("verbal", "init failed")))
		_steam = null
		_off("Steam is not running.")
		return
	up = true
	off_reason = ""
	steam_id = int(_steam.call("getSteamID"))
	persona = String(_steam.call("getPersonaName"))
	print("Steam: up as app %d" % APP_ID)
	_wire()
	_read_launch_lobby()


func _exit_tree() -> void:
	if _steam != null:
		leave_lobby()
		_steam.call("steamShutdown")
		_steam = null


func _process(_delta: float) -> void:
	if _steam != null:
		_steam.call("run_callbacks")


## Whether this run is a harness or a tool rather than the game: a scene or a script named on the
## command line. The game itself starts at the project's main scene and names neither.
static func _harness() -> bool:
	for word in OS.get_cmdline_args():
		if word.ends_with(".tscn") or word.ends_with(".scn") or word in ["-s", "--script"]:
			return true
	return false


func _off(reason: String) -> void:
	up = false
	off_reason = reason


## The stand-in (the checks): "ACCOUNT" or "ACCOUNT:NAME".
func _start_stand_in(spec: String) -> void:
	var account := int(spec.get_slice(":", 0))
	fake = true
	up = true
	off_reason = ""
	steam_id = LobbyCode.steam_id_of(account)
	persona = spec.get_slice(":", 1) if spec.contains(":") else "Rider%d" % account
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fake-friends="):
			var names := arg.get_slice("=", 1).split(",", false)
			for i in names.size():
				_fake_friends.append({"id": LobbyCode.steam_id_of(1000 + i),
					"name": names[i].trim_suffix("*"), "playing": names[i].ends_with("*")})
	print("Steam: stand-in as account %d" % account)


func _wire() -> void:
	for pair: Array in [
		["lobby_created", _on_lobby_created], ["lobby_joined", _on_lobby_joined],
		["lobby_chat_update", _on_lobby_chat_update], ["lobby_data_update", _on_lobby_data_update],
		["lobby_invite", _on_lobby_invite], ["join_requested", _on_join_requested],
		["join_game_requested", _on_join_game_requested],
		["gamepad_text_input_dismissed", _on_keyboard_dismissed],
	]:
		if _steam.has_signal(String(pair[0])):
			_steam.connect(String(pair[0]), pair[1] as Callable)


## +connect_lobby on the command line: what Steam launches a game with when an invite is accepted
## from outside it. Read once; Boot takes it.
func _read_launch_lobby() -> void:
	var words := OS.get_cmdline_args()
	var from_steam := String(_steam.call("getLaunchCommandLine")) if _steam != null else ""
	if from_steam != "":
		words = PackedStringArray(Array(words) + Array(from_steam.split(" ", false)))
	launch_grand = grand_code_in(" ".join(words))
	launch_party = party_code_in(" ".join(words))
	for i in words.size() - 1:
		if words[i] == "+connect_lobby" and words[i + 1].is_valid_int():
			launch_lobby = int(words[i + 1])
			return


# --- The lobby: an Open Field room's door on Steam ---

## Open a lobby for the room this machine now hosts, unless it is in one already - a migrated
## host keeps the room's lobby, and the code with it.
func open_lobby(max_members: int) -> void:
	if not up or lobby_id != 0 or _opening:
		return
	if fake:
		lobby_id = LobbyCode.stand_in_lobby(steam_id)
		lobby_owned = true
		print("[steam] lobby open, code %s" % lobby_code())
		changed.emit.call_deferred()
		return
	_opening = true
	_steam.call("createLobby", LOBBY_PUBLIC, clampi(max_members, 2, 250))
	_say("createLobby")


func _on_lobby_created(connect: int, id: int) -> void:
	_opening = false
	if connect != 1:
		print("[steam] no lobby: result %d" % connect)
		return
	# The room closed while Steam was making it. The transport, not is_up: Steam may answer before the
	# session has finished starting, but never before the transport is in place (same frame).
	if NetClock.transport == null or not NetClock.is_server or not NetClock.is_steam():
		_steam.call("leaveLobby", id)
		return
	lobby_id = id
	lobby_owned = true
	_steam.call("setLobbyData", id, LOBBY_KEY, _build())
	_steam.call("setLobbyJoinable", id, true)
	print("[steam] lobby open, code %s" % lobby_code())
	changed.emit()


## Join the lobby [param id] and say who owns it: {"ok", "owner", "why"}. The owner is the game's
## host, which is what the transport dials. A coroutine.
func enter_lobby(id: int) -> Dictionary:
	if not up:
		return {"ok": false, "owner": 0, "why": off_reason}
	if id <= 0:
		return {"ok": false, "owner": 0, "why": "No room with that code."}
	if fake:
		lobby_id = id
		lobby_owned = false
		await get_tree().process_frame
		return {"ok": true, "owner": LobbyCode.stand_in_owner(id), "why": ""}
	if lobby_id != 0 and lobby_id != id:
		leave_lobby()
	var waiting := {"lobby": id, "done": false, "result": {}}
	_joining = waiting
	_steam.call("joinLobby", id)
	_say("joinLobby")
	var deadline := Time.get_ticks_msec() + int(JOIN_TIMEOUT_SEC * 1000)
	while not waiting.done and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _joining == waiting:
		_joining = {}
	if not waiting.done:
		return {"ok": false, "owner": 0, "why": "No answer from Steam."}
	return waiting.result


func _on_lobby_joined(lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if _joining.is_empty() or int(_joining.lobby) != lobby:
		return
	var result := {"ok": false, "owner": 0, "why": ""}
	if response != 1:
		result.why = String(ENTER_WORDS.get(response, "Could not join that room."))
	elif String(_steam.call("getLobbyData", lobby, LOBBY_KEY)) == "":
		# Somebody else's Spacewar lobby: app 480 is shared.
		_steam.call("leaveLobby", lobby)
		result.why = "No room with that code."
	elif String(_steam.call("getLobbyData", lobby, LOBBY_KEY)) != _build():
		_steam.call("leaveLobby", lobby)
		result.why = "That room runs another version."
	else:
		lobby_id = lobby
		lobby_owned = false
		result.ok = true
		result.owner = int(_steam.call("getLobbyOwner", lobby))
		changed.emit()
	_joining.result = result
	_joining.done = true


## Leave the lobby, if in one. Called when the session ends on purpose (NetClock.close), never on
## a migration, which keeps it.
func leave_lobby() -> void:
	if lobby_id == 0:
		return
	if _steam != null:
		_steam.call("leaveLobby", lobby_id)
	_say("leaveLobby")
	lobby_id = 0
	lobby_owned = false
	host_id = 0
	changed.emit()


## The room's code ("K7QM-2XA9"), its lobby id in digits when it has no short one, or empty
## outside a lobby.
func lobby_code() -> String:
	if lobby_id == 0:
		return ""
	var code := LobbyCode.encode(lobby_id)
	return code if code != "" else str(lobby_id)


## The SteamID that owns the lobby, or 0.
func lobby_owner() -> int:
	if lobby_id == 0:
		return 0
	if fake:
		return LobbyCode.stand_in_owner(lobby_id)
	return int(_steam.call("getLobbyOwner", lobby_id))


## Who the game's host is now (its own id while hosting). [SteamTransport] calls this on every
## session it brings up, including a migrated one.
func attach(host: int) -> void:
	host_id = host
	_hand_lobby_to_host()


## [b]Steam picks its own new owner when a host's process dies, and M9 elects its own.[/b] They
## need not agree, and joiners dial the owner - so whoever Steam picked hands the lobby to the
## game's host. Only the owner may, so every member checks whenever the lobby changes.
func _hand_lobby_to_host() -> void:
	if not up or fake or lobby_id == 0 or host_id == 0:
		return
	var owner := lobby_owner()
	lobby_owned = owner == steam_id
	if owner == steam_id and host_id != steam_id:
		_steam.call("setLobbyOwner", lobby_id, host_id)
		print("[steam] handing the lobby to the new host")


func _on_lobby_chat_update(lobby: int, _changed: int, _making: int, _state: int) -> void:
	if lobby == lobby_id:
		_hand_lobby_to_host()
		changed.emit()


func _on_lobby_data_update(_success: int, lobby: int, member: int) -> void:
	if lobby == lobby_id and member == lobby:
		_hand_lobby_to_host()


# --- Invites ---

## Invite a friend to this machine's lobby. False if there is no lobby to invite them to.
func invite(friend: int) -> bool:
	if not up or lobby_id == 0:
		return false
	if fake:
		print("[steam] stand-in invite sent")
		return true
	return bool(_steam.call("inviteUserToLobby", lobby_id, friend))


## Whether Steam's overlay is drawing over this game: only then can its invite dialog open.
func overlay_up() -> bool:
	return _steam != null and bool(_steam.call("isOverlayEnabled"))


## Open Steam's own invite dialog for the lobby (decided at Start M23: both it and the list).
func overlay_invite() -> void:
	if overlay_up() and lobby_id != 0:
		_steam.call("activateGameOverlayInviteDialog", lobby_id)


## Online friends, by name: [{"id", "name", "playing"}], "playing" when they are in app 480.
func friends() -> Array:
	var out: Array = []
	if fake:
		out = _fake_friends.duplicate(true)
	elif _steam == null:
		return out
	var count := int(_steam.call("getFriendCount", FRIEND_FLAG_IMMEDIATE)) if _steam != null else 0
	for i in count:
		var id := int(_steam.call("getFriendByIndex", i, FRIEND_FLAG_IMMEDIATE))
		if int(_steam.call("getFriendPersonaState", id)) == PERSONA_STATE_OFFLINE:
			continue
		var game: Dictionary = _steam.call("getFriendGamePlayed", id)
		out.append({"id": id, "name": String(_steam.call("getFriendPersonaName", id)),
			"playing": int(game.get("id", 0)) == APP_ID})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.playing) != bool(b.playing):
			return bool(a.playing)
		return String(a.name).nocasecmp_to(String(b.name)) < 0)
	return out


## A Steam name by SteamID, or empty.
func name_of(id: int) -> String:
	if id == steam_id:
		return persona
	for f: Dictionary in _fake_friends:
		if int(f.id) == id:
			return String(f.name)
	if _steam == null:
		return ""
	return String(_steam.call("getFriendPersonaName", id))


func _on_lobby_invite(inviter: int, lobby: int, game: int) -> void:
	if game != APP_ID and game != 0:
		return
	print("[steam] an invite arrived")
	pending_invite = {"from": inviter, "lobby": lobby}
	invited.emit(inviter, lobby)


# --- The Grand Tourney's invites (M27, settled at Start M27) ---

## A Grand Tourney's code arrived by Steam: an accepted game invite, or a launch Steam made for one.
signal grand_asked(code: String)
## The code a launch carried (+qsj_grand CODE), for Boot to take once.
var launch_grand := ""


## Steam's game invite to [param friend], carrying the private lobby's [param code]: accepted, Steam
## hands the code to the friend's game, or starts it with the code.
func invite_to_grand(friend: int, code: String) -> bool:
	if not up or code == "":
		return false
	if fake:
		print("[steam] stand-in Grand Tourney invite sent: %s" % code)
		return true
	return bool(_steam.call("inviteUserToGame", friend, "+qsj_grand %s" % LobbyCode.normalize(code)))


func _on_join_game_requested(_friend: int, connect: String) -> void:
	# A partner's party (M28) rides the same invite, under its own word.
	var party := party_code_in(connect)
	if party != "":
		print("[steam] a party invite was taken")
		party_asked.emit(party)
		return
	var code := grand_code_in(connect)
	print("[steam] a Grand Tourney invite was taken")
	if code != "":
		grand_asked.emit(code)


# --- 2v2's parties (M28, settled at Start M28: a code, invited by Steam) ---

## A party's code arrived by Steam: an accepted game invite, or a launch Steam made for one.
signal party_asked(code: String)
## The code a launch carried (+qsj_party CODE), for Boot to take once.
var launch_party := ""


## INVITE A PARTNER: Steam's game invite to [param friend], carrying the party's [param code].
func invite_to_party(friend: int, code: String) -> bool:
	if not up or code == "":
		return false
	if fake:
		print("[steam] stand-in party invite sent: %s" % code)
		return true
	return bool(_steam.call("inviteUserToGame", friend, "+qsj_party %s" % LobbyCode.normalize(code)))


## "+qsj_party K7QM2XA9" -> "K7QM2XA9".
static func party_code_in(text: String) -> String:
	var words := text.split(" ", false)
	for i in words.size() - 1:
		if words[i] == "+qsj_party":
			return LobbyCode.normalize(words[i + 1])
	return ""


## The code in a connect string or command line: "+qsj_grand K7QM2XA9" -> "K7QM2XA9".
static func grand_code_in(text: String) -> String:
	var words := text.split(" ", false)
	for i in words.size() - 1:
		if words[i] == "+qsj_grand":
			return LobbyCode.normalize(words[i + 1])
	return ""


func _on_join_requested(lobby: int, _friend: int) -> void:
	print("[steam] join asked from Steam")
	join_asked.emit(lobby)


# --- The Web API ticket (the 480 proof, and the service at M25) ---

## A ticket for Steam's Web API, as hex, for [param identity]; empty on failure. A coroutine.
func web_ticket(identity: String) -> String:
	if _steam == null:
		return ""
	var got := {"done": false, "hex": ""}
	var on_ticket := func(_ticket: int, result: int, _size: int, buffer: PackedByteArray) -> void:
		got.done = true
		if result == 1:
			got.hex = buffer.hex_encode()
	_steam.connect("get_ticket_for_web_api", on_ticket)
	_steam.call("getAuthTicketForWebApi", identity)
	var deadline := Time.get_ticks_msec() + 10000
	while not got.done and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_steam.disconnect("get_ticket_for_web_api", on_ticket)
	return String(got.hex)


# --- Steam's keyboard on a Deck (decided at Start M23: Steam's, else ours) ---

## Ask Steam for its on-screen keyboard over a text field on a Deck; [param done] is called with
## the text if the player submits. False when Steam will not show one (not a Deck, not in Game
## Mode, Steam off), and the game's own keyboard opens instead.
func deck_keyboard(title: String, text: String, max_length: int, done: Callable) -> bool:
	if _steam == null or not on_deck():
		return false
	var shown := bool(_steam.call("showGamepadTextInput", 0, 0, title, maxi(1, max_length), text))
	if shown:
		_keyboard_done = done
	return shown


## Whether this is a Steam Deck. GodotSteam 4.24 does not bind Steam's IsSteamRunningOnSteamDeck, so
## this asks what Valve documents instead: Steam sets SteamDeck=1 for what it launches on a Deck, and
## SteamOS names itself in os-release.
static func on_deck() -> bool:
	if OS.get_environment("SteamDeck") == "1":
		return true
	return OS.get_name() == "Linux" and FileAccess.file_exists("/etc/os-release") \
		and FileAccess.get_file_as_string("/etc/os-release").contains("ID=steamos")


func _on_keyboard_dismissed(submitted: bool, entered: String, _app: int) -> void:
	var done := _keyboard_done
	_keyboard_done = Callable()
	if submitted and done.is_valid():
		done.call(entered)


# ---

func _build() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


func _say(what: String) -> void:
	if log_calls:
		print("[steam] %s" % what)


## One line for a log: never a name.
func describe() -> String:
	if not up:
		return "off (%s)" % off_reason
	return "%s, lobby %s" % ["stand-in" if fake else "up", lobby_code() if lobby_id != 0 else "none"]
