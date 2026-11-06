extends Node
## M0 netfox spike.
##
## Answers one question: does netfox v1.35.3 actually function on Godot 4.7.2,
## or do we hand-roll the tick loop (see docs/DESIGN.md, "Netcode foundation")?
##
## Run via tools/netfox_spike.sh, which starts a server and a client as separate
## processes over real ENet and compares what each one ended up believing.
##
##   --server / --client   role
##   --port=N              ENet port
##   --ticks=N             network ticks to run before reporting
##   --timeout=N           seconds before giving up and reporting a hang
##
## Two things this spike had to learn the hard way, both worth carrying into M1:
##
## 1. Godot 4.7's ENetMultiplayerPeer hands out random peer ids, not 2, 3, 4.
##    Anything that maps a player to a peer has to do it dynamically.
## 2. netfox's clock sync is RPC-based, so NetworkTime.start() must not be
##    called until the connection is actually established. Starting it in
##    _ready() strands the client forever with a failed RPC.

const DEFAULT_PORT := 47990
const DEFAULT_TICKS := 240
const DEFAULT_TIMEOUT := 40
const SERVER_RIDER_AUTH := 1

var _is_server := false
var _port := DEFAULT_PORT
var _run_ticks := DEFAULT_TICKS
var _timeout_sec := DEFAULT_TIMEOUT

var _rider_a: SpikeRider           # authority: server
var _rider_b: SpikeRider           # authority: the one client
var _sync_b: RollbackSynchronizer  # re-evaluated once the client id is known

var _failures: PackedStringArray = []
var _synced := false
var _peer_connected := false
var _time_started := false
var _my_id := 0
var _client_id := 0
var _deadline_msec := 0
var _done := false


func _ready() -> void:
	_parse_args()
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000
	_build_riders()

	var err := _start_peer()
	if err != OK:
		_fail("transport failed to start: error %d" % err)
		_report()
		return

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	NetworkTime.after_sync.connect(_on_after_sync)

	if not _is_server:
		# netfox syncs the clock over RPC, so the connection has to be live
		# first. Without this the client's sync RPC is dropped and start()
		# awaits an initial sync that never arrives.
		if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			await multiplayer.connected_to_server
		_my_id = multiplayer.get_unique_id()
		_claim_client_rider(_my_id)
	else:
		_my_id = multiplayer.get_unique_id()

	# start() is a coroutine on clients: it awaits the initial clock sync before
	# returning. Awaiting it is required, or the tick loop is not actually up
	# when we think it is.
	var start_err: int = await NetworkTime.start()
	if start_err != OK:
		_fail("NetworkTime.start() returned %d" % start_err)
		_report()
		return

	_time_started = true
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	_log("tick loop up: tickrate=%d unique_id=%d" % [NetworkTime.tickrate, _my_id])


func _process(_delta: float) -> void:
	# Watchdog. Several of the awaits above never return if the other side is
	# absent, so this is what turns a hang into a readable report.
	if not _done and Time.get_ticks_msec() > _deadline_msec:
		_fail("timed out after %ds (tick loop: %s, synced: %s, peer: %s)"
			% [_timeout_sec, _time_started, _synced, _peer_connected])
		_report()


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--server":
			_is_server = true
		elif arg == "--client":
			_is_server = false
		elif arg.begins_with("--port="):
			_port = int(arg.split("=")[1])
		elif arg.begins_with("--ticks="):
			_run_ticks = int(arg.split("=")[1])
		elif arg.begins_with("--timeout="):
			_timeout_sec = int(arg.split("=")[1])


func _build_riders() -> void:
	_rider_a = _make_rider("RiderA", SERVER_RIDER_AUTH)
	# RiderB's owner is not known until the client connects and is told its id.
	_rider_b = _make_rider("RiderB", SERVER_RIDER_AUTH)


func _make_rider(node_name: String, authority: int) -> SpikeRider:
	var rider := SpikeRider.new()
	rider.name = node_name
	add_child(rider)

	# Authority has to be set before the synchronizer reads it.
	rider.set_multiplayer_authority(authority)

	var sync := RollbackSynchronizer.new()
	sync.name = "RollbackSynchronizer"
	rider.add_child(sync)
	sync.root = rider
	sync.enable_prediction = true
	sync.add_state(rider, "position")
	sync.add_input(rider, "in_throttle")
	sync.process_settings()

	if node_name == "RiderB":
		_sync_b = sync
	return rider


