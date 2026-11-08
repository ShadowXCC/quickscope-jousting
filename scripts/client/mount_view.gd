extends Node3D
class_name MountView
## The visible half of a horse: the animal, and the team's heraldry.
##
## Kept out of [code]sim/[/code] on purpose - this and [RiderView] are the only
## places a material is touched - and split from [RiderView] in M5 for the same
## reason the simulation split: two riders share one horse and one banner, and
## one set of meshes should not be drawn twice.
##
## The banner is not decoration. At the 14 degree scoped FOV a rider at 500 m is
## about 20 px tall and all but invisible unscoped, so docs/DESIGN.md gives each
## team a tall heraldic banner authored to stay readable without the scope. It
## doubles as the team colour, which is why it lives on the mount: in 2v2 the
## pair are one team and fly one standard.

## Lane colours. Distinct in hue and in value, so they survive both the Mobile
## renderer's flat shading and a colour-blind viewer.
const LANE_COLOURS := {
	RailsPath.LANE_A: Color(0.78, 0.22, 0.24),
	RailsPath.LANE_B: Color(0.20, 0.38, 0.76),
}

@onready var _banner: MeshInstance3D = $Banner
@onready var _pole: MeshInstance3D = $BannerPole
@onready var _horse: MeshInstance3D = $Horse
@onready var _neck: MeshInstance3D = $Neck

var _mount: Mount


func _ready() -> void:
	_mount = get_parent() as Mount
	_banner.material_override = flat(colour_of(_mount.lane if _mount != null else RailsPath.LANE_A))
	# The horse stays grey: the silhouette is what has to read at range, and
	# colouring the whole animal would fight that.
	var hide := flat(Color(0.34, 0.33, 0.31))
	_horse.material_override = hide
	_neck.material_override = hide


static func colour_of(lane: int) -> Color:
	return LANE_COLOURS.get(lane, Color.WHITE)


## Stop drawing the banner, for the rider the camera is following.
##
## The horse and its neck are never hidden: docs/DESIGN.md has the horse block
## shots, so a rider has to be able to see its own neck in the way of a low one.
## Nor is any of this ever done to the opponent - its banner is the unscoped
## spotting aid the long passes are read by.
func set_banner_hidden(hidden: bool) -> void:
	if _banner == null or _pole == null:
		return
	_banner.visible = not hidden
	_pole.visible = not hidden


static func flat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m
