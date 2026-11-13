extends NetTransport
class_name ENetTransport
## Phase 1 transport: ENet over UDP. LAN and direct IP, no dependencies.
##
## Peer ids are assigned by ENet and are random in Godot 4.7 (M0 spike finding),
## so nothing here or above may assume the host is 1 and clients are 2, 3, 4.
## The one id that is fixed is the server's own, which Godot's MultiplayerAPI
## always reports as 1.

## Address to listen on. "*" is every interface, which is what a LAN listen
## server wants.
var bind_address := "*"

## A closed session (M14, docs/UI_FLOW.md §5): Duel, Practice, Same Couch and the attract joust.
## It listens on loopback only, on a port the system picks, and refuses every peer - so there is
## no port on the LAN, no firewall prompt, and nobody can drop into a practice. netfox still
## runs exactly as it does for a real host, which is the point: a closed session is the same
## match with the door shut, not a second code path.
var closed := false


## A transport for a closed session. See [member closed].
static func shut() -> ENetTransport:
	var t := ENetTransport.new()
	t.closed = true
	t.bind_address = "127.0.0.1"
	return t

## How long a silent link is given before ENet calls it dead, in milliseconds,
## and the multiplier it applies to the measured round trip on the way there.
##
## [b]Tightened from ENet's defaults for M9, and the defaults are the reason a
## migration felt broken before this.[/b] ENet waits 5 seconds at the very least
## and up to 30 before it reports a peer gone, which is sensible for a link that
## might come back and useless for a host that has been killed: the match simply
## stood still, and the first run of tools/migration_check.sh timed out waiting
## for a handover that had not been triggered yet.
##
## 2 seconds is long enough to survive the worst link this project tests at - 250
## ms round trip with 5% loss, where a lost packet is retransmitted several times
## over inside the window - and short enough that a dead host is noticed while
## the players are still looking at the same pass. The hard cap at 6 seconds
## bounds the case where the round trip itself has collapsed.
const TIMEOUT_LIMIT := 16
const TIMEOUT_MIN_MS := 2000
const TIMEOUT_MAX_MS := 6000

var _port := 0
var _remote := ""


func host(port: int = DEFAULT_PORT, max_peers: int = 4) -> Error:
	var enet := ENetMultiplayerPeer.new()
	enet.set_bind_ip(bind_address)
	# A closed session takes whatever port the system gives it: nobody is meant to find it, and
	# a fixed one would collide with a real host on this machine - or with the attract joust of
	# a second copy of the game.
	var err := enet.create_server(0 if closed else port, max_peers)
	if err != OK:
		return err
	if closed:
		enet.refuse_new_connections = true
	_peer = enet
	_is_server = true
	_port = enet.host.get_local_port() if closed and enet.host != null else port
	return OK


## Apply the timeouts above to a peer connection. Called for every link, both
## ends, since either end may be the one that has to notice.
func _tighten(enet: ENetMultiplayerPeer, peer_id: int) -> void:
	var connection := enet.get_peer(peer_id)
	if connection != null:
		connection.set_timeout(TIMEOUT_LIMIT, TIMEOUT_MIN_MS, TIMEOUT_MAX_MS)


func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_client(address, port)
	if err != OK:
		return err
	_peer = enet
	_is_server = false
	_port = port
	_remote = address
	# The one link a client has is to the host, and noticing promptly that it has
	# gone is the whole of a migration's reaction time. ENet gives a client its
	# server connection as peer 1.
	_tighten(enet, 1)
	return OK


## Tighten the timeout on a peer that has just connected to this server. Called
## by [NetClock] from [signal MultiplayerAPI.peer_connected], because a server
## has no connection to a peer until then.
func watch(peer_id: int) -> void:
	var enet := _peer as ENetMultiplayerPeer
	if enet != null and _is_server:
		_tighten(enet, peer_id)


## The address this server sees [param peer_id] coming from, or empty.
##
## [b]What the succession roster is built out of (M9).[/b] A client only ever
## dials the host, so it never learns any other peer's address - and after a
## migration it has to dial one of them. Only the host is in a position to say
## where everybody is, so it asks ENet and publishes the answers. The port is
## not asked for: ENet reports the ephemeral source port of the link, and what a
## successor needs is the port that peer would [i]listen[/i] on, which only that
## peer can say. See [member NetClock.requested_migration_port].
func address_of(peer_id: int) -> String:
	var enet := _peer as ENetMultiplayerPeer
	if enet == null or not _is_server:
		return ""
	var connection := enet.get_peer(peer_id)
	return connection.get_remote_address() if connection != null else ""


func describe() -> String:
	if _is_server and closed:
		return "ENet closed on %s:%d, no peers" % [bind_address, _port]
	if _is_server:
		return "ENet listening on %s:%d" % [bind_address, _port]
	return "ENet to %s:%d" % [_remote, _port]
