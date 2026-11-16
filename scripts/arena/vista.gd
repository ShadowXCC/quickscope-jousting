extends Node3D
class_name Vista
## The world around the lists, drawn (M17): the land, the mountains, the landmarks, the woods and
## the hedges - and the road, when the endless mode asks for one.
##
## [b]It draws a [WorldPlan] and decides nothing.[/b] Where every tree stands, how high every hill
## is and which landmark is the hero are the plan's, so two peers drawing the same pick draw the
## same world, and a headless peer can agree about it without drawing anything. What is decided
## here is only how it looks: the colours of the land, the tiles it is cut into, how a mountain's
## foot melts into the haze, and how much a Low machine leaves out.
##
## [b]The land is faceted, as everything else is[/b] (docs/DESIGN.md, "Generated art"): every
## triangle has one normal and one colour, so a hill reads as planes of light and shade rather
## than as a smooth blur. It is built at run time - a world is rolled per match, and committing
## twelve worlds of terrain would be committing the same height function twelve times.
##
## [b]Cut into patches, finest near the lists.[/b] The field is flat and cut into tiles small
## enough for M18's torch light limit; then a ring of 15 m cells out to 600 m beyond it, a ring of
## 60 m cells out to 3 km, and 400 m cells out to the rim at 12 km. Rings of different cell size
## do not meet vertex for vertex, so every patch hangs a skirt down from each edge: a crack between
## two rings shows a skirt, never the sky. [code]tools/world_check.sh[/code] renders every camera
## in the game against a magenta sky to prove it.
##
## [b]Built in two halves, because a world is rebuilt between matches with the game running.[/b]
## [method compute] is arithmetic on numbers - the plan, every height, every vertex - and runs on a
## worker thread; [method adopt] turns the result into nodes on the main thread, which is the only
## part that has to stop the frame. See [method TournamentGrounds._swap_world].

## How far a camera in this game can see, now that there are mountains to see (M17).
##
## [b]Raised from 1200 m, and depth precision is not the price[/b]: Godot 4 renders with reversed
## Z. The price is what the far plane lets in, which is why the mountains are few, low-poly and
## cast no shadows (docs/DESIGN.md, "Rendering & Deck budget").
const FAR_PLANE := 16000.0

## The field's tiles (M18's torches each light at most eight to a mesh) and its colour cells.
const FIELD_TILE_Z := 150.0
const FIELD_CELL := 8.0
## The rings beyond the field: how far each reaches and how big its cells are. The second ring's
## reach is a square half-width rather than a distance past the field.
const NEAR_REACH := 600.0
const NEAR_CELL := 15.0
const MID_HALF := 3000.0
const MID_CELL := 60.0
const FAR_CELL := 400.0
## How far below its edge a patch hangs its skirt, beyond its own cell size.
const SKIRT_DEPTH := 6.0

## How many slices of bearing the land's trees are batched in, so a camera looking one way does
## not draw the woods behind it.
const SECTORS := 8
## The near wood's runs, as the dressing's were (M13).
const WOOD_SEEN_M := 340.0
const WOOD_FADE_M := 70.0

## The road's colour: trodden earth, under the scenery's ceiling like everything else.
const ROAD := Color(0.42, 0.38, 0.31)
## The lane and the road under snow (M18): a trodden track of churned snow and mud, so the lists
## still read as a place horses ride (decided at planning).
const TRODDEN := Color(0.60, 0.58, 0.56)
const LAND_SHADER := preload("res://shaders/land.gdshader")

## Mountains carry their own haze rather than the gameplay fog, which would erase anything past
## 2 km (docs/DESIGN.md, "The world"): this is how thick it is, and how far up a mountain's foot
## melts into the rim it stands on.
const HAZE_DENSITY := 0.00012
const FOOT_FADE := 420.0
const HAZE_SHADER := preload("res://shaders/haze.gdshader")

