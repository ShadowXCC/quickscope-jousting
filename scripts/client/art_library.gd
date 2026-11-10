extends RefCounted
class_name ArtLibrary
## Every model in the build, and the numbers that fit it to the simulation (M11).
##
## [b]The greybox is still the game's description of itself; this is a coat over
## it.[/b] [Hitboxes] says what a rider and a horse [i]are[/i] - and says in as
## many words that the model and those constants move together or the game lies.
## So the art is not allowed to decide the shape: it is scaled, turned and
## shifted until it sits inside the volumes a bullet is already resolved against,
## and [code]tools/pageant_report.gd[/code] measures what is left over. The primitives
## in mount.tscn and seat.tscn stay in the scene, hidden, as the thing the fit is
## checked against.
##
## [b]Nothing here is loaded on a machine with no window, and that is the whole
## reason this is a library rather than a scene.[/b] Putting the models into
## mount.tscn would load a skinned mesh, a skeleton and six animation tracks
## inside [method MatchSim._spawn_mounts] - on the match-startup path, in every
## headless harness in [code]tests/net/[/code]. M8 learned what that costs the
## hard way: asking for a camo in [code]_ready[/code] shifted the handshake
## enough to move both riders and cost M2's shot check three hits out of
## seventeen. A headless peer draws nothing, so it loads nothing, and the net
## checks keep the timing they were verified at. See [method available].
##
## [b]CC0, vendored, and recorded.[/b] The horse and the knight are Quaternius's,
## the arena dressing is Kenney's Castle Kit, all under CC0 - see
## ATTRIBUTION.md for the per-pack source and INSTALLED_SOFTWARE.md for how to
## remove them. The rifle and the plate are built in this repo from numbers
## ([RifleArt]), because they are the two objects whose geometry the shot path
## reads: the muzzle is where a tracer starts and the plate is what stops a
## round, and neither may be a model somebody else chose the proportions of.

const HORSE_SCENE := "res://resources/art/horse/horse.fbx"
const KNIGHT_SCENE := "res://resources/art/knight/knight.fbx"
const BANNER_SCENE := "res://resources/art/castle/flag-banner-long.glb"
const PENNANT_SCENE := "res://resources/art/castle/flag-pennant.glb"
const FENCE_SCENE := "res://resources/art/castle/wall-narrow-wood-fence.glb"
const WALL_SCENE := "res://resources/art/castle/wall-narrow.glb"
const TOWER_BASE_SCENE := "res://resources/art/castle/tower-square-base.glb"
const TOWER_MID_SCENE := "res://resources/art/castle/tower-square-mid.glb"
const TOWER_ROOF_SCENE := "res://resources/art/castle/tower-square-top-roof.glb"
const TREE_LARGE_SCENE := "res://resources/art/castle/tree-large.glb"
const TREE_SMALL_SCENE := "res://resources/art/castle/tree-small.glb"
const ROCKS_LARGE_SCENE := "res://resources/art/castle/rocks-large.glb"
const ROCKS_SMALL_SCENE := "res://resources/art/castle/rocks-small.glb"

## --- The horse ---
##
## [b]Scaled by height, not by length, because height is where the lies would
## be.[/b] Quaternius's horse is 6.905 units tall and 9.235 long, which is a real
## horse's proportions; the hit volumes are a 2.7 m capsule with a 0.26 m neck
## capsule over it, which is a stubbier animal. The two cannot both be matched.
## Matching the barrel's girth (scale 0.385) puts the drawn head half a metre
## above [constant Hitboxes.HORSE_NECK_B] - a head you can see and shoot through,
## at exactly the height people aim. Matching the height puts the whole drawn
## animal [i]inside[/i] its volumes and leaves the nose 15 cm short of them,
## which errs toward a round stopping on thin air rather than passing through
## something solid. The second mistake is invisible; the first is the game
## lying.
##
## 0.3085 = [constant Hitboxes.HORSE_NECK_B]'s 2.135 m top divided by the model's
## 6.905. Hooves land at y = 0.006, which is the model's own 0.02 of floor gap.
const HORSE_SCALE := 0.3085
## Turned to face the lane. The model looks down +Z (nose at z = 5.12, tail at
## -4.12); this game's horse faces -Z - [constant Hitboxes.HORSE_NECK_A] is the
## neck, and it is at negative z.
const HORSE_YAW := PI
## Shifted back 3 cm so the drawn animal is centred in the volume rather than
## hanging off its front: drawn z runs -1.58..1.27, the volumes -1.73..1.35.
const HORSE_OFFSET := Vector3(0.0, 0.0, -0.03)
## The surface wearing the hide, and therefore the camo. Surface 1 is the mane,
## the hooves and the eyes, which stay dark whatever is painted on the animal.
const HORSE_HIDE_SURFACE := 0
## Which of the imported animations is a gallop, and how far it carries.
##
## The clip is 0.833 s of one stride. A galloping horse covers about 6 m in a
## stride, so the clip is honest at 7.2 m/s and the rate is scaled linearly off
## that - which is what keeps the hooves from skating at
## [member RiderTuning.base_speed] of 14 m/s, where it runs at 1.94x.
const HORSE_GALLOP := &"Armature|Run"
const HORSE_IDLE := &"Armature|Idle"
const HORSE_STRIDE_SPEED := 7.2

