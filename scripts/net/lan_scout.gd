extends Node
class_name LanScout
## Listens for [LanBeacon]s and keeps the rooms it has heard from lately (M15, docs/UI_FLOW.md
## §4.9): what the Join page lists under "On the LAN".
##
## [b]One room per announcer, by its id.[/b] A scout on the host's own machine hears the same room
## twice - once on the LAN broadcast, once on loopback - so rooms are keyed by the id in the
## announcement, and the LAN address wins over loopback: it is the one the rest of the network can
## dial too, and on this machine both reach the same socket.

## The list changed: a room appeared, went, or changed what it says.
signal changed()

## Seconds a room stays listed after its last announcement. Three missed beacons.
const FORGET_SEC := 3.5

## id -> {address, port, name, people, seated, chairs, rules, phase, v, seen}
var rooms := {}
## The port this scout got, or 0 if every one of [constant LanBeacon.PORTS] was taken.
var port := 0

var _socket: PacketPeerUDP


func _ready() -> void:
	name = "LanScout"
	_socket = PacketPeerUDP.new()
	for candidate: int in LanBeacon.PORTS:
		if _socket.bind(candidate) == OK:
			port = candidate
			break
	if port == 0:
		print("[lan] every discovery port is taken; this copy lists no rooms")


func _exit_tree() -> void:
	if _socket != null:
		_socket.close()


func _process(_delta: float) -> void:
	if _socket == null or port == 0:
		return
	var now := Time.get_ticks_msec()
	var moved := false
	while _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet()
		var from := _socket.get_packet_ip()
		var info := LanBeacon.decode(packet)
		if info.is_empty() or from.is_empty():
			continue
		moved = hear(info, from, now) or moved
	for id: String in rooms.keys():
		if now - int(rooms[id].seen) > int(FORGET_SEC * 1000.0):
			rooms.erase(id)
			moved = true
	if moved:
		changed.emit()


## Note one announcement from [param from] at [param now] msec. Public and pure of the socket, for
## the unit tests. True if what is listed changed.
func hear(info: Dictionary, from: String, now: int) -> bool:
	var id := String(info.id)
	var known: Dictionary = rooms.get(id, {})
	var address := from
	# Loopback only when it is all there is: see the class comment.
	if not known.is_empty() and from.begins_with("127.") and not String(known.address).begins_with("127."):
		address = String(known.address)
	var entry := info.duplicate()
	entry["address"] = address
	entry["seen"] = now
	var before := known.duplicate()
	before.erase("seen")
	var after := entry.duplicate()
	after.erase("seen")
	rooms[id] = entry
	return before != after


## The rooms, newest-named first, as a stable list for a page: sorted by name, then address.
func listed() -> Array:
	var out: Array = rooms.values()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [String(a.name), String(a.address), int(a.port)] < [String(b.name), String(b.address), int(b.port)])
	return out
