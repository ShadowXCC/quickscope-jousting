extends Node
class_name HostMigration
## The host quits and the match carries on (M9).
##
## docs/DESIGN.md scheduled this last and called it the most complex networking
## item in the plan, on the grounds that migration is "serialize, elect,
## transfer, re-handshake" rather than an archaeology project [i]provided[/i] the
## sim can always be written out whole. [MatchState] has been able to do that
## since the first commit, so what is left is the four verbs, and this is where
## they live.
##
## [b]A dead host cannot be asked for anything, which decides the whole
## shape.[/b] The host is not quitting politely - it is gone, mid-pass, with no
## chance to hand anything over. So everything a successor will need has to
## already be at the survivors before the fact:
##
## [br]1. [b]Serialize[/b] - the host broadcasts a whole [MatchState] a few times
##    a second ([constant HEARTBEAT_TICKS]). Scores, the round, the pass, every
##    chambered round, every wound, every ripped plate, and who is in which chair
##    by a name that outlives a peer id. A few hundred bytes, unreliable and
##    ordered: each one supersedes the last, so a lost heartbeat costs nothing.
## [br]2. [b]Elect[/b] - the host also publishes a [i]succession order[/i], with
##    each peer's address and the port it would listen on. Every peer holds the
##    same list, so when the host goes they all reach the same answer without
##    talking to each other - which is the only option available, because a
##    client is connected to the host and to nobody else. It cannot ask who else
##    survived, so the order is walked from the top and a candidate that does not
##    answer is given up on. See [method _migrate].
## [br]3. [b]Transfer[/b] - the elected peer brings up a listen socket and
##    restores the newest snapshot it holds. See
##    [method MatchSim.assume_authority].
## [br]4. [b]Re-handshake[/b] - everybody else dials it, is given back the chair
##    their token was in, and is sent the match whole: the mapping, the rules,
##    the paint, the timeline and the snapshot. The same republishing a late
##    joiner has always triggered, which is why there is no catch-up path here.
##
## [b]What this is not.[/b] It is not resilient to the whole lobby dying at once,
## it does not survive the elected peer dying during the handover (the order is
## walked once), and over ENet the token a peer presents is taken at its word - a
## peer on the same LAN could claim a chair that is not its own. The first two
## are bounded by the order being walked from a published list, so the failure is
## a reported one. The third is what a real identity buys, and over Steam (M23)
## it is bought: a token is held to the account that first claimed it
## ([method claim]).

## The slowest a whole snapshot goes out, in ticks. 30 is twice a second at 60 Hz.
##
## [b]A floor rather than a cadence, because the cadence is not what keeps a
## migrated match honest.[/b] Everything that decides a match - a wound, a kill, a
## round, a chambered round - forces a heartbeat out the moment it happens (see
## [method mark_dirty]), so the gap between heartbeats only ever covers things
## that drift. Relying on the clock alone would mean a wound landing a tenth of a
## second before the host died was simply not in the snapshot the successor took
## over from, which is exactly the claim docs/DESIGN.md's done-when makes about
## migration.
##
## [b]And it is sent reliably, which it was not at first.[/b] A whole
## [MatchState] measures a little over 2 KB on the wire - the timeline and four
## seats' worth of condition arrays, not the handful of floats it looks like - and
## that is above ENet's 1392-byte MTU, which it reported in as many words. An
## unreliable packet over the MTU is fragmented and then dropped entirely if any
## one fragment is lost, so at the 5% loss this project tests at a tenth of the
## heartbeats would have gone missing, in bursts, for no saving: reliable
## fragments are retransmitted individually. Twice a second at 2 KB is a
## rounding error next to the state netfox already sends every tick.
const HEARTBEAT_TICKS := 30

## How long a survivor waits before dialling, in seconds, so the peer it is
## dialling has had a moment to start listening.
const DIAL_DELAY := 0.5

## Tries per candidate before moving down the order. The elected peer has a
## socket up within a frame or two of noticing, but it notices on its own ENet
## timeout, which is not the same tick as everybody else's.
const DIAL_ATTEMPTS := 3

