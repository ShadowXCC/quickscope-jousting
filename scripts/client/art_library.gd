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
## [b]Nothing in the build is downloaded (M13).[/b] The horse and the rider are
## built from this repository's own numbers by [code]tools/gen_art.gd[/code] and
## loaded from [constant GENERATED_DIR] (see [method part]); the ground - trees,
## rocks, fencing, the lists, the towers, the pennants, the banner and the
## pavilions - is built by the same run and loaded from
## [constant DRESSING_DIR] (see [method prop]). The three CC0 packs M11 vendored
## are gone from the repository, not merely unloaded, and ATTRIBUTION.md records
## that rather than crediting them.
##
## [b]Which is why there is no longer a way to load a scene here.[/b] M11 and M12
## both had an [code]instance()[/code] and a [code]mesh()[/code] that reached into
## a [PackedScene] and pulled a model out of it, plus helpers for finding the
## [Skeleton3D] and [AnimationPlayer] inside somebody else's rig. Every one of
## those existed to cope with a file this project did not write. A generated part
## is a [Mesh] on disk at a known path, so loading one is [method load] and
## nothing else.
##
## The rifle and the plate are built in this repo from numbers ([KitArt]) and
## stay that way: they are the two objects whose geometry the shot path reads -
## the muzzle is where a tracer starts and the plate is what stops a round - and
## at a few hundred triangles of boxes and tubes there is nothing for a baked
## mesh to buy them.

## Where [code]tools/gen_art.gd[/code] writes the combatants, and the ground.
const GENERATED_DIR := "res://resources/art/generated/figures"
const DRESSING_DIR := "res://resources/art/generated/dressing"

## --- The figures, at 1:1 ---
##
## [b]These two are 1.0 now, and the fact that they are is the milestone.[/b]
## M11 fitted downloaded models by scaling them: 0.3085 was
## [constant Hitboxes.HORSE_NECK_B]'s 2.135 m top divided by a model that
## happened to be 6.905 units tall, and 0.3214 was 1.8 m over a 5.6-unit knight.
## Both numbers were arithmetic about somebody else's export, and the whole art
## pass was spent trimming those proportions back to constants this repo already
## held - turning the horse to face the lane, shifting it 3 cm to centre it in
## its own volume, then overriding the neck bone every frame because the drawn
## head stood 26 cm clear of anything solid.
##
## [code]tools/gen_art.gd[/code] authors in [Hitboxes]' own metres, so there is
## nothing left to scale. They are kept rather than deleted because
## [code]tools/pageant_report.gd[/code] prints them, and a run whose scales read
## 1.0000 is the one-line proof that no fitting is happening any more.
const HORSE_SCALE := 1.0
const KNIGHT_SCALE := 1.0

## Let the models load with no window. Only [code]tools/pageant_report.gd[/code] sets
## this: it is the one thing that wants the meshes in a headless process,
## because measuring them is its whole job.
const SCENERY_SHADER := preload("res://shaders/scenery.gdshader")

static var allow_headless := false

## Draw the greybox instead of the models (--greybox).
##
## [b]An A/B switch, and the reason M11's frame numbers mean anything.[/b] "The
## art pass costs 2 ms" is a claim about a difference, and a difference needs
## two runs of the same build on the same machine in the same minute. Without
## this the only comparison available is against a number written down before
## the models existed, taken on whatever the GPU was doing that day.
static var greybox := false

## Generated part name -> its baked [Mesh]. See [method part] and [method prop].
static var _parts := {}
static var _props := {}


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


## One baked prop of the ground, by its name in [DressingSpec], coloured.
##
## [b]Coloured here, on the shared mesh, and that is forced by the
## [MultiMesh].[/b] Every repeated thing in the dressing is one - hundreds of
## fence panels down a 700 m lane are one draw call rather than hundreds (see
## [ArenaDressing]) - and a [MultiMeshInstance3D] has no per-surface override to
## hang a colour on, only one [member GeometryInstance3D.material_override] for
## the whole batch. A prop with a body and an accent therefore needs its colours
## on the [Mesh] itself. That happens once, on the first load, for every instance
## of it in the arena.
##
## [b]The meshes carry no materials on disk, which is the same deal the figures
## have.[/b] A material inside a saved mesh is a sub-resource, and a
## sub-resource is a random [code]scene_unique_id[/code] nothing can pin - which
## is what made the binary format unreproducible in the first place. So the
## colours live in [constant DressingSpec.PALETTE], where a test can read them
## and hold them under a saturation ceiling, and are applied on the way out of
## here.
##
## The pennant and the banner are deliberately left bare: their colour is the
## colour of a lane, which only the node hanging them knows.
static func prop(name: StringName) -> Mesh:
	if not available():
		return null
	if _props.has(name):
		return _props[name]
	var path := "%s/%s.tres" % [DRESSING_DIR, name]
	var found := load(path) as ArrayMesh
	if found == null:
		push_warning("[art] generated prop %s would not load" % path)
	elif DressingSpec.PALETTE.has(name):
		var palette := DressingSpec.palette_of(name)
		for surface in found.get_surface_count():
			found.surface_set_material(surface,
				scenery(palette[mini(surface, 1)] as Color, DressingSpec.sway_of(name)))
	_props[name] = found
	return found


