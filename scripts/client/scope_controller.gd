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
## Whether this is a stacked couch half (M29): the glass grows, because it is a
## fraction of the view's height and a stacked half is half as tall.
var stacked := false
## The glass's radius as a fraction of the view's height, alone and stacked.
const GLASS := 0.42
const GLASS_STACKED := 0.62

## For asking whether the rifle can fire, which dims the crosshair (M29).
var sim: MatchSim
## The player's crosshair (M29): the Crosshair page's choices. Null draws the default.
var settings: GameSettings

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
	# The weather on the glass (M18): drops in the rain, flakes in the snow, scaled by the
	# Weather effects setting and gone with it Off.
	var atm := Weather.current
	var fall := atm.precipitation * SettingsApply.weather_scale() if atm != null else 0.0
	_material.set_shader_parameter(&"drops", clampf(fall, 0.0, 1.0))
	_material.set_shader_parameter(&"flakes", 1.0 if atm != null and atm.snowing else 0.0)

	_material.set_shader_parameter(&"view_fade", rig.fade() if rig != null else 0.0)
	_apply_crosshair()
	if rider == null or not is_instance_valid(rider) or rig == null or not rig.is_eye():
		_material.set_shader_parameter(&"blend", 0.0)
		_material.set_shader_parameter(&"cone_radius", 0.0)
		_material.set_shader_parameter(&"xhair_lines", 0.0)
		_material.set_shader_parameter(&"xhair_dot", 0.0)
		return

	# [b]The crosshair is the middle of the screen (M29).[/b] The view is the
	# rider's eye at every blend, so the shot line is the centre whether the
	# rifle is at the hip or shouldered. Until M29 the riding view was an orbit
	# and the hip mark hung where the line crossed the screen, some 26 degrees
	# off the middle.
	_material.set_shader_parameter(&"centre", Vector2(0.5, 0.5))
	_material.set_shader_parameter(&"blend", rig.scope_blend())
	# [b]No ring and no gap for a rider that is not holding the rifle.[/b] The
	# ring is how wrong the next shot might be, and a second has no next shot -
	# what it is looking through is a spyglass, and what it aims with is a dot.
	# Drawn anyway it would be showing its primary's cone, because the rifle
	# belongs to the mount. Found when M6 first rendered a second's view; see
	# RiderView._apply_layers for the other half of it.
	var tick := NetworkTime.tick if rig.clock_tick < 0 else rig.clock_tick
	var armed := rider.holds_rifle_at(tick)
	_material.set_shader_parameter(&"scope_radius", GLASS_STACKED if stacked else GLASS)
	var radius := _error_radius(rider, rig.vertical_fov()) if armed else 0.0
	_material.set_shader_parameter(&"cone_radius", radius)
	var dynamic := settings == null or settings.crosshair_dynamic
	_material.set_shader_parameter(&"xhair_open", radius if armed and dynamic else 0.0)
	_material.set_shader_parameter(&"xhair_lines", 1.0 if armed else 0.0)
	_material.set_shader_parameter(&"xhair_dot",
		1.0 if not armed or (settings != null and settings.crosshair_dot) else 0.0)
	# Dimmed while the rifle cannot fire: the bolt cycling, the chamber empty, or
	# the round not armed. The HUD's UNSCOPE / BOLT / EMPTY still says which.
	var live := armed and (sim == null or rig.clock_tick >= 0 or sim.can_fire(rider, tick))
	_material.set_shader_parameter(&"xhair_dim", 0.0 if live or not armed else 1.0)


## The player's crosshair, onto the shader (M29). Sizes are thousandths of the
## view's height.
func _apply_crosshair() -> void:
	var s := settings if settings != null else _DEFAULTS
	_material.set_shader_parameter(&"xhair_colour", s.crosshair_rgb())
	_material.set_shader_parameter(&"xhair_length", float(s.crosshair_length) * 0.001)
	_material.set_shader_parameter(&"xhair_thickness", float(s.crosshair_thickness) * 0.001)
	_material.set_shader_parameter(&"xhair_gap", float(s.crosshair_gap) * 0.001)
	_material.set_shader_parameter(&"xhair_outline", 1.0 if s.crosshair_outline else 0.0)


static var _DEFAULTS := GameSettings.new()


## How far off the next shot may be, as a ring radius.
##
## [b]Cone and sway share the ring, and the ring vanishing is the snap window.[/b]
## They are different mechanisms - one scatters the shot, the other drifts the
## aim - but to a player they are one quantity: how wrong this shot might be. So
## the ring is wide at the hip, closes as the rifle comes up, disappears for the
## window, and comes back as sway ramps in.
##
## That last part was missing, and the first playtest said so: with the ring
## only ever showing the cone it vanished when the window [i]opened[/i] and
## never returned, so there was no way to see the window close. Firing on time
## and firing 200 ms late looked identical. Half of "the window feels generous"
## was the window being invisible.
func _error_radius(rider: Rider, fov_degrees: float) -> float:
	var rifle := rider.rifle
	# The same product the shot line and the camera use, so a wounded rider's
	# ring tells the truth about the wider sway rather than flattering it.
	var sway_degrees := rifle.total_sway_scale(rider.scope_time, rider.speed, rider.tuning,
		NetworkTime.tick, rider.wounds(), rider.graze_tick, rider.mods,
		rider.separation_at(NetworkTime.tick)) * rifle.tuning.sway_amp_deg
	return _ring_radius(maxf(rifle.cone_deg(rider.scope_time, rider.mods), sway_degrees), fov_degrees)


## A half-angle as a radius in fractions of screen height.
##
## A ray [param cone_degrees] off the axis lands at its tangent, and the visible
## half-height is the tangent of half the field of view - so the ring has to be
## recomputed as the scope zooms in, or it would appear to shrink while the cone
## stayed the same.
func _ring_radius(cone_degrees: float, fov_degrees: float) -> float:
	if cone_degrees <= 0.0 or fov_degrees <= 0.0:
		return 0.0
	var half_fov := tan(deg_to_rad(fov_degrees) * 0.5)
	if half_fov <= 0.0:
		return 0.0
	# Floored just outside the centre pip. Full sway is a fifth of a degree, which
	# at the scoped field of view is a true-scale ring of about a dozen pixels -
	# inside the pip used to aim with, and so invisible. Below the floor the ring
	# stops being a measurement and becomes a presence indicator: what the player
	# needs there is "you are no longer perfect", not the number.
	#
	# Clamped at the other end a little outside the screen: a 6 degree cone in a
	# 14 degree scope genuinely does not fit, and a ring pinned to the rim says so
	# honestly.
	return clampf(0.5 * tan(deg_to_rad(cone_degrees)) / half_fov, 0.02, 0.62)