## A migration has begun on this peer: the clock has stopped and the match is
## standing still. Carries nothing - what happens next is not decided yet.
signal migration_started()

## This peer is the match now, and is waiting for the others to dial in.
signal became_host()

## The match is whole again on this peer, hosting or not.
signal migration_finished(as_host: bool)

## It could not be saved: nobody in the order answered and this peer is not in
## it either. The session is over.
signal migration_failed(reason: String)

## The simulation this is migrating. Set by [MatchSim], which owns this node.
var sim: MatchSim = null

## The succession order, every peer's copy, as published by the host: an array
## of [code]{token, address, port}[/code] in join order.
##
## [b]Join order rather than anything cleverer, and the ordering is the host's to
## choose.[/b] What matters for correctness is only that every peer reads the
## same list in the same order; the host could sort it by measured round trip
## tomorrow and nothing here would change.
var order: Array = []

## Host side: peer id -> [code]{token, port, joined}[/code].
var peers := {}

## The tokens the departed host had published, less this peer's own: who a new
## host should wait for before riding again.
##
## [b]Taken at the moment the host is lost, because the order does not survive
## the takeover.[/b] A peer that becomes the host rebuilds its roster from the
## survivors as they dial in, so by the time it asks "who am I waiting for" the
## published order is empty - which would have read as "nobody", and the pass
## would have been re-ridden before anybody arrived.
var expected: Array[String] = []

## Token -> the account it was first claimed from, on a carrier that vouches for
## accounts (M23: Steam's SteamIDs). Every peer learns it from the published order,
## so a successor can hold a returning token to it as well as the host can.
var accounts := {}
## Tokens presented from an account other than the one that first claimed them (M23). For the
## checks: tools/steam_check.sh forges one.
var forged := 0

## The newest snapshot this peer holds, and the tick it was taken at. Empty on
## the host, which does not need one.
var snapshot: MatchState = null

## Whether a migration is under way on this peer.
var migrating := false

# Counters, for the harness and the overlay. Rates and totals rather than logs,
# matching the rest of this project's netcode.
## Heartbeats this peer has sent (host) or applied (client).
var heartbeats_sent := 0
var heartbeats_seen := 0
## Migrations this peer has lived through, and how many of them it hosted.
var migrations := 0
var takeovers := 0
## Candidates dialled and given up on while walking the order.
var candidates_dialled := 0
var candidates_refused := 0
## The tick this peer resumed on, or -1. Host and client, so a check can ask both
## ends what the handover cost.
var resumed_tick := -1

## The tick the last heartbeat went out on, or a long time ago.
##
## Public because a harness needs to know which tick a snapshot describes: the
## only well-defined reference for "what the host believed when it died" is the
## last thing it actually sent. See tools/migration_check.sh.
var last_heartbeat_tick := -HEARTBEAT_TICKS
## Something has happened that a snapshot would answer differently, so the next
## tick loop sends one without waiting for the cadence. See [method mark_dirty].
var _dirty := false


func _ready() -> void:
	name = "HostMigration"
	NetClock.host_lost.connect(_on_host_lost)
	NetClock.peer_left.connect(_on_peer_left)
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


func _exit_tree() -> void:
	if NetworkTime.after_tick_loop.is_connected(_on_after_tick_loop):
		NetworkTime.after_tick_loop.disconnect(_on_after_tick_loop)
	NetClock.migration_armed = false


# --- The roster ---

## Host side: note what a peer calls itself and where it could be reached.
##
## Called by [MatchSim] out of the request for a chair, which is the one message
## a joining peer sends before anything else - so identity, the number of players
## and the chair arrive together rather than in three handshakes that can race.
func note_peer(peer_id: int, token: String, port: int) -> void:
	if not NetClock.is_server or peer_id <= 0 or token.is_empty():
		return
	var known: Dictionary = peers.get(peer_id, {})
	if known.get("token", "") == token and int(known.get("port", 0)) == port:
		return
	peers[peer_id] = {
		"token": token,
		"port": port if port > 0 else NetTransport.DEFAULT_PORT,
		"joined": int(known.get("joined", peers.size())),
	}
	_publish_order()


