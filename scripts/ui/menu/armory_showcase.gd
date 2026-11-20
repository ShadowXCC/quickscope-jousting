extends SubViewportContainer
class_name ArmoryShowcase
## The Armory's rider showcase (M16, docs/UI_FLOW.md §4.5): one big 3D rider on the horse with the
## rifle, on a stand that turns. It replaces M8's two small previews.
##
## [b]The real figures, through the calls the arena makes[/b]: [MountArt], [RiderArt] and
## [KitArt], painted by [CamoPaint] - so what the Armory shows is what the lists will. None of
## them needs a simulation, which is why M8's previews could already stand the horse up in a menu
## without a [Mount]. Where the rifle and the plate sit on the rider is read off
## [code]seat.tscn[/code]'s own nodes ([method _seat_point]) rather than copied, so the pose here
## cannot drift from the arena's.
##
## [b]The camera follows the picker[/b] (settled at Start M16). The rifle is about 4 cm across,
## a line when the whole horse is in frame, so focusing the Rifle picker eases in on it in the
## rider's hands and anything else eases back out. In close-up the stand stops turning and sways
## gently instead: a rifle a metre off the axis would otherwise sweep out of the frame.
##
## On a machine with no window ([code]--greybox[/code], headless) the horse and rider are the
## greybox capsules, as M8's previews were; the rifle is always [KitArt]'s, which builds from
## numbers.

enum Frame { WHOLE, RIFLE }

## A knight's banner stands 4.45 m tall, so a showcase flying one (M19) stands back further and
## looks higher.
const BANNER_CENTRE := Vector3(0.0, 2.15, 0.0)
const BANNER_RADIUS := 2.75
## What an unmet knight is drawn in (M19, decided at Start M19: "hidden until met").
const SHADOW := Color(0.07, 0.065, 0.06)

const SEAT_SCENE := "res://scenes/rider/seat.tscn"
const SPIN_DEG_PER_SEC := 18.0
## How long a change of frame takes.
const EASE_SEC := 0.6
## The stand's angle in close-up, which turns the rifle side of the rider to the camera, and how
## far it sways either side of it.
const RIFLE_YAW := 0.35
const RIFLE_SWAY := 0.22
## Each frame as a sphere to fit and the direction to look at it from: the camera stands back
## exactly far enough for the sphere to fill the narrower side of the pane, whatever shape the
## pane is. Fixed eye positions clipped the horse's head in a 1280x800 window (seen in a shot).
## The rifle's centre is its mount's plus half the barrel, read in [method _build].
const WHOLE_CENTRE := Vector3(0.0, 1.45, -0.2)
const WHOLE_RADIUS := 2.2
const WHOLE_FROM := Vector3(1.0, 0.30, -0.45)
const RIFLE_RADIUS := 0.85
const RIFLE_FROM := Vector3(1.0, 0.42, -0.55)
const RIFLE_ALONG := Vector3(0.0, 0.03, -0.55)
const FOV := 34.0
## Greybox sizes, as M8's previews had them.
const HORSE_RADIUS := 0.55
const HORSE_LENGTH := 2.7
const NECK_RADIUS := 0.26
const NECK_LENGTH := 1.5
const STAND_RADIUS := 2.1
const STAND_COLOUR := Color(0.20, 0.19, 0.18)
const PLATE_COLOUR := Color(0.62, 0.30, 0.30)

var view: SubViewport
var camera: Camera3D
## Whether it is drawn and turning. Off behind another tab: a viewport set to update always draws
## whether or not anybody can see it.
var showing := true
var frame := Frame.WHOLE

