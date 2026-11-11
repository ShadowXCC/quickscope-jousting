extends RefCounted
class_name KitArt
## The rider's kit, drawn: the rifle and the second's plate (M11).
##
## [b]These two are built from numbers in this repo rather than downloaded, and
## that is a deliberate exception to the art pass.[/b] Everything else a player
## looks at is a CC0 model ([ArtLibrary]); the rifle and the plate are the two
## objects whose geometry the shot path reads. The muzzle is where a tracer
## starts, the sight is where the camera stands when it is scoped, and the plate
## is a 1.2 x 1.0 m slab that stops exactly one round - its extent [i]is[/i]
## [constant Hitboxes.SHIELD_HALF]. A model somebody else chose the proportions
## of would have to be measured and trimmed back to these numbers anyway, so they
## are built from them.
##
## [b]Flat-shaded boxes and cylinders, which is the art direction and not a
## shortcut.[/b] docs/DESIGN.md asks for stylised mid-poly with crisp
## silhouettes; a rifle is a straight line with a tube over it, and at the
## ranges this game is read at the silhouette is all of it. The whole rifle is
## under 300 triangles.

## The rifle, in [code]RifleMount[/code]-local metres. The muzzle is at
## z = -1.3 and the butt at +0.2, which is where seat.tscn's greybox put them -
## the sight the camera uses and the muzzle a tracer leaves are unchanged.
const MUZZLE_Z := -1.3
const BUTT_Z := 0.2
## [b]The scope is a tube around the camera, and the barrel is under it.[/b]
##
## The scoped camera stands at [member RifleTuning.sight_offset], which is this
## mount's own origin - docs/DESIGN.md's promise that the scoped view is the shot
## line exactly. The first build of this rifle put a capped scope tube 20 cm in
## front of that point and the scoped view became a black disc with a bright rim:
## the player was looking at the back of their own scope. So the tube is
## [i]co-axial with the camera and open at both ends[/i], and the camera stands
## inside it, where back-face culling makes it disappear. From outside it is a
## scope.
##
## The barrel then has to come off that axis, because a bore on the sight line is
## a bore the camera is looking down. It sits [constant SIGHT_OVER_BORE] below,
## which is what a telescopic sight is: the sight line and the bore are different
## lines that cross at the zero. The muzzle a tracer leaves is still
## [constant MUZZLE_Z] on the sight line, 6 cm above the drawn muzzle, and at the
## ranges this game is played at those two are the same pixel.
const SIGHT_OVER_BORE := 0.062
const SCOPE_FROM := 0.10
const SCOPE_TO := -0.46

## What the wooden parts are. The metalwork takes the camo instead.
const WOOD := Color(0.26, 0.17, 0.10)
const FURNITURE := Color(0.10, 0.10, 0.11)

## --- The rail and the bipod (M12) ---
##
## [b]Both are placed by one rule: stay out of the scoped view.[/b] The scoped
## camera stands at this mount's origin looking down -Z with a 14 degree field,
## so anything in front of it inside 7 degrees of the axis is drawn across the
## player's sight picture. That is measured as
## [code]atan(drop / -z) > 7 degrees[/code], and it is the whole reason these two
## have the numbers they do rather than the numbers a rifle photograph would
## suggest.
##
## The rail sits where a rail belongs - on top of the receiver, bridging the bore
## up to the glass, which is what [constant SIGHT_OVER_BORE] is - and stops at
## [constant RAIL_TO] because a centimetre further forward brings its top edge
## inside 7 degrees and lays a bar across the bottom of every scoped frame.
const RAIL_Y := -0.040
const RAIL_FROM := 0.12
const RAIL_TO := -0.22
## Folded, because nobody deploys a bipod at a canter. It lies back under the
## fore-end, which is also the one place on the rifle far enough below the sight
## line to be free of the rule above.
const BIPOD_Y := -0.105
const BIPOD_FROM := -0.55
const BIPOD_TO := -0.30


