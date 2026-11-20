extends Node3D
class_name Viewmodel
## What a rider holds, seen from its own eye (M29): the M200 in gauntleted
## hands, or a second's spyglass.
##
## [b]At the hip, then shouldered as the scope comes up.[/b] The rifle rides low
## and right at the hip and rises to the eye over the scope-in, its scope tube
## co-axial with the eye by a blend of 0.625 (160 ms) - before the snap window
## opens at 180. Inside the open-ended tube back-face culling makes it vanish,
## the trick M11 settled ([KitArt]), and the scope's overlay takes over. The
## easing is [method Hitboxes.shoulder_for], the one the world rifle and the arm
## volumes use, so the rifle comes up for you exactly when others see it come up.
##
## [b]Drawn on its own view's layer, at its own field of view, and never clipped
## by the world.[/b] Godot has one projection a camera, so the hands are drawn
## through the view's camera with two transforms that make it look otherwise:
## [br]- shrunk toward the eye by [constant SHRINK], which a perspective
##   projection cannot see (every point slides along its own ray) - so the whole
##   rifle sits inside the nearest fifth of a metre, closer than anything in the
##   world but the helm the eye is inside, which this camera leaves out;
## [br]- squashed across the view by [code]tan(fov / 2) / tan(viewmodel / 2)[/code],
##   which is exactly what drawing it at the viewmodel's own field of view would
##   do to it.
## A second camera would cost a Deck another pass a view; this costs nothing but
## the meshes (see [code]tools/perf_check.sh[/code]).
##
## [b]It bobs with the gait[/b], off [MountArt]'s phase, unless the setting turns
## it off, and the eye does not: the camera rides the mount's transform, which
## the gait never moves. [b]The bolt is worked[/b] on the cycle.

## No hands at all (--no-viewmodel): tools/perf_check.sh's A/B of what they cost.
static var disabled := false

## The render layers the hands are drawn on: one per view (M29), 14 and 15.
const FIRST_BIT := 14
const LAYERS := (1 << 14) | (1 << 15)

## How far the hands are shrunk toward the eye. The muzzle at 1.65 m lands at
## 0.25 m, inside anything the world can put in front of a rider's face.
const SHRINK := 0.15

## Where the scope's centre is held at the hip, in the eye's frame (+X right, +Y
## up, -Z ahead), and how far the rifle is turned in toward the crosshair.
const HIP := Vector3(0.21, -0.22, -0.30)
const HIP_TOE := -0.03
const HIP_CANT := -0.10
## The shoulders in the eye's frame, which the arms reach from: drawn closer in
## than the body's, as every shooter's viewmodel is, so the arms come up from
## the bottom of the frame rather than across it.
const SHOULDERS := [Vector3(0.24, -0.46, 0.06), Vector3(-0.16, -0.48, 0.10)]
## The arms are drawn thinner than the volumes they are generated to fill: a hit
## capsule is 12 cm, and a sleeve that thick a foot from the eye is a wall.
const ARM_GIRTH := 0.55
## The spyglass: down at the hip, and where the hand holds it.
const GLASS_REST := Vector3(0.12, -0.24, -0.30)
const GLASS_HAND := Vector3(0.0, -0.03, -0.13)
## The bolt handle the hand goes to on the cycle, in the rifle's frame.
const BOLT := Vector3(0.10, -0.05, -0.08)

## The bob: metres up and across at a full gallop.
const BOB_UP := 0.014
const BOB_ACROSS := 0.010

## Which view's layer these are drawn on. Set by [PlayerView].
var layer := 1 << FIRST_BIT
## The rig whose eye this is.
var rig: CameraRig
## Viewmodel bob, and the viewmodel's field of view in vertical degrees (M29
## settings; 50-90, default 68, settled at Start M29).
var bob := true
var fov := 68.0

var _frame: Node3D
var _rifle: Node3D
var _rifle_art: Node3D
var _glass: MeshInstance3D
## Upper arm then forearm, right then left.
var _arms: Array[MeshInstance3D] = []
var _built := false
## The loadout the rifle was last painted for; the sentinel means never, so a
## rider with no loadout - a killcam's ghost, a bot - still gets the gunmetal.
var _painted_for: Variant = &"never"
var _arm_paint_lane := -1