var plan: WorldPlan
## Whether this machine draws the thinner world (the Low preset, decided at Start M17).
var thin := false
## How long [method compute] and [method adopt] took, in milliseconds, for the raise budget.
var compute_ms := 0.0
var adopt_ms := 0.0


## The arithmetic half of a world: everything [method adopt] needs, and nothing that is a node.
class Built extends RefCounted:
	var plan: WorldPlan
	## [code][name, arrays][/code] per land patch.
	var land: Array = []
	## The road's arrays, or empty.
	var road: Array = []
	var millis := 0.0
	var triangles := 0


## Whether this machine draws a world at all. A headless peer draws none, and nor does
## [code]--greybox[/code], which is the arm every perf claim is measured against.
static func available() -> bool:
	return ArtLibrary.available()


## A world, built and in the tree, all at once. For tools and checks, and for the first world of a
## session, which nobody is watching yet.
static func raise(parent: Node3D, pick: WorldPick, layout: ArenaLayout, with_road := false,
		p_thin := false) -> Vista:
	if not available():
		return null
	var built := compute(pick, layout, LandscapeParams.for_pick(pick), with_road or pick.road)
	var vista := Vista.new()
	vista.name = "Vista"
	vista.thin = p_thin
	parent.add_child(vista)
	vista.adopt(built)
	return vista


## The thread-safe half: the plan and every vertex of the land. Loads nothing, so it can run on a
## worker; the landscape's numbers are handed in, already loaded.
static func compute(pick: WorldPick, layout: ArenaLayout, params: LandscapeParams,
		with_road := false) -> Built:
	var started := Time.get_ticks_usec()
	var built := Built.new()
	built.plan = WorldPlan.of(pick, layout, with_road, params)
	var p := built.plan
	var f := p.field_half
	# The field: flat, in tiles across the lane and down it.
	var cols := [-f.x, -(layout.lane_width + 8.0), layout.lane_width + 8.0, f.x]
	var rows := maxi(1, ceili(f.y * 2.0 / FIELD_TILE_Z))
	for c in 3:
		for r in rows:
			var z0 := -f.y + f.y * 2.0 * float(r) / float(rows)
			var z1 := -f.y + f.y * 2.0 * float(r + 1) / float(rows)
			built.land.append(["Field%d_%d" % [c, r],
				_patch(p, cols[c], z0, cols[c + 1], z1, FIELD_CELL, false, built)])
	# The rings.
	var near := Vector2(f.x + NEAR_REACH, f.y + NEAR_REACH)
	_ring(built, "Near", f, near, NEAR_CELL)
	_ring(built, "Mid", near, Vector2(MID_HALF, MID_HALF), MID_CELL)
	_ring(built, "Far", Vector2(MID_HALF, MID_HALF), Vector2(WorldPlan.LAND_REACH,
		WorldPlan.LAND_REACH), FAR_CELL)
	if with_road and p.road.size() > 1:
		built.road = _road_arrays(p.road)
	built.millis = float(Time.get_ticks_usec() - started) / 1000.0
	return built


## The main-thread half: meshes and nodes from a [Built]. Replaces whatever was here before.
func adopt(built: Built) -> void:
	var started := Time.get_ticks_usec()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	plan = built.plan
	compute_ms = built.millis
	var land := Node3D.new()
	land.name = "Land"
	add_child(land)
	var material := _land_material()
	for pair: Array in built.land:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, pair[1] as Array, [], {}, LAND_FORMAT)
		mesh.surface_set_material(0, material)
		var node := MeshInstance3D.new()
		node.name = pair[0] as String
		node.mesh = mesh
		# The hills cast nothing: two shadow splits over 180 m are for grounding a horse
		# (docs/DESIGN.md, "Decided at M11"), and a hill a kilometre off would only cost a pass.
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		land.add_child(node)
	if not built.road.is_empty():
		var road := ArrayMesh.new()
		road.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, built.road, [], {}, LAND_FORMAT)
		road.surface_set_material(0, material)
		var node := MeshInstance3D.new()
		node.name = "Road"
		node.mesh = road
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	_place_props()
	adopt_ms = float(Time.get_ticks_usec() - started) / 1000.0


