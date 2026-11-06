extends Node3D
class_name CameraRig
## Third-person riding camera. The scope's true first person is M2; this is the
## other half of the transition docs/DESIGN.md describes, built so that the
## first-person position is just a different set of these offsets.
##
## Not a child of the rider on purpose: the rider rolls when it leans, and a
## camera parented to it would roll with it. It reads the rider's interpolated
## transform instead, with [member process_priority] pushed late so it runs
## after netfox's [TickInterpolator] has written that transform for the frame.

## Where the camera sits relative to the rider: behind, above, and off to the
## outside shoulder so the tilt barrier does not fill the frame.
@export var follow_distance := 7.0
@export var follow_height := 3.2
@export var shoulder_offset := 1.1
## What the camera looks at, relative to the rider.
@export var look_height := 2.0
## How quickly the camera settles, in units per second. Position is damped
## because the rails already move smoothly; aim is damped harder because it
## updates at tick rate, not frame rate.
@export var position_damping := 12.0
@export var aim_damping := 18.0

var rider: Rider

var _camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
var _started := false


func _ready() -> void:
	# After TickInterpolator, which runs at the default priority.
	process_priority = 100
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	# 75 degrees is the unscoped end of the scope's FOV ramp in docs/DESIGN.md,
	# so the M2 zoom starts from exactly this.
	_camera.fov = 75.0
	_camera.far = 1200.0
	add_child(_camera)


func setup(p_rider: Rider) -> void:
	rider = p_rider
	_started = false


func _process(delta: float) -> void:
	if rider == null or not is_instance_valid(rider):
		return

	var target_yaw := rider.rails.heading_yaw(rider.lane) + rider.aim_yaw
	var target_pitch := rider.aim_pitch

	if not _started:
		_yaw = target_yaw
		_pitch = target_pitch
		_started = true
	else:
		var blend := minf(1.0, aim_damping * delta)
		_yaw = lerp_angle(_yaw, target_yaw, blend)
		_pitch = lerpf(_pitch, target_pitch, blend)

	# Rider position comes from the interpolator, so it is already smooth; the
	# damping here is for the orbit, not the follow.
	var pivot := rider.position + Vector3(0.0, look_height, 0.0)
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	var want := pivot + basis * Vector3(shoulder_offset, follow_height, follow_distance)

	var move := minf(1.0, position_damping * delta)
	_camera.position = _camera.position.lerp(want, move) if _camera.position != Vector3.ZERO else want
	_camera.look_at(pivot, Vector3.UP)


## The point the camera is looking from, for M2's shot origin and killcams.
func camera() -> Camera3D:
	return _camera
