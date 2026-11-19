extends NetTransport
class_name DebugLatencyTransport
## Wraps another [NetTransport] and degrades its link, so two instances on one
## machine can be tested as if they were far apart.
##
## docs/DESIGN.md calls this the primary netcode test instrument and requires it
## from M1, because hit registration (M2) has to be validated at 0/40/80/150/250
## ms without a second machine.
##
## The impairment itself is in [LatencyPeer], whose class note documents what it
## can and cannot honestly simulate - in short, it is a send-side wrapper above
## ENet, so its loss figure covers unreliable traffic and its delay is quantised
## to a frame. tools/net_sim.py is the below-ENet alternative when a number has
## to be exact.
##
## Both ends must be configured for a symmetric link; each one adds its own
## [member one_way_delay_ms] to the round trip.

## The real transport underneath.
var inner: NetTransport

## Per-end one-way delay, jitter and unreliable-packet loss. See [LatencyPeer].
var one_way_delay_ms := 0.0
var jitter_ms := 0.0
var loss_pct := 0.0

## Seeds the impairment RNG. 0 leaves it randomised. Set it to make a run with
## loss reproducible.
var rng_seed := 0

var _latency_peer: LatencyPeer = null


static func wrapping(transport: NetTransport, delay_ms: float, jitter: float, loss: float, seed_value: int = 0) -> DebugLatencyTransport:
	var t := DebugLatencyTransport.new()
	t.inner = transport
	t.one_way_delay_ms = delay_ms
	t.jitter_ms = jitter
	t.loss_pct = loss
	t.rng_seed = seed_value
	return t


## Round trip this transport implies if the far end is configured the same way.
func rtt_ms() -> float:
	return one_way_delay_ms * 2.0


func host(port: int = DEFAULT_PORT, max_peers: int = 4) -> Error:
	var err := inner.host(port, max_peers)
	if err != OK:
		return err
	_wrap(true)
	return OK


func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var err := inner.join(address, port)
	if err != OK:
		return err
	_wrap(false)
	return OK


func _wrap(server: bool) -> void:
	_latency_peer = LatencyPeer.new()
	_latency_peer.one_way_delay_ms = one_way_delay_ms
	_latency_peer.jitter_ms = jitter_ms
	_latency_peer.loss_pct = loss_pct
	_latency_peer.setup(inner.peer(), server, rng_seed)
	_peer = _latency_peer
	_is_server = server


## Both forwarded to the real carrier: the impairment sits above ENet, so it is
## ENet that holds the links and knows where they come from.
func watch(peer_id: int) -> void:
	if inner != null:
		inner.watch(peer_id)


func address_of(peer_id: int) -> String:
	return inner.address_of(peer_id) if inner != null else ""


func resolve(address: String) -> String:
	return await inner.resolve(address) if inner != null else address


func why() -> String:
	return inner.why() if inner != null else ""


func verifies_accounts() -> bool:
	return inner != null and inner.verifies_accounts()


## Impairment counters, for test output. Empty before the link is up.
func stats() -> Dictionary:
	if _latency_peer == null:
		return {}
	return {
		"sent": _latency_peer.packets_sent,
		"dropped": _latency_peer.packets_dropped,
		"bytes": _latency_peer.bytes_sent,
	}


func is_impaired() -> bool:
	return one_way_delay_ms > 0.0 or jitter_ms > 0.0 or loss_pct > 0.0


func close() -> void:
	super()
	_latency_peer = null
	if inner != null:
		inner.close()


func describe() -> String:
	return "%s [debug link: %.0f ms one-way (%.0f ms rtt), %.0f ms jitter, %.1f%% unreliable loss]" % [
		inner.describe() if inner != null else "?",
		one_way_delay_ms, rtt_ms(), jitter_ms, loss_pct,
	]
