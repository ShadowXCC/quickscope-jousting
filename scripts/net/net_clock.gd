extends Node
## Owns the net session: the transport, and the order in which netfox's clock is
## brought up. Autoloaded as [code]NetClock[/code].
##
## This is the seam docs/DESIGN.md names so the netfox-or-hand-rolled decision
## stays in one file. It exists mainly to encode the M0 spike finding, which is
## the kind of bug that does not announce itself:
##
## [b]netfox syncs its clock over RPC.[/b] So [method _NetworkTime.start] must
## not be called before the connection is actually established, and on a client
## it is a coroutine that has to be awaited - it returns only once the initial
## sync lands. Call it in [method Node._ready] and the client sits forever
## awaiting a sync whose first RPC was dropped, silent after that.
##
## netfox's own NetworkEvents autoload would start the clock on connect for us,
## which is why it is off ([code]netfox/events/enabled=false[/code]): with it on
## the clock gets started twice.

## Session is up and the tick loop is running.
signal session_started(is_server: bool)

## Session could not be brought up, or went away. [param reason] is for logs.
signal session_failed(reason: String)

## Host only: a peer joined or left. Ids are random in Godot 4.7, so these are
## the only source of truth for who is present.
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)

## Seconds to wait for a connection before giving up.
const CONNECT_TIMEOUT := 10.0

var transport: NetTransport = null
var is_server := false
var is_up := false

## Whether this session was asked for as practice - host alone against a target
## rather than wait for a second player.
##
## Parked here next to the session intent below because it is the same kind of
## thing: something decided before the arena exists, that the arena has to read
## once it does. Changing scenes in Godot carries no arguments, so it either
## lives somewhere both ends can see or the command line gets parsed twice. The
## lobby (M4) is what replaces it, and takes the rest of the match settings with
## it.
var requested_practice := false

## The rules the host means to play under, or null for the defaults. Same
## reasoning as the flag above. The lobby writes this now; the command line
## still can.
var requested_rules: MatchRules = null

## Whether this peer should declare itself ready the moment it has a lane,
## rather than waiting for somebody to press something.
##
## For a smoke test of an exported build, where there is nobody at the keyboard
## and the point of the run is that two packaged binaries meet, form a match and
## ride. Set by [code]--ready[/code]; off for anyone playing.
var requested_ready := false

## The devices the players at this machine claimed, in slot order, as
## [method InputDevice.to_spec] dictionaries.
##
## [b]One entry per local player, and its length is how many there are.[/b] The
## lobby is where a device is claimed and the arena is where it is read, and
## nothing survives in between - changing scenes frees the lobby and every node
## in it - so the claim travels as data, for the same reason the match rules do.
## One entry is the ordinary single player; two is splitscreen.
##
## Defaults to the keyboard and mouse, which is what somebody who started the
## game and pressed H is holding.
var requested_devices: Array = [{"kind": InputDevice.Kind.KEYBOARD, "pad": -1}]

## What fraction of each viewport's resolution the 3D is rendered at.
##
## docs/DESIGN.md asks for "2P splitscreen 60 fps with resolution scaling", and
## this is the dial: 1.0 is native, and anything below renders the world smaller
## and scales it up while the HUD and the scope overlay stay sharp, because they
## are drawn after. Set by [code]--render-scale[/code]; left at native for
## anybody who has not measured a reason to lower it.
var requested_render_scale := 1.0

## What this machine's players chose in the armory, in slot order, as
## [Loadout]s (M8). Empty means "whatever the save file says".
##
## Parked here for the reason the devices above are: the armory is a screen in
## [Boot] and the paint is worn in the arena, and changing scenes in Godot
## carries no arguments. It is cosmetic, so an empty array is never an error -
## it just means the starter camo.
var requested_loadouts: Array = []

## Where the progression save lives, or empty for
## [constant LocalProgressionStore.FILE].
##
## [b]Only a harness sets this.[/b] A check that played a match into the
## player's real save file would be a test that changes the thing it is testing,
## and the done-when for M8 is that the file gains what the match earned - which
## needs a file the harness can write first and read afterwards. See
## [code]--stats-path[/code].
var requested_stats_path := ""

## What to connect as, once somebody is ready for it. See [method request_host].
var _pending := {}


