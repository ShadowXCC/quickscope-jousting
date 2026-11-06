extends Node3D
class_name RiderView
## The visible half of a rider. Greybox primitives for now; M11 swaps the meshes
## without touching anything else.
##
## Kept out of [code]sim/[/code] on purpose - this is the only place a rider's
## materials are touched - and kept separate from [CameraRig] because it applies
## to every rider, local and remote alike.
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
@onready var _pole: MeshInstance3D = $BannerPole
@onready var _horse: MeshInstance3D = $Horse
@onready var _body: MeshInstance3D = $Body
@onready var _mount: Node3D = $RifleMount

var _rider: Rider


func _ready() -> void:
	_rider = get_parent() as Rider
	var colour: Color = LANE_COLOURS.get(_rider.lane if _rider != null else RailsPath.LANE_A, Color.WHITE)
	_banner.material_override = _flat(colour)
	# The horse and rider stay grey: the silhouette is what has to read at
	# range, and colouring the whole rider would fight that.
	_horse.material_override = _flat(Color(0.34, 0.33, 0.31))
	_body.material_override = _flat(colour.darkened(0.45))
	var gunmetal := _flat(Color(0.14, 0.14, 0.16))
	for part: MeshInstance3D in [$RifleMount/Barrel, $RifleMount/Scope]:
		part.material_override = gunmetal

	# After netfox's TickInterpolator, which runs at the default priority: the
	# rifle hangs off the rider's displayed transform, so it has to be placed
	# once that transform is the one for this frame.
	process_priority = 100


## Point the rifle where the rider is actually aiming.
##
## [b]The mount's basis is set globally, not locally.[/b] The rider rolls when it
## leans, and a mount inheriting that roll would swing the barrel off the line
## the shot travels on - [method Rifle.direction_of] deliberately leaves lean out
## of the direction, because rolling about the way you are looking does not
## change the way you are looking. Lean still moves the muzzle, because the
## mount's [i]position[/i] is carried by the rider's transform, which is exactly
## the asymmetry the sim implements: leaning changes where you shoot from, not
## where you shoot.
func _process(_delta: float) -> void:
	if _rider == null or _rider.rails == null:
		return
	var heading := _rider.heading
	var sight: Vector3 = _rider.rifle_tuning.sight_offset
	_mount.global_position = _rider.global_transform * sight
	_mount.global_basis = Basis.from_euler(Vector3(_rider.aim_pitch, heading + _rider.aim_yaw, 0.0))


## Stop drawing the parts of this rider that a camera at its sight stands
## inside: the torso and the banner.
##
## [b]Only ever for the rider the camera is following, and only while scoping
## in.[/b] The scope-in sweeps the camera from the third-person orbit to the
## sight over [member RifleTuning.scope_in_ms], and it arrives standing in the
## rider's own chest: the sight sits a few centimetres outside a 0.32 m capsule,
## so from anywhere near fully scoped the torso fills the view. This went
## unnoticed until M4's killcam froze a frame in the middle of that sweep - a
## quickscope fires inside the snap window, 180-280 ms, which is exactly there.
##
## The horse and its neck are never hidden: docs/DESIGN.md has the horse block
## shots, so a rider has to be able to see its own neck in the way of a low one.
## Nor is any of this ever done to the opponent - its banner is the unscoped
## spotting aid the long passes are read by.
func set_own_parts_hidden(hidden: bool) -> void:
	if _banner == null or _pole == null or _body == null:
		return
	_banner.visible = not hidden
	_pole.visible = not hidden
	_body.visible = not hidden


func _flat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m
