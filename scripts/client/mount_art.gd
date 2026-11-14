extends Node3D
class_name MountArt
## The drawn horse (M12): rigid parts, generated from the hit volumes, cantering
## at the speed the simulation says it is going.
##
## Built by code rather than authored into mount.tscn, for the reason
## [ArtLibrary] gives: the models must not load on a machine with no window,
## because every net harness in [code]tests/net/[/code] is one and their timings
## are verified.
##
## [b]No skeleton, and the gait is a function of ground covered.[/b] M11 played a
## baked gallop and scaled its rate by speed. A clip is honest at exactly one
## speed - M11's was 7.2 m/s and the game rides from 8 to 18 - so the hooves
## skated at both ends of the range, and the rate had to be eased every frame to
## hide the cut. Here the stride phase is [member Mount.distance] over
## [constant FigureSpec.STRIDE_LENGTH]: a leg is where it is because of how far
## the animal has travelled, so a hoof cannot skate at any speed, and a peer that
## disagreed about the distance would already be wrong about the match. Nothing
## is sent and nothing is stored.
##
## [b]Which pieces exist is decided by what has to move.[/b] The barrel and the
## tail do not bend, so they are one mesh; the neck nods, so it is another; the
## legs swing and flex, so a thigh and a cannon stand at four hips apiece. That
## is ten instances for an animal rather than one skinned mesh with a skeleton
## ticking behind it - and a splitscreen pair draws every mount twice, which is
## why no part moves unless the motion is worth a draw call.
##
## [b]It never decides anything.[/b] No hitbox, no collision, no authority. A
## horse drawn mid-stride is resolved against the same two capsules it was when
## it was a grey pill.

## How fast the gait settles in or out, per second. A horse pulled up at the end
## of a pass eases out of its canter rather than cutting to a stand.
const EASE := 4.0

## The pieces that bob with the body, and the four legs.
var _rig: Node3D
var _neck: Node3D
var _legs: Array[Node3D] = []
var _knees: Array[Node3D] = []
## Every mesh the camo goes on: surface 0 of each. See [method paint].
var _painted: Array[MeshInstance3D] = []
## How much gait to apply, 0 standing to 1 cantering.
var _amount := 0.0


## Raise the horse under [param parent] and return it, or null with no window.
static func dress(parent: Node3D) -> MountArt:
	if not ArtLibrary.available():
		return null
	var body := ArtLibrary.part(FigureSpec.HORSE_BODY)
	var neck := ArtLibrary.part(FigureSpec.HORSE_NECK)
	var thigh := ArtLibrary.part(FigureSpec.HORSE_THIGH)
	var shin := ArtLibrary.part(FigureSpec.HORSE_SHIN)
	if body == null or neck == null or thigh == null or shin == null:
		return null
	var art := MountArt.new()
	art.name = "HorseArt"
	parent.add_child(art)
	art._assemble(body, neck, thigh, shin)
	return art


## Hang the parts off their joints.
##
## [b]The body and the neck are placed by cancelling their own hinge.[/b] Those
## two are authored in mount-local metres - a vertex at y = 2.0 is 2.0 m off the
## ground - which is what gives the camo one continuous object space across the
## whole animal. To hinge such a part, the pivot node stands at the joint and the
## mesh is offset back by it, so the geometry lands exactly where it was authored
## while the pivot above it is free to turn. The legs are the exception and are
## authored at their own hinge, because one mesh has to stand at four hips.
func _assemble(body: Mesh, neck: Mesh, thigh: Mesh, shin: Mesh) -> void:
	_rig = Node3D.new()
	_rig.name = "Rig"
	add_child(_rig)
	_painted.append(_mesh(_rig, "Body", FigureSpec.HORSE_BODY, body, Vector3.ZERO))

	_neck = Node3D.new()
	_neck.name = "NeckPivot"
	_neck.position = FigureSpec.HORSE_NECK_PIVOT
	_rig.add_child(_neck)
	_painted.append(_mesh(_neck, "Neck", FigureSpec.HORSE_NECK, neck,
		-FigureSpec.HORSE_NECK_PIVOT))

	# The legs hang off the figure rather than off the rig, so the bob does not
	# lift the hooves off the ground with it. The hips are inside the barrel, so
	# the 4.5 cm the body rises over them is never seen.
	var legs := Node3D.new()
	legs.name = "Legs"
	add_child(legs)
	for index in FigureSpec.legs().size():
		var leg: Array = FigureSpec.legs()[index]
		var hip := Node3D.new()
		hip.name = "Hip%s" % leg[0]
		hip.position = FigureSpec.hip_of(index)
		legs.add_child(hip)
		_painted.append(_mesh(hip, "Thigh%s" % leg[0], FigureSpec.HORSE_THIGH,
			thigh, Vector3.ZERO))
		var knee := Node3D.new()
		knee.name = "Knee%s" % leg[0]
		knee.position = Vector3(0.0, FigureSpec.HORSE_KNEE_Y - FigureSpec.HORSE_HIP_Y, 0.0)
		hip.add_child(knee)
		_painted.append(_mesh(knee, "Shin%s" % leg[0], FigureSpec.HORSE_SHIN,
			shin, Vector3.ZERO))
		_legs.append(hip)
		_knees.append(knee)
	ArtLibrary.flatten(meshes())


