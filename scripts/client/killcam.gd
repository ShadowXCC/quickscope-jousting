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

## Fired when a replay begins, with the ghost whose eye it is seen from.
signal started(killer: Rider)

## Fired when the replay ends, by running out or by being skipped.
signal finished()

var sim: MatchSim
var recorder: ReplayRecorder
var shots: ShotView

## The windows this replay is shown in, left to right.
##
## [b]One replay, two windows, and that is the M6 decision.[/b] The round is over
## for both players at once, so they watch the same kill from the same eye rather
## than two replays of it - which also settles what would otherwise be a real
## conflict: the live mounts are [i]hidden[/i] for a replay, and one player
## skipping while the other watched would need them hidden and shown at the same
## time. Either player may skip, and it ends for both. Each window needs a rig of
## its own, because a camera is current in one viewport; see
## [method PlayerView.enter_replay].
var views: Array[PlayerView] = []

## The ghost riders, by lane.
var _ghosts := {}
## One rig per window, in the same order.
var _rigs: Array[CameraRig] = []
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
	# 2v2 (seen at v0.18.3, fixed at M28 as settled at its Start): a kill that leaves the victim's side
	# riding is not the round's end. Its killcam is for the player who died, who has nothing left to
	# ride - and only where nobody else at this machine still rides, because a replay hides the live
	# riders from every window here. The kill that ends the round plays for everyone, as before.
	if not ends_round(shot) and not only_the_dead_here(shot):
		return
	_play(shot)


## Whether [param shot] leaves its victim's side with nobody riding: the round's last kill. In 1v1,
## every kill.
func ends_round(shot: Dictionary) -> bool:
	var lane := int(shot.get("target", -1))
	var mount := sim.mount_for_lane(lane) if sim != null and lane >= 0 else null
	return ends_round_on(mount, int(shot.get("seat", -1)), int(shot.get("tick", NetworkTime.tick)))


## Whether [param shot] killed a player at this machine, and every player here is down with them.
func only_the_dead_here(shot: Dictionary) -> bool:
	return only_the_dead(sim.local_riders, Hitboxes.target_id(int(shot.get("target", -1)), int(shot.get("seat", -1))))


## [method ends_round] asked of [param mount] directly: nobody but [param victim_seat] up at [param tick].
static func ends_round_on(mount: Mount, victim_seat: int, tick: int) -> bool:
	if mount == null:
		return true
	for rider: Variant in mount.living_at(tick):
		if (rider as Rider).seat != victim_seat:
			return false
	return true


## [method only_the_dead_here] asked of [param local], this machine's riders: one of them is the
## victim and none of the others still rides.
static func only_the_dead(local: Array, victim_target: int) -> bool:
	var mine := false
	for seated: Variant in local:
		if seated == null:
			continue
		var r := seated as Rider
		if r.target_id() == victim_target:
			mine = true
		elif r.is_occupied() and r.is_alive():
			return false
	return mine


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
	_mark_the_dead(shot)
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
	_rigs.clear()
	for view: PlayerView in views:
		var rig := view.enter_replay(ghost_killer)
		rig.clock_tick = _from_tick
		_rigs.append(rig)
	started.emit(ghost_killer)


func stop() -> void:
	if not _playing:
		return
	_playing = false
	_hide_live_riders(false)
	for lane: Variant in _ghosts:
		(_ghosts[lane] as Mount).visible = false
	# Every window goes back to the rider its player rides behind.
	for view: PlayerView in views:
		view.hide_replay_caption()
		view.leave_replay()
	_rigs.clear()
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
	for rig: CameraRig in _rigs:
		rig.clock_tick = tick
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
		sample.apply_to(ghost, tick)
		# The views read the replay's clock too: who holds the rifle, the
		# reseat and the fall are all functions of the tick (v0.18.2).
		for seat: int in Hitboxes.SEATS:
			var view := ghost.seat_at(seat).get_node_or_null("Visual") as RiderView
			if view != null:
				view.clock = _at
		if int(lane) == _killer_lane and tick > _shot_tick:
			# Held on the killer's own rifle, which in 2v2 is whichever of the
			# pair was carrying it - the same question the simulation asks.
			var carrier := ghost.carrier_at(tick)
			if carrier != null:
				carrier.scope_time = _shot_scope
		ghost.visible = true