func _ready() -> void:
	# After the rig, which runs at 100: the hands hang off the camera it placed.
	process_priority = 130
	_frame = Node3D.new()
	_frame.name = "Frame"
	add_child(_frame)
	_build()


## Raise the meshes, if anybody is looking. Nothing is loaded headless, for the
## reason [ArtLibrary] gives.
func _build() -> void:
	if _built or disabled or not ArtLibrary.available():
		return
	_built = true
	_rifle = Node3D.new()
	_rifle.name = "Rifle"
	_frame.add_child(_rifle)
	_rifle_art = KitArt.rifle(_rifle)
	for part: String in [FigureSpec.RIDER_UPPER_ARM, FigureSpec.RIDER_FOREARM,
			FigureSpec.RIDER_UPPER_ARM, FigureSpec.RIDER_FOREARM]:
		var mesh := ArtLibrary.part(StringName(part))
		var node := MeshInstance3D.new()
		node.name = "Arm%d" % _arms.size()
		node.mesh = mesh
		FigureSpec.dress_fixed(node, StringName(part))
		_frame.add_child(node)
		_arms.append(node)
	_glass = MeshInstance3D.new()
	_glass.name = "Spyglass"
	_glass.mesh = ArtLibrary.part(FigureSpec.RIDER_SPYGLASS)
	FigureSpec.dress_fixed(_glass, FigureSpec.RIDER_SPYGLASS)
	_glass.set_surface_override_material(FigureSpec.PAINTED_SURFACE,
		MountView.flat(FigureSpec.LEATHER))
	_frame.add_child(_glass)
	for mesh: MeshInstance3D in ArtLibrary.meshes_under(self):
		mesh.layers = layer
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ArtLibrary.flatten(ArtLibrary.meshes_under(self))


## Put the hands on [param bit] (one of [constant LAYERS]).
func set_layer(bit: int) -> void:
	layer = bit
	for mesh: MeshInstance3D in ArtLibrary.meshes_under(self):
		mesh.layers = layer


func _process(_delta: float) -> void:
	var camera := rig.camera() if rig != null else null
	var rider := rig.rider if rig != null else null
	var tick := NetworkTime.tick if rig == null or rig.clock_tick < 0 else rig.clock_tick
	var show := _built and camera != null and camera.current and rig.is_eye() \
		and rider != null and is_instance_valid(rider) and rider.mount != null \
		and rider.is_occupied() and rider.is_alive_at(tick)
	visible = show
	if not show:
		return
	_dress(rider)

	var armed := rider.holds_rifle_at(tick)
	var blend := rig.scope_blend()
	var up := Hitboxes.shoulder_for(blend)
	var squash := tan(deg_to_rad(rig.vertical_fov()) * 0.5) / tan(deg_to_rad(fov) * 0.5)
	_frame.global_transform = camera.global_transform \
		* Transform3D(Basis.from_scale(Vector3(squash, squash, 1.0) * SHRINK), Vector3.ZERO)

	var sway := _bob(rider) * (1.0 - up)
	# [b]Gone once it is at the eye[/b]: the scope tube is open and co-axial, so
	# from inside it nothing of it is drawn, but the receiver and the rail below
	# it would still cross the glass - and the scope's overlay is what is looked
	# through from here.
	var raised := blend >= Hitboxes.SHOULDERED_AT
	_rifle.visible = armed and not raised
	_glass.visible = not armed and not raised
	for i in _arms.size():
		_arms[i].visible = not raised and (armed or i < 2)

	if armed:
		var cycle := _cycle(rider, tick)
		var dip := sin(PI * cycle)
		var pose := Transform3D(
			Basis(Vector3.UP, HIP_TOE * (1.0 - up)) * Basis(Vector3.BACK, HIP_CANT * (1.0 - up)
				- 0.45 * dip),
			HIP.lerp(Vector3.ZERO, up) + sway + Vector3(0.0, -0.05, 0.02) * dip)
		_rifle.transform = pose
		var right := pose * (Hitboxes.GRIP_RIGHT.lerp(BOLT, clampf(dip * 1.6, 0.0, 1.0)))
		_pose_arm(0, right)
		_pose_arm(1, pose * Hitboxes.GRIP_LEFT)
	else:
		var glass := Transform3D(Basis.IDENTITY, GLASS_REST.lerp(Vector3.ZERO, up) + sway)
		_glass.transform = glass
		_pose_arm(0, glass * GLASS_HAND)


