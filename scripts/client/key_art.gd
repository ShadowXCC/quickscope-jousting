extends RefCounted
class_name KeyArt
## The key to the capital (M22, decided at Start M22: the Shelf trophy for each grade ridden to the
## capital, in the grade's metal): iron, bronze, silver, gold. One mesh from tools/gen_art.gd,
## coloured here, as the cups are.

const PATH := "res://resources/art/generated/road/key.tres"
const METALS := {
	&"pilgrim": [Color(0.40, 0.40, 0.42), 0.6, 0.55],
	&"drover": [Color(0.62, 0.42, 0.22), 0.75, 0.4],
	&"knight": [Color(0.78, 0.80, 0.82), 0.85, 0.28],
	&"king": [Color(0.80, 0.63, 0.28), 0.9, 0.28],
}

static var _mesh: ArrayMesh = null


static func mesh() -> ArrayMesh:
	if _mesh == null and ResourceLoader.exists(PATH):
		_mesh = load(PATH) as ArrayMesh
	return _mesh


static func material_for(grade: StringName, won := true) -> StandardMaterial3D:
	var spec: Array = METALS.get(grade, METALS[&"king"])
	var m := StandardMaterial3D.new()
	m.albedo_color = spec[0] as Color if won else CupArt.UNWON
	m.metallic = float(spec[1]) if won else 0.0
	m.roughness = float(spec[2]) if won else 1.0
	return m


## A key on [param node], in [param grade]'s metal. [param shine] lights it a little from within, for
## the ceremony, as the cup's is.
static func dress(node: MeshInstance3D, grade: StringName, won := true, shine := false) -> void:
	node.mesh = mesh()
	if node.mesh == null:
		return
	var body := material_for(grade, won)
	var accent := material_for(grade, won)
	accent.albedo_color = accent.albedo_color.darkened(0.35)
	if shine:
		for m: StandardMaterial3D in [body, accent]:
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 0.45
	node.set_surface_override_material(0, body)
	if node.mesh.get_surface_count() > 1:
		node.set_surface_override_material(1, accent)
