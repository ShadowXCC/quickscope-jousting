extends NetTransport
class_name SteamTransport
## Open Field over Steam (M23, M10 finished): a friend invited, or a lobby code shared, and Steam's
## relay carries the match - no port forwarding, and an address that is a SteamID rather than an
## IP. Never matchmade play, which rides dedicated servers over plain ENet (M24).
##
## [b]Star-shaped, like ENet.[/b] GodotSteam's [code]SteamMultiplayerPeer[/code] can also mesh a
## whole lobby together; it is driven here as a host and its clients instead
## ([code]create_host[/code] / [code]create_client[/code]), because everything above this seam -
## the seat table, the room, host migration - was built on a client that is connected to the host
## and to nobody else. The Steam lobby is only the door: a code or an invite says who owns it, and
## that is who is dialled. See [SteamLink].
##
## [b]Host migration works over it (M9), and that closes the gap M9 left.[/b] ENet "does not work
## behind NAT"; a SteamID does not care where its owner is. A peer's address is its SteamID, so
## the succession order carries SteamIDs and a nominal port, and a survivor dials the elected
## successor by id. And because Steam authenticates every connection, the address a host reads
## for a peer is that peer's real account - so a token claimed on the way back in can be held to
## the account that first held it ([method HostMigration.claim]).
##
## [b]The stand-in[/b] ([member stand_in], [code]--fake-steam[/code]): ENet on loopback, with a
## SteamID for every address, for the checks - this machine has one Steam account, and Steam
## cannot connect an account to itself. A stand-in listens on a port of its account's own and
## dials from another, so a host can read a peer's SteamID off the port it came from.

## The virtual port both ends use: Steam's own port space, per account.
const VIRTUAL_PORT := 0
## How long a silent Steam link is given before it is called dead, in milliseconds.
##
## [b]Tightened for M9's sake, as [constant ENetTransport.TIMEOUT_MIN_MS] is.[/b] Steam waits 10 s
## by default, and a migration's reaction time is exactly this number. ENet's adapts between 2 and
## 6 s to the round trip; Steam's cannot, so it sits at 3 s - long enough for a relay's hiccup,
## short enough that a dead host is noticed inside the same pass.
const TIMEOUT_MS := 3000
## Steam's networking config key for that timeout (k_ESteamNetworkingConfig_TimeoutConnected).
const CONFIG_TIMEOUT_CONNECTED := 25

## Stand-in ports: a host listens on [constant STAND_IN_HOST] plus its account number, and dials
## from [constant STAND_IN_CLIENT] plus it. Clear of every port the checks already use (47900-48100).
const STAND_IN_HOST := 48400
const STAND_IN_CLIENT := 48700
const STAND_IN_SPAN := 300

## ENet on loopback with SteamIDs for addresses (the checks). See the class comment.
var stand_in := false
## This machine's SteamID.
var own_id := 0

var _remote := 0
var _why := ""
var _enet: ENetMultiplayerPeer = null


## A transport for this run: the real thing, or the stand-in when [SteamLink] is one.
static func make() -> SteamTransport:
	var t := SteamTransport.new()
	t.stand_in = SteamLink.fake
	t.own_id = SteamLink.steam_id
	return t


## Whether Steam can carry a session now: the extension, Steam itself, or the stand-in.
static func available() -> bool:
	return SteamLink.up and (SteamLink.fake or ClassDB.class_exists(&"SteamMultiplayerPeer"))


func host(_port: int = DEFAULT_PORT, max_peers: int = 4) -> Error:
	if not available():
		_why = SteamLink.off_reason
		return ERR_UNAVAILABLE
	if stand_in:
		_enet = ENetMultiplayerPeer.new()
		_enet.set_bind_ip("127.0.0.1")
		var err := _enet.create_server(stand_in_port(STAND_IN_HOST, own_id), max_peers)
		if err != OK:
			return err
		_peer = _enet
	else:
		var steam_peer: MultiplayerPeer = ClassDB.instantiate(&"SteamMultiplayerPeer")
		_tighten()
		# Godot's server relay, which ENet has on: a client's word to another client goes through
		# the host, as it always has.
		steam_peer.call("set_server_relay", true)
		var err: int = steam_peer.call("create_host", VIRTUAL_PORT)
		if err != OK:
			return err as Error
		_peer = steam_peer
	_is_server = true
	SteamLink.attach(own_id)
	# The room's door. A migrated host is already in the lobby, and keeps it.
	SteamLink.open_lobby(max_peers + 1)
	return OK


