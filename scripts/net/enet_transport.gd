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

var _port := 0
var _remote := ""


func host(port: int = DEFAULT_PORT, max_peers: int = 4) -> Error:
	var enet := ENetMultiplayerPeer.new()
	enet.set_bind_ip(bind_address)
	var err := enet.create_server(port, max_peers)
	if err != OK:
		return err
	_peer = enet
	_is_server = true
	_port = port
	return OK


func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_client(address, port)
	if err != OK:
		return err
	_peer = enet
	_is_server = false
	_port = port
	_remote = address
	return OK


func describe() -> String:
	if _is_server:
		return "ENet listening on %s:%d" % [bind_address, _port]
	return "ENet to %s:%d" % [_remote, _port]
