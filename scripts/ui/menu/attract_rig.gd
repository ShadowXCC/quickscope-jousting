extends CameraRig
class_name AttractRig
## The attract joust's camera (M14, docs/UI_FLOW.md §3): a slow cinematic one that follows the
## riders, cutting between four set-ups every few seconds - beside the tilt where they cross,
## behind each rider in turn, and high over the lists. Nobody steers it.
##
## [b]A CameraRig, so the killcam can borrow the window and give it back[/b]: PlayerView's
## replay path makes its own rig current and calls [method make_current] on this one when the
## replay ends, exactly as it does for a player's.

## Seconds a set-up holds before the next cut.
const SHOT_SEC := 7.0
## How fast the camera eases onto a moving subject.
const EASE := 1.6

enum Shot { TRACKSIDE, CHASE_A, CHASE_B, HIGH }

var sim: MatchSim
var shot := Shot.TRACKSIDE

var _held := 0.0
var _axis := Vector3.FORWARD
var _look := Vector3.ZERO
var _placed := false


func _process(delta: float) -> void:
	if sim == null or sim.mounts.size() < 2 or _camera == null:
		return
	_held += delta
	if _held >= SHOT_SEC:
		cut()
	var a: Mount = sim.mounts.get(RailsPath.LANE_A)
	var b: Mount = sim.mounts.get(RailsPath.LANE_B)
	if a == null or b == null:
		return
	var pa := a.global_position
	var pb := b.global_position
	var apart := Vector3(pb.x - pa.x, 0.0, pb.z - pa.z)
	if apart.length() > 6.0:
		# The lane's axis, from where the riders are, kept while they cross and it means nothing.
		_axis = _axis.lerp(apart.normalized(), clampf(delta, 0.0, 1.0)).normalized()
	var framed := framing(shot, pa, pb, _axis)
	var want_at := framed[0] as Vector3
	var want_look := framed[1] as Vector3
	if not _placed:
		_camera.global_position = want_at
		_look = want_look
		_placed = true
	else:
		var k := 1.0 - exp(-EASE * delta)
		_camera.global_position = _camera.global_position.lerp(want_at, k)
		_look = _look.lerp(want_look, k)
	if _camera.global_position.distance_to(_look) > 0.5:
		_camera.look_at(_look, Vector3.UP)


## Where set-up [param p_shot] stands and what it looks at, for riders at [param pa] and
## [param pb] closing along [param axis]: [code][at, look][/code]. Static so
## tools/world_check.sh stands its cameras exactly where these stand (M17) - the menu's HIGH shot
## and its still were the views that first looked straight at the edge of the world.
static func framing(p_shot: Shot, pa: Vector3, pb: Vector3, axis: Vector3) -> Array:
	var side := axis.cross(Vector3.UP).normalized()
	var mid := (pa + pb) * 0.5
	match p_shot:
		Shot.TRACKSIDE:
			var at := mid + side * 16.0 + Vector3.UP * 2.2
			return [at, (pa if pa.distance_to(at) < pb.distance_to(at) else pb) + Vector3.UP * 1.6]
		Shot.CHASE_A:
			return [pa - axis * 10.0 + side * 3.0 + Vector3.UP * 3.4, pa + axis * 25.0 + Vector3.UP * 1.2]
		Shot.CHASE_B:
			return [pb + axis * 10.0 - side * 3.0 + Vector3.UP * 3.4, pb - axis * 25.0 + Vector3.UP * 1.2]
		_:
			return [mid + side * 34.0 + Vector3.UP * 26.0 - axis * 20.0, mid]


## The next set-up, snapped rather than swept: a cut, as a broadcast makes one.
func cut() -> void:
	_held = 0.0
	shot = ((shot + 1) % Shot.size()) as Shot
	_placed = false


func make_current() -> void:
	super.make_current()
	_placed = false