## The haze over the mountains: the horizon's colour, which [Daylight] sets.
func set_haze(colour: Color) -> void:
	for material: ShaderMaterial in _haze_materials:
		material.set_shader_parameter(&"haze_colour", colour)
	_haze = colour


var _haze := Color(0.66, 0.70, 0.76)
var _haze_materials: Array[ShaderMaterial] = []


# --- The land ------------------------------------------------------------------

## The eight patches of one ring between two rectangles.
static func _ring(built: Built, label: String, inner: Vector2, outer: Vector2, cell: float) -> void:
	var p := built.plan
	var rects := [
		["W", -outer.x, -inner.y, -inner.x, inner.y], ["E", inner.x, -inner.y, outer.x, inner.y],
		["S", -inner.x, -outer.y, inner.x, -inner.y], ["N", -inner.x, inner.y, inner.x, outer.y],
		["SW", -outer.x, -outer.y, -inner.x, -inner.y], ["SE", inner.x, -outer.y, outer.x, -inner.y],
		["NW", -outer.x, inner.y, -inner.x, outer.y], ["NE", inner.x, inner.y, outer.x, outer.y],
	]
	for r: Array in rects:
		built.land.append(["%s%s" % [label, r[0]],
			_patch(p, r[1] as float, r[2] as float, r[3] as float, r[4] as float, cell, true, built)])


