extends Node3D
class_name Weather
## What the weather and the hour do to the world (M18), beyond the light [Daylight] draws: rain or
## snow around each view, lightning on the shared schedule, the torches down both rails, puddles,
## and the four numbers every prop's shader reads (snow, wet, wind, glow).
##
## [b]Look and sound only[/b] (decided at planning). Nothing here is read by the simulation, and no
## bullet, horse or hit reads the weather. What it promises instead is that a rider still reads at
## the 500 m opening pass in every hour and weather, which [code]tools/weather_check.sh[/code]
## measures.
##
## [b]Per view where a view sees it differently[/b] (docs/DESIGN.md, "Rendering & Deck budget"):
## the rain is a box of particles following each camera, on a render layer only that camera draws,
## so a splitscreen pair does not see each other's rain hanging in the air - and pays for it twice,
## which is why Reduced halves it. Scoped, the rain in the air goes and drops land on the glass
## instead ([ScopeController]): rain magnified five times in front of a 500 m shot is a curtain.
##
## [b]Lightning is a function of a seed and a tick[/b] ([Lightning]), read through
## [member tick_source] - the match's tick, or a killcam's - so every peer and every replay sees the
## same flash. Thunder plays only on the live tick, through [signal struck], from where the bolt
## landed: [SoundField] delays it by the distance, as it delays a rifle.
##
## [b]The torches are a pool of shadows over a line of lights[/b] (docs/DESIGN.md, "Rendering &
## Deck budget"). Every torch is an unshadowed light that flickers; the [constant SHADOW_POOL]
## nearest any camera also throw shadows, when the Torch shadows setting is on. The field is cut
## into tiles short enough that no tile is lit by more than eight of them, the Mobile renderer's
## limit (see [Vista]), and the torches' reach stops short of the lists, which are one mesh the
## whole length of the lane.

## A thunderclap's worth of lightning landed, for the sound. [param at] is where.
signal struck(strike: Lightning.Strike, at: Vector3)

## The atmosphere in force, for the things that draw weather on their own: the scope's drops, a
## horse's breath and spray, a round's splash. Null when no world is drawn.
static var current: Atmosphere = null
## Bumped whenever [member current] changes, so those things can tell cheaply.
static var version := 0

## Render layers for each view's rain: bit [constant VIEW_BIT] + slot. Every camera draws its own
## and none of the others' (see [method CameraRig.weather_mask]).
const VIEW_BIT := 10
const VIEWS := 4
const VIEW_LAYERS := 0xF << VIEW_BIT

## Particles a view at full weather effects, heaviest fall.
const RAIN_COUNT := 4200
const SNOW_COUNT := 2600

## The torches.
const SHADOW_POOL := 4
const TORCH_RANGE := 12.0
const TORCH_ENERGY := 2.2
## Light, not scenery: the palette's ceilings are for what is lit, and this is what lights it.
## Its effect on the read is measured by tools/weather_check.sh instead.
const TORCH_LIGHT := Color(1.0, 0.78, 0.54)
const FLAME := Color(1.0, 0.62, 0.30)
const FLAME_SHADER := preload("res://shaders/flame.gdshader")
const PUDDLE_SHADER := preload("res://shaders/puddle.gdshader")

## A struck tree burns, then smoulders; how long for, in seconds.
const BURN_SECONDS := 45.0
const SMOULDER_SECONDS := 240.0
const PUDDLES := 90

var atmosphere: Atmosphere
var pick: WorldPick
var plan: WorldPlan
var daylight: Daylight
## The mountains' haze follows the horizon through a transition.
var vista: Vista
var layout: ArenaLayout
## The tick lightning is read at: the match's own, or a killcam's. Null reads a local clock, which
## is what the menus' still and the shot tools have.
var tick_source := Callable()
## Whether [member tick_source] is live, which is when thunder plays. A killcam replays the flash
## and not the sound: the clap has already been heard once.
var live_source := Callable()
var rate := 60
## The tick the lightning was last drawn at, for the checks.
var drawn_tick := -1

