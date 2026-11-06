extends Node
class_name MatchSim
## Root of authority. Owns the riders, decides who rides which lane, and can
## hand out or take back a [MatchState].
##
## docs/DESIGN.md makes this the one simulation every mode runs through -
## online, LAN, splitscreen and practice alike - so that netcode is never
## retrofitted. M1 populates it with two riders and nothing else; round flow
## (M3), the rifle (M2) and bots (M7) hang off the same root.
##
## [b]Lane assignment is dynamic, and has to be.[/b] Godot 4.7's ENet peer ids
## are random (M0 spike finding), so nothing may assume the host is 1 and the
## client is 2. The host owns the lane-to-peer mapping and broadcasts it whole
## and reliably whenever it changes. Broadcasting the whole mapping rather than
## a delta is deliberate: it is idempotent, a late joiner needs no catch-up
## path, and M9's migration can re-publish it as-is from a restored snapshot.

## The local peer now owns [param rider]. This is the cue for the client layer
## to attach input and a camera; it can fire well after the scene is up.
signal local_rider_assigned(rider: Rider)

## A lane changed hands, including to nobody (peer 0).
signal lane_assigned(lane: int, peer_id: int)

## Both lanes are occupied and the duel can be ridden.
signal lanes_filled()

## The charge begins on this tick, on every peer.
signal charge_scheduled(tick: int)

## Ticks between the host scheduling the charge and the charge starting. Has to
## outlast one reliable round trip on a bad link, or a client would learn about
## the start only after it had happened. 30 ticks is half a second at 60 Hz.
const CHARGE_LEAD_TICKS := 30

const RIDER_SCENE := preload("res://scenes/rider/rider.tscn")
const LANES := [RailsPath.LANE_A, RailsPath.LANE_B]

@export var layout: ArenaLayout
@export var tuning: RiderTuning

## lane -> Rider
var riders := {}
## lane -> peer id, 0 meaning unclaimed. Authoritative on the host.
var lane_peers := {RailsPath.LANE_A: 0, RailsPath.LANE_B: 0}

var rails: RailsPath
var local_rider: Rider = null

## Tick the charge begins on, -1 until the host has named it.
var start_tick := -1

var _charge_scheduled := false

var _synchronizers := {}  # lane -> RollbackSynchronizer


func _ready() -> void:
	if layout == null:
		layout = ArenaLayout.new()
	if tuning == null:
		tuning = RiderTuning.new()
	rails = RailsPath.with_layout(layout)
	_spawn_riders()

	NetClock.peer_joined.connect(_on_peer_joined)
	NetClock.peer_left.connect(_on_peer_left)


## Called once the session is up and this scene is in the tree.
##
## The host claims a lane here rather than in _ready, because before the session
## exists there is no peer id to claim it with. A client asks instead of waiting
## to be told, which removes an ordering race: the host may well have assigned
## the lane before the client had a MatchSim in the tree to hear about it, and
## that RPC would have gone nowhere.
func begin(is_server: bool) -> void:
	if not is_server:
		_rpc_request_assignment.rpc_id(_server_peer_id())
		return
	_claim_lane(RailsPath.LANE_A, multiplayer.get_unique_id())
	# Peers that connected before this scene was up still need a lane.
	for peer_id in multiplayer.get_peers():
		if _lane_of(peer_id) < 0:
			var lane := _free_lane()
			if lane >= 0:
				_claim_lane(lane, peer_id)
	_publish_assignment()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_assignment() -> void:
	if not NetClock.is_server:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if _lane_of(peer_id) < 0:
		var lane := _free_lane()
		if lane < 0:
			push_warning("[sim] peer %d asked for a lane and there is none" % peer_id)
			return
		_claim_lane(lane, peer_id)
	_publish_assignment()


