extends RefCounted
class_name CrownArt
## The Grand Crown (M27, settled at Start M27: the Grand Tourney's trophy, a crown rather than a cup,
## on a shelf row of its own). One mesh from tools/gen_art.gd, coloured here, as the cups are: old
## gold, with muted garnet stones and cushion - lane colour stays the only saturated thing on screen.

const PATH := "res://resources/art/generated/tourney/crown.tres"
const GOLD := [Color(0.78, 0.61, 0.28), 0.9, 0.26]
const VELVET := [Color(0.34, 0.17, 0.16), 0.0, 0.85]

static var _mesh: ArrayMesh = null


static func mesh() -> ArrayMesh:
	if _mesh == null and ResourceLoader.exists(PATH):
		_mesh = load(PATH) as ArrayMesh
	return _mesh


static func _material(spec: Array, won: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = spec[0] as Color if won else CupArt.UNWON
	m.metallic = float(spec[1]) if won else 0.0
	m.roughness = float(spec[2]) if won else 1.0
	return m


## The crown on [param node]; a dark outline until won. [param shine] lights it from within, for the
## ceremony, as the cup's is.
static func dress(node: MeshInstance3D, won := true, shine := false) -> void:
	node.mesh = mesh()
	if node.mesh == null:
		return
	var body := _material(GOLD, won)
	var accent := _material(VELVET, won)
	if shine:
		for m: StandardMaterial3D in [body, accent]:
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 0.45
	node.set_surface_override_material(0, body)
	if node.mesh.get_surface_count() > 1:
		node.set_surface_override_material(1, accent)