var _views: Array[Dictionary] = []
var _torches: Array[Dictionary] = []
var _torch_root: Node3D
var _puddles: MultiMeshInstance3D
var _puddle_material: ShaderMaterial
var _bolt: MeshInstance3D
var _bolt_index := -1
var _targets: Array[Dictionary] = []
var _fires := {}
var _heard_tick := -1
var _local_tick := 0.0
var _pool_clock := 0.0
var _fire_clock := 0.0
var _transition_from: Atmosphere = null
var _transition_to: Atmosphere = null
var _transition_at := 0.0
var _transition_span := 0.0
var _effects := -1.0


static func raise(parent: Node3D, p_daylight: Daylight, p_layout: ArenaLayout) -> Weather:
	var weather := Weather.new()
	weather.name = "Weather"
	weather.daylight = p_daylight
	weather.layout = p_layout
	parent.add_child(weather)
	return weather


func _ready() -> void:
	rate = maxi(1, int(ProjectSettings.get_setting("netfox/time/tickrate", 60)))
	_torch_root = Node3D.new()
	_torch_root.name = "Torches"
	add_child(_torch_root)
	_build_torches()
	_bolt = MeshInstance3D.new()
	_bolt.name = "Bolt"
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.material_override = _bolt_material()
	_bolt.visible = false
	add_child(_bolt)


func _exit_tree() -> void:
	if current == atmosphere:
		current = null
		version += 1
		_globals(null)


## Draw [param p_pick] over [param p_plan]: the world [WorldSwap] just put up.
func apply(p_pick: WorldPick, p_plan: WorldPlan) -> void:
	pick = p_pick
	plan = p_plan
	_transition_to = null
	_targets = _strike_targets()
	_clear_fires()
	_heard_tick = -1
	_build_puddles()
	_draw(Atmosphere.of(p_pick))


## Ease the weather and the hour to [param target] over [param seconds] (the endless seam: a storm
## rolling in between stages, or the day rolling on). A match never calls this.
func transition_to(target: WorldPick, seconds: float) -> void:
	_transition_from = atmosphere if atmosphere != null else Atmosphere.of(pick)
	_transition_to = Atmosphere.of(target)
	_transition_at = 0.0
	_transition_span = maxf(0.001, seconds)
	pick = target


## Whether a transition is still easing.
func transitioning() -> bool:
	return _transition_to != null


## Give view [param slot] its rain: [param camera] returns the camera it is drawn from (whichever
## that is this frame - a killcam borrows the window), [param scoped] how far its scope is up.
func watch(slot: int, camera: Callable, scoped := Callable()) -> void:
	slot = clampi(slot, 0, VIEWS - 1)
	for view: Dictionary in _views:
		if int(view.slot) == slot:
			view.camera = camera
			view.scoped = scoped
			return
	var rain := _rain()
	var snow := _snow()
	for node: GPUParticles3D in [rain, snow]:
		node.layers = 1 << (VIEW_BIT + slot)
		add_child(node)
	_views.append({"slot": slot, "camera": camera, "scoped": scoped, "rain": rain, "snow": snow})
	_fall()


## The cameras watching, this frame.
func cameras() -> Array[Camera3D]:
	var out: Array[Camera3D] = []
	for view: Dictionary in _views:
		var camera: Camera3D = (view.camera as Callable).call() if (view.camera as Callable).is_valid() else null
		if camera != null and is_instance_valid(camera):
			out.append(camera)
	return out


func _draw(atm: Atmosphere) -> void:
	atmosphere = atm
	current = atm
	version += 1
	if daylight != null:
		daylight.draw(atm)
	if vista != null:
		vista.set_haze(atm.haze())
	_globals(atm)
	_fall()
	_light_torches()
	if _puddles != null:
		_puddles.visible = atm.wet > 0.05
		_puddle_material.set_shader_parameter(&"sky", atm.horizon)
		_puddle_material.set_shader_parameter(&"wet", atm.wet)
		_puddle_material.set_shader_parameter(&"raining", atm.precipitation if not atm.snowing else 0.0)


