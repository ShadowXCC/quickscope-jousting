extends Node3D
class_name Rider
## One mounted rider, simulated authoritatively.
##
## Part of the strict [code]sim/[/code] boundary in docs/DESIGN.md: this reads
## no input and touches no camera, material or viewport. It owns movement state
## and nothing else. Input arrives as the [code]in_*[/code] properties, which
## netfox records from whichever peer has authority and ships to the host;
## [LocalPlayer] is what fills them in on that peer.
##
## [b]State is rails scalars, not a transform.[/b] The horse is on rails, so the
## whole authoritative movement state is seven floats. The node's position and
## rotation are derived from them every tick. That is deliberate: it keeps the
## replicated state tiny, makes client-side prediction exact instead of
## approximate, and gives [MatchState] something trivial to serialize - which is
## what keeps host migration (M9) possible.
##
## Simulation runs in [method _rollback_tick], called by netfox's rollback loop
## at 60 Hz, possibly several times for the same tick when a late input forces a
## resimulation. So it must be a pure function of (state, input, delta): no
## randomness, no reading the clock, no touching other riders.

## Rails state, replicated. Order here is the order in [MatchState].
## Metres ridden along this rider's lane.
var distance := 0.0
## Metres from the tilt barrier. Always positive; see [RailsPath].
var lateral := 0.0
## Current speed along the rails, m/s.
var speed := 0.0
## Current weave speed across the lane, m/s. Signed: positive is away from the
## tilt. Replicated because without it a client's prediction would snap at
## every correction instead of carrying the weave through it.
var lateral_velocity := 0.0
## Lean, radians. Positive leans toward the tilt, down behind the horse's neck.
var lean := 0.0
## Where the rider is looking, radians, relative to the lane heading. Carried in
## state as well as input so remote riders aim correctly without input
## broadcast; the rifle hangs off these.
var aim_yaw := 0.0
var aim_pitch := 0.0
## Seconds the scope has been coming up, 0 when the rifle is at the hip.
##
## Replicated state rather than something the client keeps to itself, because
## the accuracy curve is authoritative: the snap window, the cone and the sway
## are all read off this number, so the host has to hold the same one. It is a
## pure function of the [code]scope[/code] input and so predicts, rolls back and
## resimulates exactly like [member lean] does - which is the only reason it can
## be replicated this cheaply. See [Rifle] for what is deliberately [i]not[/i]
## replicated alongside it.
var scope_time := 0.0

## The rifle. Scope state lives above as replicated state; the bolt and the shot
## line live on the rifle, which holds nothing that has to cross the wire.
@onready var rifle: Rifle = $Rifle

## Where this rider's input is filled in, by whichever peer is riding it. On its
## own node because netfox decides where to send input from the owner of the
## node holding the state - see [RiderInput] for what goes wrong otherwise.
@onready var input: RiderInput = $Input

## Identity. Not replicated as state - the host assigns it over RPC, because
## Godot 4.7 hands out random peer ids (M0 spike finding).
var lane := RailsPath.LANE_A
var peer_id := 0

## Tick the charge begins on, or -1 to stand still. Set by [MatchSim] from one
## reliable message, not replicated per tick, because it is a single agreed
## number rather than state: every peer then starts riding on exactly the same
## tick and no peer ever has to catch up to another's progress.
##
## Without it the host - which starts its clock the moment it hosts - has
## already ridden some distance by the time a client joins, and that client's
## first authoritative state for the host's rider arrives as a jump the length
## of however long it took to connect. Riders waiting on the line until both
## lanes are filled is also what the round will want in M3.
var start_tick := -1

var tuning: RiderTuning
var rifle_tuning: RifleTuning
var rails: RailsPath

## Ticks this rider has been simulated, and how many of those were
## resimulations. Rollback health, surfaced by the M1 ride check.
var sim_ticks := 0
var resim_ticks := 0


