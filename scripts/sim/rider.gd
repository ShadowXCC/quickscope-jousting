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
## broadcast; M2 hangs the rifle off these.
var aim_yaw := 0.0
var aim_pitch := 0.0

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
]
## Derived, and the only thing worth interpolating for display.
const INTERPOLATED_PROPERTIES := ["position", "rotation"]


func configure(p_lane: int, p_rails: RailsPath, p_tuning: RiderTuning) -> void:
	lane = p_lane
	rails = p_rails
	tuning = p_tuning


func _ready() -> void:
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
	clear_input()
	apply_transform()


func clear_input() -> void:
	input.clear()


## Called by netfox's rollback loop. Pure in (state, input, delta).
func _rollback_tick(delta: float, tick: int, is_fresh: bool) -> void:
	sim_ticks += 1
	if not is_fresh:
		resim_ticks += 1
	if not is_riding(tick):
		return
	advance(delta)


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
	var yaw_limit := deg_to_rad(tuning.aim_yaw_limit_deg)
	aim_yaw = clampf(input.aim_yaw, -yaw_limit, yaw_limit)
	aim_pitch = clampf(input.aim_pitch, deg_to_rad(tuning.aim_pitch_min_deg), deg_to_rad(tuning.aim_pitch_max_deg))


## Derive the node transform from the rails state. Lean is the roll: because
## lane A is yawed 180 degrees, the same roll value tips both riders toward the
## tilt, which is what the sign convention promises.
func apply_transform() -> void:
	position = rails.position_at(lane, distance, lateral)
	rotation = Vector3(0.0, rails.heading_yaw(lane), lean)


## Metres still to go before this rider runs out of lane.
func lane_remaining() -> float:
	return rails.layout.lane_length - distance


func describe() -> String:
	return "lane %s peer %d  d=%.2f lat=%.2f v=%.2f lean=%.1f deg" % [
		RailsPath.lane_name(lane), peer_id, distance, lateral, speed, rad_to_deg(lean),
	]