## The four numbers every prop, the land and the cloth read (project.godot's shader globals).
func _globals(atm: Atmosphere) -> void:
	var scale := SettingsApply.weather_scale()
	RenderingServer.global_shader_parameter_set(&"qsj_snow", atm.snow if atm != null else 0.0)
	RenderingServer.global_shader_parameter_set(&"qsj_wet", atm.wet if atm != null else 0.0)
	RenderingServer.global_shader_parameter_set(&"qsj_wind", atm.wind * scale if atm != null else 0.0)
	RenderingServer.global_shader_parameter_set(&"qsj_glow", atm.glow if atm != null else 0.0)
	var white := plan.params.winter_turf.lightened(0.05) if plan != null else Color(0.88, 0.89, 0.91)
	RenderingServer.global_shader_parameter_set(&"qsj_snow_colour", white)
	_effects = scale


func _process(delta: float) -> void:
	if atmosphere == null:
		return
	if _transition_to != null:
		_transition_at = minf(1.0, _transition_at + delta / _transition_span)
		_draw(Atmosphere.blend(_transition_from, _transition_to, _transition_at))
		if _transition_at >= 1.0:
			_transition_to = null
	elif not is_equal_approx(_effects, SettingsApply.weather_scale()):
		_draw(atmosphere)
	_local_tick += delta * float(rate)
	_follow(delta)
	_lightning()
	_flicker(delta)
	_pool_clock -= delta
	if _pool_clock <= 0.0:
		_pool_clock = 0.25
		_pool()
	_fire_clock -= delta
	if _fire_clock <= 0.0:
		_fire_clock = 0.5
		_burn()


## The tick lightning is read at.
func tick() -> int:
	if tick_source.is_valid():
		return int(tick_source.call())
	return floori(_local_tick)


func _live() -> bool:
	return live_source.call() if live_source.is_valid() else true


# --- Rain and snow -------------------------------------------------------------

func _rain() -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.name = "Rain"
	node.amount = RAIN_COUNT
	node.lifetime = 1.1
	node.preprocess = 1.1
	node.visibility_aabb = AABB(Vector3(-30.0, -30.0, -30.0), Vector3(60.0, 50.0, 60.0))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(20.0, 4.0, 20.0)
	m.direction = Vector3(0.0, -1.0, 0.0)
	m.spread = 3.0
	m.initial_velocity_min = 15.0
	m.initial_velocity_max = 19.0
	m.gravity = Vector3(0.0, -9.8, 0.0)
	m.particle_flag_align_y = true
	node.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2(0.016, 0.62)
	var look := StandardMaterial3D.new()
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.albedo_color = Color(0.74, 0.78, 0.86, 0.34)
	look.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	look.billboard_keep_scale = true
	look.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	look.distance_fade_min_distance = 0.6
	look.distance_fade_max_distance = 3.0
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = look
	node.draw_pass_1 = quad
	node.emitting = false
	node.visible = false
	return node


func _snow() -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.name = "Snow"
	node.amount = SNOW_COUNT
	node.lifetime = 7.0
	node.preprocess = 7.0
	node.visibility_aabb = AABB(Vector3(-30.0, -30.0, -30.0), Vector3(60.0, 50.0, 60.0))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(22.0, 5.0, 22.0)
	m.direction = Vector3(0.0, -1.0, 0.0)
	m.spread = 25.0
	m.initial_velocity_min = 0.8
	m.initial_velocity_max = 1.6
	m.gravity = Vector3(0.0, -0.9, 0.0)
	m.damping_min = 0.4
	m.damping_max = 0.8
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 1.2
	m.turbulence_noise_scale = 6.0
	m.turbulence_influence_min = 0.04
	m.turbulence_influence_max = 0.12
	m.scale_min = 0.6
	m.scale_max = 1.3
	node.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	var look := StandardMaterial3D.new()
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.albedo_color = Color(0.95, 0.96, 0.98, 0.9)
	look.albedo_texture = _soft_dot()
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	look.distance_fade_min_distance = 0.4
	look.distance_fade_max_distance = 1.6
	quad.material = look
	node.draw_pass_1 = quad
	node.emitting = false
	node.visible = false
	return node


