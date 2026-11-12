extends RefCounted
class_name KitArt
## The rider's kit, drawn: the rifle and the second's plate (M11).
##
## [b]These two are built from numbers in this repo rather than downloaded, and
## that is a deliberate exception to the art pass.[/b] Everything else a player
## looks at is generated and baked ([ArtLibrary]); the rifle and the plate are
## the two objects whose geometry the shot path reads. The muzzle is where a
## tracer starts, the sight is where the camera stands when it is scoped, and the
## plate is a 1.2 x 1.0 m slab that stops exactly one round - its extent [i]is[/i]
## [constant Hitboxes.SHIELD_HALF]. A model somebody else chose the proportions
## of would have to be measured and trimmed back to these numbers anyway, so they
## are built from them.
##
## [b]The rifle is a CheyTac M200 Intervention (v0.13.4).[/b] docs/DESIGN.md has
## named it as the reference since the first line of the plan was written, and
## until now the model was a generic walnut-stocked bolt gun that shared none of
## its silhouette. What makes an M200 recognisable, in the order it reads at
## range: a fat ported muzzle brake, a long stepped heavy barrel, an aluminium
## chassis instead of woodwork, a box magazine standing proud under the receiver,
## a separate pistol grip, and a skeleton buttstock with an open gap through it.
## All six are here; there is no wood anywhere on this rifle, because there is
## none on that one. The contrast docs/DESIGN.md asks for comes from the rifle
## being modern in a medieval world, not from it being half-timbered.
##
## [b]Flat-shaded boxes and cylinders, which is the art direction and not a
## shortcut.[/b] docs/DESIGN.md asks for stylised mid-poly with crisp
## silhouettes; a rifle is a straight line with a tube over it, and at the
## ranges this game is read at the silhouette is all of it. The whole rifle is
## 33 meshes and 488 triangles, against 19 and 276 for the generic one it
## replaces - measured by [code]ART_DEBUG=1 tools/pageant_report.gd[/code], which
## bills every mesh on a dressed mount, not estimated. A dressed mount carries
## two of them and went from 2,634 triangles to 3,058, against the 7,000
## [code]tools/forge_check.sh[/code] holds it under.

## The rifle, in [code]RifleMount[/code]-local metres. The muzzle is at
## z = -1.3 and the butt at +0.2, which is where seat.tscn's greybox put them -
## the sight the camera uses and the muzzle a tracer leaves are unchanged.
##
## [b]Both ends are fixed, and that is what compresses this rifle.[/b]
## [code]tools/pageant_report.gd[/code] fails the build if the drawn barrel stops
## more than 2 cm from [constant MUZZLE_Z], and the butt cannot go back past
## [constant BUTT_Z] either: at +0.2 the pad clears the rider's 0.32 m torso
## capsule by about 7 cm, and by +0.34 it is inside its chest. An M200 is 54 per
## cent barrel; inside a 1.5 m envelope with the sight at the origin that leaves
## 0.22 m of stock where the real rifle has 0.33. So the skeleton's open gap,
## rather than the stock's length, is what has to carry the read.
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
## scope. The objective bell is the same deal and is uncapped for the same
## reason - it is a taper rather than a sleeve so that its shoulder closes
## against the tube instead of showing an open ring.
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

## The muzzle brake, [b]which is a sleeve over the barrel rather than the end of
## it[/b].
##
## An M200's brake is threaded onto a muzzle and the bore runs straight through
## it, so modelling it that way is both what the rifle looks like and the only
## shape that keeps [code]tools/pageant_report.gd[/code] green: that check reads
## the mesh named [code]Barrel[/code] and fails if its tip is more than 2 cm from
## [constant MUZZLE_Z]. Shortening the barrel to butt the brake onto its end
## would move the drawn muzzle 12 cm from where a tracer leaves.
const BRAKE_FROM := -1.18
const BRAKE_RADIUS := 0.045