func _spawn_ghosts() -> void:
	if _ghosts.is_empty():
		for lane: int in MatchSim.LANES:
			var ghost: Mount = MatchSim.MOUNT_SCENE.instantiate()
			ghost.name = "Ghost%s" % RailsPath.lane_name(lane)
			# Configured exactly as a simulated mount is, so the pose function,
			# the seat offsets, the rifle mount and the banner are the real ones.
			# Never added to MatchSim, so netfox never sees it: no synchronizer,
			# no interpolator, no state.
			ghost.configure(lane, sim.rails, sim.tuning, sim.rifle_tuning, sim.round_tuning, sim.flow)
			ghost.visible = false
			add_child(ghost)
			_ghosts[lane] = ghost
	# A ghost has to know which chairs were filled, or it draws nobody: the
	# views key off Rider.is_occupied, which is identity rather than state and
	# so is copied across rather than replayed.
	#
	# [b]Copied at every killcam, not once at the spawn (v0.16.2).[/b] The
	# ghosts live as long as the session, and the lobby room changes chairs and
	# team size between matches with no scene change. Copied once, a ghost kept
	# the first match's chairs - harmless only while an empty chair still drew
	# its knight, which is the bug v0.16.2 fixed.
	for lane: int in _ghosts:
		var ghost := _ghosts[lane] as Mount
		for seat: int in Hitboxes.SEATS:
			var live := sim.rider_for_target(Hitboxes.target_id(lane, seat))
			var seated := ghost.seat_at(seat)
			if seated != null:
				seated.peer_id = live.peer_id if live != null else 0


## Tell the ghosts who dies, and when (v0.18.2).
##
## [b]Until v0.18.2 a ghost never died,[/b] so a replay showed the victim riding
## on upright through the trail, and in a 2v2 it showed a primary who was
## already dead still in the saddle holding the rifle. Each ghost seat now
## carries its rider's death tick, and the views draw the slump and the fall
## from it the way the match did.
##
## The victim's comes from the shot rather than from the live rider: the host
## has answered, but a client may not have the death in its state yet. A seat
## that died before the replay opens falls out of shot on its own - see
## [method RiderView._condition].
func _mark_the_dead(shot: Dictionary) -> void:
	var victim := Hitboxes.target_id(int(shot.get("target", -1)), int(shot.get("seat", -1)))
	for lane: int in _ghosts:
		var ghost := _ghosts[lane] as Mount
		for seat: int in Hitboxes.SEATS:
			var seated := ghost.seat_at(seat) as Rider
			if seated == null:
				continue
			var live := sim.rider_for_target(Hitboxes.target_id(lane, seat))
			mark_seat(seated, live, seated.target_id() == victim, _shot_tick)
			var view := seated.get_node_or_null("Visual") as RiderView
			if view != null:
				view.restart()


## One ghost seat told who it was at [param shot_tick] (v0.18.2; M22 for the gear): its death, and
## for [param victim] the killing shot's tick. Static, for the unit test.
##
## [b]A Remount (M22) replays as the match drew it.[/b] A second who fell, climbed back on and was
## then killed by this shot dies a second time here, so the shot is the final death and the first
## death and the remount stand: overwriting the first death with the shot, as a plain victim's is,
## would have the ghost ride upright through its own fall. And the ghost wears its chair's gear, with
## the helm and the plates broken when they were.
static func mark_seat(seated: Rider, live: Rider, victim: bool, shot_tick: int) -> void:
	seated.death_tick = live.death_tick if live != null else -1
	seated.remount_tick = live.remount_tick if live != null else -1
	seated.final_death_tick = live.final_death_tick if live != null else -1
	seated.helm_tick = live.helm_tick if live != null else -1
	seated.shield_broken_tick = live.shield_broken_tick if live != null else -1
	seated.shield_rebroken_tick = live.shield_rebroken_tick if live != null else -1
	seated.mods = live.mods if live != null else Gear.NONE
	if not victim:
		return
	if seated.remount_tick >= 0 and shot_tick >= seated.remount_tick:
		seated.final_death_tick = shot_tick
	else:
		seated.death_tick = shot_tick
		seated.remount_tick = -1


## The live mounts are hidden for the replay rather than moved: they are
## authoritative nodes carrying state the next round is formed from, and the
## only thing a killcam is entitled to touch is what is drawn.
func _hide_live_riders(hidden: bool) -> void:
	for lane: int in MatchSim.LANES:
		var mount := sim.mount_for_lane(lane)
		if mount != null:
			mount.visible = not hidden


## What the replay says it is, in every window.
func _show_caption(shot: Dictionary) -> void:
	# "Yours" means any chair at this machine, because in splitscreen both
	# players are reading the same caption. A couch pair on opposite lanes is the
	# one case where one of them killed the other, and "YOUR KILL" is then true
	# of the half of the sofa that is cheering.
	var mine := false
	for seated: Rider in sim.local_riders:
		if seated != null and int(shot.get("lane", -1)) == seated.lane:
			mine = true
			break
	var text := "%s — %s at %.0f m\n%%s — SKIP" % [
		"YOUR KILL" if mine else "KILLED BY",
		Hitboxes.ZONE_NAMES.get(int(shot.get("zone", 0)), "a round").to_upper(),
		float(shot.get("range", 0.0)),
	]
	# Each view names its own player's skip (M16): a key, or a pad's button.
	for view: PlayerView in views:
		view.show_replay_caption(text % view.key_for(&"killcam_skip"))
