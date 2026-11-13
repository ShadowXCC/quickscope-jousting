extends VBoxContainer
class_name ArmoryPreviews
## The Armory's two turning previews, the horse and the rifle (M8; moved here at M14 when the
## Armory became a page). Each is a [SubViewport] in its own world with a camera framed on its
## subject; [method paint] puts a loadout on them through the same calls the arena makes.
##
## [b]Two viewports rather than one, because the subjects are an order of magnitude apart.[/b]
## The horse is three metres and the rifle barrel is 4 cm across; in one frame either the rifle
## is a line or the horse is off the edge. Two cameras also means each pattern is seen at the
## scale it was authored for.

const HORSE_RADIUS := 0.55
const HORSE_LENGTH := 2.7
const NECK_RADIUS := 0.26
const NECK_LENGTH := 1.5
const SPIN_DEG_PER_SEC := 22.0
## Where each camera sits and looks, and how far back each subject is hung so it turns about
## its own middle. Framed against the generated art (M13).
const HORSE_EYE := Vector3(4.10, 1.90, 0.55)
const HORSE_LOOK := Vector3(0.0, 1.00, 0.0)
const HORSE_CENTRE := 0.215
const RIFLE_EYE := Vector3(1.78, 0.42, 0.36)
const RIFLE_LOOK := Vector3(0.0, 0.02, 0.0)
const RIFLE_CENTRE := 0.55

var horse_view: SubViewport
var rifle_view: SubViewport
## Whether the previews are drawn and turning. Off behind another tab: a viewport set to
## update always draws whether or not anybody can see it.
var showing := true

var _horse_pivot: Node3D
var _rifle_pivot: Node3D
var _horse_art: MountArt
var _rifle_art: Node3D
var _horse_meshes: Array[MeshInstance3D] = []
var _rifle_meshes: Array[MeshInstance3D] = []


func _init() -> void:
	name = "Previews"
	horse_view = _container("Horse", 1.4)
	rifle_view = _container("Rifle", 0.8)
	_horse_pivot = _stage(horse_view, HORSE_EYE, HORSE_LOOK, 42.0)
	_rifle_pivot = _stage(rifle_view, RIFLE_EYE, RIFLE_LOOK, 42.0)


func _ready() -> void:
	_build_horse()
	_build_rifle()


func _container(which: String, stretch: float) -> SubViewport:
	var box := SubViewportContainer.new()
	box.name = which
	box.stretch = true
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = stretch
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The previews are smooth 3D, not sprites: linear, whatever the menus around them use.
	box.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(box)
	var view := SubViewport.new()
	view.name = "View"
	box.add_child(view)
	return view


## The real horse, or the greybox pair when there is no generated art (--greybox, headless).
func _build_horse() -> void:
	_horse_art = MountArt.dress(_centre(_horse_pivot, HORSE_CENTRE))
	if _horse_art != null:
		return
	var body := _mesh(CapsuleMesh.new())
	(body.mesh as CapsuleMesh).radius = HORSE_RADIUS
	(body.mesh as CapsuleMesh).height = HORSE_LENGTH
	body.transform = Transform3D(Basis.from_euler(Vector3(PI * 0.5, 0.0, 0.0)), Vector3.ZERO)
	var neck := _mesh(CapsuleMesh.new())
	(neck.mesh as CapsuleMesh).radius = NECK_RADIUS
	(neck.mesh as CapsuleMesh).height = NECK_LENGTH
	neck.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(40.0), 0.0, 0.0)),
		Vector3(0.0, 0.45, -1.15))
	for part: MeshInstance3D in [body, neck]:
		_horse_pivot.add_child(part)
		_horse_meshes.append(part)
	_look_from(horse_view, Vector3(4.2, 1.05, 0.78), Vector3(0.0, 0.15, -0.35))


## The rifle, which [KitArt] builds from numbers and always has: no greybox branch.
func _build_rifle() -> void:
	_rifle_art = KitArt.rifle(_centre(_rifle_pivot, RIFLE_CENTRE))
	_rifle_meshes = KitArt.painted_parts(_rifle_art)


func _centre(pivot: Node3D, back: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Centre"
	holder.position = Vector3(0.0, 0.0, back)
	pivot.add_child(holder)
	return holder


func _look_from(view: SubViewport, from: Vector3, look: Vector3) -> void:
	for child in view.get_children():
		var camera := child as Camera3D
		if camera != null:
			camera.position = from
			if camera.is_inside_tree():
				camera.look_at(look)
			else:
				camera.set_meta(&"look", look)
			return


## A viewport with its own world, a camera at `from` aimed at `look`, and a light to judge a
## colour by. Its own world is not optional: a SubViewport sharing the main one would be lit
## by whatever 3D is around it - Boot's attract joust.
func _stage(view: SubViewport, from: Vector3, look: Vector3, fov: float) -> Node3D:
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.46, 0.48, 0.54)
	env.ambient_light_energy = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(38.0), 0.0)
	sun.light_energy = 1.1
	view.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = fov
	camera.position = from
	camera.set_meta(&"look", look)
	view.add_child(camera)
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	view.add_child(pivot)
	return pivot


func _enter_tree() -> void:
	# Aimed once in the tree: look_at fails outright on a node outside it, silently - the bug
	# tests/client/armory_test.gd exists for.
	for view: SubViewport in [horse_view, rifle_view]:
		for child in view.get_children():
			if child is Camera3D and child.has_meta(&"look"):
				(func(c: Camera3D) -> void:
					if c.is_inside_tree():
						c.look_at(c.get_meta(&"look") as Vector3)).call_deferred(child)


func _mesh(shape: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	return instance


## Put `worn` on both subjects, through the calls the arena makes.
func paint(worn: Loadout) -> void:
	var horse := CamoPaint.for_id(worn.horse, CamoDefinition.Slot.HORSE, MountView.HIDE_COLOUR)
	if _horse_art != null:
		_horse_art.paint(horse)
	for part: MeshInstance3D in _horse_meshes:
		part.material_override = horse if horse != null else MountView.flat(MountView.HIDE_COLOUR)
	var rifle := CamoPaint.for_id(worn.rifle, CamoDefinition.Slot.RIFLE, RiderView.GUNMETAL)
	for part: MeshInstance3D in _rifle_meshes:
		part.material_override = rifle if rifle != null else MountView.flat(RiderView.GUNMETAL)


func _process(delta: float) -> void:
	var on := showing and is_visible_in_tree()
	var mode := SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	horse_view.render_target_update_mode = mode
	rifle_view.render_target_update_mode = mode
	if not on:
		return
	var turn := deg_to_rad(SPIN_DEG_PER_SEC) * delta
	_horse_pivot.rotate_y(turn)
	_rifle_pivot.rotate_y(turn)
