extends MultiplayerPeerExtension
class_name LatencyPeer
## A [MultiplayerPeer] that wraps another one and makes the link worse on the
## way out: one-way delay, jitter and packet loss.
##
## Used by [DebugLatencyTransport]. See docs/DESIGN.md, "Transport abstraction".
##
## [b]Send side only, deliberately.[/b] Only outgoing packets are impaired;
## incoming ones pass straight through to the wrapped peer. That keeps this
## class small and removes a real hazard: Godot's [SceneMultiplayer] reads
## [method MultiplayerPeer.get_packet_peer] [i]before[/i] it reads the packet,
## so a receive-side queue has to answer metadata questions about a packet it
## has not handed over yet. Impairing one direction and running the wrapper on
## both ends gives a symmetric link with none of that.
##
## So [member one_way_delay_ms] is exactly that - one way. A round trip costs
## the sum of what both ends have configured: 40 ms at each end is an 80 ms RTT.
## [method DebugLatencyTransport.rtt_ms] does that arithmetic.
##
## [b]Two limits worth knowing before trusting a number from it.[/b]
##
## 1. [b]Loss applies to unreliable traffic only.[/b] This wrapper sits above
##    ENet, so a reliable packet dropped here is gone for good - ENet never
##    learns it existed and so never retransmits it. That is not what a lossy
##    link does; a real one hides loss behind retransmission latency, and the
##    application still gets its reliable delivery. Dropping reliable packets
##    here would instead break netfox's clock-sync handshake outright. So
##    reliable packets are delayed but never dropped, and the loss figure
##    describes the unreliable channel - which is where state and input ride,
##    and is what M1 and M2 care about.
## 2. [b]Delay resolution is one frame.[/b] Releases happen in [method _poll],
##    which [MultiplayerAPI] calls once per frame, so a configured delay is
##    quantised upward by up to one frame - about 17 ms at 60 fps, far less
##    headless where the loop runs uncapped.
##
## For a link impaired below ENet instead - true loss with real retransmission,
## and sub-millisecond delay resolution - run through tools/net_sim.py, which
## is a UDP proxy and has neither limit. Both instruments exist on purpose:
## this one needs no second process and can be switched on from inside a
## running game, that one is what to trust when a number has to be exact.

## One-way delay added to every outgoing packet, in milliseconds.
var one_way_delay_ms := 0.0

## Extra random delay on top, 0..jitter, in milliseconds. Packets never
## overtake each other, matching tools/net_sim.py and most real links.
var jitter_ms := 0.0

## Chance an outgoing [b]unreliable[/b] packet is dropped, in percent. See the
## note above on why reliable packets are exempt.
var loss_pct := 0.0

## Counters, for test output.
var packets_sent := 0
var packets_dropped := 0
var bytes_sent := 0

var _inner: MultiplayerPeer
var _is_server_peer := false
var _rng := RandomNumberGenerator.new()

# Outgoing, each entry [release_usec, peer, mode, channel, bytes].
var _queue: Array[Array] = []
## Peers that have left, so a held packet for one of them is not released (M15).
var _gone := {}
var _last_release_usec := 0

# Godot sets these on the peer and then calls put_packet, so they have to be
# captured per packet rather than forwarded to the inner peer as they arrive.
var _target_peer := 0
var _transfer_mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _transfer_channel := 0


## Wrap [param inner]. [param server] says whether this end is the host, which
## cannot be asked of a [MultiplayerPeer] - it has no public is_server().
func setup(inner: MultiplayerPeer, server: bool, rng_seed: int = 0) -> void:
	_inner = inner
	_is_server_peer = server
	if rng_seed != 0:
		_rng.seed = rng_seed
	# Relayed rather than re-signalled from scratch: MultiplayerAPI listens to
	# whichever peer it was given, which is this one, not the peer underneath.
	_inner.peer_connected.connect(func(id: int) -> void: peer_connected.emit(id))
	_inner.peer_disconnected.connect(func(id: int) -> void:
		_gone[id] = true
		peer_disconnected.emit(id))
	_inner.peer_connected.connect(func(id: int) -> void: _gone.erase(id))



func _poll() -> void:
	if _inner == null:
		return
	_inner.poll()
	_release_due()


func _release_due() -> void:
	var now := Time.get_ticks_usec()
	while not _queue.is_empty() and _queue[0][0] <= now:
		var entry: Array = _queue.pop_front()
		# [b]A packet held for a peer that has since left is dropped here, as ENet would never have
		# been asked to send it (M15).[/b] Without the delay the multiplayer API stops addressing a
		# peer the moment it goes; with it, a kicked player's last few hundred milliseconds of
		# traffic were released after the door shut, and ENet answered each with an error.
		if int(entry[1]) > 0 and _gone.has(int(entry[1])):
			continue
		_inner.set_target_peer(entry[1])
		_inner.set_transfer_mode(entry[2])
		_inner.set_transfer_channel(entry[3])
		var bytes: PackedByteArray = entry[4]
		if _inner.put_packet(bytes) == OK:
			packets_sent += 1
			bytes_sent += bytes.size()


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _inner == null:
		return ERR_UNCONFIGURED

	var reliable := _transfer_mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE
	if not reliable and loss_pct > 0.0 and _rng.randf() * 100.0 < loss_pct:
		packets_dropped += 1
		# Reported as sent: a dropped packet left this end, and the caller must
		# not be told its send failed.
		return OK

	var at := Time.get_ticks_usec() + int(one_way_delay_ms * 1000.0)
	if jitter_ms > 0.0:
		at += int(_rng.randf() * jitter_ms * 1000.0)
	# Never overtake an earlier packet.
	at = maxi(at, _last_release_usec)
	_last_release_usec = at

	_queue.push_back([at, _target_peer, _transfer_mode, _transfer_channel, buffer])
	return OK


# --- Receive side: straight through, see the class note. ---

func _get_available_packet_count() -> int:
	return _inner.get_available_packet_count() if _inner != null else 0


func _get_packet_script() -> PackedByteArray:
	return _inner.get_packet() if _inner != null else PackedByteArray()


func _get_packet_peer() -> int:
	return _inner.get_packet_peer() if _inner != null else 0


func _get_packet_channel() -> int:
	return _inner.get_packet_channel() if _inner != null else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _inner.get_packet_mode() if _inner != null else MultiplayerPeer.TRANSFER_MODE_RELIABLE


# --- Pass-through plumbing. ---

func _set_target_peer(peer: int) -> void:
	_target_peer = peer


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_transfer_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _transfer_mode


func _set_transfer_channel(channel: int) -> void:
	_transfer_channel = channel


func _get_transfer_channel() -> int:
	return _transfer_channel


func _get_max_packet_size() -> int:
	return _inner.get_encode_buffer_max_size() if _inner != null else 1 << 20


func _get_unique_id() -> int:
	return _inner.get_unique_id() if _inner != null else 0


func _is_server() -> bool:
	return _is_server_peer


func _is_server_relay_supported() -> bool:
	return _inner.is_server_relay_supported() if _inner != null else false


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	if _inner == null:
		return MultiplayerPeer.CONNECTION_DISCONNECTED
	return _inner.get_connection_status()


func _set_refuse_new_connections(enable: bool) -> void:
	if _inner != null:
		_inner.set_refuse_new_connections(enable)


func _is_refusing_new_connections() -> bool:
	return _inner.is_refusing_new_connections() if _inner != null else false


func _disconnect_peer(peer: int, force: bool) -> void:
	if _inner != null:
		_inner.disconnect_peer(peer, force)


func _close() -> void:
	_queue.clear()
	if _inner != null:
		_inner.close()