## --- The knight ---
##
## 1.8 m to the crown of a 5.6-unit model. The seat is then found rather than
## authored: [RiderArt] poses the legs and arms and slides the whole figure until
## the head bone sits on [constant Hitboxes.HEAD_CENTRE], so a change to the hit
## volumes moves the rider with it and cannot be forgotten.
const KNIGHT_SCALE := 0.3214
## Surfaces, in the order the import gives them: plate, skin, boots. The plate
## takes the lane's colour, because docs/DESIGN.md makes the body the thing you
## tell a rider apart by and forbids a camo on it.
const KNIGHT_ARMOUR_SURFACE := 0
const KNIGHT_SKIN_SURFACE := 1
const KNIGHT_BOOTS_SURFACE := 2

## --- The heraldry ---
##
## Kenney's long banner is 2.17 m of cloth hanging from its top edge, and
## docs/DESIGN.md wants 2.6 m of it readable at 500 m unscoped. 1.2 gets the
## cloth to 2.6 m; the pole stays the primitive it was, because a banner pole is
## a stick and no model improves on one.
const BANNER_SCALE := 1.2
## Where the cloth's bottom edge sits, in mount-local metres.
##
## [b]The model's origin is its bottom, not its top, and the first build hung it
## from the wrong one.[/b] The cloth runs 2.17 m [i]up[/i] from its own origin,
## so putting that origin where the greybox banner's top edge was left a banner
## floating a clear metre above the pole it belongs to - which a screenshot
## showed in about a second and no amount of reading would have.
const BANNER_FOOT := Vector3(0.0, 1.85, 0.62)

## Let the models load with no window. Only [code]tools/pageant_report.gd[/code] sets
## this: it is the one thing that wants the meshes in a headless process,
## because measuring them is its whole job.
static var allow_headless := false

## Draw the greybox instead of the models (--greybox).
##
## [b]An A/B switch, and the reason M11's frame numbers mean anything.[/b] "The
## art pass costs 2 ms" is a claim about a difference, and a difference needs
## two runs of the same build on the same machine in the same minute. Without
## this the only comparison available is against a number written down before
## the models existed, taken on whatever the GPU was doing that day.
static var greybox := false

## Mesh by scene path, for the dressing's [MultiMeshInstance3D]s.
static var _meshes := {}


## Whether this process draws anything at all.
##
## A dedicated server, and every harness in [code]tests/net/[/code], runs
## [code]--headless[/code]. None of them has a viewer, so none of them needs a
## model - and none of them may pay for one. See the class comment.
static func available() -> bool:
	if greybox:
		return false
	if allow_headless:
		return true
	return DisplayServer.get_name() != "headless"


## A fresh instance of [param path], or null when there is nothing to draw with.
static func instance(path: String) -> Node3D:
	if not available():
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		push_warning("[art] %s would not load" % path)
		return null
	return scene.instantiate() as Node3D


## The one mesh inside [param path], cached, for instancing in a [MultiMesh].
##
## The dressing puts hundreds of fence panels and range pennants down a 700 m
## lane. As separate nodes that is hundreds of draw calls for scenery nobody
## looks at; as a [MultiMesh] it is one apiece. See [ArenaDressing].
static func mesh(path: String) -> Mesh:
	if not available():
		return null
	if _meshes.has(path):
		return _meshes[path]
	var found: Mesh = null
	var root := instance(path)
	if root != null:
		found = _first_mesh(root)
		root.free()
	_meshes[path] = found
	return found


## Take the shine off [param meshes]' own materials and keep their silhouettes.
##
## [b]The packs ship glossy materials and this game has no speculars.[/b] The
## whole look is flat-shaded stylised colour - [method MountView.flat] disables
## specular on every material this project builds, and an imported one that keeps
## its highlight reads as a different game sitting in the middle of this one. The
## materials are shared between every instance of a model, so this is done once
## and reaches all of them.
##
## [param bias] is the LOD bias: under 1.0 the importer's automatic
## simplification is pushed further away, because docs/DESIGN.md's whole art
## direction is a silhouette read at 500 m and a decimated silhouette is the one
## thing M11 must not ship.
static func flatten(meshes: Array[MeshInstance3D], bias: float = 0.6) -> void:
	for mesh: MeshInstance3D in meshes:
		mesh.lod_bias = bias
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null:
				continue
			material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			material.metallic = 0.0
			material.roughness = 0.9


static func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for child in node.get_children():
		var found := _first_mesh(child)
		if found != null:
			return found
	return null


## Every [MeshInstance3D] under [param node], in tree order.
static func meshes_under(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		out.append_array(meshes_under(child))
	return out


static func skeleton_under(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := skeleton_under(child)
		if found != null:
			return found
	return null


static func player_under(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := player_under(child)
		if found != null:
			return found
	return null


## Drop every model held in the cache. For the report tool, which measures the
## same mesh twice over.
static func clear_cache() -> void:
	_meshes.clear()
