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

## Render layers reserved for the parts a camera has to be able to stop drawing
## for its [i]own[/i] rider without stopping drawing them for anybody else.
##
## [b]A cull mask rather than a visibility flag, and splitscreen is why.[/b] M4
## stopped a rider drawing its own torso once the camera was standing inside it,
## and did it with [code]visible = false[/code] - which is correct with one
## camera and wrong with two: it would blank a body the player on the other half
## of the screen can legitimately see, and in a 2v2 that body may be the second
## sitting 0.7 m in front of them. Visibility is a property of a mesh;
## "don't draw this for me" is a property of a camera. So each hideable part
## gets a layer of its own and a view clears exactly the bits of the rider it is
## following. One mesh, two cameras, two answers.
##
## Four body bits (one per chair), two banner bits and two plate bits (one each
## per horse), from bit 2 up, leaving the first two layers to everything that is
## drawn for everyone. The weather's view bits start at 10.
const OWN_BODY_BIT := 2
const OWN_BANNER_BIT := 6
const OWN_PLATE_BIT := 8

const CLOTH_SHADER := preload("res://shaders/cloth.gdshader")

## What the animal is when it is wearing no camo: the grey it had before M8, so
## [constant Loadout.BARE] is exactly the old look rather than an approximation.
const HIDE_COLOUR := Color(0.34, 0.33, 0.31)

@onready var _banner: MeshInstance3D = $Banner
@onready var _pole: MeshInstance3D = $BannerPole
@onready var _horse: MeshInstance3D = $Horse
@onready var _neck: MeshInstance3D = $Neck

var _mount: Mount
## The paint this horse should be wearing, which may have been handed over
## before the meshes existed. See [method paint].
var _dress: Loadout = null
var _dressed := false
## The drawn animal (M11), or null on a machine with no window - which is every
## harness in [code]tests/net/[/code]. See [ArtLibrary].
var _art: MountArt = null
## The cloth on the pole (M11): Kenney's banner in place of the grey box.
var _cloth: MeshInstance3D = null
## The device on the banner (M19): the primary chair's knight's, or [constant Heraldry.NONE].
var device := Heraldry.NONE
## The weather on the horse (M18): breath in the cold, spray or powder off the hooves.
var _breath: GPUParticles3D = null
var _spray: GPUParticles3D = null
var _weather_seen := -1


func _ready() -> void:
	_mount = get_parent() as Mount
	_banner.material_override = flat(colour_of(_mount.lane if _mount != null else RailsPath.LANE_A))
	# [b]The models, if anybody is looking.[/b] A headless peer draws nothing,
	# so it loads nothing: this is on the match-startup path and M8's note below
	# is about exactly that. The primitives stay in the scene, hidden, as what
	# the art is fitted and measured against - see ArtLibrary.
	_art = MountArt.dress(self)
	if _art != null:
		_horse.visible = false
		_neck.visible = false
		_raise_cloth()
	# [b]The bare hide until the host says otherwise, and deliberately not the
	# starter camo.[/b] This runs inside MatchSim._spawn_mounts, before the
	# session connects, so anything it loads is on the match-startup path -
	# asking for a camo here cost M2's shot check its coverage floor once
	# already. See CamoLibrary. A flat colour loads nothing, and the published
	# table lands long before anybody rides.
	_dressed = true
	_apply_dress()


## The colour-blind pair (M14, Settings › Gameplay & accessibility): orange against blue, which
## every common colour vision tells apart, where red against blue leans on the red. Both clear
## the ground's saturation floor as the shipped pair do (tests/client/dressing_palette_test.gd).
const COLOUR_BLIND_LANES := {
	RailsPath.LANE_A: Color(0.90, 0.56, 0.08),
	RailsPath.LANE_B: Color(0.16, 0.45, 0.80),
}
## Which pair is in force. Set by SettingsApply before anything is built, and read wherever a
## lane is coloured, so the arena, the riders and the HUD agree.
static var colour_blind := false


