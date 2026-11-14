extends Node3D
class_name Daylight
## The light and the air (M17): one sun, the generated sky, the ambient light and the fog.
##
## [b]Moved out of [method ArenaBuilder._build_lighting][/b] (docs/DESIGN.md, "The architecture"),
## which keeps its old procedural sky for [code]--greybox[/code] - the arm every perf claim is
## measured against, so it has to stay what it was.
##
## [b]Noon only, for now.[/b] M17 builds the world and M18 lights it: dawn, dusk and night are stops
## on a continuous clock that this class will evaluate at any hour. [method apply] already takes a
## [WorldPick] and reads its hour, so M18 changes what the hour does and not who asks for it.
##
## [b]The sky no longer drowns in the fog.[/b] Godot fogs the background sky in full by default
## ([member Environment.fog_sky_affect] is 1), which is why the old sky read as flat grey whatever
## colour it was given. The generated sky draws its own horizon haze instead, in the same colour
## as the fog, so fogged ground and open sky meet without a seam.

const SKY_SHADER := preload("res://shaders/sky.gdshader")

## Noon's sky, which is M13's sky kept: a little more colour than the ground, and still under
## [constant DressingSpec.SKY_CEILING]. Held there by tests/client/dressing_palette_test.gd.
const NOON_TOP := Color(0.36, 0.47, 0.64)
const NOON_HORIZON := Color(0.72, 0.74, 0.70)
## Below the horizon: the haze, a shade darker. Any ray that escapes the land meets this.
const NOON_BELOW := Color(0.66, 0.68, 0.66)
## The light the shade is filled with, from the sky rather than from the sun.
const NOON_AMBIENT := Color(0.64, 0.68, 0.74)
const NOON_AMBIENT_ENERGY := 0.55
## How far the mountains' haze leans from the horizon toward the sky's blue.
const HAZE_BLUE := 0.22
## The gameplay fog. Unchanged since M1: it is the depth cue the 500 m read is judged in.
const FOG_DENSITY := 0.0012

var sun: DirectionalLight3D
var environment: Environment
var sky_material: ShaderMaterial
var pick: WorldPick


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


## Light the world for [param p_pick]. Noon in Clear in M17, whatever was rolled; M18 reads the
## hour and the weather.
func apply(p_pick: WorldPick) -> void:
	pick = p_pick
	sky_material.set_shader_parameter(&"top_colour", NOON_TOP)
	sky_material.set_shader_parameter(&"horizon_colour", NOON_HORIZON)
	sky_material.set_shader_parameter(&"below_colour", NOON_BELOW)
	environment.ambient_light_color = NOON_AMBIENT
	environment.ambient_light_energy = NOON_AMBIENT_ENERGY
	environment.fog_light_color = NOON_HORIZON


## The colour the mountains' haze fades to: the horizon, leaning a little toward the sky.
func haze() -> Color:
	return NOON_HORIZON.lerp(NOON_TOP, HAZE_BLUE)


## Every colour the sky and the air are drawn in, for the palette test.
static func colours() -> Dictionary:
	return {"noon_top": NOON_TOP, "noon_horizon": NOON_HORIZON, "noon_below": NOON_BELOW,
		"noon_ambient": NOON_AMBIENT, "noon_haze": NOON_HORIZON.lerp(NOON_TOP, HAZE_BLUE)}
