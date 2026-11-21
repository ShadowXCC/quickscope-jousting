extends Node3D
class_name BulletCam
## The killcam's ride behind the round (M29): from the killer's eye at the
## trigger, down the host's line to the hit, slowing into slow motion over the
## last few metres, then holding on the victim as it falls.
##
## [b]The line is the host's[/b] - the shot's origin and impact point, which
## [ShotView] already draws the replay's tracer from - so the bullet cam flies the
## round that killed somebody rather than a re-enactment of it. The round itself
## is hitscan; what it is given here is a flight to watch, and that flight is
## drawing.
##
## [b]Slow motion on the replay's own clock, never [code]Engine.time_scale[/code][/b],
## which would reach the netcode: the [Killcam] holds its replay tick through the
## flight ([method replay_rate]) and lets it run again slowly through the hit.
##
## One camera a window, as the [Killcam]'s rigs are, because a camera is current
## in one viewport; each is lent to its [PlayerView] and given back.

## Seconds of the flight at full speed, and of the last few metres in slow
## motion. The whole range is covered in the first, whatever it is, so a 500 m
## kill and a 140 m one take the same time to watch.
const FAST_S := 0.24
const SLOW_S := 0.36
## The last metres, flown slowly, and how far short of the impact the camera
## stops to watch.
const SLOW_M := 5.0
const STOP_M := 4.0
## How far behind the round the camera rides, and how far above the line, so the
## round is in the frame rather than behind the lens.
const BEHIND_M := 0.55
const ABOVE_M := 0.07
## The replay's speed through the hit: this slow at the impact, back to full by
## the end of [constant RECOVER_S].
const HIT_RATE := 0.3
const RECOVER_S := 0.5
## The bullet cam's field of view, degrees.
const FOV := 48.0

var _origin := Vector3.ZERO
var _point := Vector3.ZERO
var _range := 0.0
var _t := 0.0
var _cameras: Array[Camera3D] = []
var _round: MeshInstance3D
var _flying := false


func _ready() -> void:
	_round = MeshInstance3D.new()
	_round.name = "Round"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.012
	mesh.height = 0.07
	mesh.radial_segments = 8
	mesh.rings = 2
	_round.mesh = mesh
	_round.material_override = MountView.flat(FigureSpec.BRASS)
	_round.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_round.visible = false
	add_child(_round)


## Start the ride down [param shot]'s line, in every one of [param views].
func fly(shot: Dictionary, views: Array[PlayerView]) -> void:
	_origin = shot.get("origin", Vector3.ZERO)
	_point = shot.get("point", _origin)
	_range = _origin.distance_to(_point)
	_t = 0.0
	_flying = _range > 0.5
	if not _flying:
		return
	_cameras.clear()
	for view: PlayerView in views:
		var camera := Camera3D.new()
		camera.name = "BulletCam"
		camera.fov = FOV
		camera.near = 0.02
		camera.far = Vista.FAR_PLANE
		# Not an eye: no hands, and only its own window's weather.
		camera.cull_mask = (CameraRig.ALL_LAYERS & ~Weather.VIEW_LAYERS & ~Viewmodel.LAYERS) \
			| view.weather_bit()
		view.lend(camera)
		_cameras.append(camera)
	_round.visible = true
	_place()


## Hand the windows back.
func land(views: Array[PlayerView]) -> void:
	_flying = false
	_round.visible = false
	for i in mini(views.size(), _cameras.size()):
		views[i].give_back(_cameras[i])
	_cameras.clear()


func is_flying() -> bool:
	return _flying


## Seconds since the trigger, which the [Killcam] advances.
func advance(delta: float) -> void:
	if not _flying:
		return
	_t += delta
	_place()


## How fast the replay's clock runs now, as a share of real time: held through
## the flight, the hit in slow motion, then back up to speed.
func replay_rate() -> float:
	if not _flying:
		return 1.0
	var flight := FAST_S + SLOW_S
	if _t < flight:
		return 0.0
	return lerpf(HIT_RATE, 1.0, clampf((_t - flight) / RECOVER_S, 0.0, 1.0))


## Metres down the line the round has flown at [param t] seconds.
func flown(t: float) -> float:
	var slow_from := maxf(0.0, _range - SLOW_M)
	if t <= FAST_S:
		var f := t / FAST_S
		return slow_from * f * (2.0 - f)
	var g := clampf((t - FAST_S) / SLOW_S, 0.0, 1.0)
	return slow_from + (_range - slow_from) * (1.0 - (1.0 - g) * (1.0 - g))


func _place() -> void:
	var dir := (_point - _origin) / maxf(_range, 0.001)
	var at := flown(_t)
	_round.global_transform = Transform3D(Basis.looking_at(dir, _up(dir)) * Basis(Vector3.RIGHT, PI * 0.5),
		_origin + dir * at)
	_round.visible = at < _range - 0.05
	var camera_at := minf(at, _range - STOP_M) - BEHIND_M
	var eye := _origin + dir * maxf(camera_at, 0.0) + _up(dir) * ABOVE_M
	var look := _origin + dir * minf(at + 1.0, _range)
	if at >= _range - STOP_M:
		# Stopped short, watching the victim go down: drawn back, up and aside as it falls, so the
		# body is in the frame rather than the banner behind it (found in a picture).
		var drift := clampf((_t - FAST_S - SLOW_S) / 1.2, 0.0, 1.0)
		eye += dir.cross(_up(dir)).normalized() * 1.6 * drift - dir * 2.0 * drift \
			+ _up(dir) * 0.6 * drift
		look = _point + Vector3.DOWN * 0.9 * drift
	for camera: Camera3D in _cameras:
		if is_instance_valid(camera):
			camera.global_transform = Transform3D(Basis.IDENTITY, eye).looking_at(look, _up(dir))


static func _up(dir: Vector3) -> Vector3:
	return Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.BACK