## What [param peer_id] calls itself, or empty. [constant SeatTable.BOT_TOKEN] for a chair
## the host is filling itself.
func token_of_peer(peer_id: int) -> String:
	# Negative is the host filling a chair itself - see MatchSim.BOT_PEER_ID,
	# which is negative precisely so it cannot be mistaken for a real id.
	if peer_id < 0:
		return SeatTable.BOT_TOKEN
	if peer_id > 0 and peer_id == _own_peer_id():
		return NetClock.player_token
	return String((peers.get(peer_id, {}) as Dictionary).get("token", ""))


## The token [param peer_id] is known by, given that it presented [param token] (M23). Host only.
##
## [b]Over Steam a token is held to the account that first claimed it.[/b] A token is what gives a
## returning player back their chairs after a migration, and it is sent by the player - so over
## ENet anybody who learned it could claim somebody else's horse, which M9 left open until there was
## a real identity. Steam authenticates the connection, so the SteamID a host reads for a peer is an
## account and not a claim. A carrier that cannot vouch for accounts is taken at its word, as before.
##
## The token itself, bound to the peer's account if it was not yet - or, when another account
## already holds it, the token with this peer's account after it: a newcomer of its own, which can
## take nobody's chair and nobody's place in the room. Everything a peer says it is called goes
## through here first: the request for a chair, and the room's hello.
func claim(token: String, peer_id: int) -> String:
	if token.is_empty():
		return token
	var account := _account_of(peer_id)
	if account == "":
		return token
	if not accounts.has(token):
		accounts[token] = account
		return token
	if String(accounts[token]) == account:
		return token
	forged += 1
	print("[migrate] %s is claimed by another account; a newcomer instead" % token)
	return "%s@%s" % [token, account]


## The account [param peer_id] connected as, or empty on a carrier that cannot say.
func _account_of(peer_id: int) -> String:
	var t := NetClock.transport
	if t == null or not t.verifies_accounts():
		return ""
	return t.address_of(peer_id)


## Whether [param token] is a peer this match knows about - which is what decides
## whether a migrated host should wait for it. The host's own token is not in
## here, and that is the point: it is the one peer that is never coming back.
func expects(token: String) -> bool:
	if token.is_empty() or token == SeatTable.BOT_TOKEN or token == NetClock.player_token:
		return false
	return expected.has(token)


func _publish_order() -> void:
	if not NetClock.is_server:
		return
	# [b]A dedicated server sends no succession order (M24).[/b] The order carries every peer's
	# address, which is fine among friends and not among strangers, and a server nobody sits in has
	# nobody to hand the match to anyway: if it dies, the match is void.
	if NetClock.dedicated:
		return
	var ids := peers.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		return int(peers[a]["joined"]) < int(peers[b]["joined"]))
	var built := []
	for peer_id: int in ids:
		var address := NetClock.transport.address_of(peer_id) if NetClock.transport != null else ""
		if address.is_empty():
			# A peer the carrier cannot place is left out rather than published
			# with a guess: an entry nobody can dial would stall every survivor
			# walking the order for its whole timeout.
			continue
		built.append({
			"token": peers[peer_id]["token"],
			"address": address,
			"port": peers[peer_id]["port"],
		})
	_apply_order(built)
	_rpc_order.rpc(built)


## Reliable and whole, for the reasons the seat mapping is: it is idempotent, a
## late joiner needs no catch-up path, and the list is tiny.
@rpc("authority", "call_remote", "reliable")
func _rpc_order(entries: Array) -> void:
	_apply_order(entries)