## [param address] is a SteamID in digits: the host's, or a successor's after a migration.
func join(address: String, _port: int = DEFAULT_PORT) -> Error:
	if not available():
		_why = SteamLink.off_reason
		return ERR_UNAVAILABLE
	if not address.is_valid_int() or LobbyCode.account_of(int(address)) < 0:
		_why = "That is not a Steam account."
		return ERR_INVALID_PARAMETER
	_remote = int(address)
	if stand_in:
		_enet = ENetMultiplayerPeer.new()
		var err := _enet.create_client("127.0.0.1", stand_in_port(STAND_IN_HOST, _remote), 0, 0, 0,
			stand_in_port(STAND_IN_CLIENT, own_id))
		if err != OK:
			return err
		_peer = _enet
		_tighten_enet(1)
	else:
		var steam_peer: MultiplayerPeer = ClassDB.instantiate(&"SteamMultiplayerPeer")
		_tighten()
		steam_peer.call("set_server_relay", true)
		var err: int = steam_peer.call("create_client", _remote, VIRTUAL_PORT)
		if err != OK:
			return err as Error
		_peer = steam_peer
	_is_server = false
	SteamLink.attach(_remote)
	return OK


## "lobby:ID" is a room's door, and the host is whoever owns it: join the lobby and answer with
## the owner's SteamID. Anything else is already an address. A coroutine.
func resolve(address: String) -> String:
	if not address.begins_with("lobby:"):
		return address
	var found: Dictionary = await SteamLink.enter_lobby(int(address.trim_prefix("lobby:")))
	if not bool(found.ok):
		_why = String(found.why)
		return ""
	return str(int(found.owner))


func why() -> String:
	return _why


func watch(peer_id: int) -> void:
	if stand_in and _is_server:
		_tighten_enet(peer_id)


## Steam's timeout, before any connection exists: it is global, and read when one is made.
func _tighten() -> void:
	if Engine.has_singleton("Steam"):
		Engine.get_singleton("Steam").call("setGlobalConfigValueInt32", CONFIG_TIMEOUT_CONNECTED, TIMEOUT_MS)


func _tighten_enet(peer_id: int) -> void:
	var connection := _enet.get_peer(peer_id) if _enet != null else null
	if connection != null:
		connection.set_timeout(ENetTransport.TIMEOUT_LIMIT, ENetTransport.TIMEOUT_MIN_MS,
			ENetTransport.TIMEOUT_MAX_MS)


## The SteamID [param peer_id] connected as, in digits - which is what the succession order
## carries, and what a successor is dialled by.
func address_of(peer_id: int) -> String:
	if not _is_server or _peer == null:
		return ""
	if stand_in:
		var connection := _enet.get_peer(peer_id) if _enet != null else null
		if connection == null:
			return ""
		var account := connection.get_remote_port() - STAND_IN_CLIENT
		return str(LobbyCode.steam_id_of(account)) if account >= 0 and account < STAND_IN_SPAN else ""
	var id := int(_peer.call("get_steam_id_for_peer_id", peer_id))
	return str(id) if id > 0 else ""


## Steam authenticates every connection, so an address here is an account, not a claim.
func verifies_accounts() -> bool:
	return true


func close() -> void:
	super()
	_enet = null


## The stand-in's port for [param steam_id] from [param base].
static func stand_in_port(base: int, steam_id: int) -> int:
	return base + posmod(LobbyCode.account_of(steam_id), STAND_IN_SPAN)


## A log line: never a name.
func describe() -> String:
	var kind := "Steam stand-in (ENet on loopback)" if stand_in else "Steam P2P"
	if _is_server:
		return "%s, hosting as %d" % [kind, own_id]
	return "%s to %d" % [kind, _remote]
