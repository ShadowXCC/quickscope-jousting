extends Node3D
## The playable arena. Builds the grounds, then wires input and a camera to
## whichever rider this machine turns out to own.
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
var _player: LocalPlayer


func _ready() -> void:
	_arena.build(LAYOUT)

	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_overlay.setup(_sim)

	# A camera from the first frame, so a peer still waiting for a lane sees the
	# arena rather than a grey void.
	_rig = CameraRig.new()
	_rig.name = "CameraRig"
	add_child(_rig)
	_rig.setup(_sim.rider_for_lane(RailsPath.LANE_A))

	# Connect only now, with the riders already in the tree. Doing it the other
	# way round means the host starts replicating to a peer whose riders do not
	# exist yet; see NetClock.request_host.
	if NetClock.has_pending():
		var err := await NetClock.start_pending()
		if err != OK:
			return
	_sim.begin(NetClock.is_server)


func _on_local_rider_assigned(rider: Rider) -> void:
	_rig.setup(rider)

	if _player != null:
		_player.queue_free()
	_player = LocalPlayer.new()
	_player.name = "LocalPlayer"
	_player.setup(rider)
	rider.add_child(_player)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("[arena] riding lane %s" % RailsPath.lane_name(rider.lane))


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
		_sim.reset_pass(0)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _player != null:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
