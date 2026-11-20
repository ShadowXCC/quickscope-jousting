extends Node3D
class_name RiderArt
## The drawn rider (M12): generated from the volumes a shot is resolved against.
##
## [b]The pose is not solved, because the geometry is authored in the pose.[/b]
## M11 took a rigged knight and aimed its bones; [code]tools/gen_art.gd[/code]
## builds every part in the frame it is drawn in, so there is no aim to get
## wrong and no measured offset to feed back into a constant.
##
## [b]From M29 the arms move and the torso turns.[/b] Until then only the helm
## turned, because the arms were laid along the fixed [constant Hitboxes.ARMS]
## and swinging them would walk them off the capsules a round resolves against.
## M29 moved the capsules instead: [method Hitboxes.arms_for] bends the rifle
## carrier's arms to the grips of a rifle carried at the hip and shouldered as it
## scopes, and this draws the arms along exactly those segments
## ([method pose]). The torso turns half the aim, up to 60 degrees
## ([method Hitboxes.twist_for]); it is an upright capsule on its own axis, so the
## turn changes nothing a bullet can tell. The legs stay in the stirrups.
##
## [b]Two chairs, two bodies, one helm.[/b] The second is drawn hunched - see
## [constant FigureSpec.CROUCH_PITCH] for why the hunch stops at the shoulders
## and the head stays where the volume is. A second that reseats sits up into
## the primary's body ([method posture]), and a dead rider of either kind
## leaves the horse ([RiderFall]).
##
## [b]Two kinds of part for the cull layers (M29).[/b] The helm and the arms are
## what an eye is inside or what its viewmodel replaces, so they go on the
## chair's own layer ([method own_parts]); the torso, the legs and the
## Breastplate are shared, so looking down from the saddle you see your chest
## and your legs in the stirrups.

## Print where each marker landed. Set by [code]tools/pageant_report.gd[/code],
## which is the one place that wants it.
static var debug := false

var _fold: Node3D
var _helm: Node3D
## The torso's turn with the aim (M29), at the fold's origin, which is on the
## torso's axis.
var _twist: Node3D
var _painted: Array[MeshInstance3D] = []
## The arms (M29): upper arm then forearm, the +X arm first, as
## [method Hitboxes.arms_for] lists them.
var _arms: Array[MeshInstance3D] = []
## The hunched torso and legs and the upright ones, for a second (v0.18.2). Only
## a second has both: see [method posture]. Empty on a primary.
var _hunched: Array[MeshInstance3D] = []
var _upright: Array[MeshInstance3D] = []
## The Long Road's gear (M22): a Great helm over the helm, a Breastplate over the cuirass (two, on a
## second, for the hunch and the reseat), and a Buckler the view places where its hit volume is.
var _great_helm: MeshInstance3D = null
var _plates: Array[MeshInstance3D] = []
var buckler: MeshInstance3D = null
var _paint: Material = null
var _crouched := false


## Raise the rider for [param seat] under [param parent], or null with no window.
static func dress(parent: Node3D, seat: int = Hitboxes.SEAT_PRIMARY) -> RiderArt:
	if not ArtLibrary.available():
		return null
	var crouched := seat == Hitboxes.SEAT_SECOND
	var helm := ArtLibrary.part(FigureSpec.RIDER_HELM)
	if helm == null or ArtLibrary.part(FigureSpec.RIDER_TORSO) == null:
		return null
	var art := RiderArt.new()
	art.name = "KnightArt"
	art._crouched = crouched
	parent.add_child(art)
	art._assemble(crouched, helm)
	return art


