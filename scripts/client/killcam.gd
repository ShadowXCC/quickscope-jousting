extends Node3D
class_name Killcam
## The kill, played back from the killer's eye.
##
## docs/DESIGN.md puts killcams in the tone - "sincere medieval world,
## MLG-nostalgia meta layer (heralds + killcams)" - and the hold after a kill
## already exists to play one in: [member RoundTuning.round_end_ms] is 3 s and
## its comment has said "M4's killcam goes here" since M3.
##
## [b]Replayed from recorded rails scalars, through the same camera the player
## rides behind.[/b] Two riders are rebuilt from a [ReplayBuffer] as ghosts -
## real [Rider] nodes, configured but never simulated and never replicated - and
## a second [CameraRig] is pointed at the killer. So the replay is not a
## re-enactment with its own idea of how a horse moves or where a scope sits: it
## is the same pose function, the same rifle mount and the same third-person-to-
## scope blend, driven by a tick that happens to be in the past. The one thing
## that cannot be replayed is the shot, and it does not need to be - the host's
## answer carries the origin, the direction and the impact point, so the tracer
## is drawn from the authoritative record rather than recomputed.
##
## [b]It is presentation, and nothing in the match may depend on it.[/b] The
## round is already over when this runs: the phase is
## [constant RoundFlow.PHASE_ROUND_END], so no horse is moving and no rifle is
## armed. Hiding the live riders and taking over the camera therefore cannot
## affect the simulation, and a peer that skips the replay, or whose buffer was
## too short to hold it, rejoins the next round exactly where everyone else is.
## That is also why the recording is local: see [ReplayBuffer].

## Seconds of the ride before the shot. The lead-in is what makes a killcam
## readable - it shows the killer settling, which is the part worth watching -
## and 2 s leaves the rest of the hold for the shot and its aftermath.
@export var lead_in := 2.0
## Seconds after the shot, for the round to land.
@export var trail := 0.8

## Fired when a replay begins, with the ghost whose eye it is seen from and the
## rig showing it. The scope overlay follows these for the length of the replay:
## a killcam that kept drawing the live rider's scope would be showing the
## viewer's own rifle over somebody else's shot, two seconds out of date.
signal started(killer: Rider, rig: CameraRig)

## Fired when the replay ends, by running out or by being skipped.
signal finished()

var sim: MatchSim
var recorder: ReplayRecorder
var shots: ShotView

## The ghost riders, by lane.
var _ghosts := {}
var _rig: CameraRig
var _caption: Label
## The shot being replayed, as the host resolved it.
var _shot := {}
## The lane that fired it, and how far its scope was up on the tick it did.
var _killer_lane := -1
## Which seat on that mount pulled the trigger (M5).
var _killer_seat := Hitboxes.SEAT_PRIMARY
var _shot_scope := 0.0
var _from_tick := 0
var _to_tick := 0
var _shot_tick := 0
## Where the replay has got to, in ticks, as a float so it advances with the
## frame rather than with the tick loop.
var _at := 0.0
var _playing := false
## Whether the tracer for this replay has been drawn yet.
var _fired := false


func _ready() -> void:
	# After the ghosts' own transform work, so the camera reads poses that are
	# already placed for this frame. Same reason CameraRig does it.
	process_priority = 120


func setup(p_sim: MatchSim, p_recorder: ReplayRecorder, p_shots: ShotView) -> void:
	sim = p_sim
	recorder = p_recorder
	shots = p_shots
	sim.shot_resolved.connect(_on_shot_resolved)
	sim.round_started.connect(_on_round_started)


func is_playing() -> bool:
	return _playing


## The tick the replay is showing. Read by the arena, which has to stage the
## barrier at the length it stood at then rather than at the length it is now.
func replay_tick() -> int:
	return floori(_at)


## Remember the shot that ended the round, so that the replay can start when the
## hold does.
##
## [b]Started by the kill, not by the phase.[/b] The round-end phase is scheduled
## a little ahead of the kill, so waiting for it would cost the lead-in a sample
## at the only moment that matters.
func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	if not Damage.is_lethal(int(shot.get("damage", Damage.OUTCOME_NONE))):
		return
	_play(shot)


func _on_round_started(_number: int) -> void:
	if _playing:
		stop()


func _play(shot: Dictionary) -> void:
	if _playing:
		stop()
	var killer := int(shot.get("lane", -1))
	if killer < 0 or not sim.mounts.has(killer):
		return
	_shot = shot
	_killer_lane = killer
	# Which of the pair fired it. The shot already says, because the host
	# resolved it for a seat and not for a team.
	_killer_seat = int(shot.get("seat_of", Hitboxes.SEAT_PRIMARY))
	_shot_tick = int(shot.get("tick", NetworkTime.tick))
	var at_shot := recorder.sample(killer, _shot_tick)
	var seat_at_shot := at_shot.seat(_killer_seat) if at_shot != null else null
	_shot_scope = seat_at_shot.scope_time if seat_at_shot != null else 0.0

	# Shortened to what was actually recorded rather than opened on a frozen
	# frame: a peer that joined moments ago has a buffer with only a second in
	# it, and a short killcam is better than a still one.
	var want_from := _shot_tick - roundi(lead_in * NetworkTime.tickrate)
	_from_tick = maxi(want_from, recorder.earliest_tick())
	_to_tick = _shot_tick + roundi(trail * NetworkTime.tickrate)
	if _from_tick >= _shot_tick:
		# Nothing to lead in with at all, which means the recorder never ran -
		# a headless peer, or a kill in the first moments of a session.
		return

	_spawn_ghosts()
	_hide_live_riders(true)
	_at = float(_from_tick)
	_fired = false
	_playing = true
	_show_caption(shot)
	_advance_ghosts()
	# Snapped to the opening pose rather than damped in from wherever the live
	# camera was standing.
	# Pointed at the rider who fired, not at the horse: in 2v2 the two seats are
	# 0.7 m apart and the scoped view is the shot line, exactly.
	var ghost_killer := (_ghosts[killer] as Mount).seat_at(_killer_seat)
	_rig.setup(ghost_killer)
	_rig.clock_tick = _from_tick
	_rig.make_current()
	started.emit(ghost_killer, _rig)


