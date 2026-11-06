extends Node3D
class_name CameraRig
## The view: third person riding, true first person when scoped, and the
## transition between them.
##
## Not a child of the rider on purpose: the rider rolls when it leans, and a
## camera parented to it would roll with it. It reads the rider's interpolated
## transform instead, with [member process_priority] pushed late so it runs
## after netfox's [TickInterpolator] has written that transform for the frame.
##
## [b]The scoped view is the shot line, exactly.[/b] When fully scoped the camera
## sits at [member RifleTuning.sight_offset] - the same point
## [method Rifle.origin_of] starts the bullet from - and looks along the same
## direction [method Rifle.direction_of] sends it, sway included. There is no
## parallax to explain and no "it looked like it was on him": what the scope
## shows is where the round goes. That is why sway is applied here, to the view,
## rather than wobbling a reticle over a steady world - the world drifting under
## a fixed crosshair is both how the reference games read and the only version
## that stays honest.
##
## [b]Damped in third person, undamped in first.[/b] The orbit is smoothed
## because it is a camera; the scoped view is not, because it is the player's
## aim, and smoothing someone's own crosshair is the one thing a shooter may
## never do.

## Where the camera sits relative to the rider when riding: behind, above, and
## off to the outside shoulder so the tilt barrier does not fill the frame.
@export var follow_distance := 7.0
@export var follow_height := 3.2
@export var shoulder_offset := 1.1
## What the camera looks at, relative to the rider.
@export var look_height := 2.0
## How quickly the third-person camera settles, in units per second.
@export var position_damping := 12.0
@export var aim_damping := 18.0

var rider: Rider

## Tick to read sway and the scope from, or -1 for "now".
##
## [b]A replay is the same view at an older tick, which is why this is one
## number and not a second camera implementation.[/b] Everything this rig
## derives - the scope blend, the sway, the aim it points along - is a function
## of the rider's state and the tick. The [Killcam] rebuilds the state from its
## recording and sets the tick here, and the view it gets is the one the killer
## had, sway included. Left at -1 for the camera the player rides behind.
var clock_tick := -1

var _camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
var _started := false
## Scope progress this frame, 0 riding to 1 fully scoped.
var _blend := 0.0
## Where sway has carried the view this frame, radians.
var _sway := Vector2.ZERO


func _ready() -> void:
	# After TickInterpolator, which runs at the default priority.
	process_priority = 100
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	_camera.fov = 75.0
	_camera.far = 1200.0
	add_child(_camera)


func setup(p_rider: Rider) -> void:
	rider = p_rider
	_started = false


## Scope progress, for the overlay to fade itself in against.
func scope_blend() -> float:
	return _blend


## Where sway has carried the view, for anything that has to agree with it.
func sway() -> Vector2:
	return _sway


func _process(delta: float) -> void:
	if rider == null or not is_instance_valid(rider) or rider.rails == null:
		return

	var rifle := rider.rifle
	var rifle_tuning := rider.rifle_tuning
	var tick := NetworkTime.tick if clock_tick < 0 else clock_tick
	_blend = rifle.scope_blend(rider.scope_time)
	# The same clock the sim reads at the fire tick, so the view and the bullet
	# share one sway value. At 60 Hz a 0.37 Hz sine moves by hundredths of a
	# percent a tick, so this needs no interpolating to look smooth.
	_sway = rifle.sway_at(float(tick) / NetworkTime.tickrate,
		rifle.total_sway_scale(rider.scope_time, rider.speed, rider.tuning,
			tick, rider.wounds(), rider.graze_tick))

	var heading := rider.heading
	var aim_yaw := heading + rider.aim_yaw + _sway.x
	var aim_pitch := rider.aim_pitch + _sway.y

	# --- third person: a damped orbit around the rider ---
	if not _started:
		_yaw = aim_yaw
		_pitch = aim_pitch
		_started = true
	else:
		var blend := minf(1.0, aim_damping * delta)
		_yaw = lerp_angle(_yaw, aim_yaw, blend)
		_pitch = lerpf(_pitch, aim_pitch, blend)

	var pivot := rider.global_position + Vector3(0.0, look_height, 0.0)
	var orbit := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	var want := pivot + orbit * Vector3(shoulder_offset, follow_height, follow_distance)

	var move := minf(1.0, position_damping * delta)
	var third_position := _camera.global_position.lerp(want, move) if _started and _camera.global_position != Vector3.ZERO else want
	var third_basis := Transform3D(Basis.IDENTITY, third_position).looking_at(pivot, Vector3.UP).basis

	# --- first person: the sight, looking down the shot line ---
	var sight := rider.global_transform * rifle_tuning.sight_offset
	var aim_basis := Basis.from_euler(Vector3(aim_pitch, aim_yaw, 0.0))

	_camera.global_position = third_position.lerp(sight, _blend)
	_camera.global_basis = Basis(third_basis.get_rotation_quaternion().slerp(
		aim_basis.get_rotation_quaternion(), _blend))
	_camera.fov = rifle_tuning.fov_for(_blend)


## The point the camera is looking from. The killcam swaps between two of these.
func camera() -> Camera3D:
	return _camera


## Make this rig's camera the one being rendered.
##
## Also resets the damping, so taking the view back after a replay snaps to the
## rider rather than sweeping across the arena to find it.
func make_current() -> void:
	_started = false
	if _camera != null:
		_camera.current = true
