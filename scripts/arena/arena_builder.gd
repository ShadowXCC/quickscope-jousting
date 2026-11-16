extends Node3D
class_name ArenaBuilder
## Builds the tournament grounds from an [ArenaLayout] at run time.
##
## docs/DESIGN.md calls for one arena with data-driven lane length, tilt height,
## gaps and obstacles, so the geometry is generated rather than authored: moving
## a number in the layout resource moves the arena, and M3 can add gaps and
## obstacles to the same loop. M11's art pass replaces these primitives but not
## the layout they are driven by.
##
## [b]The solid geometry comes from [StaticWorld], not from here.[/b] The ground,
## the tilt barrier and the outer rails are generated from the box list that
## hit registration resolves shots against, so the thing you see, the thing you
## ride into and the thing that stops a bullet are one set of numbers. Build the
## meshes independently and they agree right up until someone moves one of them,
## at which point the tilt stops being cover somewhere a metre from where it
## looks like it stopped being cover.
##
## Collision shapes are still built here, for everything non-ballistic, and
## colours live here too - [StaticWorld] is part of the simulation and has no
## business knowing what grass looks like.

## Metres between the range posts down each lane. They make closing speed
## legible and give the 500 m silhouette test something to read against.
@export var marker_spacing := 100.0

var layout: ArenaLayout

## The barrier, kept so its length can be changed per pass. See
## [method set_barrier_length].
var _tilt: Node3D
## The standing dummies, kept so practice can put them up and take them down
## without rebuilding the arena.
var _dummies: Node3D
## The models over the top of all of it (M11), or null on a machine with no
## window. See [ArenaDressing].
var _dressing: ArenaDressing
## The world around the lists (M17) and its light, or null on a machine that draws neither: a
## headless peer and [code]--greybox[/code]. See [Vista] and [Daylight].
var _vista: Vista
var _daylight: Daylight
## What the weather and the hour do beyond the light (M18): the rain, the lightning, the torches.
## Null where no world is drawn, as the other two are.
var _weather: Weather


func build(p_layout: ArenaLayout) -> void:
	layout = p_layout
	for child in get_children():
		child.queue_free()
	_tilt = null
	_dummies = null
	_vista = null
	_daylight = null
	_weather = null
	_build_solids()
	_build_range_markers()
	# The light: the generated sky and its air where a world is drawn (M17), and the old
	# procedural sky for --greybox, which has to stay what it was to be an A/B arm at all.
	if Vista.available():
		_daylight = Daylight.raise(self)
		_weather = Weather.raise(self, _daylight, layout)
		# The flat field is drawn by the world now, in tiles; the grey box keeps its collision,
		# as the rails' and the tilt's do.
		_hide_mesh(String(StaticWorld.ID_GROUND))
	else:
		_build_lighting()
	# [b]The models last, over the boxes rather than instead of them.[/b] What
	# stops a bullet is still StaticWorld's list and what a rider collides with
	# is still the shapes raised above - the dressing is a coat, and on a machine
	# with no window there is no coat and the game is exactly what it was.
	_dressing = ArenaDressing.raise(self, layout)
	if _dressing != null:
		# The grey boxes under the stone and the fencing would z-fight with it,
		# so their meshes go and their collision stays.
		for id: StringName in [StaticWorld.ID_TILT, StaticWorld.ID_RAIL_LEFT,
				StaticWorld.ID_RAIL_RIGHT]:
			_hide_mesh(String(id))


## Put up the world [param built] describes (M17), replacing any before it. See [WorldSwap],
## which computes it off the frame and calls this once it is ready.
func adopt_world(built: Vista.Built) -> void:
	if not Vista.available() or built == null:
		return
	if _vista == null:
		_vista = Vista.new()
		_vista.name = "Vista"
		add_child(_vista)
	_vista.thin = SettingsApply.quality == GameSettings.Quality.LOW
	_vista.adopt(built)
	if _weather != null:
		_weather.vista = _vista
		_weather.apply(built.plan.pick, built.plan)
	elif _daylight != null:
		_daylight.apply(built.plan.pick)
	if _daylight != null:
		_vista.set_haze(_daylight.haze())