## Raise a rifle under [param parent]. Returns the node, whose
## [code]paint[/code] method takes the barrel-and-scope camo.
static func rifle(parent: Node3D) -> Node3D:
	var art := Node3D.new()
	art.name = "RifleArt"
	parent.add_child(art)

	var painted: Array[MeshInstance3D] = []
	var bore := -SIGHT_OVER_BORE
	# The barrel, from the receiver to the muzzle, under the sight line.
	painted.append(_tube(art, "Barrel", 0.021, Vector3(0.0, bore, -0.26),
		Vector3(0.0, bore, MUZZLE_Z)))
	# A thicker breech end, so the barrel does not read as a wire at range.
	painted.append(_tube(art, "Breech", 0.030, Vector3(0.0, bore, -0.10),
		Vector3(0.0, bore, -0.32)))
	# The scope, open at both ends: the camera is inside it. See SCOPE_FROM.
	painted.append(_tube(art, "Scope", 0.034, Vector3(0.0, 0.0, SCOPE_FROM),
		Vector3(0.0, 0.0, SCOPE_TO), false))
	# The eyepiece, behind the camera, which is where an eyepiece is.
	painted.append(_tube(art, "Eyepiece", 0.044, Vector3(0.0, 0.0, SCOPE_FROM + 0.04),
		Vector3(0.0, 0.0, SCOPE_FROM - 0.03), false))
	# The mounts, bridging the scope down to the breech.
	for z in [SCOPE_FROM - 0.09, SCOPE_TO + 0.07]:
		_box(art, "ScopeMount", Vector3(0.022, SIGHT_OVER_BORE, 0.02),
			Vector3(0.0, bore * 0.5, z), FURNITURE)

	# The receiver and the bolt, under the sight line so neither is drawn across
	# the scoped view.
	painted.append(_box(art, "Receiver", Vector3(0.050, 0.058, 0.24),
		Vector3(0.0, bore - 0.004, -0.04), null))
	_box(art, "BoltHandle", Vector3(0.09, 0.016, 0.016),
		Vector3(0.05, bore + 0.008, 0.03), FURNITURE)
	_box(art, "TriggerGuard", Vector3(0.016, 0.04, 0.07),
		Vector3(0.0, bore - 0.048, 0.0), FURNITURE)

	# The woodwork: a fore-end under the barrel, the wrist, and a butt angled
	# into the shoulder.
	_box(art, "ForeEnd", Vector3(0.046, 0.05, 0.34), Vector3(0.0, bore - 0.014, -0.40), WOOD)
	_box(art, "Wrist", Vector3(0.04, 0.05, 0.16), Vector3(0.0, bore - 0.026, 0.08), WOOD)
	var butt := _box(art, "Butt", Vector3(0.046, 0.115, 0.14),
		Vector3(0.0, bore - 0.05, BUTT_Z - 0.07), WOOD)
	butt.rotation = Vector3(deg_to_rad(-7.0), 0.0, 0.0)

	# The rail, carrying the camo with the rest of the metalwork. Three ribs
	# rather than a Picatinny's twenty: at the range a rifle is read at this is
	# one dark line, and the ribs exist for the killcam and the armory preview.
	painted.append(_box(art, "Rail",
		Vector3(0.024, 0.010, RAIL_FROM - RAIL_TO),
		Vector3(0.0, RAIL_Y, (RAIL_FROM + RAIL_TO) * 0.5), null))
	for i in 3:
		_box(art, "RailRib", Vector3(0.028, 0.004, 0.012),
			Vector3(0.0, RAIL_Y + 0.006, RAIL_TO + 0.06 + 0.09 * float(i)), FURNITURE)

	# The bipod, folded back along the fore-end. Two legs and a collar; the legs
	# are boxes rather than tubes because a folded bipod is read as a pair of
	# lines under the stock and a six-sided tube would cost triple for the same
	# two pixels.
	_box(art, "BipodCollar", Vector3(0.030, 0.018, 0.022),
		Vector3(0.0, BIPOD_Y + 0.012, BIPOD_FROM), FURNITURE)
	for side in [-1.0, 1.0]:
		var leg := _box(art, "BipodLeg", Vector3(0.008, 0.008, BIPOD_TO - BIPOD_FROM),
			Vector3(0.016 * side, BIPOD_Y, (BIPOD_FROM + BIPOD_TO) * 0.5), FURNITURE)
		# Splayed a little, so the pair reads as two legs rather than one bar.
		leg.rotation = Vector3(0.0, deg_to_rad(-3.0 * side), 0.0)

	art.set_meta(&"painted", painted.map(func(m: MeshInstance3D) -> NodePath:
		return art.get_path_to(m)))
	return art


