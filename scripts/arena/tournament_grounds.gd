extends Node3D
## The playable arena. Builds the grounds, then wires input, a camera and a
## scope to whichever rider this machine turns out to own.
##
## Everything here is the client half of the split in docs/DESIGN.md: the
## simulation under [MatchSim] does not know this scene exists, which is what
## will let a dedicated server run it headless.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")

@onready var _arena: ArenaBuilder = $Arena
@onready var _sim: MatchSim = $MatchSim
@onready var _overlay: DebugOverlay = $DebugOverlay

var _rig: CameraRig
var _scope: ScopeController
var _shots: ShotView
var _player: LocalPlayer
var _target: TargetRider


func _ready() -> void:
	_arena.build(LAYOUT)

	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.lane_assigned.connect(_on_lane_assigned)
	_overlay.setup(_sim)

	# A camera from the first frame, so a peer still waiting for a lane sees the
	# arena rather than a grey void.
	_rig = CameraRig.new()
	_rig.name = "CameraRig"
	add_child(_rig)
	_rig.setup(_sim.rider_for_lane(RailsPath.LANE_A))

	_scope = ScopeController.new()
	_scope.name = "Scope"
	add_child(_scope)

	_shots = ShotView.new()
	_shots.name = "ShotView"
	add_child(_shots)
	_shots.scope = _scope
	_shots.attach(_sim)

	# Connect only now, with the riders already in the tree. Doing it the other
	# way round means the host starts replicating to a peer whose riders do not
	# exist yet; see NetClock.request_host.
	if NetClock.has_pending():
		var err := await NetClock.start_pending()
		if err != OK:
			return
	_sim.begin(NetClock.is_server)

	if NetClock.requested_practice:
		_fill_practice_lane()


## The barrier is as long as the pass and withdrawn through a turnaround, so the
## mesh follows what the simulation resolves shots against - both derived from
## the same tick, so they cannot drift apart.
func _process(_delta: float) -> void:
	if _sim != null and _arena != null:
		_arena.set_barrier_length(_sim.barrier_length_at(NetworkTime.tick))


func _on_local_rider_assigned(rider: Rider) -> void:
	_rig.setup(rider)
	_scope.setup(rider, _rig)
	_shots.local_lane = rider.lane

	if _player != null:
		_player.queue_free()
	_player = LocalPlayer.new()
	_player.name = "LocalPlayer"
	_player.setup(rider, _sim)
	rider.add_child(_player)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("[arena] riding lane %s" % RailsPath.lane_name(rider.lane))


## A lane claimed by [constant MatchSim.BOT_PEER_ID] needs something filling in
## its input, and that something is host-side. Wired from the assignment signal
## rather than from [method _fill_practice_lane] so that it also covers a lane
## the host fills later - and so M7's bots have one place to appear.
func _on_lane_assigned(lane: int, peer_id: int) -> void:
	if peer_id != MatchSim.BOT_PEER_ID or not NetClock.is_server:
		return
	if _target != null:
		_target.queue_free()
	var rider := _sim.rider_for_lane(lane)
	_target = TargetRider.new()
	_target.name = "TargetRider"
	_target.setup(rider)
	rider.add_child(_target)
	print("[arena] lane %s filled by a practice target" % RailsPath.lane_name(lane))


func _fill_practice_lane() -> void:
	if _sim.fill_bot_lane() < 0:
		print("[arena] no free lane for a practice target")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		# First press gives the mouse back, second leaves the match. Quitting
		# straight out of a captured mouse is a good way to lose a session by
		# accident.
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			NetClock.close()
			get_tree().quit()
	elif event.is_action_pressed(&"ride_reset"):
		_sim.restart_round()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_B:
		# Add a practice target to a host already running, for when the second
		# player has not turned up. The lobby (M4) is where this becomes a menu.
		_fill_practice_lane()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _player != null:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
