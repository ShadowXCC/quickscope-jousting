extends CanvasLayer
class_name ScopeController
## The scope, as the player sees it: the overlay, the reticle, the spread cone
## and the hit marker.
##
## Everything here is one [ColorRect] running shaders/scope_overlay.gdshader -
## no second viewport, no render target, no screen copy. [CameraRig] owns the
## zoom and the sway; this draws the picture over it and tells the player the two
## things they cannot otherwise see: how wide their cone is right now, and
## whether the last round connected.
##
## [b]The cone ring is not a debug aid.[/b] docs/DESIGN.md makes the accuracy
## curve the centre of the game - wide at the hip, perfect through the snap
## window, sway-governed after it. A player who cannot see the cone close has to
## be told about the snap window; a player who can see it learns the timing by
## watching, which is how the reference games taught it too.

const OVERLAY_SHADER := preload("res://shaders/scope_overlay.gdshader")

## How long a hit marker stays up, in seconds.
@export var hit_flash_time := 0.35

var rig: CameraRig
var rider: Rider

var _rect: ColorRect
var _material: ShaderMaterial
var _flash := 0.0


func _ready() -> void:
	# Above the world, below anything M4's HUD will add.
	layer = 1
	_material = ShaderMaterial.new()
	_material.shader = OVERLAY_SHADER

	_rect = ColorRect.new()
	_rect.name = "Overlay"
	_rect.material = _material
	_rect.color = Color.WHITE
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)

	# Drawn after the camera has settled for the frame, so the cone radius is
	# computed against the field of view actually in use.
	process_priority = 150


func setup(p_rider: Rider, p_rig: CameraRig) -> void:
	rider = p_rider
	rig = p_rig


## A shot connected. Called with the authoritative answer, not the prediction:
## a hit marker is a promise, and promising on a prediction is how a game comes
## to feel like it is lying about hits.
func flash_hit() -> void:
	_flash = 1.0


func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta / maxf(0.001, hit_flash_time))
	_material.set_shader_parameter(&"hit_flash", _flash)

	var size := _rect.size
	_material.set_shader_parameter(&"aspect", size.x / maxf(1.0, size.y))

	if rider == null or not is_instance_valid(rider) or rig == null:
		_material.set_shader_parameter(&"blend", 0.0)
		_material.set_shader_parameter(&"cone_radius", 0.0)
		return

	_material.set_shader_parameter(&"blend", rig.scope_blend())
	_material.set_shader_parameter(&"cone_radius",
		_cone_radius(rider.rifle.cone_deg(rider.scope_time), rig.camera().fov))


## The spread cone as a radius in fractions of screen height.
##
## A ray [param cone_degrees] off the axis lands at its tangent, and the visible
## half-height is the tangent of half the field of view - so the ring has to be
## recomputed as the scope zooms in, or it would appear to shrink while the cone
## stayed the same.
func _cone_radius(cone_degrees: float, fov_degrees: float) -> float:
	if cone_degrees <= 0.0 or fov_degrees <= 0.0:
		return 0.0
	var half_fov := tan(deg_to_rad(fov_degrees) * 0.5)
	if half_fov <= 0.0:
		return 0.0
	# Clamped a little outside the screen: a 6 degree cone in a 14 degree scope
	# genuinely does not fit, and a ring pinned to the rim says that honestly.
	return minf(0.5 * tan(deg_to_rad(cone_degrees)) / half_fov, 0.62)