static func colour_of(lane: int) -> Color:
	var table := COLOUR_BLIND_LANES if colour_blind else LANE_COLOURS
	return table.get(lane, Color.WHITE)


## The layer one chair's body is drawn on. See [constant OWN_BODY_BIT].
static func body_layer(target: int) -> int:
	return 1 << (OWN_BODY_BIT + clampi(target, 0, SeatTable.TARGETS.size() - 1))


## The layer one horse's heraldry is drawn on.
##
## [b]Per horse rather than per chair, because the banner is the team's.[/b] Two
## local players on one mount need different answers about it: the primary
## scoping in has it swinging through the view, while its second - not scoped,
## sitting in front of it - should still see the standard it rides under.
static func banner_layer(lane: int) -> int:
	return 1 << (OWN_BANNER_BIT + clampi(lane, 0, 1))


## The layer one horse's plate is drawn on (v0.18.3).
##
## [b]Per horse rather than per chair, because both riders on it look into
## it.[/b] The second holds it at arm's length where it is aiming, and a plate
## screening its primary's head is held high, 0.9 m in front of the primary's
## raised sight: it filled the primary's glass, live and in every replay, for as
## long as the second covered it. A plate never stops its own team's rounds (the
## rewind skips the shooter's lane), so leaving it out of a scoped view hides
## nothing that matters to the shot.
static func plate_layer(lane: int) -> int:
	return 1 << (OWN_PLATE_BIT + clampi(lane, 0, 1))


## Put the heraldry on its own layer, so a camera can leave it out.
##
## The horse and its neck are never hidden from anybody: docs/DESIGN.md has the
## horse block shots, so a rider has to be able to see its own neck in the way of
## a low one. Nor is any of this ever done to the opponent - its banner is the
## unscoped spotting aid the long passes are read by.
func _apply_layers() -> void:
	if _mount == null or _banner == null or _pole == null:
		return
	var layer := banner_layer(_mount.lane)
	if _banner.layers == layer:
		return
	_banner.layers = layer
	_pole.layers = layer
	# The cloth is the banner as far as a camera leaving the heraldry out is
	# concerned, so it goes on the same layer rather than being drawn when the
	# box it replaced would not be.
	if _cloth != null:
		_cloth.layers = layer


## Assigned every frame rather than once, because the lane arrives with
## [method Mount.configure] and that can run either side of this node's
## [code]_ready[/code]. Guarded above, so it reaches the rendering server once.
func _process(delta: float) -> void:
	_apply_layers()
	if _art != null and _mount != null:
		# [b]The gallop is driven off the replicated speed.[/b] Nothing is sent
		# and nothing is stored: a peer that disagreed about how fast that horse
		# is going would already be wrong about the match. See [MountArt].
		var riding := _mount.flow == null or _mount.flow.rides_at(NetworkTime.tick)
		_art.drive(_mount.speed, _mount.distance, riding, delta)
		_weather_on_the_horse()


## The heraldry's material (M18): a lane's colour that flutters in the wind and glows at night.
## See shaders/cloth.gdshader. The banner and the pennants wear it; the greybox plate does not.
static func cloth(colour: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CLOTH_SHADER
	m.set_shader_parameter(&"albedo", colour)
	return m


## The horse in the weather (decided at Start M18): its breath steams in the snow and at dawn, and
## its hooves throw spray in the rain and powder in the snow while it gallops. Particles, so the
## Weather effects setting scales them and Off takes them away.
func _weather_on_the_horse() -> void:
	if Weather.version != _weather_seen:
		_weather_seen = Weather.version
		_dress_for_weather()
	if _spray != null:
		var on := absf(_mount.speed) > 3.0
		if _spray.emitting != on:
			_spray.emitting = on
	if _breath != null:
		# In puffs, on the stride: a horse breathes with its gallop.
		var beat := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 1000.0 * TAU * 0.8 + float(_mount.lane))
		_breath.amount_ratio = _breath_level * beat


var _breath_level := 0.0


