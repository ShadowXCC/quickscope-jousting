extends Node
## Whether the GodotSteam in addons/godotsteam/ binds everything this game calls (M23), without
## starting Steam: the extension loads headless, and every method, signal and constant
## [SteamLink] and [SteamTransport] reach for by name is there. They reach by name because the
## extension is optional, so a GodotSteam bump that renamed one would otherwise surface as a silent
## no-op in front of a player. tools/steam_check.sh section 1.
##
##   tools/godot.sh --headless res://tools/steam_report.tscn
##
## A scene rather than a -s script, so the autoloads exist and the constants below can be the
## game's own.

const METHODS := ["steamInitEx", "steamShutdown", "run_callbacks", "getSteamID", "getPersonaName",
	"getLaunchCommandLine", "createLobby", "joinLobby", "leaveLobby", "getLobbyOwner", "setLobbyOwner",
	"setLobbyData", "getLobbyData", "setLobbyJoinable", "inviteUserToLobby", "isOverlayEnabled",
	"activateGameOverlayInviteDialog", "getFriendCount", "getFriendByIndex", "getFriendPersonaState",
	"getFriendPersonaName", "getFriendGamePlayed", "getAuthTicketForWebApi", "showGamepadTextInput",
	"setGlobalConfigValueInt32", "inviteUserToGame"]
const SIGNALS := ["lobby_created", "lobby_joined", "lobby_chat_update", "lobby_data_update",
	"lobby_invite", "join_requested", "get_ticket_for_web_api", "gamepad_text_input_dismissed",
	"join_game_requested"]
const PEER_METHODS := ["create_host", "create_client", "get_steam_id_for_peer_id", "set_server_relay"]
## Steam's numbers the game writes down as its own constants, which must still agree.
const CONSTANTS := {
	"NETWORKING_CONFIG_TIMEOUT_CONNECTED": SteamTransport.CONFIG_TIMEOUT_CONNECTED,
	"LOBBY_TYPE_PUBLIC": SteamLink.LOBBY_PUBLIC,
	"FRIEND_FLAG_IMMEDIATE": SteamLink.FRIEND_FLAG_IMMEDIATE,
	"PERSONA_STATE_OFFLINE": SteamLink.PERSONA_STATE_OFFLINE,
	"CHAT_ROOM_ENTER_RESPONSE_SUCCESS": 1,
	"CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST": 2,
	"CHAT_ROOM_ENTER_RESPONSE_FULL": 4,
	"GAMEPAD_TEXT_INPUT_MODE_NORMAL": 0,
	"GAMEPAD_TEXT_INPUT_LINE_MODE_SINGLE_LINE": 0,
}


func _ready() -> void:
	var missing := PackedStringArray()
	if not Engine.has_singleton("Steam"):
		print("STEAMREPORT loaded=0")
		get_tree().quit(1)
		return
	var steam := Engine.get_singleton("Steam")
	for m: String in METHODS:
		if not steam.has_method(m):
			missing.append(m + "()")
	for s: String in SIGNALS:
		if not steam.has_signal(s):
			missing.append("signal " + s)
	if not ClassDB.class_exists(&"SteamMultiplayerPeer"):
		missing.append("SteamMultiplayerPeer")
	else:
		for m: String in PEER_METHODS:
			if not ClassDB.class_has_method(&"SteamMultiplayerPeer", m):
				missing.append("SteamMultiplayerPeer." + m + "()")
	var wrong := PackedStringArray()
	for name: String in CONSTANTS:
		var got := ClassDB.class_get_integer_constant(&"Steam", name)
		if got != int(CONSTANTS[name]):
			wrong.append("%s=%d (want %d)" % [name, got, CONSTANTS[name]])
	print("STEAMREPORT loaded=1 methods=%d signals=%d constants=%d" % [METHODS.size(), SIGNALS.size(), CONSTANTS.size()])
	print("STEAMREPORT missing=%s" % (", ".join(missing) if not missing.is_empty() else "none"))
	print("STEAMREPORT wrong=%s" % (", ".join(wrong) if not wrong.is_empty() else "none"))
	get_tree().quit(0 if missing.is_empty() and wrong.is_empty() else 1)