## A round, soft-edged dot, generated rather than drawn: a flake, an ember, a puff.
static func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	g.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 32
	t.height = 32
	return t


## Start, stop and size every view's fall for the atmosphere and the setting.
func _fall() -> void:
	if atmosphere == null:
		return
	var scale := SettingsApply.weather_scale()
	var amount := clampf(atmosphere.precipitation * scale, 0.0, 1.0)
	var wind := atmosphere.wind
	for view: Dictionary in _views:
		var rain := view.rain as GPUParticles3D
		var snow := view.snow as GPUParticles3D
		var raining := amount > 0.01 and not atmosphere.snowing
		var snowing := amount > 0.01 and atmosphere.snowing
		rain.amount_ratio = amount
		snow.amount_ratio = amount
		if rain.emitting != raining:
			rain.emitting = raining
		if snow.emitting != snowing:
			snow.emitting = snowing
		rain.visible = raining
		snow.visible = snowing
		(rain.process_material as ParticleProcessMaterial).direction = \
			Vector3(wind * 0.35, -1.0, wind * 0.12).normalized()
		(snow.process_material as ParticleProcessMaterial).direction = \
			Vector3(wind * 1.2, -1.0, wind * 0.4).normalized()


## Keep each view's fall over its camera, a little ahead of it, and out of the scope.
func _follow(_delta: float) -> void:
	for view: Dictionary in _views:
		var rain := view.rain as GPUParticles3D
		var snow := view.snow as GPUParticles3D
		if not rain.visible and not snow.visible:
			continue
		var camera: Camera3D = (view.camera as Callable).call() if (view.camera as Callable).is_valid() else null
		if camera == null or not is_instance_valid(camera):
			continue
		var ahead := -camera.global_basis.z
		ahead.y = 0.0
		var at := camera.global_position + ahead.normalized() * 8.0
		rain.global_position = at + Vector3(0.0, 9.0, 0.0)
		snow.global_position = at + Vector3(0.0, 7.0, 0.0)
		var scoped: float = (view.scoped as Callable).call() if (view.scoped as Callable).is_valid() else 0.0
		var through := scoped < 0.5
		# The layer, not the visibility: the particles keep falling behind the glass, so the rain is
		# already there when the rifle comes down.
		var bit := (1 << (VIEW_BIT + int(view.slot))) if through else 0
		if rain.layers != bit:
			rain.layers = bit
			snow.layers = bit


# --- Lightning -----------------------------------------------------------------

func _lightning() -> void:
	if not atmosphere.lightning or pick == null:
		if _bolt.visible:
			_bolt.visible = false
		if daylight != null:
			daylight.flash(0.0)
		return
	var now := tick()
	drawn_tick = now
	var soft := SettingsApply.calm
	var s := Lightning.latest(pick.storm_seed(), now, rate)
	var amount := Lightning.flash_at(pick.storm_seed(), now, rate, soft)
	var at := strike_point(s) if s != null else Vector3.ZERO
	if daylight != null:
		daylight.flash(amount, (at + Vector3(0.0, 900.0, 0.0)).normalized())
	_draw_bolt(s, now, soft)
	if _live():
		if _heard_tick < 0 or now < _heard_tick:
			_heard_tick = now
		elif now > _heard_tick:
			for heard: Lightning.Strike in Lightning.between(pick.storm_seed(), _heard_tick + 1, now, rate):
				struck.emit(heard, strike_point(heard))
			_heard_tick = now


## Where [param s] lands: on the land over the horizon, or on the tree or tower it struck.
func strike_point(s: Lightning.Strike) -> Vector3:
	if s.kind == Lightning.Kind.NEAR and not _targets.is_empty():
		var target: Dictionary = _targets[mini(_targets.size() - 1, floori(s.target * _targets.size()))]
		return target.at as Vector3
	var x := sin(s.bearing) * s.distance
	var z := cos(s.bearing) * s.distance
	var y := plan.height_at(x, z) if plan != null else 0.0
	return Vector3(x, y, z)