## The world for [param pick], computed and put up at once, for a tool, a check or the menus'
## still - anything that is not changing worlds under a running match.
func raise_world(pick: WorldPick, with_road := false) -> void:
	if not Vista.available():
		return
	adopt_world(Vista.compute(pick, layout, LandscapeParams.for_pick(pick), with_road or pick.road))


func vista() -> Vista:
	return _vista


func daylight() -> Daylight:
	return _daylight


func weather() -> Weather:
	return _weather


## Raise a body for every dummy on [param practice], or clear them with null
## (M7).
##
## [b]Built from the hitbox constants, for the reason the solids are built from
## [StaticWorld].[/b] A dummy exists to teach a player what a head and a chest
## look like at a known range, so a mesh that sat anywhere other than exactly
## where the volumes are would be teaching the wrong lesson. The volumes come
## from [Hitboxes], which is also what the drawn figures are built from - so a
## dummy, a rider and the ray that resolves against either are one description.
func build_dummies(practice: PracticeRange) -> void:
	if _dummies != null:
		_dummies.queue_free()
		_dummies = null
	if practice == null or practice.count() == 0:
		return
	_dummies = Node3D.new()
	_dummies.name = "PracticeDummies"
	add_child(_dummies)
	for dummy: PracticeRange.Dummy in practice.dummies:
		_dummies.add_child(_build_dummy(dummy))