## The turntable everything stands on.
var stand: Node3D
var _horse_art: MountArt
var _rider_art: RiderArt
var _rifle_art: Node3D
var _horse_meshes: Array[MeshInstance3D] = []
var _rider_meshes: Array[MeshInstance3D] = []
## The middle of the rifle, in the stand's metres.
var _rifle_centre := Vector3(0.22, 2.15, -0.97)
var _yaw := 0.0
var _sway := 0.0
## 0 whole, 1 rifle, eased between.
var _blend := 0.0
## The knight's banner (M19), hidden while a player's own rider is on the stand.
var _banner: MeshInstance3D
var _body_paint: Material
var _plate_face: MeshInstance3D
var _shadowed := false
## The knight on the stand, or null for the player's own rider.
var knight: Knight
## The trophy shelf (M20), instead of the stand: four rows by grade, a cup for each size.
var shelf: Node3D
var _cups := {}
var _focus_cup := ""
const SHELF_CENTRE := Vector3(0.0, 1.55, 0.0)
## Wide enough for the fifth column, the road's keys (M22).
const SHELF_RADIUS := 2.15
const SHELF_FROM := Vector3(0.0, 0.18, 1.0)
const SHELF_ROW := 0.62
const SHELF_STEP := 0.62
const SHELF_WOOD := Color(0.30, 0.21, 0.14)
## The Grand Crown's key on the shelf (M27): shown won when [method show_shelf] is handed it.
const GRAND_KEY := "grand/crown"
## The crown's size on the shelf, against the cups' 1.25: at theirs it read as a speck (a picture).
const CROWN_SCALE := 3.0


func _init() -> void:
	name = "Showcase"
	stretch = true
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Smooth 3D, not sprites: linear, whatever the menus around it use.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	view = SubViewport.new()
	view.name = "View"
	# Its own world: a SubViewport sharing the main one would be lit by Boot's attract joust.
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	_stage()


func _ready() -> void:
	_build()
	_apply_camera()


func _stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.46, 0.48, 0.54)
	env.ambient_light_energy = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation = Vector3(deg_to_rad(-40.0), deg_to_rad(52.0), 0.0)
	sun.light_energy = 1.15
	view.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.name = "Rim"
	rim.rotation = Vector3(deg_to_rad(-20.0), deg_to_rad(-150.0), 0.0)
	rim.light_energy = 0.45
	view.add_child(rim)
	camera = Camera3D.new()
	camera.name = "Camera"
	view.add_child(camera)
	stand = Node3D.new()
	stand.name = "Stand"
	view.add_child(stand)


## The stand, the horse, the rider and the kit.
func _build() -> void:
	var plinth := MeshInstance3D.new()
	plinth.name = "Plinth"
	var disc := CylinderMesh.new()
	disc.top_radius = STAND_RADIUS
	disc.bottom_radius = STAND_RADIUS * 1.04
	disc.height = 0.18
	disc.radial_segments = 40
	plinth.mesh = disc
	plinth.position = Vector3(0.0, -0.09, -0.2)
	plinth.material_override = MountView.flat(STAND_COLOUR)
	stand.add_child(plinth)

	_horse_art = MountArt.dress(stand)
	if _horse_art == null:
		_greybox_horse()
	var rider := Node3D.new()
	rider.name = "Rider"
	stand.add_child(rider)
	var body := MountView.flat(MountView.colour_of(RailsPath.LANE_A).darkened(0.45))
	_body_paint = body
	_rider_art = RiderArt.dress(rider)
	if _rider_art != null:
		_rider_art.paint(body)
	else:
		var torso := _mesh(CapsuleMesh.new())
		(torso.mesh as CapsuleMesh).radius = 0.28
		(torso.mesh as CapsuleMesh).height = 1.1
		torso.position = Vector3(0.0, 2.05, 0.1)
		torso.material_override = body
		rider.add_child(torso)
		_rider_meshes.append(torso)
	var rifle_mount := Node3D.new()
	rifle_mount.name = "RifleMount"
	rifle_mount.transform = _seat_point("Visual/RifleMount", Transform3D(Basis(), Vector3(0.22, 2.12, -0.42)))
	rider.add_child(rifle_mount)
	_rifle_art = KitArt.rifle(rifle_mount)
	_rifle_centre = rifle_mount.position + RIFLE_ALONG
	var shield_mount := Node3D.new()
	shield_mount.name = "ShieldMount"
	shield_mount.transform = _seat_point("Visual/ShieldMount", Transform3D(Basis(), Vector3(0.0, 2.15, -0.35)))
	rider.add_child(shield_mount)
	var plate := KitArt.plate(shield_mount)
	var face := plate.get_node_or_null("Face") as MeshInstance3D if plate != null else null
	if face != null:
		face.material_override = MountView.flat(MountView.colour_of(RailsPath.LANE_A).lightened(0.15))
		_plate_face = face
	_raise_banner()