## One rectangle of land as flat-shaded triangles, with a skirt down each edge when asked.
##
## [b]Wound so the face is seen from above[/b] - (x0,z0), (x1,z0), (x1,z1) - and given the normal
## of the side that is drawn, which is the convention [code]tools/gen_art.gd[/code]'s Forge was
## corrected to at M17.
static func _patch(p: WorldPlan, x0: float, z0: float, x1: float, z1: float, cell: float,
		skirts: bool, built: Built) -> Array:
	var nx := maxi(1, ceili((x1 - x0) / cell - 0.001))
	var nz := maxi(1, ceili((z1 - z0) / cell - 0.001))
	var dx := (x1 - x0) / float(nx)
	var dz := (z1 - z0) / float(nz)
	var heights := PackedFloat32Array()
	heights.resize((nx + 1) * (nz + 1))
	for j in nz + 1:
		var z := z0 + dz * float(j)
		for i in nx + 1:
			heights[j * (nx + 1) + i] = p.height_at(x0 + dx * float(i), z)
	var tris := nx * nz * 2 + (2 * (nx + nz) * 2 if skirts else 0)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colours := PackedColorArray()
	var winter := PackedByteArray()
	verts.resize(tris * 3)
	norms.resize(tris * 3)
	colours.resize(tris * 3)
	winter.resize(tris * 3 * 4)
	var at := [0]
	var salt := int(absf(x0) * 7.0 + absf(z0) * 13.0)
	for j in nz:
		for i in nx:
			var a := Vector3(x0 + dx * i, heights[j * (nx + 1) + i], z0 + dz * j)
			var b := Vector3(x0 + dx * (i + 1), heights[j * (nx + 1) + i + 1], z0 + dz * j)
			var c := Vector3(x0 + dx * (i + 1), heights[(j + 1) * (nx + 1) + i + 1], z0 + dz * (j + 1))
			var d := Vector3(x0 + dx * i, heights[(j + 1) * (nx + 1) + i], z0 + dz * (j + 1))
			# Enough to read as facets, not so much that the flat field reads as a quilt from above.
			var jitter := 0.975 + 0.05 * float(WorldPlan._hash2(i + salt, j, 7) % 1000) / 999.0
			# Alternating diagonals, so the facets do not all lean one way.
			if (i + j) % 2 == 0:
				_winter(winter, at, _winter_colour(p, a, b, c, jitter))
				_tri(verts, norms, colours, at, a, b, c, _land_colour(p, a, b, c, jitter))
				_winter(winter, at, _winter_colour(p, a, c, d, jitter * 0.985))
				_tri(verts, norms, colours, at, a, c, d, _land_colour(p, a, c, d, jitter * 0.985))
			else:
				_winter(winter, at, _winter_colour(p, a, b, d, jitter))
				_tri(verts, norms, colours, at, a, b, d, _land_colour(p, a, b, d, jitter))
				_winter(winter, at, _winter_colour(p, b, c, d, jitter * 0.985))
				_tri(verts, norms, colours, at, b, c, d, _land_colour(p, b, c, d, jitter * 0.985))
	if skirts:
		var drop := cell * 0.75 + SKIRT_DEPTH
		var shade := p.params.earth.darkened(0.25)
		var shade_winter := p.params.winter_earth.darkened(0.25)
		# -z edge, +z edge, -x edge, +x edge: each quad wound to face out of the patch, in the order
		# a Forge box winds the same face.
		for i in nx:
			var q0 := Vector3(x0 + dx * i, heights[i], z0)
			var q1 := Vector3(x0 + dx * (i + 1), heights[i + 1], z0)
			_winter_quad(winter, at, shade_winter)
			_quad(verts, norms, colours, at, q0 - Vector3(0, drop, 0), q1 - Vector3(0, drop, 0), q1, q0, shade)
			var r0 := Vector3(x0 + dx * (i + 1), heights[nz * (nx + 1) + i + 1], z1)
			var r1 := Vector3(x0 + dx * i, heights[nz * (nx + 1) + i], z1)
			_winter_quad(winter, at, shade_winter)
			_quad(verts, norms, colours, at, r0 - Vector3(0, drop, 0), r1 - Vector3(0, drop, 0), r1, r0, shade)
		for j in nz:
			var s0 := Vector3(x0, heights[(j + 1) * (nx + 1)], z0 + dz * (j + 1))
			var s1 := Vector3(x0, heights[j * (nx + 1)], z0 + dz * j)
			_winter_quad(winter, at, shade_winter)
			_quad(verts, norms, colours, at, s0 - Vector3(0, drop, 0), s1 - Vector3(0, drop, 0), s1, s0, shade)
			var t0 := Vector3(x1, heights[j * (nx + 1) + nx], z0 + dz * j)
			var t1 := Vector3(x1, heights[(j + 1) * (nx + 1) + nx], z0 + dz * (j + 1))
			_winter_quad(winter, at, shade_winter)
			_quad(verts, norms, colours, at, t0 - Vector3(0, drop, 0), t1 - Vector3(0, drop, 0), t1, t0, shade)
	built.triangles += tris
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_CUSTOM0] = winter
	return arrays


## The format flag for a land surface: its winter colour rides in CUSTOM0 as four bytes a vertex.
const LAND_FORMAT := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT


## Write [param colour] as the winter colour of the triangle about to be written at [param at].
## Called before [method _tri], which moves [param at] on.
static func _winter(winter: PackedByteArray, at: Array, colour: Color) -> void:
	var k: int = at[0] * 4
	var r := clampi(roundi(colour.r * 255.0), 0, 255)
	var g := clampi(roundi(colour.g * 255.0), 0, 255)
	var b := clampi(roundi(colour.b * 255.0), 0, 255)
	for m in 3:
		winter[k + m * 4] = r
		winter[k + m * 4 + 1] = g
		winter[k + m * 4 + 2] = b
		winter[k + m * 4 + 3] = 255


## The same for both triangles of a quad.
static func _winter_quad(winter: PackedByteArray, at: Array, colour: Color) -> void:
	_winter(winter, at, colour)
	_winter(winter, [int(at[0]) + 3], colour)


