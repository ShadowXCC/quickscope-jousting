extends Node
class_name LocalPlayer
## Turns this machine's input into the rider's input properties.
##
## Attached by the client layer to whichever [Rider] the local peer owns. It is
## the only thing that writes [code]Rider.in_*[/code], which is what keeps the
## sim free of input polling (docs/DESIGN.md, the strict [code]sim/[/code]
## boundary).
##
## Input is sampled on [signal _NetworkTime.before_tick_loop] rather than in
## [method Node._process], so exactly one sample feeds each 60 Hz tick. Mouse
## motion is the exception: it arrives as events at frame rate, so it is
## accumulated and consumed at tick time. Sampling it per frame instead would
## make aim speed depend on framerate.

## Degrees of aim per 1000 units of mouse motion. A placeholder until M2 tunes
## the quickscope on both inputs in one session; exported so it can be tried.
@export var mouse_sensitivity := 12.0
## Degrees per second of aim from a fully deflected stick.
@export var stick_sensitivity := 180.0

var rider: Rider

var _aim_yaw := 0.0
var _aim_pitch := 0.0
var _mouse_motion := Vector2.ZERO


func setup(p_rider: Rider) -> void:
	rider = p_rider
	_aim_yaw = rider.aim_yaw
	_aim_pitch = rider.aim_pitch


func _ready() -> void:
	NetworkTime.before_tick_loop.connect(_sample)


func _exit_tree() -> void:
	if NetworkTime.before_tick_loop.is_connected(_sample):
		NetworkTime.before_tick_loop.disconnect(_sample)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_motion += (event as InputEventMouseMotion).relative


func _sample() -> void:
	# Authority over the input node, not the rider: the rider belongs to the
	# host for its whole life. See RiderInput.
	if rider == null or not rider.input.is_multiplayer_authority():
		return

	rider.input.throttle = Input.get_axis(&"ride_brake", &"ride_sprint")
	# The tilt is always on the rider's left, so "left" means "toward the tilt"
	# on both lanes and this needs no per-lane flip.
	rider.input.strafe = Input.get_axis(&"ride_left", &"ride_right")
	rider.input.lean = Input.get_axis(&"ride_lean_out", &"ride_lean_in")

	_advance_aim()
	rider.input.aim_yaw = _aim_yaw
	rider.input.aim_pitch = _aim_pitch


func _advance_aim() -> void:
	var tick_delta := NetworkTime.ticktime

	# Mouse: a fixed amount of aim per unit of motion, framerate independent.
	_aim_yaw -= deg_to_rad(_mouse_motion.x * mouse_sensitivity * 0.001)
	_aim_pitch -= deg_to_rad(_mouse_motion.y * mouse_sensitivity * 0.001)
	_mouse_motion = Vector2.ZERO

	# Stick: a rate, so it has to be scaled by the tick it feeds.
	var stick := Input.get_vector(&"aim_left", &"aim_right", &"aim_up", &"aim_down")
	if stick != Vector2.ZERO:
		var rate := deg_to_rad(stick_sensitivity) * tick_delta
		_aim_yaw -= stick.x * rate
		_aim_pitch -= stick.y * rate

	# Clamped here as well as in the sim: the sim's clamp is what authority
	# enforces, this one stops the local value drifting past it and then
	# feeling dead until it winds back.
	var yaw_limit := deg_to_rad(rider.tuning.aim_yaw_limit_deg)
	_aim_yaw = clampf(_aim_yaw, -yaw_limit, yaw_limit)
	_aim_pitch = clampf(_aim_pitch,
		deg_to_rad(rider.tuning.aim_pitch_min_deg),
		deg_to_rad(rider.tuning.aim_pitch_max_deg))