## A knight's banner on its pole (M19), where the arena hangs one: the same cloth and the same
## shader, in lane A's colour.
func _raise_banner() -> void:
	var mesh := ArtLibrary.prop(DressingSpec.BANNER)
	if mesh == null:
		return
	_banner = MeshInstance3D.new()
	_banner.name = "Banner"
	_banner.mesh = mesh
	_banner.position = DressingSpec.BANNER_FOOT
	_banner.material_override = MountView.cloth(MountView.colour_of(RailsPath.LANE_A))
	_banner.visible = false
	stand.add_child(_banner)


## Stand knight [param k] on the showcase (M19): its camo, and its device on its banner. Shadowed
## and bannerless when [param met] is false - an unmet knight is a silhouette.
func show_knight(k: Knight, met := true) -> void:
	knight = k
	if k == null:
		show_rider(null)
		return
	_shadow(not met)
	if met:
		paint(k.loadout())
	if _banner != null:
		_banner.visible = met
		(_banner.material_override as ShaderMaterial).set_shader_parameter(&"device", k.device)


## Back to the player's own rider in [param worn] (or as painted, for null), with no banner.
func show_rider(worn: Loadout) -> void:
	knight = null
	_shadow(false)
	if _banner != null:
		_banner.visible = false
	if worn != null:
		paint(worn)


func is_flying_banner() -> bool:
	return _banner != null and _banner.visible


func _shadow(on: bool) -> void:
	if on == _shadowed:
		return
	_shadowed = on
	var dark := MountView.flat(SHADOW)
	if _rider_art != null:
		_rider_art.paint(dark if on else _body_paint)
	for part: MeshInstance3D in _rider_meshes:
		part.material_override = dark if on else _body_paint
	# The plate too: a lane-coloured plate on a shadow was the first thing anyone saw (in a shot).
	if _plate_face != null:
		if on:
			_plate_face.set_meta(&"paint", _plate_face.material_override)
			_plate_face.material_override = dark
		elif _plate_face.has_meta(&"paint"):
			_plate_face.material_override = _plate_face.get_meta(&"paint")
	if on:
		if _horse_art != null:
			_horse_art.paint(dark)
		for part: MeshInstance3D in _horse_meshes + rifle_meshes():
			part.material_override = dark


func _greybox_horse() -> void:
	var body := _mesh(CapsuleMesh.new())
	(body.mesh as CapsuleMesh).radius = HORSE_RADIUS
	(body.mesh as CapsuleMesh).height = HORSE_LENGTH
	body.transform = Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), Vector3(0.0, 1.05, 0.0))
	var neck := _mesh(CapsuleMesh.new())
	(neck.mesh as CapsuleMesh).radius = NECK_RADIUS
	(neck.mesh as CapsuleMesh).height = NECK_LENGTH
	neck.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(40.0), 0.0, 0.0)),
		Vector3(0.0, 1.5, -1.15))
	for part: MeshInstance3D in [body, neck]:
		stand.add_child(part)
		_horse_meshes.append(part)


## Where node `path` stands in [code]seat.tscn[/code], read off the packed scene without
## instancing it: an instance is a [Rider], with netfox behind it, in a menu with no session.
static func _seat_point(path: String, fallback: Transform3D) -> Transform3D:
	var scene := load(SEAT_SCENE) as PackedScene
	if scene == null:
		return fallback
	var state := scene.get_state()
	for i in state.get_node_count():
		if String(state.get_node_path(i)) != "./" + path:
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"transform":
				return state.get_node_property_value(i, p)
	return fallback