func _mesh(parent: Node3D, node_name: String, part: StringName, mesh: Mesh,
		at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	# The mane, the tail and the hooves, which never take paint. The hide on
	# surface 0 is left to the view, which paints it with the camo or a flat.
	FigureSpec.dress_fixed(node, part)
	return node


## Put [param material] on the hide, or null for the hide's own colour.
##
## [b]Surface 0 and never anything above it.[/b] The generated parts put the
## paintable geometry in surface 0 and the fixed detail - mane, hooves, eyes -
## above it, so a camo is a single surface override per mesh and the mane stays
## dark whatever is painted on the animal. M11 discovered that split in an
## imported model's surface list and depended on it; M12 builds it, so it cannot
## be lost to a re-export. See [constant FigureSpec.PAINTED_SURFACE].
##
## [b]Null means the hide, and it had to stop meaning "no material" (M13).[/b]
## This took null to mean "the model's own colouring", which is what an imported
## mesh has and a generated one does not: [code]tools/gen_art.gd[/code] bakes
## geometry and no materials at all, because a material inside a saved mesh is
## the unpinnable sub-resource that made the file unreproducible. So clearing
## surface 0 left the engine's own white on it - and two ordinary paths pass
## null. [method MountView._apply_dress] does it for the second or so between a
## mount spawning and the loadout table being published, and
## [method CamoPaint.for_id] returns null for [constant Loadout.BARE], which is
## a player choosing "no paint" in the armory. Both drew a white horse. Nothing
## caught it: the fit report measures where geometry is, the forge report reads
## back the surface a camo lands on, and a camo was always present in both. It
## took a picture of the arena.
func paint(material: Material) -> void:
	var dress: Material = material
	if dress == null:
		dress = MountView.flat(FigureSpec.HIDE)
	for mesh: MeshInstance3D in _painted:
		mesh.set_surface_override_material(FigureSpec.PAINTED_SURFACE, dress)


## Run the legs for an animal that has covered [param distance] metres at
## [param speed].
##
## [param riding] is false when the lists are being set or the round is over,
## which is when a horse should be shifting its weight rather than cantering on
## the spot.
func drive(speed: float, distance: float, riding: bool, delta: float) -> void:
	var want := 1.0 if riding and absf(speed) > FigureSpec.WALK_SPEED else 0.0
	_amount = lerpf(_amount, want, clampf(delta * EASE, 0.0, 1.0))
	if _amount < 0.001:
		# Standing: put everything back on its rest pose and stop, rather than
		# leaving the legs wherever the last frame of the canter happened to be.
		for index in _legs.size():
			_legs[index].rotation.x = 0.0
			_knees[index].rotation.x = 0.0
		_rig.position.y = 0.0
		_neck.rotation.x = 0.0
		return
	for index in _legs.size():
		var phase := FigureSpec.gait_phase(index, distance)
		var swing := sin(TAU * phase)
		_legs[index].rotation.x = FigureSpec.GAIT_SWING * swing * _amount
		# The knee flexes only while the leg is coming forward, which is what
		# lifts the hoof clear of the ground; a planted leg is a straight one.
		_knees[index].rotation.x = -FigureSpec.GAIT_KNEE * maxf(0.0, swing) * _amount
	# The body rises once a stride and the neck answers it a little late, which
	# is most of what makes a canter read as a canter rather than four legs
	# moving.
	var stride := fposmod(distance / FigureSpec.STRIDE_LENGTH, 1.0)
	_rig.position.y = FigureSpec.GAIT_BOB * sin(TAU * stride) * _amount
	_neck.rotation.x = 0.06 * sin(TAU * stride - 0.9) * _amount


## A node at the tip of the horse's muzzle, which nods with the head (M18: its breath, in the
## cold). Made on first asking, from the neck mesh's own bounds, so it follows the model.
func muzzle() -> Node3D:
	if _neck == null:
		return null
	var found := _neck.get_node_or_null("Muzzle") as Node3D
	if found != null:
		return found
	var mesh := _neck.get_node_or_null("Neck") as MeshInstance3D
	var box := mesh.mesh.get_aabb() if mesh != null and mesh.mesh != null else AABB()
	var tip := Node3D.new()
	tip.name = "Muzzle"
	# The front of the neck-and-head part, a little above its lowest point: the nostrils.
	tip.position = Vector3(0.0, box.position.y + box.size.y * 0.18, box.position.z + 0.06) \
		- FigureSpec.HORSE_NECK_PIVOT
	_neck.add_child(tip)
	return tip


## Every mesh drawn by this model, for the fit report and for the layer rules.
func meshes() -> Array[MeshInstance3D]:
	return ArtLibrary.meshes_under(self)
