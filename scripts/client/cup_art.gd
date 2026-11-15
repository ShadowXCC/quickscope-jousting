extends RefCounted
class_name CupArt
## The cups (M20, decided at Start M20: grade is the metal, size is the shape): a cup for a 4, two
## handles for an 8, a lid for a 16, and a tall crowned cup for a 32, in wood, pewter, silver or
## gold. Four meshes from tools/gen_art.gd, coloured here, as the dressing is.

const METALS := {
	&"fair": [Color(0.46, 0.33, 0.21), 0.0, 0.75],
	&"county": [Color(0.56, 0.57, 0.58), 0.55, 0.45],
	&"royal": [Color(0.78, 0.80, 0.82), 0.85, 0.28],
	&"kings": [Color(0.76, 0.60, 0.29), 0.85, 0.30],
}
## A cup not yet won: a dark outline on the shelf.
const UNWON := Color(0.09, 0.08, 0.07)

static var _meshes := {}


static func mesh_for(size: int, _grade: StringName = &"") -> ArrayMesh:
	if _meshes.has(size):
		return _meshes[size]
	var path := "res://resources/art/generated/tourney/cup_%d.tres" % size
	var mesh: ArrayMesh = load(path) as ArrayMesh if ResourceLoader.exists(path) else null
	_meshes[size] = mesh
	return mesh


## The metal for [param grade]'s cup.
static func material_for(grade: StringName, won := true) -> StandardMaterial3D:
	var spec: Array = METALS.get(grade, METALS[&"county"])
	var m := StandardMaterial3D.new()
	m.albedo_color = spec[0] as Color if won else UNWON
	m.metallic = float(spec[1]) if won else 0.0
	m.roughness = float(spec[2]) if won else 1.0
	return m


## A cup's band and crown: the same metal, darker.
static func accent_for(grade: StringName, won := true) -> StandardMaterial3D:
	var m := material_for(grade, won)
	m.albedo_color = m.albedo_color.darkened(0.35)
	return m


## A cup on [param node], dressed in its grade's metal. [param shine] lights it a little from within,
## for the ceremony: a final rides at night, and an unlit cup under the torches is a dark shape.
static func dress(node: MeshInstance3D, size: int, grade: StringName, won := true, shine := false) -> void:
	node.mesh = mesh_for(size, grade)
	if node.mesh == null:
		return
	var body := material_for(grade, won)
	var band := accent_for(grade, won)
	if shine:
		for m: StandardMaterial3D in [body, band]:
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 0.45
	node.set_surface_override_material(0, body)
	if node.mesh.get_surface_count() > 1:
		node.set_surface_override_material(1, band)