## What the furniture is: the grip, the trigger, the magazine, the bolt, the
## bipod and the dark slots cut through the brake. The chassis and the glass take
## the camo instead - see [method painted_parts].
const FURNITURE := Color(0.10, 0.10, 0.11)

## --- The rail and the bipod (M12) ---
##
## [b]Both were placed by one rule: stay out of the scoped view.[/b] The scoped
## camera stands at this mount's origin looking down -Z with a 14 degree field,
## so anything in front of it inside 7 degrees of the axis would be drawn across
## the player's sight picture. That is measured as
## [code]atan(drop / -z) > 7 degrees[/code], and it is the whole reason these two
## have the numbers they do rather than the numbers a rifle photograph would
## suggest.
##
## [b]That rule is weaker than it reads, and v0.13.4 is what established it.[/b]
## Since M11 the whole rifle is on its owner's body cull layer
## ([method RiderView._apply_layers]) and
## [member CameraRig.hide_own_parts_blend] drops it at a scope blend of 0.25, so
## at full scope the rifle is not drawn at all - and at 0.25 the camera is still
## most of the way out on the third-person orbit, nowhere near inside the rifle.
## The committed barrel and breech have always sat inside that cone anyway: a
## bore 6.2 cm under the sight line is 1.8 degrees off it at the muzzle. So the
## brake, the objective bell and the scope turrets are allowed to sit where the
## real rifle has them, near and above the sight axis, and were checked in a
## render at blend 0.2 rather than argued about here.
##
## The rail and the bipod keep M12's numbers regardless. They are good numbers
## and nothing about the M200 wants them moved: a rail belongs on top of the
## receiver, bridging the bore up to the glass, which is what
## [constant SIGHT_OVER_BORE] is.
const RAIL_Y := -0.040
const RAIL_FROM := 0.12
const RAIL_TO := -0.22
## Folded, because nobody deploys a bipod at a canter. It lies back under the
## fore-end, which on this chassis is where a Harris mounts anyway.
const BIPOD_Y := -0.105
const BIPOD_FROM := -0.55
const BIPOD_TO := -0.30