func stop() -> void:
	if not _playing:
		return
	_playing = false
	_hide_live_riders(false)
	if _caption != null:
		_caption.visible = false
	for lane: Variant in _ghosts:
		(_ghosts[lane] as Mount).visible = false
	# Hand the view back to the rig the player rides behind. Finding it through
	# the signal rather than holding a reference keeps the killcam ignorant of
	# how the arena is wired.
	finished.emit()


## Cut the replay short. The player asked for the next round rather than the
## rerun, which docs/DESIGN.md's cadence allows for at every round.
func skip() -> void:
	if _playing:
		stop()


func _process(delta: float) -> void:
	if not _playing:
		return
	_at += delta * NetworkTime.tickrate
	var tick := floori(_at)
	if tick > _to_tick or not recorder.has_any():
		stop()
		return
	_advance_ghosts()
	_rig.clock_tick = tick
	# The shot, once the replay reaches the tick it was fired on. Drawn from the
	# host's answer: the origin and the impact point are the authoritative ones,
	# so the tracer in the replay is the tracer that killed somebody.
	if not _fired and tick >= _shot_tick:
		_fired = true
		if shots != null:
			shots.replay(_shot)


## Put both ghosts where the recording says they were.
##
## [b]The killer keeps the scope it fired with for the rest of the replay.[/b]
## A round ends a few ticks after the kill that caused it, and a rider who is no
## longer riding lowers the rifle - correctly, see [method Rider._rollback_tick]
## - so the recording of the trail has the scope at nothing. Replayed as
## recorded, the camera drops out of the killer's scope to a third-person orbit
## a few frames after the shot, which reads as a glitch rather than as an
## aftermath. The pose still advances; only the scope is held.
func _advance_ghosts() -> void:
	var tick := floori(_at)
	for lane: Variant in _ghosts:
		var ghost := _ghosts[lane] as Mount
		var sample := recorder.sample(int(lane), tick)
		if sample == null:
			continue
		sample.apply_to(ghost)
		if int(lane) == _killer_lane and tick > _shot_tick:
			# Held on the killer's own rifle, which in 2v2 is whichever of the
			# pair was carrying it - the same question the simulation asks.
			var carrier := ghost.carrier_at(tick)
			if carrier != null:
				carrier.scope_time = _shot_scope
		ghost.visible = true


func _spawn_ghosts() -> void:
	if not _ghosts.is_empty():
		return
	for lane: int in MatchSim.LANES:
		var ghost: Mount = MatchSim.MOUNT_SCENE.instantiate()
		ghost.name = "Ghost%s" % RailsPath.lane_name(lane)
		# Configured exactly as a simulated mount is, so the pose function, the
		# seat offsets, the rifle mount and the banner are the real ones. Never
		# added to MatchSim, so netfox never sees it: no synchronizer, no
		# interpolator, no state.
		ghost.configure(lane, sim.rails, sim.tuning, sim.rifle_tuning, sim.round_tuning, sim.flow)
		ghost.visible = false
		add_child(ghost)
		# A ghost has to know which chairs were filled, or it draws nobody: the
		# views key off Rider.is_occupied, which is identity rather than state
		# and so is copied across rather than replayed.
		for seat: int in Hitboxes.SEATS:
			var live := sim.rider_for_target(Hitboxes.target_id(lane, seat))
			var seated := ghost.seat_at(seat)
			if live != null and seated != null:
				seated.peer_id = live.peer_id
		_ghosts[lane] = ghost

	_rig = CameraRig.new()
	_rig.name = "KillcamRig"
	add_child(_rig)


## The live mounts are hidden for the replay rather than moved: they are
## authoritative nodes carrying state the next round is formed from, and the
## only thing a killcam is entitled to touch is what is drawn.
func _hide_live_riders(hidden: bool) -> void:
	for lane: int in MatchSim.LANES:
		var mount := sim.mount_for_lane(lane)
		if mount != null:
			mount.visible = not hidden


func _show_caption(shot: Dictionary) -> void:
	if _caption == null:
		_caption = Label.new()
		_caption.name = "Caption"
		_caption.anchor_right = 1.0
		_caption.anchor_top = 1.0
		_caption.anchor_bottom = 1.0
		_caption.offset_top = -148.0
		_caption.offset_bottom = -96.0
		_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_caption.add_theme_font_size_override(&"font_size", 28)
		_caption.add_theme_color_override(&"font_color", Color(1.0, 0.96, 0.88))
		_caption.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
		_caption.add_theme_constant_override(&"outline_size", 7)
		_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var layer := CanvasLayer.new()
		layer.name = "CaptionLayer"
		# Above the HUD, which takes layer 2: for the length of the replay this
		# is what the screen is about.
		layer.layer = 3
		layer.add_child(_caption)
		add_child(layer)
	var mine: bool = sim.local_rider != null and int(shot.get("lane", -1)) == sim.local_rider.lane
	_caption.text = "%s — %s at %.0f m\nSPACE — SKIP" % [
		"YOUR KILL" if mine else "KILLED BY",
		Hitboxes.ZONE_NAMES.get(int(shot.get("zone", 0)), "a round").to_upper(),
		float(shot.get("range", 0.0)),
	]
	_caption.visible = true