func _spawn_riders() -> void:
	for lane: int in LANES:
		var rider: Rider = RIDER_SCENE.instantiate()
		rider.name = "Rider%s" % RailsPath.lane_name(lane)
		rider.configure(lane, rails, tuning)
		add_child(rider)
		# The rider itself stays the host's for its whole life, because it
		# carries the authoritative state. Only its input node changes hands.
		# See RiderInput for why those cannot be the same node.
		rider.set_multiplayer_authority(_server_peer_id())
		# Until the host says otherwise the host also fills in the input, which
		# is the right resting state for an unclaimed lane and for a bot-filled
		# one later (M7).
		rider.input.set_multiplayer_authority(_server_peer_id())
		rider.place_for_pass(layout.separation_for_pass(0))
		riders[lane] = rider
		_synchronizers[lane] = _attach_netfox(rider)


## Godot's MultiplayerAPI always reports the server as 1, whatever ENet handed
## out for everyone else.
func _server_peer_id() -> int:
	return 1


## Predict a rider only on a peer that actually receives its input.
##
## Prediction means carrying the last known input forward when none has arrived
## for the tick yet. That is right for the host, which receives everyone's
## input and must never stall, and right for a peer's own rider, which is what
## client-side prediction is. It is actively wrong for a client's view of a
## remote rider: input is sent to the host only, so the client has none to carry
## forward, and predicting from nothing means inventing a rider that gallops
## straight and level while the real one brakes and weaves - then snapping it
## back every time authoritative state lands.
##
## The first ride check measured that as the remote rider repeatedly jumping
## about 21 m. With prediction off for those riders they are pure authoritative
## state, smoothed by the interpolator, which is what docs/DESIGN.md's data flow
## describes: predict your own rider, interpolate the others.
func _set_prediction(sync: RollbackSynchronizer, rider: Rider) -> void:
	sync.enable_prediction = NetClock.is_server or rider.input.is_multiplayer_authority()


func _attach_netfox(rider: Rider) -> RollbackSynchronizer:
	var sync := RollbackSynchronizer.new()
	sync.name = "RollbackSynchronizer"
	sync.root = rider
	# Input goes to the host only. Clients learn what a remote rider did from
	# authoritative state, which is the model in docs/DESIGN.md and saves
	# sending every rider's input to everyone.
	sync.enable_input_broadcast = false
	rider.add_child(sync)
	for property: String in Rider.STATE_PROPERTIES:
		sync.add_state(rider, property)
	for property: String in RiderInput.PROPERTIES:
		sync.add_input(rider.input, property)
	_set_prediction(sync, rider)
	sync.process_settings()

	# Interpolates the derived transform, not the rails scalars, so no frame has
	# to re-derive it after the fact.
	var interpolator := TickInterpolator.new()
	interpolator.name = "TickInterpolator"
	interpolator.root = rider
	rider.add_child(interpolator)
	for property: String in Rider.INTERPOLATED_PROPERTIES:
		interpolator.add_property(rider, property)
	interpolator.process_settings()

	return sync


# --- Lane assignment, host side ---