## The bolt of the latest strike, while it is still in the air.
func _draw_bolt(s: Lightning.Strike, now: int, soft: bool) -> void:
	if s == null or s.kind == Lightning.Kind.SHEET or soft:
		_bolt.visible = false
		return
	var since := float(now - s.tick) / float(rate)
	var shown := Lightning.envelope(since)
	if shown <= 0.05:
		_bolt.visible = false
		return
	if _bolt_index != s.index:
		_bolt_index = s.index
		var foot := strike_point(s)
		var height := 380.0 if s.kind == Lightning.Kind.NEAR else 1100.0
		var width := 0.9 if s.kind == Lightning.Kind.NEAR else 9.0
		_bolt.mesh = bolt_mesh(foot, height, width, s.shape)
	_bolt.visible = true
	(_bolt.material_override as StandardMaterial3D).albedo_color = Color(0.86, 0.90, 1.0, shown)


## A jagged bolt from [param height] above [param foot] down to it, as two crossed ribbons so it
## reads from any side. [param shape] seeds the zigzag, so two peers draw the same one.
static func bolt_mesh(foot: Vector3, height: float, width: float, shape: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = shape
	var points := PackedVector3Array()
	var steps := 14
	var top := foot + Vector3(rng.randf_range(-0.2, 0.2), 1.0, rng.randf_range(-0.2, 0.2)) * height
	for i in steps + 1:
		var t := float(i) / float(steps)
		var p := top.lerp(foot, t)
		if i > 0 and i < steps:
			var wander := height * 0.06 * (1.0 - t * 0.6)
			p += Vector3(rng.randf_range(-wander, wander), 0.0, rng.randf_range(-wander, wander))
		points.append(p)
	var verts := PackedVector3Array()
	for across: Vector3 in [Vector3(width * 0.5, 0.0, 0.0), Vector3(0.0, 0.0, width * 0.5)]:
		for i in steps:
			var taper := 1.0 - 0.5 * float(i) / float(steps)
			var a := points[i]
			var b := points[i + 1]
			verts.append_array([a - across * taper, a + across * taper, b + across * taper,
				a - across * taper, b + across * taper, b - across * taper])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _bolt_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.albedo_color = Color(0.86, 0.90, 1.0, 1.0)
	return m


## What a near strike may hit: a tree in the wood beside the lists, or a tower at an end of them.
## Never a rider - nothing on this list is in the lane.
func _strike_targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if plan == null or layout == null:
		return out
	var half := layout.lane_length * 0.5
	for p: WorldPlan.Placement in plan.placements:
		if p.group != WorldPlan.WOOD:
			continue
		if p.part != DressingSpec.TREE_LARGE and p.part != DressingSpec.TREE_SMALL \
				and p.part != DressingSpec.TREE_PINE:
			continue
		if absf(p.transform.origin.z) > half - 20.0:
			continue
		var tall: float = (DressingSpec.EXTENTS[p.part] as Vector3).y * p.transform.basis.get_scale().y
		out.append({"at": p.transform.origin + Vector3(0.0, tall * 0.92, 0.0), "burns": true,
			"foot": p.transform.origin})
	var out_x := layout.lane_width + 4.0
	for x in [-out_x, out_x]:
		for z in [-half, half]:
			out.append({"at": Vector3(x, DressingSpec.TOWER_COURSE * 4.0 + 1.2, z), "burns": false,
				"foot": Vector3(x, 0.0, z)})
	return out


# --- What a strike leaves behind ---------------------------------------------------

## Keep a fire on every tree struck in the last [constant BURN_SECONDS], and smoke over every
## tree or tower struck in the last [constant SMOULDER_SECONDS] (decided at Start M18: a struck
## tree burns, then smoulders). From the schedule, so a killcam and a late joiner agree.
func _burn() -> void:
	if atmosphere == null or not atmosphere.lightning or pick == null or _targets.is_empty():
		_clear_fires()
		return
	var now := tick()
	var since := now - roundi(SMOULDER_SECONDS * float(rate))
	var keep := {}
	for s: Lightning.Strike in Lightning.between(pick.storm_seed(), maxi(0, since), now, rate):
		if s.kind != Lightning.Kind.NEAR:
			continue
		keep[s.index] = true
		var target: Dictionary = _targets[mini(_targets.size() - 1, floori(s.target * _targets.size()))]
		var fire: Node3D = _fires.get(s.index)
		if fire == null:
			fire = _fire(target.at as Vector3)
			_fires[s.index] = fire
		var age := float(now - s.tick) / float(rate)
		var burning := bool(target.burns) and age < BURN_SECONDS
		(fire.get_node("Flames") as GPUParticles3D).emitting = burning
		(fire.get_node("Flames") as GPUParticles3D).visible = burning
		(fire.get_node("Glow") as OmniLight3D).visible = burning
		var smoke := fire.get_node("Smoke") as GPUParticles3D
		smoke.amount_ratio = 1.0 if burning else 0.45
	for index: int in _fires.keys():
		if not keep.has(index):
			(_fires[index] as Node3D).queue_free()
			_fires.erase(index)


func _clear_fires() -> void:
	for index: int in _fires.keys():
		(_fires[index] as Node3D).queue_free()
	_fires.clear()


func _fire(at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Fire"
	add_child(root)
	root.global_position = at
	var flames := _ember_particles(28, 1.0, 2.5, Color(1.0, 0.70, 0.36), 0.55)
	flames.name = "Flames"
	(flames.process_material as ParticleProcessMaterial).emission_sphere_radius = 1.4
	root.add_child(flames)
	var smoke := GPUParticles3D.new()
	smoke.name = "Smoke"
	smoke.amount = 48
	smoke.lifetime = 9.0
	smoke.preprocess = 4.0
	smoke.visibility_aabb = AABB(Vector3(-20.0, -2.0, -20.0), Vector3(40.0, 60.0, 40.0))
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.8
	m.direction = Vector3(0.0, 1.0, 0.0)
	m.spread = 12.0
	m.initial_velocity_min = 1.6
	m.initial_velocity_max = 2.6
	m.gravity = Vector3(0.6, 0.25, 0.2)
	m.scale_min = 1.0
	m.scale_max = 2.2
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.6))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	m.scale_curve = grow_tex
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.55))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	m.color_ramp = fade_tex
	smoke.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2(2.4, 2.4)
	var look := StandardMaterial3D.new()
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.vertex_color_use_as_albedo = true
	look.albedo_color = Color(0.30, 0.30, 0.31, 0.7)
	look.albedo_texture = _soft_dot()
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	quad.material = look
	smoke.draw_pass_1 = quad
	root.add_child(smoke)
	var glow := OmniLight3D.new()
	glow.name = "Glow"
	glow.light_color = TORCH_LIGHT
	glow.light_energy = 3.0
	glow.omni_range = 16.0
	glow.shadow_enabled = false
	root.add_child(glow)
	return root


