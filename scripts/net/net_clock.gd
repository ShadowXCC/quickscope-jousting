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

## Session is up and the tick loop is running. Fires again after a migration,
## on every peer, with whatever that peer has become.
signal session_started(is_server: bool)

## Session could not be brought up, or went away. [param reason] is for logs.
signal session_failed(reason: String)

## Host only: a peer joined or left. Ids are random in Godot 4.7, so these are
## the only source of truth for who is present.
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)

## The host went away while a match was in progress, and something is standing
## by to take it over (M9).
##
## [b]Emitted instead of [signal session_failed], not as well as it.[/b] A host
## that vanishes is the same event either way; what differs is whether anybody
## can do anything about it. [HostMigration] arms this by setting
## [member migration_armed] once it holds a succession roster, and from then on a
## lost host is a handover rather than the end of the session. Unarmed - in the
## lobby, in practice, before the roster has been published - the old behaviour
## stands, because a failure nothing can recover from should be reported as one.
signal host_lost()

## A matchmade client lost its dedicated server (M24), and is about to dial it again.
##
## [b]Instead of [signal host_lost], because there is nobody to hand over to.[/b] A dedicated
## server has no succession order (docs/DESIGN.md: the order carries every peer's address, which is
## fine among friends and not among strangers), so the only way back is the server it was on. The
## arena dials it again on its ticket for as long as the server holds the chair. See
## [member reconnect_armed].
signal server_lost()

## Seconds to wait for a connection before giving up.
const CONNECT_TIMEOUT := 10.0

## Seconds to wait when dialling a successor, which is much shorter.
##
## A migration walks the succession order until something answers, so a dead
## candidate has to be given up on quickly - the next one is waiting. Three
## seconds is several round trips at any latency this project supports and still
## leaves the whole handover inside a few seconds.
const MIGRATE_TIMEOUT := 3.0

## What this machine's players are called, across a reconnection.
##
## [b]Peer ids do not survive a migration, so chairs cannot be keyed to
## them.[/b] Godot 4.7 hands out random ids (the M0 spike finding) and a fresh
## session draws fresh ones, so after a handover every id in the seat table
## names nobody. This is the name a peer answers to instead: generated once per
## process, sent with the request for a chair, remembered by the host in the seat
## table and in every snapshot, and presented again on the way back in - which is
## how a player gets the horse they were already riding rather than somebody
## else's.
##
## Random rather than derived from anything: a token that was a function of the
## machine would collide between two instances on one developer's desk, which is
## exactly how every check in tools/ runs. [code]--token[/code] overrides it so a
## harness log says "host" and "alice" instead of two numbers.
var player_token := ""

## The port this peer will listen on if it is elected host (M9). 0 means the
## port the session is already using, which is what a player on a LAN wants:
## the old host is gone, so its port is free.
##
## Set by [code]--migrate-port[/code], because every check in tools/ runs several
## peers on one machine and they cannot all listen on the same one.
var requested_migration_port := 0

## Whether a lost host should be treated as a handover. Set by [HostMigration].
var migration_armed := false

## Whether this peer takes part in a handover at all.
##
## Off by [code]--no-migrate[/code], which exists so the behaviour M9 replaced
## can still be run: a lost host is reported as a failed session, the way it was
## before there was anywhere for the match to go. The check uses it as the
## control arm - a run that is meant to end when the host dies, next to the one
## that is meant to carry on.
var migration_enabled := true

## This process is a dedicated server (M24): headless, nobody in a chair, run by its orders.
## Set by [code]--dedicated[/code] or the [code]dedicated_server[/code] export's feature tag,
## never by a missing display - every harness is a headless player.
var dedicated := false

## A matchmade client's join ticket (M24), or empty. Sent in place of [member player_token]
## wherever a peer says who it is to a dedicated server. See [method credential].
var requested_ticket := ""

## Whether a lost server is dialled again rather than reported (M24): set by the arena once a
## matchmade client is seated. See [signal server_lost].
var reconnect_armed := false

var transport: NetTransport = null
var is_server := false
var is_up := false