## Record the intent to host, without acting on it.
##
## Connecting is deliberately separated from deciding to connect, because the
## order matters and getting it wrong is noisy: netfox starts replicating as
## soon as the host's clock is running, and it addresses state by node path. A
## peer that connects before its riders are in the tree is sent state for nodes
## it does not have, which Godot reports as "Node not found" and drops. So the
## scene that owns the replicated nodes is what calls [method start_pending],
## once it is actually built.
func request_host(port: int = NetTransport.DEFAULT_PORT, max_peers: int = 4, with_transport: NetTransport = null, practice: bool = false, rules: MatchRules = null) -> void:
	_pending = {"mode": "host", "port": port, "max_peers": max_peers, "transport": with_transport}
	requested_practice = practice
	requested_rules = rules


## Record the intent to join. See [method request_host].
func request_join(address: String, port: int = NetTransport.DEFAULT_PORT, with_transport: NetTransport = null) -> void:
	_pending = {"mode": "join", "address": address, "port": port, "transport": with_transport}
	requested_practice = false


func has_pending() -> bool:
	return not _pending.is_empty()


## Act on the recorded intent. Call this from the scene holding the replicated
## nodes, after they are in the tree.
func start_pending() -> Error:
	if _pending.is_empty():
		return ERR_UNCONFIGURED
	var request := _pending
	_pending = {}
	if request["mode"] == "host":
		return await host(request["port"], request["max_peers"], request["transport"])
	return await join(request["address"], request["port"], request["transport"])


## Bring up a listen server. [param transport] defaults to plain ENet; pass a
## [DebugLatencyTransport] to host over an impaired link.
func host(port: int = NetTransport.DEFAULT_PORT, max_peers: int = 4, with_transport: NetTransport = null) -> Error:
	var t := with_transport if with_transport != null else ENetTransport.new()
	var err := t.host(port, max_peers)
	if err != OK:
		_report_failure("host on port %d failed: error %d" % [port, err])
		return err
	return await _begin(t)


## Join a host. [param transport] defaults to plain ENet.
func join(address: String, port: int = NetTransport.DEFAULT_PORT, with_transport: NetTransport = null) -> Error:
	var t := with_transport if with_transport != null else ENetTransport.new()
	var err := t.join(address, port)
	if err != OK:
		_report_failure("join %s:%d failed: error %d" % [address, port, err])
		return err
	return await _begin(t)


func close() -> void:
	if not is_up and transport == null:
		return
	if is_up:
		NetworkTime.stop()
	if transport != null:
		transport.close()
	transport = null
	is_up = false
	multiplayer.multiplayer_peer = null


func describe() -> String:
	if transport == null:
		return "offline"
	return transport.describe()


func _begin(t: NetTransport) -> Error:
	transport = t
	is_server = t.is_server()
	multiplayer.multiplayer_peer = t.peer()

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	print("[net] %s" % t.describe())

	if not is_server:
		# The clock sync below is an RPC, so the link has to be live first.
		if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			var timeout := get_tree().create_timer(CONNECT_TIMEOUT)
			# Whichever lands first wins; the timer is what turns a dead host
			# into a reported failure instead of a hang.
			await _race(multiplayer.connected_to_server, timeout.timeout)
			if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				_report_failure("no answer from the host after %.0fs" % CONNECT_TIMEOUT)
				return ERR_TIMEOUT

	# Awaited because on a client this returns only once the initial sync is in.
	var start_err: int = await NetworkTime.start()
	if start_err != OK:
		_report_failure("clock would not start: error %d" % start_err)
		return start_err as Error

	is_up = true
	print("[net] tick loop up at %d Hz, peer id %d" % [NetworkTime.tickrate, multiplayer.get_unique_id()])
	session_started.emit(is_server)
	return OK


## Await whichever of two signals fires first.
func _race(a: Signal, b: Signal) -> void:
	var done := [false]
	var finish := func() -> void: done[0] = true
	a.connect(finish, CONNECT_ONE_SHOT)
	b.connect(finish, CONNECT_ONE_SHOT)
	while not done[0]:
		await get_tree().process_frame


func _on_peer_connected(peer_id: int) -> void:
	print("[net] peer %d joined" % peer_id)
	peer_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	print("[net] peer %d left" % peer_id)
	peer_left.emit(peer_id)


func _on_connection_failed() -> void:
	_report_failure("connection refused")


func _on_server_disconnected() -> void:
	_report_failure("host went away")


func _report_failure(reason: String) -> void:
	push_warning("[net] %s" % reason)
	print("[net] FAILED: %s" % reason)
	session_failed.emit(reason)