## A small fire's worth of rising sparks: a torch's embers or a burning tree's flames.
func _ember_particles(count: int, life: float, rise: float, colour: Color, size: float) -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.amount = maxi(1, count)
	node.lifetime = life
	node.preprocess = life
	node.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 10.0, 8.0))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.08
	m.direction = Vector3(0.0, 1.0, 0.0)
	m.spread = 18.0
	m.initial_velocity_min = rise * 0.6
	m.initial_velocity_max = rise
	m.gravity = Vector3(0.3, 0.6, 0.1)
	m.scale_min = 0.5
	m.scale_max = 1.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	m.color_ramp = fade_tex
	node.process_material = m
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	look.vertex_color_use_as_albedo = true
	look.albedo_color = colour
	look.albedo_texture = _soft_dot()
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad.material = look
	node.draw_pass_1 = quad
	return node


# --- Torches -------------------------------------------------------------------

func _build_torches() -> void:
	if layout == null:
		return
	var flame := flame_mesh()
	var look := ShaderMaterial.new()
	look.shader = FLAME_SHADER
	look.set_shader_parameter(&"colour", FLAME)
	var index := 0
	for at: Vector3 in DressingSpec.torches(layout.lane_length * 0.5, layout.lane_width):
		var top := at + Vector3(0.0, DressingSpec.TORCH_FLAME_Y, 0.0)
		var node := MeshInstance3D.new()
		node.name = "Flame%d" % index
		node.mesh = flame
		node.material_override = look
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position = top
		node.set_instance_shader_parameter(&"phase", float(index) * 1.618)
		_torch_root.add_child(node)
		var light := OmniLight3D.new()
		light.name = "Light%d" % index
		light.light_color = TORCH_LIGHT
		light.omni_range = TORCH_RANGE
		light.omni_attenuation = 1.2
		light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		light.shadow_enabled = false
		light.position = top + Vector3(0.0, 0.25, 0.0)
		light.distance_fade_enabled = true
		light.distance_fade_begin = 260.0
		light.distance_fade_length = 60.0
		_torch_root.add_child(light)
		var embers := _ember_particles(8, 1.6, 1.4, FLAME, 0.06)
		embers.name = "Embers%d" % index
		embers.position = top + Vector3(0.0, 0.15, 0.0)
		embers.visibility_range_end = 120.0
		_torch_root.add_child(embers)
		_torches.append({"at": top, "light": light, "flame": node, "embers": embers,
			"phase": float(index) * 2.399})
		index += 1
	_torch_root.visible = false


