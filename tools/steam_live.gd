extends Node
## The real Steam, on this machine (M23): what one account can prove without a second one.
## Run by tools/steam_live_check.sh only, and only when asked - the player's friends see them
## "playing Spacewar" while it runs.
##
## Hosts a real Steam session ([SteamTransport], GodotSteam's peer) so a real lobby is opened and
## coded, checks the code against [constant LobbyCode.LOBBY_HIGH], and fetches a Web API ticket for
## the shell to verify - the shell holds the key, never this process. Prints no names.
##
##   tools/godot.sh --headless res://tools/steam_live.tscn -- --steam --ticket-out=PATH
##
## M25's live service check (tools/azure_check.sh) asks only for a ticket, for the service's own
## identity string: [code]--ticket-only --identity=qsj[/code]. No session, no lobby.

const IDENTITY := "qsj-proof"

var _ticket_out := ""
var _identity := IDENTITY
var _ticket_only := false
var _fails := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ticket-out="):
			_ticket_out = arg.get_slice("=", 1)
		elif arg.begins_with("--identity="):
			_identity = arg.get_slice("=", 1)
		elif arg == "--ticket-only":
			_ticket_only = true
	_run()


func _say(ok: bool, what: String) -> void:
	print("LIVE %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _run() -> void:
	_say(SteamLink.up and not SteamLink.fake, "Steam is up as app %d" % SteamLink.APP_ID)
	if not SteamLink.up:
		return _end()
	_say(LobbyCode.account_of(SteamLink.steam_id) >= 0, "this account's SteamID is an individual's")
	_say(SteamLink.persona != "", "a Steam name (%d characters)" % SteamLink.persona.length())
	if _ticket_only:
		await _ticket()
		return _end()
	var friends := SteamLink.friends()
	print("LIVE friends online: %d" % friends.size())

	# A real session: GodotSteam's peer hosting, and the lobby it opens.
	var err := await NetClock.host(NetTransport.DEFAULT_PORT, 4, SteamTransport.make())
	# The kind only: describe() carries this account's SteamID.
	_say(err == OK and NetClock.is_steam(), "a Steam session hosts (%s)" % NetClock.describe().get_slice(",", 0))
	var deadline := Time.get_ticks_msec() + 15000
	while SteamLink.lobby_id == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var lobby := SteamLink.lobby_id
	_say(lobby != 0, "Steam made the lobby")
	if lobby != 0:
		print("LIVE lobby high half 0x%08X" % (lobby >> 32))
		_say((lobby >> 32) == LobbyCode.LOBBY_HIGH, "its top half is LobbyCode.LOBBY_HIGH")
		var code := SteamLink.lobby_code()
		_say(LobbyCode.decode(code) == lobby, "its code %s decodes to it" % code)
		_say(SteamLink.lobby_owner() == SteamLink.steam_id, "and this account owns it")
		var tag := String(Engine.get_singleton("Steam").call("getLobbyData", lobby, SteamLink.LOBBY_KEY))
		_say(tag == str(ProjectSettings.get_setting("application/config/version")), "it says which build opened it")

	await _ticket()
	_end()


## The 480 proof's half: a ticket for the Web API, handed to the shell to verify.
func _ticket() -> void:
	var hex := await SteamLink.web_ticket(_identity)
	_say(hex.length() > 32, "a Web API ticket (%d bytes)" % (hex.length() / 2))
	if _ticket_out != "" and hex != "":
		var f := FileAccess.open(_ticket_out, FileAccess.WRITE)
		f.store_string("%s %s %d" % [_identity, hex, SteamLink.steam_id])
		f.close()
		# The shell verifies it now, while this process holds it.
		print("LIVE ticket written")
		var wait_until := Time.get_ticks_msec() + 20000
		while FileAccess.file_exists(_ticket_out) and Time.get_ticks_msec() < wait_until:
			await get_tree().create_timer(0.2).timeout


func _end() -> void:
	NetClock.close()
	_say(SteamLink.lobby_id == 0, "the lobby closed with the session")
	print("LIVE %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(0 if _fails == 0 else 1)