## Prop [param name] with its crown in [constant DressingSpec.FOLIAGE]'s [param variant] (M21): the
## same shared mesh with the second surface recoloured, kept once per crown.
static func prop_in(name: StringName, variant: StringName) -> Mesh:
	var base := prop(name)
	if base == null or not DressingSpec.FOLIAGE.has(variant):
		return base
	var key := StringName("%s@%s" % [name, variant])
	if _props.has(key):
		return _props[key]
	var copy := base.duplicate() as ArrayMesh
	if copy != null and copy.get_surface_count() > 1:
		copy.surface_set_material(1, scenery(DressingSpec.FOLIAGE[variant] as Color,
			DressingSpec.sway_of(name)))
	_props[key] = copy
	return copy


## A prop's colour under the weather (M18): snow on its tops, wet, and - for the trees and the
## hedges - the wind. See shaders/scenery.gdshader. It draws exactly what [method MountView.flat]
## did in fair weather at no wind, which is every match before M18.
static func scenery(colour: Color, sway := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SCENERY_SHADER
	m.set_shader_parameter(&"albedo", colour)
	m.set_shader_parameter(&"sway", sway)
	return m


## The colour a [method scenery] material was made in, for the checks that read a prop's paint.
static func colour_of_material(material: Material) -> Color:
	if material is ShaderMaterial:
		var c: Variant = (material as ShaderMaterial).get_shader_parameter(&"albedo")
		return c as Color if c is Color else Color(-1, -1, -1)
	if material is StandardMaterial3D:
		return (material as StandardMaterial3D).albedo_color
	return Color(-1, -1, -1)


## One baked part of a generated figure, by its name in [FigureSpec].
##
## [b]Shared between every instance that draws it, which is the point of
## baking.[/b] A thigh is one mesh standing at four hips on every horse in the
## arena, and a splitscreen pair draws all of it twice. Loading it once and
## handing the same [Mesh] to each [MeshInstance3D] means the vertex data is
## uploaded once; the gait lives in the node transforms above it, which cost
## nothing to differ.
##
## Returns null on a machine with no window, exactly as [method instance] does,
## and for the same reason: a headless peer draws nothing, so it loads nothing,
## and the net harnesses keep the timings they were verified at.
static func part(name: StringName) -> Mesh:
	if not available():
		return null
	if _parts.has(name):
		return _parts[name]
	var path := "%s/%s.tres" % [GENERATED_DIR, name]
	var found := load(path) as Mesh
	if found == null:
		push_warning("[art] generated part %s would not load" % path)
	_parts[name] = found
	return found


## Hold [param meshes] off the simplifier, and take the shine off any material
## they brought with them.
##
## [b]What is left of this is the LOD bias, and it is the half that mattered
## anyway.[/b] Under 1.0 the automatic simplification is pushed further away,
## because docs/DESIGN.md's whole art direction is a silhouette read at 400-500 m
## and a decimated silhouette is the one thing the art pass must not ship.
##
## The specular loop is now a no-op and is kept deliberately. It existed because
## the CC0 packs shipped glossy materials into a game with no speculars anywhere,
## and a generated part carries no material at all - its colours are applied by
## the assembly ([method FigureSpec.dress_fixed], [method MountArt.paint]) from
## [method MountView.flat], which disables specular itself. Removing the loop
## would be removing the guard rather than the cause: this is the one place every
## drawn mesh in the build passes through.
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


## Every [MeshInstance3D] under [param node], in tree order.
static func meshes_under(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		out.append_array(meshes_under(child))
	return out


## Drop every model held in the cache. For the report tool, which measures the
## same mesh twice over.
static func clear_cache() -> void:
	_parts.clear()
	_props.clear()