## Whether the tree is stopped for a pause menu, and the tick it stopped on.
## See [method freeze].
var _frozen := false
var _frozen_tick := -1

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

## Whether the session about to start is closed (M14, docs/UI_FLOW.md §5): loopback only, no
## peers, no port on the LAN. Duel, Practice, Same Couch, the attract joust and --solo are; an
## Open Field host and --host are not. See [method ENetTransport.shut].
var requested_closed := false

## Fill every empty chair with the rules' bot once the session is up, without calling the
## session practice. Same Couch's 2v2 is the case: the pair are on one horse and the other is
## the bots', and Discord should still say "Splitscreen".
var requested_fill := false

## What the menus launched, for the arena, Discord and the checks: "duel", "practice", "couch",
## "host", "join", or "" for the command line.
var requested_mode := ""

## Whether this session opens in a lobby room (M15, docs/UI_FLOW.md §4.9): Open Field and Same
## Couch from the menus, and [code]--room[/code] on the command line. A host with it on runs the
## room; a joiner with it on is ready to be shown one, and stays in the plain arena if the host it
## reached has none.
var requested_room := false

## The seed the host rolls its first world from (M17), or 0 for a fresh one each session.
## Command line only ([code]--world-seed[/code]): the checks and the shot tools need the same
## world twice, and nobody playing does.
var requested_world_seed := 0

## Say the world and its placement hash every time it changes (M17, [code]--world-log[/code]),
## which costs a whole [WorldPlan] - so only when a check is asking. tools/world_check.sh
## compares two peers' lines.
var requested_world_log := false

## Whether an Open Field host announces itself on the LAN (M15; a toggle on the Host page, decided
## at Start M15). Closed sessions never do, whatever this says.
var requested_lan := true

## What this machine's players are called in the room and on the results page, in slot order:
## their profile names, or [code]--name[/code]. Empty entries fall back to the profile.
var requested_names: Array = []
## The titles they wear (M16), in slot order: "Noscope Paladin", or empty for a name the command
## line gave.
var requested_titles: Array = []
## The profile each local seat rides as (M16), by id, so the arena's store credits the same
## records the menus picked. Empty: whatever the save file's seats say.
var requested_profiles: Array = []

## Whether a lost host closes the session instead of being handed over (M15).
##
## [b]The room is not a match, and migration stays an in-match feature[/b] (settled at Start
## M15: "the host leaving the room closes it"). [Room] holds this while its doors are open and
## lets go while a match rides, on every peer, so a host who walks out of the room ends it with
## "The host fled" rather than electing somebody to keep an empty lobby going.
var migration_held := false

## The address a join is dialling, for the Connecting page and a failure's note (M14).
var requested_join_address := ""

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

## The whole mix, 0 to 1, and whether to print cues instead of playing them
## (M11). Carried here with the rest of the command line's answers; see
## [AudioMixer].
var requested_volume := 1.0
var requested_audio_log := false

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

## Where the settings file lives, or empty for
## [constant LocalSettingsStore.FILE] (v0.13.1).
##
## [b]Only a harness sets this[/b], for the reason
## [member requested_stats_path] gives: a check that dialled the real player's
## field of view down to 60 degrees to prove it could would be a test that
## changes the thing it is testing. See [code]--settings-path[/code].
var requested_settings_path := ""

## What to connect as, once somebody is ready for it. See [method request_host].
var _pending := {}

## Which bringing-up this is: bumped by every [method _begin], [method close] and [method suspend].
##
## [b]A session attempt that has been given up on must not come back (M15).[/b] [method _begin]
## awaits - the far end, then netfox's clock - and a join that was refused is reported at once
## while its wait for an answer runs on for [constant CONNECT_TIMEOUT]. Leave, host a room, and
## ten seconds later that old wait woke, found the new host's peer connected, started a clock that
## was already running, failed, and suspended the new session out from under the room. Found by
## tools/menu_shots.sh, which hosts a room straight after a join to nobody. An attempt now checks
## it is still the current one each time it wakes, and leaves quietly if not.
var _epoch := 0

## The port this peer brought the session up on, so a successor can reuse it.
var _session_port := NetTransport.DEFAULT_PORT