## Light the torches, or put them out, for the atmosphere.
func _light_torches() -> void:
	if atmosphere == null:
		return
	var lit := atmosphere.torches
	_torch_root.visible = lit > 0.05
	var scale := SettingsApply.weather_scale()
	for torch: Dictionary in _torches:
		var embers := torch.embers as GPUParticles3D
		embers.amount_ratio = scale
		embers.emitting = lit > 0.05 and scale > 0.0
		embers.visible = embers.emitting


## Every torch's light, flickering: its brightness and, by a few centimetres, where it stands -
## which is what makes a shadow flicker.
func _flicker(_delta: float) -> void:
	if not _torch_root.visible:
		return
	var t := float(Time.get_ticks_msec()) / 1000.0
	var lit := atmosphere.torches
	for torch: Dictionary in _torches:
		var light := torch.light as OmniLight3D
		var phase := float(torch.phase)
		var wave := 0.55 * sin(t * 7.3 + phase) + 0.30 * sin(t * 13.1 + phase * 1.7) \
			+ 0.15 * sin(t * 23.7 + phase * 2.3)
		light.light_energy = TORCH_ENERGY * lit * (0.86 + 0.14 * wave)
		light.position = (torch.at as Vector3) + Vector3(0.03 * wave, 0.25 + 0.02 * wave, 0.03 * sin(t * 5.1 + phase))


## The [constant SHADOW_POOL] torches nearest any camera throw shadows; the rest do not.
func _pool() -> void:
	if not _torch_root.visible:
		return
	var eyes := cameras()
	var shadows := SettingsApply.torch_shadows and not eyes.is_empty()
	var ranked: Array = []
	for i in _torches.size():
		var at := _torches[i].at as Vector3
		var best := INF
		for eye in eyes:
			best = minf(best, eye.global_position.distance_squared_to(at))
		ranked.append([best, i])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var chosen := {}
	if shadows:
		for k in mini(SHADOW_POOL, ranked.size()):
			chosen[ranked[k][1]] = true
	for i in _torches.size():
		var light := _torches[i].light as OmniLight3D
		var want := chosen.has(i)
		if light.shadow_enabled != want:
			light.shadow_enabled = want


## How many torches throw shadows now, for the checks.
func shadowed() -> int:
	var n := 0
	for torch: Dictionary in _torches:
		if (torch.light as OmniLight3D).shadow_enabled:
			n += 1
	return n