func _on_peer_joined(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	if _lane_of(peer_id) >= 0:
		return
	var lane := _free_lane()
	if lane < 0:
		push_warning("[sim] peer %d joined with no free lane" % peer_id)
		return
	_claim_lane(lane, peer_id)
	_publish_assignment()


func _on_peer_left(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	for lane: int in LANES:
		if lane_peers[lane] == peer_id:
			_claim_lane(lane, 0)
	_publish_assignment()


func _free_lane() -> int:
	for lane: int in LANES:
		if lane_peers[lane] == 0:
			return lane
	return -1


## Whether both lanes currently have an owner.
func _is_filled() -> bool:
	for lane: int in LANES:
		if (riders[lane] as Rider).peer_id == 0:
			return false
	return true


## Lane a peer already holds, or -1.
func _lane_of(peer_id: int) -> int:
	for lane: int in LANES:
		if lane_peers[lane] == peer_id:
			return lane
	return -1


func _claim_lane(lane: int, peer_id: int) -> void:
	lane_peers[lane] = peer_id


func _publish_assignment() -> void:
	# Reliable: a lost assignment would leave a client riding nothing, with no
	# later message to correct it.
	_rpc_assign_lanes.rpc(lane_peers)
	_apply_assignment(lane_peers)


@rpc("authority", "call_remote", "reliable")
func _rpc_assign_lanes(mapping: Dictionary) -> void:
	_apply_assignment(mapping)


func _apply_assignment(mapping: Dictionary) -> void:
	var was_filled := _is_filled()
	var filled := true
	for lane: int in LANES:
		var peer_id := int(mapping.get(lane, 0))
		lane_peers[lane] = peer_id
		var rider: Rider = riders[lane]
		if rider.peer_id == peer_id:
			if peer_id == 0:
				filled = false
			continue

		rider.peer_id = peer_id
		# The input node changes hands; the rider does not. An unclaimed lane
		# falls back to the host, so somebody is always filling in its input.
		rider.input.set_multiplayer_authority(peer_id if peer_id != 0 else _server_peer_id())
		var sync := _synchronizers[lane] as RollbackSynchronizer
		sync.process_authority()
		# Authority just changed hands, so whether this peer should predict this
		# rider may have changed with it.
		_set_prediction(sync, rider)
		print("[sim] lane %s -> peer %d" % [RailsPath.lane_name(lane), peer_id])
		lane_assigned.emit(lane, peer_id)

		if peer_id == multiplayer.get_unique_id():
			local_rider = rider
			local_rider_assigned.emit(rider)
		if peer_id == 0:
			filled = false

	# Only on the transition. The host republishes the whole mapping whenever
	# anything changes, which is idempotent by design, so emitting on every
	# application would fire this repeatedly at anything listening.
	if filled and not was_filled:
		lanes_filled.emit()
		# The host names the tick and everyone obeys it, so no peer has to
		# catch up to another's progress. See Rider.start_tick.
		if NetClock.is_server and not _charge_scheduled:
			_charge_scheduled = true
			_rpc_begin_charge.rpc(NetworkTime.tick + CHARGE_LEAD_TICKS)
			_apply_charge(NetworkTime.tick + CHARGE_LEAD_TICKS)


@rpc("authority", "call_remote", "reliable")
func _rpc_begin_charge(tick: int) -> void:
	_apply_charge(tick)


func _apply_charge(tick: int) -> void:
	if start_tick == tick:
		return
	start_tick = tick
	for lane: int in LANES:
		(riders[lane] as Rider).start_tick = tick
	print("[sim] charge begins at tick %d (now %d)" % [tick, NetworkTime.tick])
	charge_scheduled.emit(tick)


# --- State ---

func rider_for_lane(lane: int) -> Rider:
	return riders.get(lane)


## Metres still between the two riders. Negative once they have crossed.
func separation() -> float:
	return rails.separation_between(
		(riders[RailsPath.LANE_A] as Rider).distance,
		(riders[RailsPath.LANE_B] as Rider).distance,
	)


func snapshot() -> MatchState:
	var state := MatchState.capture(NetworkTime.tick, riders)
	return state


func restore(state: MatchState) -> void:
	state.restore(riders)


## Put both riders back on the line. Host only; M1 uses it to ride the pass
## again without restarting, and M3 replaces it with the real pass flow.
func reset_pass(pass_index: int = 0) -> void:
	if not NetClock.is_server:
		return
	_rpc_reset_pass.rpc(pass_index)
	_apply_reset(pass_index)


@rpc("authority", "call_remote", "reliable")
func _rpc_reset_pass(pass_index: int) -> void:
	_apply_reset(pass_index)


func _apply_reset(pass_index: int) -> void:
	var separation_m := layout.separation_for_pass(pass_index)
	for lane: int in LANES:
		var rider: Rider = riders[lane]
		rider.place_for_pass(separation_m)
		rider.start_tick = start_tick
		var interpolator := rider.get_node_or_null("TickInterpolator") as TickInterpolator
		if interpolator != null:
			# Otherwise the respawn is interpolated and the rider slides the
			# length of the arena to its new place.
			interpolator.teleport()
	print("[sim] pass %d: riders placed %.0f m apart" % [pass_index, separation_m])