func _mesh(shape: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	return instance


## Put `worn` on the horse and the rifle, through the calls the arena makes.
func paint(worn: Loadout) -> void:
	if worn == null or _shadowed:
		return
	var horse := CamoPaint.for_id(worn.horse, CamoDefinition.Slot.HORSE, MountView.HIDE_COLOUR)
	if _horse_art != null:
		# Never null into MountArt.paint: null means "the model's own colouring", which a
		# generated mesh does not have - the white horse M13 found (docs/DESIGN.md).
		_horse_art.paint(horse if horse != null else MountView.flat(MountView.HIDE_COLOUR))
	for part: MeshInstance3D in _horse_meshes:
		part.material_override = horse if horse != null else MountView.flat(MountView.HIDE_COLOUR)
	var rifle := CamoPaint.for_id(worn.rifle, CamoDefinition.Slot.RIFLE, RiderView.GUNMETAL)
	for part: MeshInstance3D in rifle_meshes():
		part.material_override = rifle if rifle != null else MountView.flat(RiderView.GUNMETAL)


## Ease to `which` (a [enum Frame]).
func frame_on(which: Frame) -> void:
	frame = which


func horse_meshes() -> Array[MeshInstance3D]:
	return _horse_art.meshes() if _horse_art != null else _horse_meshes


func rifle_meshes() -> Array[MeshInstance3D]:
	return KitArt.painted_parts(_rifle_art) if _rifle_art != null else []


func rider_meshes() -> Array[MeshInstance3D]:
	return _rider_art.meshes() if _rider_art != null else _rider_meshes


## Jump straight to the frame asked for, with no easing: for the screenshots.
func settle() -> void:
	_blend = 1.0 if frame == Frame.RIFLE else 0.0
	if frame == Frame.RIFLE:
		_yaw = RIFLE_YAW
	stand.rotation.y = _yaw
	_apply_camera()


func _process(delta: float) -> void:
	var on := showing and is_visible_in_tree()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if not on:
		return
	var want := 1.0 if frame == Frame.RIFLE else 0.0
	_blend = move_toward(_blend, want, delta / EASE_SEC)
	if frame == Frame.WHOLE:
		_yaw = wrapf(_yaw + deg_to_rad(SPIN_DEG_PER_SEC) * delta, -PI, PI)
		_sway = 0.0
	else:
		_sway += delta
		var target := RIFLE_YAW + sin(_sway * 0.9) * RIFLE_SWAY
		_yaw = lerp_angle(_yaw, target, clampf(delta * 3.0, 0.0, 1.0))
	stand.rotation.y = _yaw
	if shelf_shown():
		for key: Variant in _cups:
			var cup: MeshInstance3D = _cups[key]
			var focused := String(key) == _focus_cup
			cup.rotation.y = wrapf(cup.rotation.y + delta * (1.6 if focused else 0.35), -PI, PI)
			var grow := 1.55 if focused else 1.25
			# The Grand Crown stands larger than the cups (M27): one trophy on a row of its own.
			if String(key) == GRAND_KEY:
				grow *= CROWN_SCALE / 1.25
			cup.scale = cup.scale.lerp(Vector3.ONE * grow, clampf(delta * 8.0, 0.0, 1.0))
	_apply_camera()


## Put the trophy shelf up (M20, decided at Start M20: a fifth Armory tab, in 3D): the cups
## [param won] in their metal, the rest as dark outlines.
func show_shelf(won: PackedStringArray) -> void:
	if shelf == null:
		_build_shelf()
	stand.visible = false
	shelf.visible = true
	for key: Variant in _cups:
		var cup: MeshInstance3D = _cups[key]
		var grade := StringName(String(key).get_slice("/", 1))
		if String(key).begins_with("key/"):
			# The Long Road's (M22): the key to the capital, in the grade's metal.
			KeyArt.dress(cup, grade, won.has(String(key)))
			continue
		if String(key) == GRAND_KEY:
			# The Grand Tourney's (M27): the Grand Crown, on its own row.
			CrownArt.dress(cup, won.has(GRAND_KEY))
			continue
		CupArt.dress(cup, String(key).get_slice("/", 0).to_int(), grade, won.has(String(key)))
	_apply_camera()


func hide_shelf() -> void:
	if shelf != null:
		shelf.visible = false
	stand.visible = true


## Turn cup [param key] ("16/county") to face, a little larger: the focused row's.
func focus_cup(key: String) -> void:
	_focus_cup = key


func shelf_shown() -> bool:
	return shelf != null and shelf.visible


func _build_shelf() -> void:
	shelf = Node3D.new()
	shelf.name = "Shelf"
	view.add_child(shelf)
	var wood := MountView.flat(SHELF_WOOD)
	var grades := TourneyConfig.GRADES
	for row in grades.size():
		var y := float(row) * SHELF_ROW
		var plank := _mesh(BoxMesh.new())
		(plank.mesh as BoxMesh).size = Vector3(SHELF_STEP * 5.3, 0.05, 0.42)
		plank.position = Vector3(0.0, y - 0.025, 0.0)
		plank.material_override = wood
		shelf.add_child(plank)
		for col in TourneyConfig.SIZES.size():
			var key := TourneyRecord.key_of(TourneyConfig.SIZES[col], grades[row])
			var cup := MeshInstance3D.new()
			cup.name = "Cup_" + key.replace("/", "_")
			cup.position = Vector3((float(col) - 2.0) * SHELF_STEP, y, 0.0)
			cup.scale = Vector3.ONE * 1.25
			shelf.add_child(cup)
			_cups[key] = cup
		# The road's key for the grade of the same rank, at the end of the row (M22).
		var road_key := "key/%s" % RoadConfig.GRADES[row]
		var key_mesh := MeshInstance3D.new()
		key_mesh.name = "Key_" + String(RoadConfig.GRADES[row])
		key_mesh.position = Vector3(2.0 * SHELF_STEP, y, 0.0)
		key_mesh.scale = Vector3.ONE * 1.25
		shelf.add_child(key_mesh)
		_cups[road_key] = key_mesh
	# The Grand Crown's row (M27, settled at Start M27: a shelf row of its own), over the cups.
	var top_y := float(grades.size()) * SHELF_ROW
	var top_plank := _mesh(BoxMesh.new())
	(top_plank.mesh as BoxMesh).size = Vector3(SHELF_STEP * 5.3, 0.05, 0.42)
	top_plank.position = Vector3(0.0, top_y - 0.025, 0.0)
	top_plank.material_override = wood
	shelf.add_child(top_plank)
	var crown := MeshInstance3D.new()
	crown.name = "GrandCrown"
	crown.position = Vector3(0.0, top_y, 0.0)
	# Bigger than the cups: it is one trophy on a row of its own, and at the cups' scale it read as a
	# speck in the showcase (found by a picture).
	crown.scale = Vector3.ONE * CROWN_SCALE
	shelf.add_child(crown)
	_cups[GRAND_KEY] = crown
	var back := _mesh(BoxMesh.new())
	(back.mesh as BoxMesh).size = Vector3(SHELF_STEP * 5.4, SHELF_ROW * 5.0 + 0.1, 0.05)
	back.position = Vector3(0.0, SHELF_ROW * 2.0, -0.24)
	back.material_override = MountView.flat(SHELF_WOOD.darkened(0.35))
	shelf.add_child(back)
	shelf.visible = false


func _apply_camera() -> void:
	var t := smoothstep(0.0, 1.0, _blend)
	camera.fov = FOV
	if shelf_shown():
		var framed := _fit(SHELF_CENTRE, SHELF_RADIUS, SHELF_FROM)
		camera.position = framed[0]
		if camera.is_inside_tree():
			camera.look_at(framed[1])
		else:
			camera.basis = Basis.looking_at((framed[1] as Vector3) - (framed[0] as Vector3))
		return
	var whole := _fit(BANNER_CENTRE, BANNER_RADIUS, WHOLE_FROM) if is_flying_banner() \
		else _fit(WHOLE_CENTRE, WHOLE_RADIUS, WHOLE_FROM)
	# The rifle turns with the stand, so its middle is found where the stand has put it.
	var rifle := _fit(stand.transform * _rifle_centre, RIFLE_RADIUS, RIFLE_FROM)
	var eye: Vector3 = (whole[0] as Vector3).lerp(rifle[0] as Vector3, t)
	var look: Vector3 = (whole[1] as Vector3).lerp(rifle[1] as Vector3, t)
	camera.position = eye
	if camera.is_inside_tree():
		camera.look_at(look)
	else:
		# look_at fails outright on a node outside the tree, silently - the bug
		# tests/client/armory_test.gd exists for. So aim by basis instead.
		camera.basis = Basis.looking_at(look - eye)


## [eye, look] that fits a sphere of `radius` at `centre` into the view, seen from `from`.
func _fit(centre: Vector3, radius: float, from: Vector3) -> Array:
	var size := Vector2(view.size) if view.size.x > 0 and view.size.y > 0 else Vector2(1.0, 1.0)
	var half_v := deg_to_rad(FOV) * 0.5
	var half_h := atan(tan(half_v) * size.x / size.y)
	var distance := radius / sin(minf(half_v, half_h))
	return [centre + from.normalized() * distance, centre]