## Hang the parts off the hip and the neck, and mark the joints the fit report
## asks about.
##
## [b]The fold is a node and not a transform on this one, because of where this
## figure's origin is.[/b] A dead rider folds over its horse at the hips. M11
## learned that rotating about the figure's own origin - which after its seating
## pass was somewhere under the saddle - swings the body out sideways instead of
## over. So the pivot stands at [constant FigureSpec.RIDER_HIP] and the meshes
## are offset back by it, exactly as [MountArt] hinges its neck.
func _assemble(crouched: bool, helm: Mesh) -> void:
	_fold = Node3D.new()
	_fold.name = "Fold"
	_fold.position = FigureSpec.RIDER_HIP
	add_child(_fold)
	# The hip is on the torso's axis, so the twist turns about the fold's origin.
	_twist = Node3D.new()
	_twist.name = "Twist"
	_fold.add_child(_twist)
	var torso := FigureSpec.RIDER_TORSO_CROUCHED if crouched else FigureSpec.RIDER_TORSO
	var legs := FigureSpec.RIDER_LEGS_CROUCHED if crouched else FigureSpec.RIDER_LEGS
	var body := _mesh(_twist, "Body", torso, ArtLibrary.part(torso), -FigureSpec.RIDER_HIP)
	var shins := _mesh(_fold, "Legs", legs, ArtLibrary.part(legs), -FigureSpec.RIDER_HIP)
	_painted.append(body)
	_painted.append(shins)
	if crouched:
		_hunched.assign([body, shins])
		var up_body := _mesh(_twist, "BodyUpright", FigureSpec.RIDER_TORSO,
			ArtLibrary.part(FigureSpec.RIDER_TORSO), -FigureSpec.RIDER_HIP)
		var up_legs := _mesh(_fold, "LegsUpright", FigureSpec.RIDER_LEGS,
			ArtLibrary.part(FigureSpec.RIDER_LEGS), -FigureSpec.RIDER_HIP)
		_upright.assign([up_body, up_legs])
		for mesh: MeshInstance3D in _upright:
			mesh.visible = false
			_painted.append(mesh)

	_helm = Node3D.new()
	_helm.name = "HelmPivot"
	_helm.position = FigureSpec.RIDER_HELM_AT - FigureSpec.RIDER_HIP
	_fold.add_child(_helm)
	_painted.append(_mesh(_helm, "Helm", FigureSpec.RIDER_HELM, helm,
		-FigureSpec.RIDER_HELM_AT))

	for i in 4:
		var part := FigureSpec.RIDER_UPPER_ARM if i % 2 == 0 else FigureSpec.RIDER_FOREARM
		var arm := _mesh(_fold, "Arm%d" % i, part, ArtLibrary.part(part), Vector3.ZERO)
		_arms.append(arm)
		_painted.append(arm)

	# The joints the fit report names. [b]Markers rather than bones[/b]:
	# tools/pageant_report.gd asks where the hands and the skull ended up, and
	# here they are where [method pose] last put them.
	_marker(_fold, "Head", FigureSpec.RIDER_HELM_AT)
	_marker(_fold, "Palm.R", Hitboxes.ARMS[0][1] as Vector3)
	_marker(_fold, "Palm.L", Hitboxes.ARMS[1][1] as Vector3)
	pose(Hitboxes.arms_for(0.0, 0.0, 0.0, Vector3.ZERO, false), 0.0)
	ArtLibrary.flatten(meshes())
	if debug:
		for bone: String in ["Head", "Palm.R", "Palm.L"]:
			print("[mark] %-8s at=%s" % [bone, joint(bone)])


## Lay the arms along [param segments] - seat-local, as
## [method Hitboxes.arms_for] gives them - and turn the torso by [param twist]
## radians (M29). The same segments a round resolves against.
func pose(segments: Array, twist: float) -> void:
	if _twist != null:
		_twist.rotation = Vector3(0.0, twist, 0.0)
	if segments.size() < _arms.size():
		return
	var hip := FigureSpec.RIDER_HIP
	for i in _arms.size():
		var seg: Array = segments[i]
		Viewmodel._place(_arms[i], (seg[0] as Vector3) - hip, (seg[1] as Vector3) - hip,
			Hitboxes.UPPER_ARM if i % 2 == 0 else Hitboxes.FOREARM)
	for pair: Array in [["PalmR", segments[1]], ["PalmL", segments[3]]]:
		var marker := _fold.get_node_or_null(NodePath(pair[0] as String)) as Node3D
		if marker != null:
			marker.position = ((pair[1] as Array)[1] as Vector3) - hip


## The helm's pivot in the world, which a fallen rider's eye rides (M29).
func head() -> Node3D:
	return _helm


## The parts on the chair's own layer: what an eye is inside, or what its
## viewmodel replaces (M29). Everything else is shared.
func own_parts() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if _helm != null:
		out.append_array(ArtLibrary.meshes_under(_helm))
	out.append_array(_arms)
	return out


