extends CameraRig
class_name CeremonyRig
## The ceremony's camera (M20): a slow orbit round the champion's rider, or, with nobody to orbit,
## round the middle of the lists from high up - the nod to a winner who never rode here.

var sim: MatchSim
var target: Node3D
var radius := 7.5
var height := 3.2
var speed := 0.35
var _angle := 0.6


func _process(delta: float) -> void:
	if _camera == null:
		return
	_angle += delta * speed
	var pivot := target.global_position if target != null and is_instance_valid(target) else Vector3.ZERO
	var at := pivot + Vector3(cos(_angle) * radius, height, sin(_angle) * radius)
	_camera.global_position = at
	var look := pivot + Vector3.UP * (2.2 if target != null else 0.0)
	if at.distance_to(look) > 0.5:
		_camera.look_at(look, Vector3.UP)