## The properties netfox replicates. Named here rather than configured in the
## scene so a fresh checkout is reproducible, for the same reason the netfox
## autoloads are declared in project.godot.
const STATE_PROPERTIES := [
	"distance", "lateral", "speed", "lateral_velocity", "lean", "aim_yaw", "aim_pitch",
	"scope_time",
]
## Derived, and the only thing worth interpolating for display.
const INTERPOLATED_PROPERTIES := ["position", "rotation"]


## Longest a scope-in is tracked for, in seconds. The accuracy curve has
## nothing left to say after a fraction of a second; this only stops a rider who
## has held the scope for an hour carrying a number whose precision has gone.
const SCOPE_TIME_MAX := 10.0

## This rider was simulated for [param tick], whether or not it moved.
##
## The cue for the host to record a [HitboxHistory] sample. A signal rather than
## the rider writing to the history itself: the history is a netcode concern and
## the rider should not know who is listening - and this fires during
## resimulation too, which is what keeps the history describing a past the host
## still believes in.
signal simulated(tick: int)


func configure(p_lane: int, p_rails: RailsPath, p_tuning: RiderTuning, p_rifle_tuning: RifleTuning = null) -> void:
	lane = p_lane
	rails = p_rails
	tuning = p_tuning
	rifle_tuning = p_rifle_tuning if p_rifle_tuning != null else RifleTuning.new()


func _ready() -> void:
	rifle.configure(lane, rifle_tuning)

	# The transform has to be re-derived after every tick loop, not only inside
	# _rollback_tick.
	#
	# A peer does not simulate a rider it has no input for: for a remote rider
	# netfox writes the authoritative rails scalars straight onto this node and
	# never calls _rollback_tick (the M0 spike saw the same asymmetry). Deriving
	# the transform only while simulating therefore leaves every remote rider
	# frozen at its spawn point while its state updates correctly underneath -
	# which is exactly the bug the first ride check caught.
	#
	# This connection is made here, in _ready, so that it runs before the
	# TickInterpolator that MatchSim adds afterwards: the interpolator snapshots
	# the transform on the same signal, and has to see the refreshed one.
	NetworkTime.after_tick_loop.connect(_refresh_transform)


func _exit_tree() -> void:
	if NetworkTime.after_tick_loop.is_connected(_refresh_transform):
		NetworkTime.after_tick_loop.disconnect(_refresh_transform)


func _refresh_transform() -> void:
	if rails != null:
		apply_transform()


## Put the rider on the line for a pass. Host and clients both call this with
## the same arguments, so they agree without a message.
func place_for_pass(separation: float) -> void:
	distance = rails.start_distance(separation)
	lateral = rails.clamp_lateral(rails.layout.start_lateral)
	speed = tuning.base_speed
	lateral_velocity = 0.0
	lean = 0.0
	aim_yaw = 0.0
	aim_pitch = 0.0
	scope_time = 0.0
	rifle.reset()
	clear_input()
	apply_transform()


func clear_input() -> void:
	input.clear()


## Called by netfox's rollback loop. Pure in (state, input, delta).
func _rollback_tick(delta: float, tick: int, is_fresh: bool) -> void:
	sim_ticks += 1
	if not is_fresh:
		resim_ticks += 1
	if is_riding(tick):
		advance(delta)
	# Emitted whether or not the rider moved. A rider still on the line is still a
	# target, and the host resolves shots against what this records.
	simulated.emit(tick)


## Whether the charge has begun as of [param tick]. A pure function of the tick
## and one agreed number, so it survives rollback and resimulation unchanged.
func is_riding(tick: int) -> bool:
	return start_tick >= 0 and tick >= start_tick


## The simulation itself, separable from netfox so it can be unit tested and so
## a future headless server can step it directly.
func advance(delta: float) -> void:
	_advance_lean(delta)
	_advance_lateral(delta)
	_advance_speed(delta)
	_advance_distance(delta)
	_advance_aim()
	_advance_scope(delta)
	apply_transform()


