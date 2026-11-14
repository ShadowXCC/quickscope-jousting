extends Node3D
class_name Daylight
## The light and the air (M17, lit by the clock at M18): one sun or moon, the generated sky, the
## ambient light and the fog.
##
## [b]Moved out of [method ArenaBuilder._build_lighting][/b] (docs/DESIGN.md, "The architecture"),
## which keeps its old procedural sky for [code]--greybox[/code] - the arm every perf claim is
## measured against, so it has to stay what it was.
##
## [b]It draws an [Atmosphere] and decides nothing.[/b] What an hour in a weather looks like is
## arithmetic under [code]scripts/world/[/code], so the palette test and the endless mode can ask
## it without a window; this only puts the numbers on a light, a sky and an environment. One
## [DirectionalLight3D] is the sun by day and the moon by night, always across the lane.
##
## [b]The sky no longer drowns in the fog.[/b] Godot fogs the background sky in full by default
## ([member Environment.fog_sky_affect] is 1), which is why the old sky read as flat grey whatever
## colour it was given. The generated sky draws its own horizon haze instead, in the same colour
## as the fog, so fogged ground and open sky meet without a seam.
##
## [b]Lightning lights the field from here[/b] ([method flash]): the ambient fills, the sky
## whitens, and a second light falls from the bolt's side of the sky. [Weather] decides when from
## the shared schedule; this only draws how bright.

const SKY_SHADER := preload("res://shaders/sky.gdshader")

## Noon's sky, kept where M17 put it for anything that still asks here. See [Atmosphere].
const NOON_TOP := Atmosphere.NOON_TOP
const NOON_HORIZON := Atmosphere.NOON_HORIZON
const NOON_BELOW := Atmosphere.NOON_BELOW
const NOON_AMBIENT := Atmosphere.NOON_AMBIENT
const NOON_AMBIENT_ENERGY := Atmosphere.NOON_AMBIENT_ENERGY
const HAZE_BLUE := Atmosphere.HAZE_BLUE
## The gameplay fog at its base. Unchanged since M1: it is the depth cue the 500 m read is judged
## in, and weather thickens it only as far as [constant Atmosphere.FOG_CAP].
const FOG_DENSITY := Atmosphere.FOG_BASE

## What a lightning flash adds at its peak: to the ambient energy, and as the flash light's energy.
const FLASH_AMBIENT := 1.4
const FLASH_LIGHT := 1.6
const FLASH_COLOUR := Color(0.86, 0.90, 1.0)

var sun: DirectionalLight3D
## The light a flash throws, from the bolt's side of the sky. Off between flashes.
var flash_light: DirectionalLight3D
var environment: Environment
var sky_material: ShaderMaterial
var pick: WorldPick
## What is drawn now.
var atmosphere: Atmosphere
var _flash := 0.0


static func raise(parent: Node3D, p_pick: WorldPick = null) -> Daylight:
	var daylight := Daylight.new()
	daylight.name = "Daylight"
	parent.add_child(daylight)
	daylight._build()
	daylight.apply(p_pick if p_pick != null else WorldPick.default_pick())
	return daylight


func _build() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	# The noon sun M1 placed, and its shadows as M11 budgeted them: see ArenaBuilder's notes.
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(38.0), 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = SettingsApply.shadows()
	sun.directional_shadow_mode = SettingsApply.shadow_mode()
	sun.directional_shadow_max_distance = 180.0
	sun.directional_shadow_fade_start = 0.8
	add_child(sun)

	flash_light = DirectionalLight3D.new()
	flash_light.name = "Flash"
	flash_light.light_color = FLASH_COLOUR
	flash_light.shadow_enabled = false
	flash_light.visible = false
	# The flash lights the field and not the sky shader, which whitens on its own uniform: a second
	# LIGHT1 would draw a second sun disc wherever it pointed.
	flash_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(flash_light)

	sky_material = ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = sky_material
	# Nothing reads the radiance (see the shader's header), so it is kept as small as it goes.
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.fog_enabled = true
	environment.fog_density = FOG_DENSITY
	environment.fog_sky_affect = 0.0

	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = environment
	add_child(world)