## The drawn muzzle, in the world: where a tracer of this player's own shot
## starts (M29). The round itself leaves the eye; a tracer is drawing.
##
## [b]Grown back out along its own ray[/b] to the distance the muzzle really is,
## which projects to the same pixel: a tracer starting at the shrunk muzzle a
## quarter of a metre from the eye would be a fat bar across the view.
func muzzle() -> Vector3:
	if _rifle == null or not visible or rig == null or rig.camera() == null:
		return Vector3.INF
	var drawn := _rifle.global_transform * Vector3(0.0, -KitArt.SIGHT_OVER_BORE, KitArt.MUZZLE_Z)
	var eye := rig.camera().global_position
	return eye + (drawn - eye) / SHRINK


## Bend arm [param index] (0 right, 1 left) from its shoulder to [param hand].
func _pose_arm(index: int, hand: Vector3) -> void:
	var shoulder: Vector3 = SHOULDERS[index]
	var elbow := Hitboxes.elbow_for(shoulder, hand, Hitboxes.ELBOW_POLES[index] as Vector3)
	_place_slim(_arms[index * 2], shoulder, elbow, Hitboxes.UPPER_ARM)
	_place_slim(_arms[index * 2 + 1], elbow, hand, Hitboxes.FOREARM)


## Lay a part authored along -Z from its joint between [param from] and
## [param to], stretched to fit.
static func _place(node: MeshInstance3D, from: Vector3, to: Vector3, length: float) -> void:
	var span := to - from
	var d := span.length()
	if d < 0.0001:
		return
	var back := -span / d
	var up := Vector3.UP if absf(back.dot(Vector3.UP)) < 0.98 else Vector3.BACK
	var x := up.cross(back).normalized()
	var y := back.cross(x)
	node.transform = Transform3D(Basis(x, y, back * (d / length)), from)


## The same, for an arm in the viewmodel: thinner than the world's.
static func _place_slim(node: MeshInstance3D, from: Vector3, to: Vector3, length: float) -> void:
	_place(node, from, to, length)
	node.transform.basis = Basis(node.transform.basis.x * ARM_GIRTH,
		node.transform.basis.y * ARM_GIRTH, node.transform.basis.z)


## How far through the bolt's cycle the rifle is, 0 to 1, or 0 with it home.
static func _cycle(rider: Rider, tick: int) -> float:
	var left := rider.bolt_remaining_at(tick)
	if left <= 0 or rider.rifle == null:
		return 0.0
	var total := rider.rifle.bolt_ticks(rider.wounds_at(tick), rider.mods)
	return clampf(1.0 - float(left) / float(maxi(1, total)), 0.0, 1.0)


## The bob for the gait, off the ground covered, as [MountArt] nods the horse:
## nothing at a walk, all of it at the charge.
func _bob(rider: Rider) -> Vector3:
	if not bob:
		return Vector3.ZERO
	var mount := rider.mount
	var pace := clampf((mount.speed - FigureSpec.WALK_SPEED) / 10.0, 0.0, 1.0)
	var phase := FigureSpec.gait_phase(0, mount.distance)
	return Vector3(sin(TAU * phase) * BOB_ACROSS, -absf(sin(TAU * phase)) * BOB_UP, 0.0) * pace


## Wear the rider's camo on the rifle and its lane's colour on the arms.
func _dress(rider: Rider) -> void:
	var visual := rider.get_node_or_null("Visual") as RiderView
	var choice := visual.dress_choice() if visual != null else null
	if typeof(_painted_for) == TYPE_STRING_NAME or choice != _painted_for:
		_painted_for = choice
		var camo: ShaderMaterial = null
		if choice != null:
			camo = CamoPaint.for_id(choice.rifle, CamoDefinition.Slot.RIFLE, RiderView.GUNMETAL)
		var finish: Material = camo if camo != null else MountView.flat(RiderView.GUNMETAL)
		for part: MeshInstance3D in KitArt.painted_parts(_rifle_art):
			part.material_override = finish
	if rider.lane != _arm_paint_lane:
		_arm_paint_lane = rider.lane
		var paint := MountView.flat(MountView.colour_of(rider.lane).darkened(0.45))
		for arm: MeshInstance3D in _arms:
			arm.set_surface_override_material(FigureSpec.PAINTED_SURFACE, paint)