## Raise a rifle under [param parent]. Returns the node, whose
## [code]paint[/code] method takes the chassis-and-glass camo.
static func rifle(parent: Node3D) -> Node3D:
	var art := Node3D.new()
	art.name = "RifleArt"
	parent.add_child(art)

	var painted: Array[MeshInstance3D] = []
	var bore := -SIGHT_OVER_BORE

	# --- The barrel, in three steps from the chamber to the muzzle. ---
	# An M200's barrel is heavy and fluted, and flutes are grooves: additive
	# primitives cannot cut one. Three diameters stepping down instead reads as a
	# heavy target barrel from the side, which is the view this is judged in, and
	# costs two meshes rather than the six a ring of fake flutes would.
	painted.append(_tube(art, "Barrel", 0.021, Vector3(0.0, bore, -0.42),
		Vector3(0.0, bore, MUZZLE_Z)))
	painted.append(_tube(art, "BarrelMid", 0.026, Vector3(0.0, bore, -0.42),
		Vector3(0.0, bore, -0.86)))
	painted.append(_tube(art, "Breech", 0.032, Vector3(0.0, bore, -0.14),
		Vector3(0.0, bore, -0.46)))

	# The brake, over the barrel's last 12 cm. See BRAKE_FROM. The ports are dark
	# slots standing a little proud of it rather than holes, because a hole in a
	# flat-shaded primitive is four more meshes and at 400 m a dark band and a
	# hole are the same pixel.
	painted.append(_tube(art, "Brake", BRAKE_RADIUS, Vector3(0.0, bore, BRAKE_FROM),
		Vector3(0.0, bore, MUZZLE_Z)))
	for i in 3:
		_box(art, "BrakePort", Vector3(0.098, 0.013, 0.013),
			Vector3(0.0, bore, BRAKE_FROM - 0.03 - 0.035 * float(i)), FURNITURE)

	# --- The glass. ---
	# The scope, open at both ends: the camera is inside it. See SCOPE_FROM.
	painted.append(_tube(art, "Scope", 0.034, Vector3(0.0, 0.0, SCOPE_FROM),
		Vector3(0.0, 0.0, SCOPE_TO), false))
	# The objective bell, tapering out to a 56 mm front - the one part of this
	# rifle a player sees most of, because it is what the far rider's scope looks
	# like pointed at them.
	painted.append(_tube(art, "ObjectiveBell", 0.034, Vector3(0.0, 0.0, -0.33),
		Vector3(0.0, 0.0, SCOPE_TO), false, 0.046))
	# The eyepiece, behind the camera, which is where an eyepiece is.
	painted.append(_tube(art, "Eyepiece", 0.044, Vector3(0.0, 0.0, SCOPE_FROM + 0.04),
		Vector3(0.0, 0.0, SCOPE_FROM - 0.03), false))
	# Elevation on top and parallax on the left, as the scope this is drawn from
	# wears them. They are part of the glass, so they take its camo.
	painted.append(_box(art, "TurretTop", Vector3(0.030, 0.034, 0.040),
		Vector3(0.0, 0.046, -0.17), null))
	painted.append(_box(art, "TurretSide", Vector3(0.034, 0.030, 0.040),
		Vector3(-0.046, 0.0, -0.17), null))

	# --- The receiver, the rail and the rings. ---
	# A long receiver, hung under the rail rather than centred on the bore: the
	# rail is the top of this rifle and everything else is measured down from it.
	painted.append(_box(art, "Receiver", Vector3(0.052, 0.056, 0.36),
		Vector3(0.0, RAIL_Y - 0.033, -0.20), null))
	# Three ribs rather than a Picatinny's twenty: at the range a rifle is read at
	# this is one dark line, and the ribs exist for the killcam and the armory
	# preview.
	painted.append(_box(art, "Rail",
		Vector3(0.024, 0.010, RAIL_FROM - RAIL_TO),
		Vector3(0.0, RAIL_Y, (RAIL_FROM + RAIL_TO) * 0.5), null))
	for i in 3:
		_box(art, "RailRib", Vector3(0.028, 0.004, 0.012),
			Vector3(0.0, RAIL_Y + 0.006, RAIL_TO + 0.05 + 0.08 * float(i)), FURNITURE)
	# The rings, clamping the tube to the rail. Spaced to miss the ribs above.
	for z in [0.02, -0.20]:
		_box(art, "ScopeRing", Vector3(0.026, 0.022, 0.024),
			Vector3(0.0, -0.037, z), FURNITURE)

	# --- The chassis. ---
	# A squared aluminium fore-end around the barrel's lower half, standing 2.2 cm
	# under it - which is exactly where BIPOD_Y already was, so M12's folded bipod
	# mounts to this without moving.
	painted.append(_box(art, "ChassisForeEnd", Vector3(0.054, 0.058, 0.30),
		Vector3(0.0, bore - 0.014, -0.49), null))
	# A separate pistol grip, raked back 12 degrees. This is the single clearest
	# tell that the rifle is modern: the thing it replaces was a wooden wrist
	# running continuously into a wooden butt.
	var grip := _box(art, "PistolGrip", Vector3(0.034, 0.115, 0.052),
		Vector3(0.0, bore - 0.085, 0.015), FURNITURE)
	grip.rotation = Vector3(deg_to_rad(-12.0), 0.0, 0.0)
	# A bar under the trigger rather than a loop around it: from the side, which
	# is the only angle this is seen from, they are the same silhouette.
	_box(art, "TriggerGuard", Vector3(0.014, 0.012, 0.098),
		Vector3(0.0, bore - 0.072, -0.052), FURNITURE)
	_box(art, "Trigger", Vector3(0.008, 0.030, 0.010),
		Vector3(0.0, bore - 0.052, -0.040), FURNITURE)
	# The magazine, standing proud under the receiver and ahead of the trigger,
	# where a seven-round .408 box sits.
	_box(art, "Magazine", Vector3(0.030, 0.090, 0.092),
		Vector3(0.0, bore - 0.086, -0.145), FURNITURE)
	# The bolt, and the ball knob on the end of it that an M200 is known for.
	_box(art, "BoltHandle", Vector3(0.085, 0.015, 0.015),
		Vector3(0.048, bore + 0.012, -0.08), FURNITURE)
	_box(art, "BoltKnob", Vector3(0.022, 0.022, 0.022),
		Vector3(0.088, bore + 0.012, -0.08), FURNITURE)

	# --- The skeleton stock. ---
	# Two struts with 6 cm of daylight between them, which is the whole point:
	# this rifle is identified from the side by a hole through its stock. Both
	# take the camo, because on an M200 they are chassis.
	for strut: Array in [["StockStrutTop", -0.046], ["StockStrutBase", -0.124]]:
		painted.append(_box(art, strut[0] as String, Vector3(0.014, 0.016, 0.22),
			Vector3(0.0, strut[1] as float, 0.09), null))
	painted.append(_box(art, "CheekPiece", Vector3(0.040, 0.030, 0.140),
		Vector3(0.0, -0.031, 0.10), null))
	# The pad, closing the back of the skeleton at BUTT_Z.
	_box(art, "ButtPad", Vector3(0.044, 0.105, 0.028),
		Vector3(0.0, bore - 0.023, BUTT_Z - 0.014), FURNITURE)

	# --- The bipod, folded back along the fore-end (M12). ---
	# Two legs and a collar; the legs are boxes rather than tubes because a folded
	# bipod is read as a pair of lines under the stock and a six-sided tube would
	# cost triple for the same two pixels.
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