func _dress_for_weather() -> void:
	for fx: GPUParticles3D in [_breath, _spray]:
		if fx != null:
			fx.queue_free()
	_breath = null
	_spray = null
	var atm := Weather.current
	var scale := SettingsApply.weather_scale()
	if atm == null or scale <= 0.0 or _art == null:
		return
	var cold := atm.snow > 0.5 or atm.time_key() == &"dawn"
	if cold:
		var muzzle := _art.muzzle()
		if muzzle != null:
			_breath = _puff(16, 1.5, Color(0.92, 0.93, 0.95, 0.30), 0.22, Vector3(0.0, 0.2, -1.0), 0.6)
			_breath.name = "Breath"
			muzzle.add_child(_breath)
			_breath_level = scale
	if atm.wet > 0.5 or atm.snow > 0.5:
		var powder := atm.snow > 0.5
		_spray = _puff(roundi(48 * scale), 0.7 if not powder else 1.1,
			Color(0.62, 0.62, 0.62, 0.45) if not powder else Color(0.95, 0.96, 0.98, 0.7),
			0.07 if not powder else 0.16, Vector3(0.0, 1.0, 0.6), 3.2 if not powder else 2.0)
		_spray.name = "Spray"
		var m := _spray.process_material as ParticleProcessMaterial
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		m.emission_box_extents = Vector3(0.35, 0.05, 0.9)
		m.gravity = Vector3(0.0, -9.8 if not powder else -3.0, 0.0)
		m.spread = 35.0
		_spray.position = Vector3(0.0, 0.08, 0.0)
		add_child(_spray)


## A small soft-particle emitter: breath, spray, powder.
static func _puff(count: int, life: float, colour: Color, size: float, toward: Vector3,
		speed: float) -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.amount = maxi(1, count)
	node.lifetime = life
	node.visibility_aabb = AABB(Vector3(-6.0, -2.0, -6.0), Vector3(12.0, 8.0, 12.0))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ParticleProcessMaterial.new()
	m.direction = toward.normalized()
	m.spread = 14.0
	m.initial_velocity_min = speed * 0.6
	m.initial_velocity_max = speed
	m.gravity = Vector3(0.0, 0.3, 0.0)
	m.damping_min = 1.0
	m.damping_max = 2.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 1.8))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	m.scale_curve = grow_tex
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
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.vertex_color_use_as_albedo = true
	look.albedo_color = colour
	look.albedo_texture = Weather._soft_dot()
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	quad.material = look
	node.draw_pass_1 = quad
	return node


static func flat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## Paint the animal with [param choice]'s horse camo (M8).
##
## [b]The banner and its pole are never painted, and that is the one rule the
## horse camo has.[/b] docs/DESIGN.md gives each team a tall heraldic banner
## because at the 14 degree scoped FOV a rider at 500 m is about 20 px tall, and
## the banner is what makes a team readable at that range. A camo is a
## silhouette-breaking device by definition. Letting one onto the heraldry would
## be letting a cosmetic choice degrade the thing the art direction exists to
## protect - so paint goes on the hide and the neck, and the standard stays the
## lane's colour.
##
## [b]The pair share one animal, so one of them paints it.[/b] Two riders on one
## horse can have chosen two horse camos and the horse can only wear one. The
## primary's wins: it is the chair that carries the rifle at the start of the
## round, the one the killcam frames, and the only one of the two that exists in
## a 1v1 - which makes it the seat whose choice is visible in every match type.
## The second's horse camo is simply not shown, and their rifle camo is, because
## the rifle is inherited on a handoff.
##
## [b]Remembered rather than applied, if the meshes are not up yet.[/b] The
## table of who is wearing what is published by the host on the same cadence as
## the seat mapping, and a horse spawned in the same frame may be told before its
## own [method Node._ready] has run. Storing the choice and applying it on both
## paths means the order of those two cannot matter.
func paint(choice: Loadout) -> void:
	if choice == null:
		return
	_dress = choice
	if _dressed:
		_apply_dress()