## What one facet of land is under snow (M18): the landscape's winter turf, lifting toward its far
## colour with distance as the summer one does, rock showing on the steep faces, and the lane a
## trodden track down the lists. The same jitter as [method _land_colour], so snow is faceted too.
static func _winter_colour(p: WorldPlan, a: Vector3, b: Vector3, c: Vector3, jitter: float) -> Color:
	var centre := (a + b + c) / 3.0
	var out := p.outside_field(centre.x, centre.z)
	var params := p.params
	var colour := params.winter_turf.lerp(params.winter_far, smoothstep(150.0, 1500.0, out))
	var n := (c - a).cross(b - a).normalized()
	colour = colour.lerp(params.winter_earth, smoothstep(0.18, 0.40, 1.0 - n.y))
	if p.layout != null and absf(centre.x) <= p.layout.lane_width \
			and absf(centre.z) <= p.layout.lane_length * 0.5 + 30.0:
		colour = TRODDEN
	return Color(colour.r * jitter, colour.g * jitter, colour.b * jitter)


static func _tri(verts: PackedVector3Array, norms: PackedVector3Array, colours: PackedColorArray,
		at: Array, a: Vector3, b: Vector3, c: Vector3, colour: Color) -> void:
	var n := (c - a).cross(b - a)
	n = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP
	var k: int = at[0]
	verts[k] = a
	verts[k + 1] = b
	verts[k + 2] = c
	for m in 3:
		norms[k + m] = n
		colours[k + m] = colour
	at[0] = k + 3


static func _quad(verts: PackedVector3Array, norms: PackedVector3Array, colours: PackedColorArray,
		at: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, colour: Color) -> void:
	_tri(verts, norms, colours, at, a, b, c, colour)
	_tri(verts, norms, colours, at, a, c, d, colour)


## What colour one facet of land is: the turf near the lists, lifting toward the hills' colour
## with distance, earth where it is steep, the patchwork where there is farmland, and a little
## jitter so a flat field still reads as facets rather than as paint.
static func _land_colour(p: WorldPlan, a: Vector3, b: Vector3, c: Vector3, jitter: float) -> Color:
	var centre := (a + b + c) / 3.0
	var out := p.outside_field(centre.x, centre.z)
	var params := p.params
	var colour := params.turf.lerp(params.turf_far, smoothstep(150.0, 1500.0, out))
	var field := p.farm_field_at(centre.x, centre.z)
	if field >= 0:
		colour = colour.lerp(params.field_tints[field], 0.8)
	var n := (c - a).cross(b - a).normalized()
	colour = colour.lerp(params.earth, smoothstep(0.10, 0.32, 1.0 - n.y))
	return Color(colour.r * jitter, colour.g * jitter, colour.b * jitter)


static func _road_arrays(points: PackedVector3Array) -> Array:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colours := PackedColorArray()
	var segments := points.size() - 1
	var winter := PackedByteArray()
	verts.resize(segments * 6)
	norms.resize(segments * 6)
	colours.resize(segments * 6)
	winter.resize(segments * 6 * 4)
	var at := [0]
	var w := WorldPlan.ROAD_HALF_WIDTH
	for i in segments:
		var p0 := points[i] + Vector3(0.0, 0.06, 0.0)
		var p1 := points[i + 1] + Vector3(0.0, 0.06, 0.0)
		# The road runs toward +z, so x - w is its left edge: (x0,z0), (x1,z0), (x1,z1), (x0,z1).
		_winter_quad(winter, at, TRODDEN)
		_quad(verts, norms, colours, at, p0 - Vector3(w, 0, 0), p0 + Vector3(w, 0, 0),
			p1 + Vector3(w, 0, 0), p1 - Vector3(w, 0, 0), ROAD)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_CUSTOM0] = winter
	return arrays


## The land's material (M18): its colour and its winter colour per facet, under the world's snow
## and wet. See shaders/land.gdshader, which also brings the sRGB vertex colours to linear - Godot
## reads a vertex colour as linear unless told, which drew the first land half again too bright.
static func _land_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = LAND_SHADER
	return m


# --- What stands on it -----------------------------------------------------------

