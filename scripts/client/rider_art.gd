extends Node3D
class_name RiderArt
## The drawn rider (M11): a CC0 knight, seated, with its limbs aimed at the
## volumes a shot is resolved against.
##
## [b]The pose is solved against [Hitboxes], not authored.[/b] A rigged figure
## can be put in any pose, and the only pose this game may draw is the one whose
## arms lie along [constant Hitboxes.ARMS], whose skull sits on
## [constant Hitboxes.HEAD_CENTRE] and whose legs stay inside the horse's body
## capsule - because that is what the rewind already believes. So the bones are
## aimed at those points: the upper arm is turned until it points at the far end
## of its own arm capsule and the forearm continues down it, which puts the drawn
## arm [i]along[/i] its hit volume by construction rather than by eye. Move a
## constant in [Hitboxes] and the rider follows it, which is what that file asks
## for in as many words. See [BonePose] for why nothing here is a table of
## angles.
##
## [b]Seated first, then aimed.[/b] The targets are absolute - the rifle hand
## belongs 1.98 m off the ground - so a limb aimed before the figure is sitting
## where it belongs is a limb aimed from the wrong shoulder. The first build of
## this did it the other way round and put both hands 1.1 m out, which is exactly
## how far the figure moves when its skull is slid onto the head volume.
##
## [b]The arm capsules are straight, so the elbows are straight.[/b] It reads as
## a rider holding a long gun out across the horse's neck, which is what it is,
## and it leaves no bend for the fit to be wrong about. The arm is 2 cm shy of
## the capsule's far end, because an arm is only so long.
##
## [b]The legs are aimed inside the animal on purpose.[/b] docs/DESIGN.md's hit
## model has no leg volume: a leg tucked against the flank is the horse, and a
## ray reaches the horse capsule first. So the knee and the boot are placed where
## the horse's own capsule still covers them - far enough out to clear the drawn
## barrel and no further. tools/pageant_report.gd measures what is left.
##
## [b]Only the head turns with the aim.[/b] The head is a sphere in the hit
## volumes, so turning it changes nothing a bullet can tell; the torso and the
## arms are not spheres, and swinging them would walk the drawn arms off the
## capsules this class exists to line up with. So a rider looks where it aims and
## holds its shoulders square - which is also how a long gun is actually fired.

## Where the knee and the boot go, in rider-local metres, on the +X side.
## [b]Out far enough to clear the drawn barrel, in far enough to stay inside the
## capsule that covers it.[/b] The horse's body volume is 0.55 m about its axis
## and the drawn animal is 0.40 m across at the ribs, which leaves about 8 cm of
## room for a thigh. tools/pageant_report.gd is what settled these two.
const KNEE := Vector3(0.36, 1.40, -0.28)
const BOOT := Vector3(0.40, 1.02, -0.18)
## Where the drawn skull's centre sits relative to the head joint, in rider
## metres. Measured off the posed figure by tools/pageant_report.gd and fed back
## here, which is why it has a z: the joint is at the base of the neck and the
## skull hangs forward of it.
const SKULL_OFFSET := Vector3(0.0, 0.233, -0.029)
## How far a killed rider slumps over its horse, in radians, and how fast.
const SLUMP := 0.6
const SLUMP_RATE := 5.0

var _skeleton: Skeleton3D
var _armour: MeshInstance3D
var _head := -1
var _hips := -1
## Which bone suffix is on the +X side of the rider, measured off the pose rather
## than assumed: [constant Hitboxes.ARMS]'s first entry is the +X arm, and that
## is the one on the rifle.
var _plus_x := "R"
var _slumped := 0.0
## The local pose of the bones that are driven every frame, as the import left
## them. See [method BonePose.drive].
var _base := {}
## Print every aim and where it landed. Set by tools/pageant_report.gd, which is the
## one place that wants it: an art pass is tuned by re-reading these.
static var debug := false


## Raise the model under [param parent] and return it, or null with no window.
static func dress(parent: Node3D) -> RiderArt:
	var model := ArtLibrary.instance(ArtLibrary.KNIGHT_SCENE)
	if model == null:
		return null
	var art := RiderArt.new()
	art.name = "KnightArt"
	art.scale = Vector3.ONE * ArtLibrary.KNIGHT_SCALE
	art.add_child(model)
	parent.add_child(art)
	art._adopt(model)
	return art


func _adopt(model: Node3D) -> void:
	var meshes := ArtLibrary.meshes_under(model)
	if not meshes.is_empty():
		_armour = meshes[0]
	ArtLibrary.flatten(meshes)
	# The import ships a dozen clips - running, rolling, swinging a sword - and
	# a seated rider plays none of them. An AnimationPlayer left in the tree
	# would tick a skeleton nobody is animating, so it goes and the bones are
	# posed once instead.
	var player := ArtLibrary.player_under(model)
	if player != null:
		player.get_parent().remove_child(player)
		player.queue_free()
	_skeleton = ArtLibrary.skeleton_under(model)
	if _skeleton == null:
		return
	_head = _skeleton.find_bone("Head")
	_hips = _skeleton.find_bone("Hips")
	for bone: int in [_head, _hips]:
		if bone >= 0:
			_base[bone] = _skeleton.get_bone_pose(bone)
	var palm := _skeleton.find_bone("Palm.R")
	if palm >= 0:
		_plus_x = "R" if BonePose.origin_of(_skeleton, palm).x >= global_position.x else "L"
	_seat()