## How the impaired link was configured, so a migrated session is carried over
## the same one.
##
## [b]A migration must not quietly repair the link it is tested on.[/b] Every
## check in tools/ runs over [DebugLatencyTransport], and a handover that brought
## the new session up on plain ENet would measure a migration at 0 ms whatever
## the run asked for - the one number the check is about. So the shape of the
## transport is remembered rather than the instance, and rebuilt for each
## session.
var _link := {}


func _ready() -> void:
	if player_token.is_empty():
		player_token = _mint_token()


## A name for this machine's players that no other process is likely to pick.
##
## The process id alone would not do: a check that starts four peers and kills
## one is entitled to see the operating system reuse a number. The random half is
## what makes a collision a coincidence rather than a certainty.
## What this peer presents when it asks for a chair: its ticket on a dedicated server (M24), its
## token everywhere else.
func credential() -> String:
	return requested_ticket if requested_ticket != "" else player_token


func _mint_token() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "p%d-%04x" % [OS.get_process_id(), rng.randi() & 0xFFFF]


## Record the intent to host, without acting on it.
##
## Connecting is deliberately separated from deciding to connect, because the
## order matters and getting it wrong is noisy: netfox starts replicating as
## soon as the host's clock is running, and it addresses state by node path. A
## peer that connects before its riders are in the tree is sent state for nodes
## it does not have, which Godot reports as "Node not found" and drops. So the
## scene that owns the replicated nodes is what calls [method start_pending],
## once it is actually built.
func request_host(port: int = NetTransport.DEFAULT_PORT, max_peers: int = 4, with_transport: NetTransport = null, practice: bool = false, rules: MatchRules = null, closed: bool = false) -> void:
	# A closed session is plain ENet on loopback whatever link was asked for: there is nobody at
	# the other end for a debug delay to delay.
	if closed:
		with_transport = ENetTransport.shut()
	_pending = {"mode": "host", "port": port, "max_peers": max_peers, "transport": with_transport}
	requested_practice = practice
	requested_rules = rules
	requested_closed = closed
	requested_join_address = ""


## Record the intent to join. See [method request_host].
func request_join(address: String, port: int = NetTransport.DEFAULT_PORT, with_transport: NetTransport = null) -> void:
	_pending = {"mode": "join", "address": address, "port": port, "transport": with_transport}
	requested_practice = false
	requested_closed = false
	requested_fill = false
	requested_join_address = address


## Whether the session up now is closed. See [member requested_closed].
func is_closed() -> bool:
	var enet := transport as ENetTransport
	return enet != null and enet.closed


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
	_remember_link(t)
	_session_port = port
	var err := t.host(port, max_peers)
	if err != OK:
		_report_failure(t.why() if t.why() != "" else "host on port %d failed: error %d" % [port, err])
		return err
	return await _begin(t)


## Join a host. [param transport] defaults to plain ENet.
func join(address: String, port: int = NetTransport.DEFAULT_PORT, with_transport: NetTransport = null) -> Error:
	var t := with_transport if with_transport != null else ENetTransport.new()
	_remember_link(t)
	_session_port = port
	# A carrier that has to look the host up first: a Steam lobby answers with its owner (M23).
	# Given up on if the session is closed while it asks - Cancel on the Connecting page.
	var epoch := _epoch
	var dial: String = await t.resolve(address)
	if epoch != _epoch:
		return ERR_UNAVAILABLE
	if dial.is_empty():
		_report_failure(t.why() if t.why() != "" else "nobody answers at %s" % address)
		return ERR_CANT_RESOLVE
	var err := t.join(dial, port)
	if err != OK:
		_report_failure(t.why() if t.why() != "" else "join %s:%d failed: error %d" % [address, port, err])
		return err
	return await _begin(t)


# --- Host migration (M9) ---

## The port this peer would listen on if elected. See
## [member requested_migration_port].
func migration_port() -> int:
	return requested_migration_port if requested_migration_port > 0 else _session_port


## The port this session is on: what a host listens on, or what a client dialled (M15: what the
## LAN beacon announces).
func session_port() -> int:
	return _session_port