## Light the world for [param p_pick]: its hour, in its weather.
func apply(p_pick: WorldPick) -> void:
	pick = p_pick
	draw(Atmosphere.of(p_pick))


## Put [param atm] on the light, the sky and the air. Called once per world, and every frame of a
## transition (the endless seam; see [method Weather.transition_to]).
func draw(atm: Atmosphere) -> void:
	atmosphere = atm
	sun.rotation = Vector3(deg_to_rad(atm.pitch), deg_to_rad(atm.yaw), 0.0)
	sun.light_color = atm.light
	sun.light_energy = atm.energy
	# Nothing to cast a shadow with at the bottom of a twilight, so the pass is not paid for.
	sun.visible = atm.energy > 0.01
	sky_material.set_shader_parameter(&"top_colour", atm.top)
	sky_material.set_shader_parameter(&"horizon_colour", atm.horizon)
	sky_material.set_shader_parameter(&"below_colour", atm.below)
	sky_material.set_shader_parameter(&"sun_strength", atm.sun_disc)
	sky_material.set_shader_parameter(&"sun_size", lerpf(0.8, 1.2, _lowness(atm)))
	sky_material.set_shader_parameter(&"sun_glow", lerpf(0.22, 0.5, _lowness(atm)))
	sky_material.set_shader_parameter(&"sun_colour", atm.light.lerp(Color(1.0, 0.96, 0.88), 0.4))
	sky_material.set_shader_parameter(&"moon_strength", atm.moon_disc)
	if atm.moon > 0.5:
		sky_material.set_shader_parameter(&"moon_direction", atm.toward_light())
	sky_material.set_shader_parameter(&"star_strength", atm.stars)
	sky_material.set_shader_parameter(&"cloud_cover", atm.cloud_cover)
	sky_material.set_shader_parameter(&"cloud_colour", atm.cloud_colour)
	sky_material.set_shader_parameter(&"cloud_shade", atm.cloud_shade)
	environment.fog_light_color = atm.horizon
	environment.fog_density = atm.fog_density
	_lit()


## A lightning flash at [param amount] (0 to 1), thrown from [param toward] - the direction of the
## bolt from the lists. Zero puts the light out.
func flash(amount: float, toward := Vector3(0.3, 0.8, 0.5)) -> void:
	amount = clampf(amount, 0.0, 1.0)
	if is_equal_approx(amount, _flash) and amount <= 0.0:
		return
	_flash = amount
	flash_light.visible = amount > 0.001
	if flash_light.visible:
		flash_light.light_energy = amount * FLASH_LIGHT
		var up := toward.normalized()
		if absf(up.y) > 0.99:
			up = Vector3(0.3, 0.9, 0.3).normalized()
		flash_light.basis = Basis.looking_at(-up, Vector3.UP)
	sky_material.set_shader_parameter(&"flash", amount)
	_lit()


## How bright the lightning is lighting the field now, 0 to 1.
func flash_amount() -> float:
	return _flash


## The ambient light, which a flash adds to.
func _lit() -> void:
	if atmosphere == null:
		return
	environment.ambient_light_color = atmosphere.ambient.lerp(FLASH_COLOUR, _flash * 0.5)
	environment.ambient_light_energy = atmosphere.ambient_energy + _flash * FLASH_AMBIENT


## 0 with the sun high, 1 with it on the horizon: a low sun is a larger, softer disc.
static func _lowness(atm: Atmosphere) -> float:
	return 1.0 - smoothstep(8.0, 40.0, -atm.pitch)


## The colour the mountains' haze fades to: the horizon, leaning a little toward the sky.
func haze() -> Color:
	return atmosphere.haze() if atmosphere != null else NOON_HORIZON.lerp(NOON_TOP, HAZE_BLUE)


## Every colour the sky and the air are drawn in at noon in clear weather, for the palette test.
## Every other hour and weather is read from [Atmosphere] directly.
static func colours() -> Dictionary:
	return {"noon_top": NOON_TOP, "noon_horizon": NOON_HORIZON, "noon_below": NOON_BELOW,
		"noon_ambient": NOON_AMBIENT, "noon_haze": NOON_HORIZON.lerp(NOON_TOP, HAZE_BLUE)}
