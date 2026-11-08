extends Node3D
## The playable arena. Builds the grounds, then wires input, a camera, a scope
## and a HUD to whichever rider this machine turns out to own.
##
## Everything here is the client half of the split in docs/DESIGN.md: the
## simulation under [MatchSim] does not know this scene exists, which is what
## will let a dedicated server run it headless.
##
## [b]This scene is also where the match becomes something a person plays.[/b]
## The sim rides as soon as both lanes are filled, which is what the harnesses
## need; a person needs to be asked first. So the arena switches
## [member MatchSim.require_ready] on, puts the prompt on the [Hud], and sends
## the keypress back - the sim stays the arbiter of when a round forms, and the
## only new thing it learns is that somebody pressed something.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const TUNING: RiderTuning = preload("res://resources/tuning/rider.tres")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")

@onready var _arena: ArenaBuilder = $Arena
@onready var _sim: MatchSim = $MatchSim
@onready var _overlay: DebugOverlay = $DebugOverlay

var _rig: CameraRig
var _scope: ScopeController
var _shots: ShotView
var _hud: Hud
var _recorder: ReplayRecorder
var _killcam: Killcam
var _player: LocalPlayer
## Practice targets, one per bot-filled chair. A list rather than one, because a
## 2v2 can have three of them: an arena that kept only the last would leave two
## riders sitting still.
var _targets: Array[TargetRider] = []


func _ready() -> void:
	_arena.build(LAYOUT)

	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.seat_assigned.connect(_on_seat_assigned)
	# A person is watching, so the first round waits to be asked for. See the
	# class comment, and MatchSim.require_ready for why this is not the default.
	_sim.require_ready = true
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

	_hud = HUD_SCENE.instantiate()
	add_child(_hud)
	_hud.setup(_sim)

	# Recording starts with the arena and runs for the whole match: a killcam
	# cannot ask for the seconds before it was wanted.
	_recorder = ReplayRecorder.new()
	_recorder.name = "ReplayRecorder"
	add_child(_recorder)
	_recorder.setup(_sim)

	_killcam = Killcam.new()
	_killcam.name = "Killcam"
	add_child(_killcam)
	_killcam.setup(_sim, _recorder, _shots)
	_killcam.started.connect(_on_killcam_started)
	_killcam.finished.connect(_on_killcam_finished)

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
	# A lane claimed before this scene finished coming up has already fired the
	# signal above, so an unattended run has to be asked once more here.
	if NetClock.requested_ready and _sim.local_rider != null:
		_sim.set_local_ready(true)


## The barrier is as long as the pass and withdrawn through a turnaround, so the
## mesh follows what the simulation resolves shots against - both derived from
## the same tick, so they cannot drift apart.
##
## Through a killcam the tick is the replay's, for the same reason: the lists
## were a different length two seconds ago, and a replay of a pass ridden inside
## a 280 m barrier must not be staged inside a 500 m one.
func _process(_delta: float) -> void:
	if _sim == null or _arena == null:
		return
	_arena.set_barrier_length(_sim.barrier_length_at(_killcam.replay_tick()
		if _killcam != null and _killcam.is_playing() else NetworkTime.tick))


func _on_local_rider_assigned(rider: Rider) -> void:
	_rig.setup(rider)
	_rig.make_current()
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
	if NetClock.requested_ready:
		_sim.set_local_ready(true)


## A lane claimed by [constant MatchSim.BOT_PEER_ID] needs something filling in
## its input, and that something is host-side. Wired from the assignment signal
## rather than from [method _fill_practice_lane] so that it also covers a lane
## the host fills later - and so M7's bots have one place to appear.
func _on_seat_assigned(target: int, peer_id: int) -> void:
	if peer_id != MatchSim.BOT_PEER_ID or not NetClock.is_server:
		return
	var rider := _sim.rider_for_target(target)
	if rider == null or rider.get_node_or_null("TargetRider") != null:
		return
	var driver := TargetRider.new()
	driver.name = "TargetRider"
	driver.setup(rider)
	rider.add_child(driver)
	_targets.append(driver)
	print("[arena] lane %s %s filled by a practice target" % [
		RailsPath.lane_name(Hitboxes.lane_of_target(target)),
		Hitboxes.seat_name(Hitboxes.seat_of_target(target))])


## Fill every chair nobody is in, so practice is the match the rules describe.
##
## [b]Every chair, not one.[/b] In a duel that is the other lane and nothing
## else. In a 2v2 it is three riders - the second beside you and the pair
## opposite - and filling only the first would leave a lone host riding a 2v2
## with no screen of its own and half an enemy team. docs/DESIGN.md insists
## practice is "host a match with one player and a bot" rather than a separate
## code path, and a match with three empty chairs is a different match.
func _fill_practice_lane() -> void:
	var filled := 0
	while _sim.fill_bot_lane() >= 0:
		filled += 1
	if filled == 0:
		print("[arena] no free chair for a practice target")
	else:
		print("[arena] %d practice target(s) on the line" % filled)


## For the length of a replay the scope belongs to the killer, not to the
## viewer: the overlay reads its rider's scope state and its rig's field of
## view, so pointing both at the ghost makes the replay show the scope coming up
## exactly as it did for the player who took the shot.
func _on_killcam_started(killer: Rider, rig: CameraRig) -> void:
	_scope.setup(killer, rig)


## The view and the scope both come back to the rider the player is riding,
## snapped rather than swept. See [method CameraRig.make_current].
func _on_killcam_finished() -> void:
	_rig.make_current()
	_scope.setup(_sim.local_rider, _rig)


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
	elif event.is_action_pressed(&"match_ready"):
		# Ignored by the sim unless it is actually waiting on this peer, so it
		# costs nothing to send and needs no state here.
		_sim.set_local_ready(true)
	elif event.is_action_pressed(&"seat_1") or event.is_action_pressed(&"seat_2") \
			or event.is_action_pressed(&"seat_3") or event.is_action_pressed(&"seat_4"):
		# [b]The roster, asked for on the line rather than in the menu.[/b] M5
		# decided players claim the chair they want, and the lobby cannot offer
		# that: it runs before the session exists, so it does not know how many
		# people there are, let alone which chairs they are in. The arena does,
		# and it is where the other riders are visible - the same reasoning that
		# put readiness here (see MatchSim.require_ready).
		#
		# Refused by the host unless the chair is free and offered by the team
		# size, so pressing a key for a seat somebody else is in does nothing.
		for i in MatchSim.TARGETS.size():
			if event.is_action_pressed(StringName("seat_%d" % (i + 1))):
				_sim.request_seat(MatchSim.TARGETS[i])
				break
	elif event.is_action_pressed(&"killcam_skip"):
		if _killcam != null:
			_killcam.skip()
	elif event.is_action_pressed(&"ride_reset"):
		# One key, two jobs, decided by whether there is a match left to ride:
		# a finished match restarts at nothing all, and anything else puts the
		# current round back on the line. The second is the playtest key M1
		# added; the first is the rematch M4's scoreboard offers.
		if _sim.match_over():
			_sim.restart_match()
		else:
			_sim.restart_round()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_B:
		# Add a practice target to a host already running, for when the second
		# player has not turned up.
		_fill_practice_lane()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _player != null:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