func _build_dummy(dummy: PracticeRange.Dummy) -> Node3D:
	var node := Node3D.new()
	node.name = "Dummy%.0f%s" % [dummy.range_m, RailsPath.lane_name(dummy.side)]
	node.transform = dummy.pose

	var body := _material(Color(0.52, 0.42, 0.32))
	var mark := _material(Color(0.78, 0.66, 0.40))

	# The post it stands on, from the ground to the bottom of the torso. Not a
	# target: the shootable part begins where a rider's body does.
	var post := MeshInstance3D.new()
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.18, Hitboxes.TORSO_A.y, 0.18)
	post.mesh = post_mesh
	post.material_override = body
	post.position = Vector3(0.0, Hitboxes.TORSO_A.y * 0.5, 0.0)
	node.add_child(post)

	var torso := MeshInstance3D.new()
	var torso_mesh := CapsuleMesh.new()
	torso_mesh.radius = Hitboxes.TORSO_RADIUS
	torso_mesh.height = Hitboxes.TORSO_A.distance_to(Hitboxes.TORSO_B) + Hitboxes.TORSO_RADIUS * 2.0
	torso.mesh = torso_mesh
	torso.material_override = body
	torso.position = (Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5
	node.add_child(torso)

	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = Hitboxes.HEAD_RADIUS
	head_mesh.height = Hitboxes.HEAD_RADIUS * 2.0
	head.mesh = head_mesh
	head.material_override = mark
	head.position = Hitboxes.HEAD_CENTRE
	node.add_child(head)

	for arm: Array in Hitboxes.ARMS:
		var limb := MeshInstance3D.new()
		var limb_mesh := CapsuleMesh.new()
		limb_mesh.radius = Hitboxes.ARM_RADIUS
		var a := arm[0] as Vector3
		var b := arm[1] as Vector3
		limb_mesh.height = a.distance_to(b) + Hitboxes.ARM_RADIUS * 2.0
		limb.mesh = limb_mesh
		limb.material_override = body
		limb.position = (a + b) * 0.5
		limb.look_at_from_position((a + b) * 0.5, b, Vector3.UP)
		# A capsule's length is its Y, and look_at points -Z, so turn it onto
		# the axis it was measured along.
		limb.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		node.add_child(limb)

	# What range this one is, because knowing it is the entire point of standing
	# here.
	#
	# [b]A number painted on a board, not a screen-space tag - and the first
	# version was the second.[/b] `fixed_size` keeps a Label3D the same size in
	# pixels however far away it is, which sounds exactly right for a range post
	# and is a disaster in this game: ten of them at once smear into an
	# unreadable line along the horizon, and scoping at 14 degrees of field of
	# view blows each one up until it fills the scope and hides the target behind
	# it. A practice range that makes it harder to see what you are shooting at
	# is worse than no range.
	#
	# So it is sized in metres like everything else, and stops drawing past the
	# longest pass: a post is readable as you come up on it, and the thing you
	# read at 500 m is the silhouette, which is the whole point of the arena.
	var label := Label3D.new()
	label.text = "%.0f m" % dummy.range_m
	label.font_size = 48
	label.pixel_size = 0.023
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(0.95, 0.88, 0.62)
	label.visibility_range_end = 420.0
	label.visibility_range_end_margin = 80.0
	label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	label.position = Vector3(0.0, Hitboxes.HEAD_CENTRE.y + 0.75, 0.0)
	node.add_child(label)
	return node


func _material(colour: Color, roughness: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	# Flat-shaded stylised look, and nothing here needs a specular highlight.
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


func _add_box(node_name: String, size: Vector3, where: Vector3, colour: Color, with_collision: bool) -> Node3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = _material(colour)
	instance.position = where

	if not with_collision:
		add_child(instance)
		return instance

	var body := StaticBody3D.new()
	body.name = node_name
	body.position = where
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	instance.position = Vector3.ZERO
	body.add_child(instance)
	body.add_child(shape)
	add_child(body)
	return body


## Colour per solid box. Keyed by the ids [StaticWorld] gives them, so adding a
## box there and forgetting it here shows up as a glaring white obstacle rather
## than as an invisible one.
##
## [b]Held under a saturation ceiling by a test, with the sky and the posts
## below (M13).[/b] docs/DESIGN.md's M13 done-when is that the scenery is
## desaturated enough that lane colour is the only saturated thing on screen,
## which is a claim about every colour in the build at once - so these are named
## constants a test can read rather than literals inside
## [method _build_lighting]. See [code]tests/client/dressing_palette_test.gd[/code]
## and [constant DressingSpec.SCENERY_CEILING].
const COLOURS := {
	StaticWorld.ID_GROUND: Color(0.26, 0.28, 0.24),
	StaticWorld.ID_TILT: Color(0.55, 0.52, 0.48),
	StaticWorld.ID_RAIL_LEFT: Color(0.42, 0.36, 0.30),
	StaticWorld.ID_RAIL_RIGHT: Color(0.42, 0.36, 0.30),
}


## The sky, which gets a little more colour than the ground does: it is behind
## everything rather than on it, and a grey sky is a different game. Still well
## under a lane. See [constant DressingSpec.SKY_CEILING].
const SKY_TOP := Color(0.36, 0.47, 0.64)
const SKY_HORIZON := Color(0.72, 0.74, 0.70)
const SKY_GROUND_BOTTOM := Color(0.22, 0.22, 0.20)
const SKY_GROUND_HORIZON := Color(0.58, 0.56, 0.50)
const FOG := Color(0.72, 0.74, 0.72)

## The range posts, alternating so a rider can count them going past rather than
## just see a blur.
const MARKER_SHADES := [0.62, 0.44]


## What a range post at [param shade] is painted.
static func marker_colour(shade: float) -> Color:
	return Color(shade, shade * 0.95, shade * 0.85)


## Raise every solid box in the arena: the ground, the outer rails that tell a
## rider where the lane ends without looking down, and the tilt barrier down the
## middle - low enough to be cover for a crossing shot and no higher.
##
## The barrier is raised at its longest and then resized, because its length is
## not a constant: it is as long as the pass being ridden and is withdrawn
## altogether through a turnaround. See [method set_barrier_length], which is
## what the arena calls every frame.
func _build_solids() -> void:
	for box in StaticWorld.build_boxes(layout):
		_add_box(String(box.id), box.size(), box.centre,
			COLOURS.get(box.id, Color.MAGENTA), true)
	var longest := StaticWorld.tilt_box(layout, layout.barrier_length_for_pass(0))
	if longest != null:
		_tilt = _add_box(String(longest.id), longest.size(), longest.centre,
			COLOURS.get(longest.id, Color.MAGENTA), true)
		set_barrier_length(longest.size().z)


## Stretch the barrier to [param length] metres, or hide it when there is none.
##
## [b]Scaled rather than rebuilt.[/b] It changes every frame of a turnaround, and
## rebuilding a mesh and a collision shape sixty times a second to animate a
## barrier would be absurd. The simulation does not read any of this: what stops
## a bullet is [method StaticWorld.tilt_box], built from the same layout and the
## same length, so the thing you see and the thing that stops a shot remain one
## set of numbers.
func set_barrier_length(length: float) -> void:
	if _tilt == null:
		return
	var full := minf(layout.barrier_length_for_pass(0), layout.lane_length)
	var wanted := clampf(length, 0.0, full)
	_tilt.visible = wanted > 0.01
	if not _tilt.visible:
		return
	# Z is the lane axis, so only that scale moves; the box was raised at full
	# length, so the scale is the fraction of it standing now.
	_tilt.scale = Vector3(1.0, 1.0, wanted / maxf(0.0001, full))
	if _dressing != null:
		# The stone follows the same number, from the same call, so the thing
		# you see and the thing that stops a shot are still one length.
		_dressing.set_barrier_length(wanted)


## Stop drawing the greybox named [param part], leaving whatever collision it
## carries.
func _hide_mesh(part: String) -> void:
	var node := get_node_or_null(part)
	if node == null:
		return
	for child in node.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visible = false
	if node is MeshInstance3D:
		(node as MeshInstance3D).visible = false


func _build_range_markers() -> void:
	if marker_spacing <= 0.0:
		return
	var half := layout.lane_length * 0.5
	var markers := Node3D.new()
	markers.name = "RangeMarkers"
	add_child(markers)

	var z := -half
	var index := 0
	while z <= half + 0.01:
		var shade := MARKER_SHADES[index % MARKER_SHADES.size()] as float
		for side in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.3, 2.2, 0.3)
			post.mesh = mesh
			post.material_override = _material(marker_colour(shade))
			post.position = Vector3(side * layout.lane_width, 1.1, z)
			markers.add_child(post)
		z += marker_spacing
		index += 1


func _build_lighting() -> void:
	# One directional light with shadows, per the Mobile renderer budget in
	# docs/DESIGN.md. Lightmaps come with the art pass (M11).
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(38.0), 0.0)
	sun.light_energy = 1.1
	# Off on the Low preset (M14, Settings › Display): the one setting that buys back the most
	# frame on a Deck, at the price of the horse looking pasted on.
	sun.shadow_enabled = SettingsApply.shadows()
	# [b]Two splits over 180 m, which is a Deck decision (M11).[/b] The default
	# is four parallel splits over whatever range it is given, and each one is
	# another pass over the shadow casters - on a 700 m lane with four riders,
	# two horses and a dressed arena that is the single most expensive thing in
	# the frame after the two viewports themselves. What shadows are actually
	# for here is grounding the horse and its rider on the turf, which happens
	# within a few metres of the camera; a shadow 300 m away is a smudge in the
	# fog. So: half the passes, and a range that covers the near half of the
	# longest pass.
	#
	# The arena's dressing casts none at all - see [ArenaDressing].
	sun.directional_shadow_mode = SettingsApply.shadow_mode()
	sun.directional_shadow_max_distance = 180.0
	# Past the last split the shadow fades out rather than ending on a line.
	sun.directional_shadow_fade_start = 0.8
	add_child(sun)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = SKY_TOP
	material.sky_horizon_color = SKY_HORIZON
	material.ground_bottom_color = SKY_GROUND_BOTTOM
	material.ground_horizon_color = SKY_GROUND_HORIZON
	sky.sky_material = material
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5
	# Distance fog gives the 500 m read a depth cue without costing anything
	# the Mobile renderer minds.
	env.fog_enabled = true
	env.fog_density = 0.0012
	env.fog_light_color = FOG

	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = env
	add_child(world)