## Take the session down without reporting a failure, keeping what it would take
## to bring another one up.
##
## [b]Stopping the clock is what freezes the match, and that is deliberate.[/b]
## netfox emits no ticks while it is stopped, so every rider, every phase and
## every timer in the simulation simply stands still for the length of the
## handover - without a pause flag anywhere in [code]sim/[/code], and without a
## single line that has to remember to check one. The arena is still standing and
## nothing has been freed; it resumes mid-match when a new clock starts.
func suspend() -> void:
	_epoch += 1
	# [b]Unconditionally, not only when the session came up.[/b] netfox's clock
	# is started partway through [method _begin] and keeps emitting ticks once it
	# has been, whether or not this ever reached [member is_up] - and a tick loop
	# running against a closed peer asks it for its id every tick, which Godot
	# answers with an error, for ever. One abandoned dial during a migration
	# wrote 450 MB of "the multiplayer instance isn't currently active" into a
	# check's log before anything else went wrong. Stopping an already-stopped
	# clock is a no-op.
	NetworkTime.stop()
	if transport != null:
		transport.close()
	transport = null
	is_up = false
	multiplayer.multiplayer_peer = null
	_disconnect_session_signals()


# --- The pause (v0.13.1) ---

## Whether anybody else is in this session.
##
## [b]Peers, not [member is_server].[/b] A practice session is a listen server
## with nobody on it, and so is a host still waiting on the line - both are
## genuinely offline and can be stopped dead. A practice host somebody joined is
## not, and neither is a client. What decides it is whether stopping this
## machine would stop somebody else's pass.
func is_solo() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	return multiplayer.get_peers().is_empty()


## Whether the match is frozen. See [method freeze].
func is_frozen() -> bool:
	return _frozen


## Stop the match where it stands, for a pause menu over a solo session.
##
## [b]A tree pause rather than [method suspend], and the difference is the
## transport.[/b] Stopping netfox's clock does freeze the simulation - that is
## the whole of the handover freeze, and docs/DESIGN.md says so - but
## [method suspend] also closes the socket and drops the peer, and
## [method _NetworkTime.start] sets the tick counter back to zero on the way in
## again. A pause that reconnected the session and dated every wound a thousand
## ticks in the future is not a pause. So this stops the tree instead: netfox's
## autoloads are pausable, so no tick is emitted, and every rider, phase and
## timer in the simulation stands still because all of them are functions of the
## tick.
##
## [b]Only ever called where [method is_solo] holds.[/b] A pass with somebody
## else in it keeps riding behind the menu - see [TournamentGrounds].
func freeze() -> void:
	if _frozen:
		return
	_frozen = true
	_frozen_tick = NetworkTime.tick
	get_tree().paused = true


## Let it ride again, from the tick the freeze left on.
##
## [b]This is the line the pause turns on.[/b] netfox notices a pause
## ([code]NOTIFICATION_UNPAUSED[/code], network-time.gd) and recovers from it by
## reading the tick back off [NetworkTimeSynchronizer] - whose clock is
## [code]Time.get_unix_time_from_system()[/code] plus an offset, which is wall
## clock and does not stop for anything. Left alone, a thirty second pause snaps
## the counter forward eighteen hundred ticks [i]without running them[/i]: in
## this simulation every condition is remembered as the tick it landed on and
## [RoundFlow] is a timeline of scheduled ticks, so the phase would jump a pass
## ahead while the riders stood on the start line. That is M9's tick-rebase
## problem arriving from the other direction, and it would be silent until
## something desynced.
##
## So both clocks are set back to the frozen tick and netfox's own recovery is
## stood down, which is exactly what [method _NetworkTime.start] does on the way
## in (network-time.gd, "Set initial clock state"). The tree is unpaused first
## because that is when netfox latches the notification; overruling it
## afterwards is what makes this deterministic rather than a race with the
## length of one frame.
func thaw() -> void:
	if not _frozen:
		return
	_frozen = false
	get_tree().paused = false
	_realign_clock(_frozen_tick)


