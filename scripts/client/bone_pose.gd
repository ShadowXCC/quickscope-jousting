extends RefCounted
class_name BonePose
## Posing a rig you have no opinions about (M11).
##
## [b]Both of the drawn figures are somebody else's armature, and neither can be
## posed by a table of angles.[/b] The knight's forearms, thighs and feet do not
## share an axis convention and its boots are inverse-kinematics targets hung off
## the root rather than off the shins; the horse is a different artist's rig
## again. "Rotate the thigh 70 degrees about X" is therefore a guess per limb,
## and a guess that looks plausible in one pose and folds a leg backwards in the
## next.
##
## What is not a guess is a point. The direction a bone currently runs and the
## direction it should run are both measurable, and the rotation between them is
## arithmetic - so every pose in this project is expressed as "put this joint
## here", where "here" is a constant out of [Hitboxes]. Move a hit volume and the
## drawn limb follows it.
##
## [b]Set through [method Skeleton3D.set_bone_global_pose].[/b] Conjugating the
## rotation into the parent bone's frame is the textbook alternative; it worked on
## the knight's arms and quietly did nothing recognisable to its legs, where the
## thigh came out along its parent's own axis whatever it was aimed at. Letting
## the engine do the conversion against the rig it actually has removes the last
## assumption from this file.


## Turn [param bone] so the line from it to [param child] points at the
## world-space [param target]. Returns false if there was nothing to do.
static func aim(skeleton: Skeleton3D, bone: String, child: String,
		target: Vector3) -> bool:
	if skeleton == null:
		return false
	var index := skeleton.find_bone(bone)
	var tip := skeleton.find_bone(child)
	if index < 0 or tip < 0:
		return false
	var here := skeleton.get_bone_global_pose(index).origin
	var from := skeleton.get_bone_global_pose(tip).origin - here
	var to := (skeleton.global_transform.affine_inverse() * target) - here
	if from.length() < 0.00001 or to.length() < 0.00001:
		return false
	from = from.normalized()
	to = to.normalized()
	var axis := from.cross(to)
	var rotation: Basis
	if axis.length() < 0.00001:
		if from.dot(to) > 0.0:
			return false
		# Exactly reversed: any perpendicular axis turns it round.
		axis = from.cross(Vector3.UP)
		if axis.length() < 0.00001:
			axis = from.cross(Vector3.RIGHT)
		rotation = Basis(axis.normalized(), PI)
	else:
		rotation = Basis(axis.normalized(), from.angle_to(to))
	turn(skeleton, index, rotation)
	return true


## Apply the skeleton-space rotation [param rotation] to [param index]'s pose.
static func turn(skeleton: Skeleton3D, index: int, rotation: Basis) -> void:
	var here := skeleton.get_bone_global_pose(index)
	skeleton.set_bone_global_pose(index, Transform3D(rotation * here.basis, here.origin))
	# The global poses are read straight back by the next aim in the chain, and
	# without this they would still be the previous frame's.
	skeleton.force_update_all_bone_transforms()


## Move [param bone] to the world-space [param target], leaving its rotation.
static func place(skeleton: Skeleton3D, bone: String, target: Vector3) -> void:
	if skeleton == null:
		return
	var index := skeleton.find_bone(bone)
	if index < 0:
		return
	var here := skeleton.get_bone_global_pose(index)
	skeleton.set_bone_global_pose(index, Transform3D(here.basis,
		skeleton.global_transform.affine_inverse() * target))
	skeleton.force_update_all_bone_transforms()


## Turn [param bone] by [param rotation] from [param base] - the local pose it
## was dressed in.
##
## [b]Composed from a remembered pose rather than from the live one.[/b] A head
## that follows the aim is turned on every frame it moves, and a rotation applied
## to whatever is there now compounds into a spin. The base is the pose the
## import left behind, which on both of these rigs is not the rest pose.
static func drive(skeleton: Skeleton3D, index: int, base: Transform3D,
		rotation: Basis) -> void:
	if skeleton == null or index < 0:
		return
	var parent := skeleton.get_bone_parent(index)
	var outer := skeleton.get_bone_global_pose(parent) if parent >= 0 \
		else Transform3D.IDENTITY
	var from := outer * base
	skeleton.set_bone_global_pose(index,
		Transform3D(rotation * from.basis, from.origin))


## A direction in [param frame]'s space, expressed in [param skeleton]'s.
##
## Both armatures are built Z-up and everything this project says about a rider
## is Y-up, so an axis a rotation turns about has to be carried across. Measured
## off the live transforms rather than written down: which way an importer leaves
## an armature is not a thing to have an opinion about either.
static func axis(skeleton: Skeleton3D, frame: Node3D, direction: Vector3) -> Vector3:
	if skeleton == null:
		return direction
	var world := (frame.global_basis * direction) if frame != null else direction
	return (skeleton.global_basis.inverse() * world).normalized()


## The world-space point [param local] metres in [param frame]'s own space.
static func world_of(frame: Node3D, local: Vector3) -> Vector3:
	return frame.to_global(local) if frame != null else local


## [param bone]'s origin in world space.
static func origin_of(skeleton: Skeleton3D, bone: int) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
