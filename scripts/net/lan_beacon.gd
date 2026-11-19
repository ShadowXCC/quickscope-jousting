extends Node
class_name LanBeacon
## An Open Field room saying it is there (M15, docs/UI_FLOW.md §4.9): a small UDP broadcast on the
## LAN once a second, which the Join page's [LanScout] lists. docs/DESIGN.md has promised "LAN
## broadcast discovery + direct IP" of the ENet transport since the plan was written; this is the
## first half.
##
## [b]Several ports, because Godot will not share one.[/b] [PacketPeerUDP] cannot bind a port
## another socket already holds - measured at Start M15: the second bind is ERR_UNAVAILABLE - and
## every check in tools/ runs several copies of the game on one machine. So the announcement goes
## to each of [constant PORTS] and a scout listens on the first it can have. On a real LAN with one
## copy a machine, the first port is the only one anybody uses.
##
## [b]What is said, and to whom.[/b] The host's name, the room's port and how full it is, to the
## local network and nowhere else: a broadcast does not leave the LAN, and nothing here contacts an
## outside service. A closed session never runs one ([member NetClock.requested_closed]), and the
## Host page can turn it off (decided at Start M15).

## Where scouts listen: the first free one of these.
const PORTS := [47900, 47901, 47902, 47903]
## Seconds between announcements.
const EVERY_SEC := 1.0
## What every announcement starts with, so a stray packet on the port is never read as a room.
const MAGIC := "qsj-room"
## The broadcast addresses: the LAN, and loopback for a machine with no LAN at all (a scout on the
## same machine hears both and keeps one - see [LanScout]).
const TARGETS := ["255.255.255.255", "127.255.255.255"]

## What to announce, asked for each time: a [Callable] returning the dictionary [method encode]
## takes. The room provides it.
var describe := Callable()
## Announcements sent, for the checks.
var sent := 0

var _socket: PacketPeerUDP
var _left := 0.0
## Set when the network refuses a broadcast, so the log says it once rather than every second.
var _complained := false


func _ready() -> void:
	name = "LanBeacon"
	_socket = PacketPeerUDP.new()
	_socket.set_broadcast_enabled(true)


func _exit_tree() -> void:
	if _socket != null:
		_socket.close()


func _process(delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	_left = EVERY_SEC
	announce()


## Send one announcement now. Public for the checks.
func announce() -> void:
	if not describe.is_valid() or _socket == null:
		return
	var packet := encode(describe.call() as Dictionary)
	var any := false
	for address: String in TARGETS:
		for port: int in PORTS:
			_socket.set_dest_address(address, port)
			if _socket.put_packet(packet) == OK:
				any = true
	if any:
		sent += 1
	elif not _complained:
		_complained = true
		print("[lan] could not broadcast on this network")


## The announcement for [param info]: {id, name, port, people, seated, chairs, rules, phase, v,
## code}. Everything is clamped, because a scout trusts none of it either. [code]code[/code] is a
## Steam room's lobby code (M23), which a LAN joiner joins it by; empty for a room on ENet.
static func encode(info: Dictionary) -> PackedByteArray:
	var wire := {
		"magic": MAGIC,
		"v": str(ProjectSettings.get_setting("application/config/version", "")),
		"id": str(info.get("id", "")).left(32),
		"name": str(info.get("name", "")).left(48),
		"port": int(info.get("port", NetTransport.DEFAULT_PORT)),
		"people": int(info.get("people", 0)),
		"seated": int(info.get("seated", 0)),
		"chairs": int(info.get("chairs", 2)),
		"rules": str(info.get("rules", "")).left(80),
		"phase": str(info.get("phase", "room")).left(12),
		"code": str(info.get("code", "")).left(24),
	}
	return JSON.stringify(wire).to_utf8_buffer()


## An announcement read back, or an empty dictionary for anything that is not one. Nothing off the
## wire is trusted: a field of the wrong type, a port out of range or a missing magic is no room.
static func decode(packet: PackedByteArray) -> Dictionary:
	if packet.size() > 1024:
		return {}
	# An instance rather than JSON.parse_string, which prints an error for every packet that is not
	# JSON - and a port on a LAN hears all sorts.
	var json := JSON.new()
	if json.parse(packet.get_string_from_utf8()) != OK or json.data is not Dictionary:
		return {}
	var d: Dictionary = json.data
	if d.get("magic", "") != MAGIC:
		return {}
	for key: String in ["v", "id", "name", "rules", "phase"]:
		if d.get(key, "") is not String:
			return {}
	for key: String in ["port", "people", "seated", "chairs"]:
		if not (d.get(key, 0) is float or d.get(key, 0) is int):
			return {}
	var port := int(d.port)
	if port <= 0 or port > 65535 or String(d.id).is_empty():
		return {}
	# A code that does not decode is no code: the room is listed as an ENet one, which is what an
	# older build announcing without one is.
	var code: Variant = d.get("code", "")
	var steam_code := String(code) if code is String and LobbyCode.decode(String(code)) != 0 else ""
	return {
		"v": String(d.v), "id": String(d.id), "name": String(d.name).strip_edges().left(48),
		"port": port, "people": clampi(int(d.people), 0, 99), "seated": clampi(int(d.seated), 0, 4),
		"chairs": clampi(int(d.chairs), 0, 4), "rules": String(d.rules), "phase": String(d.phase),
		"code": steam_code,
	}