## Every mesh on a rifle that the camo goes on: the barrel, the breech, the
## scope and the receiver.
##
## [b]The metalwork takes paint and the woodwork does not.[/b] docs/DESIGN.md
## puts the camo on the barrel and the scope; a painted walnut stock would be a
## painted stock, which is a different object. The wood and the small furniture
## keep their own colours, which is also what makes a camo legible on a rifle
## that is 5 cm across.
static func painted_parts(art: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if art == null:
		return out
	for path: NodePath in art.get_meta(&"painted", [] as Array):
		var node := art.get_node_or_null(path) as MeshInstance3D
		if node != null:
			out.append(node)
	return out


## The second's plate, built to [constant Hitboxes.SHIELD_HALF].
##
## [b]Nothing on it leaves the slab.[/b] The hit volume is 0.08 m thick and a
## boss or a rim standing out past that would be a part of the shield that stops
## nothing - the one thing a one-shot plate must not have. So the rim and the
## boss are inside the depth, and the detail is in the silhouette's edge rather
## than in its profile.
static func plate(parent: Node3D) -> Node3D:
	var art := Node3D.new()
	art.name = "PlateArt"
	parent.add_child(art)
	var half := Hitboxes.SHIELD_HALF
	# The face, a touch inside the volume so the rim can stand proud of it
	# without leaving the slab.
	_box(art, "Face", Vector3(half.x * 2.0 - 0.04, half.y * 2.0 - 0.04, half.z * 1.0),
		Vector3.ZERO, null)
	# The rim, four bands at the full extent.
	for pair in [[Vector3(half.x * 2.0, 0.045, half.z * 2.0), Vector3(0.0, half.y - 0.022, 0.0)],
			[Vector3(half.x * 2.0, 0.045, half.z * 2.0), Vector3(0.0, -half.y + 0.022, 0.0)],
			[Vector3(0.045, half.y * 2.0, half.z * 2.0), Vector3(half.x - 0.022, 0.0, 0.0)],
			[Vector3(0.045, half.y * 2.0, half.z * 2.0), Vector3(-half.x + 0.022, 0.0, 0.0)]]:
		_box(art, "Rim", pair[0] as Vector3, pair[1] as Vector3, FURNITURE)
	# The boss: a flattened sphere, kept inside the depth.
	var boss := MeshInstance3D.new()
	boss.name = "Boss"
	var dome := SphereMesh.new()
	dome.radius = 0.12
	dome.height = 0.24
	dome.radial_segments = 12
	dome.rings = 6
	boss.mesh = dome
	boss.scale = Vector3(1.0, 1.0, half.z * 2.0 / 0.24)
	boss.material_override = MountView.flat(FURNITURE)
	art.add_child(boss)
	return art


static func _box(parent: Node3D, part: String, size: Vector3, where: Vector3,
		colour: Variant) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = part
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = where
	if colour != null:
		node.material_override = MountView.flat(colour as Color)
	parent.add_child(node)
	return node


## A cylinder from [param from] to [param to]. Eight sides: at the width of a
## barrel, a round tube and an octagonal one are the same handful of pixels, and
## the saving is real when four of these are drawn twice for a splitscreen pair.
static func _tube(parent: Node3D, part: String, radius: float, from: Vector3,
		to: Vector3, capped: bool = true) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = part
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = maxf(0.001, from.distance_to(to))
	mesh.radial_segments = 8
	mesh.rings = 0
	# Uncapped means a camera standing inside it sees nothing of it: every face
	# it could meet is a back face. That is what lets the scope surround the
	# sight rather than block it.
	mesh.cap_top = capped
	mesh.cap_bottom = capped
	node.mesh = mesh
	# A cylinder's length is its Y and these are measured along the bore, so the
	# basis is built with Y down the tube. Built rather than aimed with
	# [method Node3D.look_at]: that works in global space, and this has to be
	# right whatever the rifle mount happens to be pointing at.
	var along := (to - from).normalized()
	var up := Vector3.UP if absf(along.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var across := up.cross(along).normalized()
	node.transform = Transform3D(
		Basis(across, along, along.cross(across).normalized()), (from + to) * 0.5)
	parent.add_child(node)
	return node