## Put the figure on the horse and aim its limbs at the hit volumes. Once, at
## dress time: nothing below changes while a match is ridden except the head and
## the slump.
func _seat() -> void:
	_sit_on_the_head()
	for sign_x in [1.0, -1.0]:
		var suffix := _plus_x if sign_x > 0.0 else ("L" if _plus_x == "R" else "R")
		var hand: Vector3 = Hitboxes.ARMS[0][1] if sign_x > 0.0 else Hitboxes.ARMS[1][1]
		var elbow: Vector3 = Hitboxes.ARMS[0][0] if sign_x > 0.0 else Hitboxes.ARMS[1][0]
		# The shoulder first, so the upper arm starts from the right place, then
		# both segments at the hand: the capsule is straight, so they share a
		# target.
		_aim("Shoulder.%s" % suffix, "UpperArm.%s" % suffix, elbow)
		_aim("UpperArm.%s" % suffix, "LowerArm.%s" % suffix, hand)
		_aim("LowerArm.%s" % suffix, "Palm.%s" % suffix, hand)
		_aim("UpperLeg.%s" % suffix, "LowerLeg.%s" % suffix,
			Vector3(KNEE.x * sign_x, KNEE.y, KNEE.z))
		_aim("LowerLeg.%s" % suffix, "LowerLeg.%s_end" % suffix,
			Vector3(BOOT.x * sign_x, BOOT.y, BOOT.z))
		# The boot is an inverse-kinematics target on the root rather than a
		# child of the shin, so it does not follow the leg it belongs to. It is
		# put where it belongs instead.
		BonePose.place(_skeleton, "Foot.%s" % suffix,
			_rider(Vector3(BOOT.x * sign_x, BOOT.y - 0.04, BOOT.z)))
	# Again, because posing the spine's children can shift the head a little,
	# and the skull is the one thing that has to be exactly where its volume is.
	_sit_on_the_head()


## Aim [param bone] at a point given in rider-local metres.
func _aim(bone: String, child: String, target: Vector3) -> void:
	if not BonePose.aim(_skeleton, bone, child, _rider(target)):
		return
	if not debug:
		return
	var tip := _skeleton.find_bone(child)
	print("[aim] %-14s -> %-14s landed=%s want=%s off_cm=%.1f" % [
		bone, child, BonePose.origin_of(_skeleton, tip), _rider(target),
		BonePose.origin_of(_skeleton, tip).distance_to(_rider(target)) * 100.0])


## A point in rider-local metres, in world space.
func _rider(point: Vector3) -> Vector3:
	return BonePose.world_of(get_parent_node_3d(), point)


## Slide the whole figure until its skull sits on
## [constant Hitboxes.HEAD_CENTRE].
##
## [b]The head is what gets aligned, because the head is what the game is
## about.[/b] A headshot kills and the sphere is 0.34 m across, so a figure drawn
## with its head anywhere but on that sphere is a figure being shot at in the
## wrong place. Everything else about the pose is measured afterwards rather than
## promised - see tools/pageant_report.gd.
func _sit_on_the_head() -> void:
	if _head < 0:
		return
	global_position += _rider(Hitboxes.HEAD_CENTRE - SKULL_OFFSET) \
		- BonePose.origin_of(_skeleton, _head)


## Put [param material] on the plate armour, leaving the skin and the boots.
##
## [b]The lane's colour, never a camo.[/b] docs/DESIGN.md makes the body how you
## tell whose rider that is and forbids paint on it, so the one surface this
## touches is the armour and what goes on it is the team's colour.
func paint(material: Material) -> void:
	if _armour == null:
		return
	_armour.set_surface_override_material(ArtLibrary.KNIGHT_ARMOUR_SURFACE, material)


## Look where this rider is aiming, in its own frame.
func look(yaw: float, pitch: float) -> void:
	if _skeleton == null or _head < 0:
		return
	# A neck is not a turret: past about 70 degrees the helmet starts to pass
	# through the shoulder it is turning over.
	BonePose.drive(_skeleton, _head, _base[_head],
		Basis(_axis(Vector3.UP), clampf(yaw, -1.2, 1.2))
			* Basis(_axis(Vector3.RIGHT), clampf(pitch, -0.5, 0.5)))


## Slump a killed rider over its horse, or sit it back up for the next round.
##
## Folded at the hips rather than at the figure's own origin, which after
## [method _sit_on_the_head] is somewhere under the saddle: rotating about that
## would swing the body out sideways instead of over.
func condition(alive: bool, delta: float) -> void:
	if _skeleton == null or _hips < 0:
		return
	var want := 0.0 if alive else SLUMP
	if is_equal_approx(_slumped, want):
		return
	_slumped = lerpf(_slumped, want, clampf(delta * SLUMP_RATE, 0.0, 1.0))
	BonePose.drive(_skeleton, _hips, _base[_hips],
		Basis(_axis(Vector3.RIGHT), _slumped) * Basis(_axis(Vector3.FORWARD), _slumped * 0.7))


func _axis(direction: Vector3) -> Vector3:
	return BonePose.axis(_skeleton, get_parent_node_3d(), direction)


## Where a joint actually ended up, in rider-local metres. For the fit report.
func joint(bone: String) -> Vector3:
	if _skeleton == null:
		return Vector3.ZERO
	var index := _skeleton.find_bone(bone)
	if index < 0:
		return Vector3.ZERO
	var parent := get_parent_node_3d()
	var world := BonePose.origin_of(_skeleton, index)
	return parent.to_local(world) if parent != null else world


## The suffix of the bones on the rider's +X side - the arm on the rifle.
func plus_x() -> String:
	return _plus_x


func meshes() -> Array[MeshInstance3D]:
	return ArtLibrary.meshes_under(self)