## Put netfox's two clocks back on [param tick]. See [method thaw].
func _realign_clock(tick: int) -> void:
	if tick < 0:
		return
	var seconds := NetworkTime.ticks_to_seconds(tick)
	# The sync clock first: netfox's pause recovery and its clock stretch are
	# both differences against it, so a clock left on wall time would drag the
	# tick loop back to the pause's length however the counter was set.
	NetworkTimeSynchronizer._clock.set_time(seconds)
	NetworkTime._clock.set_time(seconds)
	NetworkTime._last_process_time = seconds
	NetworkTime._next_tick_time = seconds
	NetworkTime._tick = tick
	NetworkTime._was_paused = false


## Become the host of a session that already exists, on [param port].
##
## Called by [HostMigration] on the elected peer, after [method suspend].
func become_host(port: int, max_peers: int = 4) -> Error:
	var t := _rebuild_link()
	_session_port = port
	var err := t.host(port, max_peers)
	if err != OK:
		_report_failure("could not take the match over on port %d: error %d" % [port, err])
		return err
	print("[net] taking the match over as host on port %d" % port)
	return await _begin(t)


## Dial the peer that has taken the match over.
##
## The short timeout is the point: a migration walks the succession order, so a
## candidate that does not answer has to be given up on rather than waited for.
func rejoin(address: String, port: int) -> Error:
	var t := _rebuild_link()
	_session_port = port
	var err := t.join(address, port)
	if err != OK:
		return err
	return await _begin(t, MIGRATE_TIMEOUT)


## Remember the shape of the link so a later session can be carried the same
## way. See [member _link].
##
## [b]The carrier is part of the shape (M23).[/b] A migrated Steam session that
## came back up on ENet would dial a SteamID as if it were an IP address, and the
## handover would fail for a reason that has nothing to do with migration.
func _remember_link(t: NetTransport) -> void:
	var wrapper := t as DebugLatencyTransport
	var base: NetTransport = wrapper.inner if wrapper != null else t
	_link = {"steam": base is SteamTransport}
	if wrapper == null:
		return
	_link.merge({
		"delay": wrapper.one_way_delay_ms, "jitter": wrapper.jitter_ms,
		"loss": wrapper.loss_pct, "seed": wrapper.rng_seed,
	})


func _rebuild_link() -> NetTransport:
	var base: NetTransport = SteamTransport.make() if bool(_link.get("steam", false)) else ENetTransport.new()
	if not _link.has("delay"):
		return base
	return DebugLatencyTransport.wrapping(base,
		float(_link["delay"]), float(_link["jitter"]), float(_link["loss"]),
		int(_link["seed"]))


## Whether the session up now is carried by Steam (M23): the room shows a lobby code rather than
## addresses, and its door is a Steam lobby rather than the LAN.
func is_steam() -> bool:
	var wrapper := transport as DebugLatencyTransport
	var base: NetTransport = wrapper.inner if wrapper != null else transport
	return base is SteamTransport


## Shut the session down on purpose. Unlike [method suspend], this is the end of
## it: a migration is disarmed, so nothing tries to take over a match that is
## being left deliberately.
func close() -> void:
	_epoch += 1
	# The room's Steam lobby goes with the session (M23) - only here, never on a migration's
	# suspend, which keeps it so the code still finds the match.
	SteamLink.leave_lobby()
	migration_armed = false
	migration_held = false
	reconnect_armed = false
	requested_ticket = ""
	# A frozen tree outlives this scene, so the pause is lifted even on the way
	# out: a menu that quit a match while it was frozen would otherwise hand
	# Boot a paused lobby. No realignment, because there is no tick to go back
	# to - the session being closed is the end of this epoch.
	if _frozen:
		_frozen = false
		_frozen_tick = -1
		get_tree().paused = false
	if not is_up and transport == null:
		return
	NetworkTime.stop()
	if transport != null:
		transport.close()
	transport = null
	is_up = false
	# Offline rather than none (M14): Godot starts every process with an offline peer, and the
	# arena asks for its own id before it connects. With the attract joust closing a session in
	# the menus, every match is now the second session of the process, and a null peer there
	# printed a dozen "No multiplayer peer is assigned" errors on the way into each one.
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_disconnect_session_signals()