func _mesh(parent: Node3D, node_name: String, part: StringName, mesh: Mesh,
		at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	# The gauntlets, the boots and the visor, which never take the lane colour.
	FigureSpec.dress_fixed(node, part)
	return node


func _marker(parent: Node3D, part: String, at: Vector3) -> void:
	var node := Node3D.new()
	node.name = _node_name(part)
	node.position = at - parent.position
	parent.add_child(node)


## A bone name as a node name.
##
## [b]A node name cannot contain a dot, and Godot does not tell you so.[/b] The
## bones this report asks about are [code]Palm.R[/code] and [code]Palm.L[/code] -
## Blender's naming, inherited from M11's armature. Assigning that to
## [member Node.name] silently sanitises it, so the marker was created under a
## different name than it was looked up by and every hand read as the origin:
## 208.6 cm off, which is the distance from a rider's hand to its own feet.
static func _node_name(bone: String) -> String:
	return bone.replace(".", "")


## Put [param material] on the plate armour, leaving the skin and the boots.
##
## [b]The lane's colour, never a camo.[/b] docs/DESIGN.md makes the body how you
## tell whose rider that is and forbids paint on it, so what goes on surface 0
## here is the team's colour. The hands, the boots and the visor are above it and
## keep their own.
func paint(material: Material) -> void:
	_paint = material
	for mesh: MeshInstance3D in _painted:
		mesh.set_surface_override_material(FigureSpec.PAINTED_SURFACE, material)


## Put on what [param mods] carries (M22, decided at Start M22: "Gear is drawn"): the Great helm,
## a Breastplate for Breastplate or Heavy plate, and the Buckler. Whatever was worn before comes off.
func wear(mods: Gear.Mods) -> void:
	for node: MeshInstance3D in [_great_helm, buckler] + _plates:
		if node != null:
			_painted.erase(node)
			node.queue_free()
	_great_helm = null
	buckler = null
	_plates.clear()
	if mods == null or mods.is_plain():
		return
	var added: Array[MeshInstance3D] = []
	if mods.has(Gear.GREAT_HELM):
		var helm := ArtLibrary.part(FigureSpec.RIDER_GREAT_HELM)
		if helm != null and _helm != null:
			_great_helm = _mesh(_helm, "GreatHelm", FigureSpec.RIDER_GREAT_HELM, helm, -FigureSpec.RIDER_HELM_AT)
			added.append(_great_helm)
	if mods.has(Gear.BREASTPLATE) or mods.has(Gear.HEAVY_PLATE):
		var parts: Array[StringName] = [FigureSpec.RIDER_BREASTPLATE]
		if _crouched:
			parts = [FigureSpec.RIDER_BREASTPLATE_CROUCHED, FigureSpec.RIDER_BREASTPLATE]
		for part: StringName in parts:
			var mesh := ArtLibrary.part(part)
			if mesh != null and _twist != null:
				var plate := _mesh(_twist, "Breastplate" if part == FigureSpec.RIDER_BREASTPLATE \
					else "BreastplateHunched", part, mesh, -FigureSpec.RIDER_HIP)
				_plates.append(plate)
				added.append(plate)
		if _crouched and _plates.size() == 2:
			_plates[1].visible = false
	if mods.has(Gear.BUCKLER):
		var mesh := ArtLibrary.part(FigureSpec.RIDER_BUCKLER)
		if mesh != null:
			buckler = _mesh(self, "Buckler", FigureSpec.RIDER_BUCKLER, mesh, Vector3.ZERO)
			buckler.top_level = true
			added.append(buckler)
	for node: MeshInstance3D in added:
		_painted.append(node)
		if _paint != null:
			node.set_surface_override_material(FigureSpec.PAINTED_SURFACE, _paint)
	ArtLibrary.flatten(added)


## The Breastplate's face, a shade lighter than the cuirass it covers, so it reads as a plate (found
## in a figure sheet: in the body's own colour only its steel ridge showed).
func plate_paint(material: Material) -> void:
	for plate: MeshInstance3D in _plates:
		plate.set_surface_override_material(FigureSpec.PAINTED_SURFACE, material)


## The Great helm is gone once it has turned its headshot.
func helm_broken(broken: bool) -> void:
	if _great_helm != null:
		_great_helm.visible = not broken


## Look where this rider is aiming, in its own frame.
func look(yaw: float, pitch: float) -> void:
	if _helm == null:
		return
	# A neck is not a turret: past about 70 degrees the helm starts to pass
	# through the shoulder it is turning over.
	_helm.rotation = Vector3(clampf(pitch, -0.5, 0.5), clampf(yaw, -1.2, 1.2), 0.0)


## Fold the body over at the hips by [param amount] radians, leaning toward
## [param side] (+1 away from the tilt). Zero sits it up. See [RiderFall].
func slump(amount: float, side: float) -> void:
	if _fold != null:
		_fold.rotation = RiderFall.fold_rotation(amount, side)


## Sit a second up as a primary once it has reseated, or hunch it again for the
## next round. Does nothing on a primary, which has only the one body.
func posture(upright: bool) -> void:
	if _upright.is_empty() or _upright[0].visible == upright:
		return
	for mesh: MeshInstance3D in _upright:
		mesh.visible = upright
	for mesh: MeshInstance3D in _hunched:
		mesh.visible = not upright
	if _plates.size() == 2:
		_plates[0].visible = not upright
		_plates[1].visible = upright


## Where a named joint ended up, in rider-local metres. For the fit report.
##
## Named for the bones M11's report asked about, so the instrument carries over
## unchanged: [code]Head[/code], [code]Palm.R[/code] and [code]Palm.L[/code].
func joint(bone: String) -> Vector3:
	var node := _fold.get_node_or_null(NodePath(_node_name(bone))) as Node3D \
		if _fold != null else null
	if node == null:
		return Vector3.ZERO
	var parent := get_parent_node_3d()
	return parent.to_local(node.global_position) if parent != null else node.position


## The suffix of the bones on the rider's +X side - the arm on the rifle.
##
## Always R, because this figure is generated and
## [constant Hitboxes.ARMS]'s first entry is the +X arm by definition. M11 had to
## measure it off an imported armature, whose author had their own idea about
## which way a bone's axes ran.
func plus_x() -> String:
	return "R"


func meshes() -> Array[MeshInstance3D]:
	return ArtLibrary.meshes_under(self)