func torch_count() -> int:
	return _torches.size()


## A flame: a faceted teardrop, a hand high, standing in the basket.
static func flame_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var sides := 5
	var rings := [[0.0, 0.10], [0.16, 0.14], [0.42, 0.08], [0.62, 0.0]]
	for r in rings.size() - 1:
		var y0: float = rings[r][0]
		var y1: float = rings[r + 1][0]
		var r0: float = rings[r][1]
		var r1: float = rings[r + 1][1]
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var p00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var p01 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var p10 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var p11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			verts.append_array([p00, p10, p11, p00, p11, p01])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# --- Puddles -------------------------------------------------------------------

## Puddles on the field, from the world's seed: most of them in and beside the lanes, where the
## ground is churned. Drawn in rain and storms, and only there.
func _build_puddles() -> void:
	if _puddles != null:
		_puddles.queue_free()
		_puddles = null
	if plan == null or layout == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = pick.seed ^ 0x9D1D
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = _puddle_mesh()
	multi.instance_count = PUDDLES
	var half := layout.lane_length * 0.5
	for i in PUDDLES:
		var in_lane := rng.randf() < 0.55
		var x := rng.randf_range(-layout.lane_width + 1.0, layout.lane_width - 1.0) if in_lane \
			else rng.randf_range(-plan.field_half.x + 6.0, plan.field_half.x - 6.0)
		if in_lane and absf(x) < 1.2:
			x = 1.2 * signf(x if x != 0.0 else 1.0)
		var z := rng.randf_range(-half - 40.0, half + 40.0)
		var size := rng.randf_range(0.7, 2.6)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(size * rng.randf_range(0.8, 1.6), 1.0, size))
		multi.set_instance_transform(i, Transform3D(basis, Vector3(x, 0.025, z)))
	_puddles = MultiMeshInstance3D.new()
	_puddles.name = "Puddles"
	_puddles.multimesh = multi
	_puddles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puddle_material = ShaderMaterial.new()
	_puddle_material.shader = PUDDLE_SHADER
	_puddles.material_override = _puddle_material
	_puddles.visibility_range_end = 340.0
	_puddles.visible = false
	add_child(_puddles)


## A flat, faceted, irregular disc a metre across.
static func _puddle_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var sides := 9
	var radii := [1.0, 0.82, 0.95, 0.74, 0.9, 1.05, 0.8, 0.92, 0.86]
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var r0: float = radii[i] * 0.5
		var r1: float = radii[(i + 1) % sides] * 0.5
		# Wound to face up, as Vista winds the land: (x0,z0), (x1,z0), (x1,z1) turns the same way.
		verts.append_array([Vector3.ZERO, Vector3(cos(a0) * r0, 0.0, sin(a0) * r0),
			Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)])
	var normals := PackedVector3Array()
	for _v in verts:
		normals.append(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## How many fires are burning or smouldering, for the checks.
func fires() -> int:
	return _fires.size()


## Whether the fire left by strike [param index] is still alight (rather than smouldering), or
## null-ish -1 when there is none.
func fire_state(index: int) -> int:
	var fire: Node3D = _fires.get(index)
	if fire == null:
		return -1
	return 1 if (fire.get_node("Flames") as GPUParticles3D).emitting else 0


## Stop every particle where it is (the checks): two renders a frame apart then differ only in what
## they were asked to differ in.
func hold(on: bool) -> void:
	for view: Dictionary in _views:
		(view.rain as GPUParticles3D).speed_scale = 0.0 if on else 1.0
		(view.snow as GPUParticles3D).speed_scale = 0.0 if on else 1.0
	# And the wind, whose sway and flutter run on the shaders' own clock.
	RenderingServer.global_shader_parameter_set(&"qsj_wind",
		0.0 if on or atmosphere == null else atmosphere.wind * SettingsApply.weather_scale())


## Whether the torches are lit, for the checks.
func torches_lit() -> bool:
	return _torch_root.visible
