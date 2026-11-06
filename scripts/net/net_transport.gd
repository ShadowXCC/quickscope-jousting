extends RefCounted
class_name NetTransport
## How a match gets carried over the wire. One interface, several carriers.
##
## This seam exists so that Steam Networking (M10) slots in beside ENet without
## the game knowing, and so that the debug impairment wrapper can sit in front
## of either. See docs/DESIGN.md, "Transport abstraction".
##
## A transport only builds and owns a [MultiplayerPeer]; it does not drive the
## session. Connection ordering and the netfox clock lifecycle belong to
## [NetClock] (scripts/net/net_clock.gd), because getting that order wrong is
## silent — see the M0 spike finding in docs/DESIGN.md.

## Default UDP port. Picked above the netfox spike's 47990-47999 range so a
## spike and a match can run side by side.
const DEFAULT_PORT := 47910

var _peer: MultiplayerPeer = null
var _is_server := false


## Start listening. Returns an [enum Error].
func host(_port: int = DEFAULT_PORT, _max_peers: int = 4) -> Error:
	push_error("%s does not implement host()" % _label())
	return ERR_UNAVAILABLE


## Dial a host. Returns an [enum Error].
func join(_address: String, _port: int = DEFAULT_PORT) -> Error:
	push_error("%s does not implement join()" % _label())
	return ERR_UNAVAILABLE


## The peer to hand to [member MultiplayerAPI.multiplayer_peer], or null if the
## transport has not been brought up.
func peer() -> MultiplayerPeer:
	return _peer


func is_server() -> bool:
	return _is_server


func is_up() -> bool:
	return _peer != null and _peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


func close() -> void:
	if _peer != null:
		_peer.close()
	_peer = null


## One line naming the transport and its settings, for logs and the HUD. Every
## net test prints this so a run's conditions are recoverable from its log.
func describe() -> String:
	return _label()


func _label() -> String:
	var script := get_script() as Script
	return script.get_global_name() if script != null else "NetTransport"
