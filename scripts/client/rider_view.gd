extends Node3D
class_name RiderView
## The visible half of a rider. Greybox primitives for now; M11 swaps the meshes
## without touching anything else.
##
## Kept out of [code]sim/[/code] on purpose - this is the only place a rider's
## materials are touched - and kept separate from [CameraRig] because it applies
## to every rider, local and remote alike. netfox's [TickInterpolator] has
## already smoothed the parent transform by the time this is seen, so there is
## no per-frame work here at all beyond what the engine does.
##
## The banner is not decoration. At the 14 degree scoped FOV a rider at 500 m is
## about 20 px tall and all but invisible unscoped, so docs/DESIGN.md gives each
## rider a tall heraldic banner authored to stay readable without the scope. It
## doubles as the team colour.

## Lane colours. Distinct in hue and in value, so they survive both the Mobile
## renderer's flat shading and a colour-blind viewer.
const LANE_COLOURS := {
	RailsPath.LANE_A: Color(0.78, 0.22, 0.24),
	RailsPath.LANE_B: Color(0.20, 0.38, 0.76),
}

@onready var _banner: MeshInstance3D = $Banner
@onready var _horse: MeshInstance3D = $Horse
@onready var _body: MeshInstance3D = $Body


func _ready() -> void:
	var rider := get_parent() as Rider
	var colour: Color = LANE_COLOURS.get(rider.lane if rider != null else RailsPath.LANE_A, Color.WHITE)
	_banner.material_override = _flat(colour)
	# The horse and rider stay grey: the silhouette is what has to read at
	# range, and colouring the whole rider would fight that.
	_horse.material_override = _flat(Color(0.34, 0.33, 0.31))
	_body.material_override = _flat(colour.darkened(0.45))


func _flat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m