func _apply_order(entries: Array) -> void:
	var built := []
	for item: Variant in entries:
		if item is not Dictionary:
			continue
		# Nothing off the wire is trusted into a dial. A token that is not a
		# string, an address that is not one, or a port outside the legal range
		# would otherwise be handed to the transport during a migration, which is
		# the worst possible moment to find out.
		var entry: Dictionary = item
		var token: Variant = entry.get("token", "")
		var address: Variant = entry.get("address", "")
		var port := int(entry.get("port", 0))
		if token is not String or address is not String:
			continue
		if (token as String).is_empty() or (address as String).is_empty():
			continue
		if port <= 0 or port > 65535:
			continue
		built.append({"token": token, "address": address, "port": port})
	order = built
	# Every peer keeps who each token belongs to, so a successor can check a returning one (M23).
	# The first claim stands: an order that later disagreed would be the very thing being checked.
	if NetClock.transport != null and NetClock.transport.verifies_accounts():
		for entry: Dictionary in built:
			if not accounts.has(entry.token):
				accounts[entry.token] = String(entry.address)
	# From here on a lost host is a handover rather than the end of the session.
	# Armed only once there is somewhere to go: before this, and when the peer
	# has opted out, reporting a failure is the honest answer.
	NetClock.migration_armed = NetClock.migration_enabled and not order.is_empty()
	if not order.is_empty():
		print("[migrate] succession: %s" % describe_order())


func describe_order() -> String:
	var parts := PackedStringArray()
	for entry: Dictionary in order:
		parts.append("%s@%s:%d" % [entry["token"], entry["address"], entry["port"]])
	return "none" if parts.is_empty() else " then ".join(parts)