## Every placement, batched into [MultiMesh]es: the near wood in its runs down the lane, the land's
## trees by slice of bearing, the landmarks and the mountains by kind.
func _place_props() -> void:
	var batches := {}
	var index := 0
	var season := plan.pick.season if plan.pick != null else &""
	for p: WorldPlan.Placement in plan.placements:
		index += 1
		if thin and _thinned(p, index):
			continue
		# The Long Road's autumn and spring turn the broadleaf trees (M21).
		var crown: StringName = DressingSpec.foliage_for(season, p.transform.origin) \
			if DressingSpec.BROADLEAF.has(p.part) else &""
		var key: String
		match p.group:
			WorldPlan.WOOD:
				key = "Wood%d_%s" % [p.chunk, p.part]
			WorldPlan.TREELINE, WorldPlan.SCATTER, WorldPlan.BELT, WorldPlan.HEDGE:
				var bearing := atan2(p.transform.origin.x, p.transform.origin.z)
				var slice := posmod(int(floor((bearing + PI) / TAU * SECTORS)), SECTORS)
				key = "Land%d_%s" % [slice, p.part]
			_:
				key = "%s_%s" % [String(p.group).capitalize(), p.part]
		if crown != &"":
			key += "_" + String(crown)
		if not batches.has(key):
			batches[key] = [p.part, p.group, [], crown]
		((batches[key] as Array)[2] as Array).append(p.transform)
	var keys := batches.keys()
	keys.sort()
	for key: String in keys:
		var batch: Array = batches[key]
		var part := batch[0] as StringName
		var group := batch[1] as StringName
		var crown := batch[3] as StringName
		var mesh := _mountain_mesh(part) if group == WorldPlan.MOUNTAIN \
			else (ArtLibrary.prop_in(part, crown) if crown != &"" else ArtLibrary.prop(part))
		if mesh == null:
			continue
		var node := _batch(key, mesh, batch[2] as Array)
		if group == WorldPlan.WOOD:
			node.visibility_range_end = WOOD_SEEN_M
			node.visibility_range_end_margin = WOOD_FADE_M
			node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## What a Low machine leaves out (decided at Start M17): half of the land's trees, and the small
## buildings of the far landmarks. The terrain, the mountains, the hero and the near wood stay.
static func _thinned(p: WorldPlan.Placement, index: int) -> bool:
	match p.group:
		WorldPlan.TREELINE, WorldPlan.SCATTER, WorldPlan.BELT:
			return index % 2 == 0
		WorldPlan.HEDGE:
			return p.part != DressingSpec.HEDGE and index % 2 == 0
		WorldPlan.FAR:
			return p.part == DressingSpec.COTTAGE or p.part == DressingSpec.BARN
	return false


func _batch(label: String, mesh: Mesh, poses: Array) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = poses.size()
	for i in poses.size():
		multi.set_instance_transform(i, poses[i] as Transform3D)
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = multi
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


## A mountain in this landscape's rock and snow, under its own haze rather than the gameplay fog.
##
## A copy of the generated mesh with its two surfaces given haze materials: the colours are the
## landscape's, so the shared mesh [ArtLibrary] hands out cannot carry them.
func _mountain_mesh(part: StringName) -> Mesh:
	var base := ArtLibrary.prop(part)
	if base == null:
		return null
	var mesh := base.duplicate() as ArrayMesh
	var colours := [plan.params.rock, plan.params.snow]
	for surface in mesh.get_surface_count():
		var m := ShaderMaterial.new()
		m.shader = HAZE_SHADER
		m.set_shader_parameter(&"albedo", colours[mini(surface, 1)])
		m.set_shader_parameter(&"haze_colour", _haze)
		m.set_shader_parameter(&"haze_density", HAZE_DENSITY)
		m.set_shader_parameter(&"foot_fade", FOOT_FADE)
		mesh.surface_set_material(surface, m)
		_haze_materials.append(m)
	return mesh


## How many placements this vista drew, by [WorldPlan] group, for the checks.
func drawn() -> Dictionary:
	var out := {}
	for child in get_children():
		var multi := child as MultiMeshInstance3D
		if multi == null:
			continue
		out[multi.name] = multi.multimesh.instance_count
	return out