func describe() -> String:
	if transport == null:
		return "offline"
	return transport.describe()


## [param connect_timeout] is how long a client waits for the far end. A
## migration passes a short one: it has other candidates to try.
func _begin(t: NetTransport, connect_timeout: float = CONNECT_TIMEOUT) -> Error:
	_epoch += 1
	var epoch := _epoch
	transport = t
	is_server = t.is_server()
	multiplayer.multiplayer_peer = t.peer()

	_disconnect_session_signals()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	print("[net] %s" % t.describe())

	if not is_server:
		# The clock sync below is an RPC, so the link has to be live first.
		if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			var timeout := get_tree().create_timer(connect_timeout)
			# Whichever lands first wins; the timer is what turns a dead host
			# into a reported failure instead of a hang.
			await _race(multiplayer.connected_to_server, timeout.timeout)
			if epoch != _epoch:
				# Given up on while it waited: somebody closed it, or another session began.
				return ERR_UNAVAILABLE
			if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
				if connect_timeout < CONNECT_TIMEOUT:
					# A candidate that did not answer. The caller has an order
					# to walk, so this is a result rather than a failure.
					suspend()
					return ERR_TIMEOUT
				_report_failure("no answer from the host after %.0fs" % connect_timeout)
				return ERR_TIMEOUT

	# Awaited because on a client this returns only once the initial sync is in.
	var start_err: int = await NetworkTime.start()
	if epoch != _epoch:
		return ERR_UNAVAILABLE
	if start_err != OK:
		# Torn down before reporting, for the reason suspend() gives: a clock
		# that half-started would otherwise tick against this dead peer for the
		# rest of the process.
		suspend()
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


## Signals are reconnected for each session, so a migration does not leave the
## previous one's connections behind. Godot's MultiplayerAPI keeps them across a
## peer swap, and a second connect is an error rather than a no-op.
func _disconnect_session_signals() -> void:
	for pair: Array in [
		[multiplayer.peer_connected, _on_peer_connected],
		[multiplayer.peer_disconnected, _on_peer_disconnected],
		[multiplayer.connection_failed, _on_connection_failed],
		[multiplayer.server_disconnected, _on_server_disconnected],
	]:
		var sig: Signal = pair[0]
		var handler: Callable = pair[1]
		if sig.is_connected(handler):
			sig.disconnect(handler)


func _on_peer_connected(peer_id: int) -> void:
	print("[net] peer %d joined" % peer_id)
	# The carrier may have per-link settings to apply, and a server has no link
	# to a peer until it arrives. See ENetTransport.TIMEOUT_MIN_MS, which is what
	# decides how quickly this host would notice that peer going away.
	if transport != null and is_server:
		transport.watch(peer_id)
	peer_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	print("[net] peer %d left" % peer_id)
	peer_left.emit(peer_id)


func _on_connection_failed() -> void:
	_report_failure("connection refused")


## The host has gone. A handover if anything is standing by, a failure if not.
func _on_server_disconnected() -> void:
	if reconnect_armed:
		# A matchmade client (M24): the arena dials the same server again. Suspended first, for
		# the reason the failure branch below gives.
		print("[net] the server has gone; dialling it again")
		suspend()
		server_lost.emit()
		return
	if migration_armed and migration_enabled and not migration_held:
		# [HostMigration] takes it from here, and suspends the session itself -
		# it has to, because the clock has to stop before anything else happens.
		print("[net] the host has gone; standing by to re-form")
		host_lost.emit()
		return
	# [b]Suspended before the failure is reported, and this is not tidiness.[/b]
	# Without it the peer is left pointing at a closed socket with netfox still
	# ticking against it, which is an error per tick for ever. It happened the
	# first time a run armed a migration and then switched it off: nothing was
	# standing by, so nothing tore the session down, and the match neither
	# continued nor ended - it just filled the disk.
	suspend()
	_report_failure("host went away")


func _report_failure(reason: String) -> void:
	push_warning("[net] %s" % reason)
	print("[net] FAILED: %s" % reason)
	session_failed.emit(reason)