## Hand RiderB to the client peer. Both processes run this with the same id, so
## they agree on who owns what.
func _claim_client_rider(peer_id: int) -> void:
	_client_id = peer_id
	_rider_b.set_multiplayer_authority(peer_id)
	_sync_b.process_authority()
	_log("RiderB assigned to peer %d" % peer_id)


func _start_peer() -> int:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(_port, 4) if _is_server else peer.create_client("127.0.0.1", _port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


func _on_peer_connected(id: int) -> void:
	_peer_connected = true
	_log("peer %d connected" % id)
	# Peer ids are random in Godot 4.7, so the client's rider can only be
	# assigned once we have been told the real id.
	if _is_server and id != SERVER_RIDER_AUTH:
		_claim_client_rider(id)


func _on_connection_failed() -> void:
	_fail("connection to the server failed")
	_report()


func _on_after_sync() -> void:
	_synced = true
	_log("clock sync done at tick %d, rtt %.2f ms" % [NetworkTime.tick, NetworkTime.remote_rtt * 1000.0])


func _on_before_tick_loop() -> void:
	var tick := NetworkTime.tick

	# Each peer drives only the rider it owns; netfox ships that input to the rest.
	if _is_server:
		_rider_a.drive_input(tick, 1.0)
	else:
		_rider_b.drive_input(tick, -1.0)

	if tick >= _run_ticks:
		_check()
		_report()


func _check() -> void:
	# 1. The transport actually paired the two processes.
	if not _peer_connected:
		_fail("no peer ever connected")
	if _client_id == 0:
		_fail("client rider was never assigned an owner")

	# 2. Clock sync.
	if not _synced:
		_fail("after_sync never fired")
	if not NetworkTime.is_initial_sync_done():
		_fail("is_initial_sync_done() still false")
	if not _is_server and NetworkTime.remote_rtt <= 0.0:
		_fail("client never measured remote_rtt (%f)" % NetworkTime.remote_rtt)

	# 3. The tick loop ran at the rate docs/DESIGN.md specifies.
	if NetworkTime.tickrate != 60:
		_fail("tickrate is %d, expected 60" % NetworkTime.tickrate)

	# 4. The rider this peer owns was simulated locally. Distance travelled is
	#    the check rather than position, which a symmetric input can cancel out.
	var owned := _rider_a if _is_server else _rider_b
	if is_zero_approx(owned.travel):
		_fail("locally owned rider %s never simulated" % owned.name)

	# 5. The rider the other peer owns arrived over the wire. Note the asymmetry
	#    netfox has here, which matters for M1: the client applies the server's
	#    authoritative state for a remote rider rather than simulating it
	#    forward, so its travel stays 0 while its position is still correct.
	#    Position is therefore the honest check, and tools/netfox_spike.sh
	#    compares it against what the owner itself believes.
	var remote := _rider_b if _is_server else _rider_a
	if is_zero_approx(remote.position.x):
		_fail("remote rider %s state never arrived" % remote.name)


func _report() -> void:
	if _done:
		return
	_done = true

	# Machine-readable; tools/netfox_spike.sh parses these.
	print("SPIKE role=%s" % ["server" if _is_server else "client"])
	print("SPIKE tick=%d" % NetworkTime.tick)
	print("SPIKE unique_id=%d" % _my_id)
	print("SPIKE client_id=%d" % _client_id)
	print("SPIKE rtt_ms=%.2f" % (NetworkTime.remote_rtt * 1000.0))
	print("SPIKE rider_a_x=%.4f" % _rider_a.position.x)
	print("SPIKE rider_b_x=%.4f" % _rider_b.position.x)
	print("SPIKE travel_a=%.4f" % _rider_a.travel)
	print("SPIKE travel_b=%.4f" % _rider_b.travel)
	print("SPIKE sim_a=%d" % _rider_a.sim_ticks)
	print("SPIKE sim_b=%d" % _rider_b.sim_ticks)
	print("SPIKE resim_a=%d" % _rider_a.resim_ticks)
	print("SPIKE resim_b=%d" % _rider_b.resim_ticks)
	for f in _failures:
		print("SPIKE FAIL %s" % f)
	print("SPIKE result=%s" % ("PASS" if _failures.is_empty() else "FAIL"))

	# Only tear down what came up. quit() takes effect at the end of the frame,
	# so netfox's autoloads get one more _process with a closing peer and log
	# some teardown noise after the result above; that is not a failure.
	if _time_started:
		NetworkTime.stop()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _fail(msg: String) -> void:
	_failures.append(msg)


func _log(msg: String) -> void:
	print("[spike:%s] %s" % ["server" if _is_server else "client", msg])