func _on_peer_left(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	if peers.erase(peer_id):
		_publish_order()


# --- The heartbeat ---

## The match has changed in a way worth carrying over at once. Called by
## [MatchSim] from damage, a round won and a chambered round.
##
## Sets a flag rather than sending, so several changes on one tick - a kill is a
## wound and a round and a phase - cost one heartbeat between them.
func mark_dirty() -> void:
	_dirty = true


func _on_after_tick_loop() -> void:
	if not NetClock.is_server or sim == null or migrating:
		return
	# [b]Nothing is sent when nobody could act on it.[/b] A host playing alone -
	# practice, or a harness driving one process - would otherwise serialize the
	# whole match twice a second and send it to an empty room, and a peer that
	# has opted out of migration will never take anything over. That is not only
	# waste: it is 2 KB of reliable traffic a second on a link some of this
	# project's checks are measuring to the tick, and switching M9 on perturbed
	# M7's bot check by exactly one sample tick in a hundred and seventy before
	# this guard existed.
	if not NetClock.migration_enabled or multiplayer.get_peers().is_empty():
		return
	if not _dirty and NetworkTime.tick - last_heartbeat_tick < HEARTBEAT_TICKS:
		return
	# Nothing to carry over before a round is on the line, and nothing worth
	# carrying once the match is decided: a migration during either resolves to
	# the arena re-forming by itself.
	if sim.flow.phase_at(NetworkTime.tick) == RoundFlow.PHASE_FORMING:
		return
	last_heartbeat_tick = NetworkTime.tick
	_dirty = false
	heartbeats_sent += 1
	_rpc_heartbeat.rpc(sim.snapshot().to_bytes())


## Reliable, for the reason given at [constant HEARTBEAT_TICKS]: a snapshot is
## over ENet's MTU, and an unreliable packet that has to be fragmented is lost
## whole whenever one fragment is.
@rpc("authority", "call_remote", "reliable")
func _rpc_heartbeat(bytes: PackedByteArray) -> void:
	var state := MatchState.from_bytes(bytes)
	if state == null:
		# A format this build does not know. Reported rather than swallowed: it
		# means the two ends are different builds, and the match is going to
		# behave oddly in ways that have nothing to do with migration.
		push_warning("[migrate] a heartbeat this build cannot read")
		return
	snapshot = state
	heartbeats_seen += 1


## How stale this peer's snapshot is, in ticks, or -1 if it has none.
func snapshot_age() -> int:
	return -1 if snapshot == null else maxi(0, NetworkTime.tick - snapshot.tick)


# --- Elect, transfer, re-handshake ---

func _on_host_lost() -> void:
	if migrating or not NetClock.migration_enabled:
		return
	_migrate()


## The whole handover, on a survivor. Coroutine: most of it is waiting.
func _migrate() -> void:
	migrating = true
	migrations += 1
	_dirty = false
	last_heartbeat_tick = NetworkTime.tick - HEARTBEAT_TICKS
	expected.clear()
	for entry: Dictionary in order:
		var token := String(entry["token"])
		if token != NetClock.player_token:
			expected.append(token)
	# The clock stops here, and with it every rider, phase and timer in the
	# simulation. See NetClock.suspend.
	NetClock.suspend()
	migration_started.emit()
	print("[migrate] host lost at tick %d; %s" % [NetworkTime.tick, describe_order()])

	var mine := NetClock.player_token
	for index in order.size():
		var entry: Dictionary = order[index]
		if String(entry["token"]) == mine:
			await _take_over(int(entry["port"]))
			return
		if await _dial(entry):
			return

	# Nobody in the order answered. If this peer was not in it at all - it joined
	# after the last publish - hosting is still better than ending the match.
	if not _in_order(mine):
		print("[migrate] not in the order and nobody answered; taking it over anyway")
		await _take_over(NetClock.migration_port())
		return
	migrating = false
	var reason := "no successor answered"
	print("[migrate] FAILED: %s" % reason)
	migration_failed.emit(reason)


func _in_order(token: String) -> bool:
	for entry: Dictionary in order:
		if String(entry["token"]) == token:
			return true
	return false


## Dial one candidate. True if the match was rejoined through it.
func _dial(entry: Dictionary) -> bool:
	candidates_dialled += 1
	for attempt in DIAL_ATTEMPTS:
		# The candidate notices the dead host on its own ENet timeout, which is
		# not this peer's tick, so the first dial can be early.
		await _wait(DIAL_DELAY)
		var err := await NetClock.rejoin(String(entry["address"]), int(entry["port"]))
		if err == OK:
			print("[migrate] rejoined %s at %s:%d" % [
				entry["token"], entry["address"], entry["port"]])
			sim.resume_session(false)
			_finish(false)
			return true
	candidates_refused += 1
	print("[migrate] %s did not answer; next in the order" % entry["token"])
	return false


## Become the match. Brings up a listen socket, then hands the restored snapshot
## to the simulation.
func _take_over(port: int) -> void:
	takeovers += 1
	print("[migrate] taking the match over on port %d" % port)
	var err := await NetClock.become_host(port)
	if err != OK:
		migrating = false
		var reason := "could not listen on port %d: error %d" % [port, err]
		print("[migrate] FAILED: %s" % reason)
		migration_failed.emit(reason)
		return
	# Re-publish the order with this peer out of it, so a second migration has
	# somewhere to go. Rebuilt from the survivors as they dial in; until then it
	# is empty, which correctly disarms a handover that has nowhere to land.
	peers.clear()
	_publish_order()
	# Its own paint first, then the match: assume_authority republishes the whole
	# arena, and the paint table is rebuilt from what each peer has declared.
	sim.resume_session(true)
	sim.assume_authority(snapshot)
	became_host.emit()
	_finish(true)


func _finish(as_host: bool) -> void:
	migrating = false
	resumed_tick = NetworkTime.tick
	migration_finished.emit(as_host)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _own_peer_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1


## One line for a log or the debug overlay.
func describe() -> String:
	if migrating:
		return "re-forming"
	var parts := PackedStringArray()
	parts.append("%d migration(s)" % migrations)
	if takeovers > 0:
		parts.append("%d as host" % takeovers)
	if NetClock.is_server:
		parts.append("%d heartbeat(s) out" % heartbeats_sent)
	else:
		parts.append("%d in, %d ticks stale" % [heartbeats_seen, snapshot_age()])
	return ", ".join(parts)