func _apply_dress() -> void:
	if _dress == null:
		# Nothing published yet: the greybox, from a colour, touching no
		# resource at all.
		var bare := flat(HIDE_COLOUR)
		_horse.material_override = bare
		_neck.material_override = bare
		if _art != null:
			_art.paint(null)
		return
	var camo := CamoPaint.for_id(_dress.horse, CamoDefinition.Slot.HORSE, HIDE_COLOUR)
	if _art != null:
		# [b]On the model, bare means the animal's own hide rather than the
		# greybox grey.[/b] [constant Loadout.BARE] is how a player asks for no
		# paint, and with a real horse under them the honest answer to that is
		# the colour the horse is, not the colour the placeholder was.
		_art.paint(camo)
		return
	# One material instance on both meshes - see CamoPaint for why they are
	# shared rather than built per mesh.
	#
	# [b]It does not make the pattern continuous across the neck joint, and
	# nothing on this path could.[/b] The mask is sampled in each mesh's own
	# object space, and the greybox hide and neck are separate MeshInstance3Ds at
	# different transforms, so the pattern restarts at the joint however the
	# material is shared. On a capsule neck at a 40 degree angle that reads as a
	# change of blotch rather than as a seam, which is why it is left alone.
	#
	# [b]The generated art is continuous, and not because it is one mesh
	# (M12).[/b] M11's model was a single skinned mesh and got continuity for
	# free; M12's horse is a body, a neck and eight leg instances, which by the
	# argument above should restart the pattern at every joint. It does not,
	# because [code]tools/gen_art.gd[/code] authors the body and the neck in
	# mount-local metres and cancels the hinge in the node above the mesh - so
	# both carry the same object space and the pattern runs across the withers
	# unbroken. The legs are the deliberate exception: one mesh stands at four
	# hips, so it has to be hinge-local, and the pattern restarts on each leg
	# where nobody can see it.
	var dress: Material = camo if camo != null else flat(HIDE_COLOUR)
	_horse.material_override = dress
	_neck.material_override = dress


## Hang the cloth on the pole (M11, generated at M13).
##
## [b]The pole stays a box.[/b] A banner pole is a stick, and no model improves
## on one - what had to change is the cloth, because docs/DESIGN.md makes the
## banner the thing a rider is spotted by at 500 m unscoped and a flat quad was
## standing in for it. The lane colour goes on the cloth exactly as it went on
## the box, and the camo still never touches either.
##
## [b]One [MeshInstance3D] and no scale, since the cloth is this repository's own
## (M13).[/b] M11 instanced Kenney's long banner, which arrived as a scene with
## meshes somewhere inside it at 2.17 m of cloth, and scaled the whole thing by
## 1.2 to reach the 2.6 m docs/DESIGN.md asks be readable at 500 m. The generated
## banner is 2.6 m of cloth authored as 2.6 m of cloth, hanging from
## [constant DressingSpec.BANNER_FOOT] - the same foot, because
## [code]--greybox[/code] still A/Bs against the plate in mount.tscn and moving
## the banner would make that a comparison of two different arenas.
func _raise_cloth() -> void:
	var mesh := ArtLibrary.prop(DressingSpec.BANNER)
	if mesh == null:
		return
	_banner.visible = false
	_cloth = MeshInstance3D.new()
	_cloth.name = "Cloth"
	_cloth.mesh = mesh
	_cloth.position = DressingSpec.BANNER_FOOT
	_cloth.material_override = cloth(
		colour_of(_mount.lane if _mount != null else RailsPath.LANE_A))
	# Never simplified: this is the shape a rider is found by at 500 m with no
	# scope up, which is the one silhouette docs/DESIGN.md names.
	_cloth.lod_bias = 0.0
	add_child(_cloth)
	blazon(device)


## Put [param p_device] on the banner (M19): a knight's, when a knight holds the reins of this
## horse. A person's banner stays plain, and so does the greybox plate.
func blazon(p_device: int) -> void:
	device = p_device if Heraldry.is_valid(p_device) else Heraldry.NONE
	if _cloth != null and _cloth.material_override is ShaderMaterial:
		(_cloth.material_override as ShaderMaterial).set_shader_parameter(&"device", device)