## Every mesh on a rifle that the camo goes on: the chassis and the glass.
##
## [b]The chassis takes paint and the furniture does not[/b] - the barrel, the
## brake, the scope, the bell, the turrets, the receiver, the rail, the fore-end,
## the stock struts and the cheek piece, but not the grip, the trigger, the
## magazine, the bolt, the brake ports, the rings, the ribs or the bipod.
##
## [b]This was metalwork-against-woodwork until v0.13.4, and the M200 is what
## retired that split.[/b] The old rule left the camo on the barrel and the scope
## because the rest of the rifle was walnut and a painted walnut stock is a
## painted stock, which is a different object. There is no walnut on an M200:
## held to the old rule, a camo would have left the fore-end and the whole
## buttstock in plain gunmetal, which is most of what you see of a rifle from the
## side. So the line moved to where the real one is - the aluminium takes the
## finish, the polymer and the steel furniture do not - and more of each camo is
## visible now than before.
##
## What has not changed is why there is a line at all: a camo is legible on an
## object 5 cm across only if something on it stays dark.
##
## [b]Every mesh on this rifle is either in here or built with a colour, and
## never neither.[/b] [code]tests/client/armory_test.gd[/code] asserts that an
## unpainted rifle is still the greybox rather than default white, which a mesh
## with no [member GeometryInstance3D.material_override] at all would be.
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
##
## [param to_radius] tapers the far end, for the objective bell. Left negative it
## is [param radius] and the tube is straight. A taper rather than a wider sleeve
## because an uncapped sleeve over a thinner tube shows an open ring at its
## shoulder, and these cannot be capped - see [constant SCOPE_FROM].
static func _tube(parent: Node3D, part: String, radius: float, from: Vector3,
		to: Vector3, capped: bool = true, to_radius: float = -1.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = part
	var mesh := CylinderMesh.new()
	# The basis below puts local +Y at `to`, so the top radius is the far end's.
	mesh.top_radius = to_radius if to_radius >= 0.0 else radius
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