func _advance_lean(delta: float) -> void:
	var target := clampf(input.lean, -1.0, 1.0) * tuning.lean_max()
	lean = move_toward(lean, target, tuning.lean_rate() * delta)


func _advance_lateral(delta: float) -> void:
	# Leaning costs weave speed: the whole point of lean is that cover is paid
	# for with mobility.
	var lean_fraction := absf(lean) / tuning.lean_max() if tuning.lean_max() > 0.0 else 0.0
	var penalty := 1.0 - tuning.lean_lateral_penalty * lean_fraction
	var target := clampf(input.strafe, -1.0, 1.0) * tuning.lateral_speed * penalty

	lateral_velocity = move_toward(lateral_velocity, target, tuning.lateral_accel * delta)
	var moved := lateral + lateral_velocity * delta
	var clamped := rails.clamp_lateral(moved)
	if not is_equal_approx(moved, clamped):
		# Pressed into the tilt or the outer rail; stop rather than keep a
		# velocity that would fight the next input.
		lateral_velocity = 0.0
	lateral = clamped


func _advance_speed(delta: float) -> void:
	var target := tuning.target_speed(input.throttle)
	var rate := tuning.accel if target > speed else tuning.brake
	speed = move_toward(speed, target, rate * delta)


func _advance_distance(delta: float) -> void:
	var moved := distance + speed * delta
	var clamped := rails.clamp_distance(moved)
	if not is_equal_approx(moved, clamped):
		# End of the rail. M3 turns this into the TURN phase; for now the horse
		# simply runs out of lane.
		speed = 0.0
	distance = clamped


func _advance_aim() -> void:
	var aim := clamped_aim(input.aim_yaw, input.aim_pitch)
	aim_yaw = aim.x
	aim_pitch = aim.y


## An aim pair brought inside what a rider can physically bring the rifle to.
##
## Public because the shot path needs it: the host clamps a shooter's reported
## aim the same way the sim would have, so a report outside the limits resolves
## to the same line the simulation would have produced rather than to a
## different one.
func clamped_aim(yaw: float, pitch: float) -> Vector2:
	var yaw_limit := deg_to_rad(tuning.aim_yaw_limit_deg)
	return Vector2(
		clampf(yaw, -yaw_limit, yaw_limit),
		clampf(pitch, deg_to_rad(tuning.aim_pitch_min_deg), deg_to_rad(tuning.aim_pitch_max_deg)),
	)


## Scope-in progress.
##
## Releasing resets it to zero rather than winding it down, so letting go and
## re-scoping always starts a fresh snap window. That is the quickscope loop:
## the window is earned by a new scope-in, never by holding one.
func _advance_scope(delta: float) -> void:
	if input.scope:
		scope_time = minf(scope_time + delta, SCOPE_TIME_MAX)
	else:
		scope_time = 0.0


## Derive the node transform from the rails state. Lean is the roll: because
## lane A is yawed 180 degrees, the same roll value tips both riders toward the
## tilt, which is what the sign convention promises.
func apply_transform() -> void:
	position = rails.position_at(lane, distance, lateral)
	rotation = Vector3(0.0, rails.heading_yaw(lane), lean)


## The transform this rider's hitboxes hang off. Identical to what
## [method apply_transform] writes, derived the same way, so where a rider is
## drawn and where it can be shot cannot drift apart.
func pose() -> Transform3D:
	return Hitboxes.pose_of(rails, lane, distance, lateral, lean)


## Metres still to go before this rider runs out of lane.
func lane_remaining() -> float:
	return rails.layout.lane_length - distance


func describe() -> String:
	return "lane %s peer %d  d=%.2f lat=%.2f v=%.2f lean=%.1f deg scope=%.0f ms" % [
		RailsPath.lane_name(lane), peer_id, distance, lateral, speed, rad_to_deg(lean),
		scope_time * 1000.0,
	]
