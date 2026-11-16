extends Node
class_name RoadRide
## The ride between stops (M21, docs/UI_FLOW.md §4.12): about 5 s alongside your horse cantering
## off down the road, the lists falling behind. Any press skips it.
##
## [b]Client-only, like the ceremony[/b] (decided at planning): a figure built through the calls the
## arena makes ([MountArt], [RiderArt]), moved down the road's own points at a canter with the gait
## driven by its speed (M12), and a camera lent to every view beside it. Nothing in the sim rides it.

signal finished()

const SECONDS := 5.0
const CANTER := 10.0
## Where the camera rides: beside the horse, a little behind and above it.
const SIDE := 7.5
const BACK := 4.0
const UP := 2.4

var director: RoadDirector
var _horse: Node3D
var _art: MountArt
var _cameras: Array[Camera3D] = []
var _points := PackedVector3Array()
var _start := 0
var _along := 0.0
var _t := 0.0
var _ended := false


func stage(p_director: RoadDirector) -> void:
	director = p_director
	var vista := director.arena.vista() if director.arena != null else null
	if vista == null or vista.plan == null or vista.plan.road.size() < 2:
		_end.call_deferred()
		return
	_points = vista.plan.road
	# From beside the lists, toward the far end and on.
	for i in _points.size():
		if _points[i].z >= 0.0:
			_start = i
			break
	_horse = Node3D.new()
	_horse.name = "RideHorse"
	director.arena.add_child(_horse)
	_art = MountArt.dress(_horse)
	if _art != null:
		var worn := director.store.loadout(0) if director.store != null else Loadout.starter()
		var paint := CamoPaint.for_id(worn.horse, CamoDefinition.Slot.HORSE, MountView.HIDE_COLOUR)
		_art.paint(paint if paint != null else MountView.flat(MountView.HIDE_COLOUR))
	var rider := Node3D.new()
	rider.name = "Rider"
	_horse.add_child(rider)
	var body := RiderArt.dress(rider)
	if body != null:
		body.paint(MountView.flat(MountView.colour_of(RailsPath.LANE_A).darkened(0.45)))
	for view: PlayerView in director.split.views():
		var cam := Camera3D.new()
		cam.name = "RideCamera"
		cam.fov = 60.0
		cam.far = 12000.0
		view.lend(cam)
		_cameras.append(cam)
		if view.hud() != null:
			view.hud().visible = false
		if view.scope() != null:
			view.scope().visible = false
	if director.screen != null:
		director.screen.quiet = true
	_overlay(true)
	_place(0.0)
	print("[road] the ride · %d points" % _points.size())


func _process(delta: float) -> void:
	if _ended or _points.is_empty():
		return
	_t += delta
	_along += CANTER * delta
	_place(delta)
	if _t >= SECONDS:
		_end()


## The horse at [member _along] metres down the road from where it starts, and the cameras beside it.
func _place(delta: float) -> void:
	var left := _along
	var i := _start
	while i < _points.size() - 2 and left > _points[i].distance_to(_points[i + 1]):
		left -= _points[i].distance_to(_points[i + 1])
		i += 1
	var a := _points[i]
	var b := _points[mini(i + 1, _points.size() - 1)]
	var ahead := (b - a)
	ahead.y = 0.0
	ahead = ahead.normalized() if ahead.length() > 0.01 else Vector3.BACK
	var at := a.lerp(b, clampf(left / maxf(0.01, a.distance_to(b)), 0.0, 1.0))
	_horse.global_transform = Transform3D(Basis.looking_at(ahead, Vector3.UP), at)
	if _art != null:
		_art.drive(CANTER, _along, true, delta)
	var side := ahead.cross(Vector3.UP).normalized()
	for cam in _cameras:
		cam.global_position = at + side * SIDE - ahead * BACK + Vector3.UP * UP
		cam.look_at(at + ahead * 2.0 + Vector3.UP * 1.6, Vector3.UP)


## The F3 report off the screen while the ride plays, and back as it was after.
func _overlay(hide: bool) -> void:
	var overlay := director.grounds.get_node_or_null(^"DebugOverlay") as CanvasLayer \
		if director != null and director.grounds != null else null
	if overlay == null:
		return
	if hide:
		overlay.set_meta(&"was", overlay.visible)
		overlay.visible = false
	elif overlay.has_meta(&"was"):
		overlay.visible = bool(overlay.get_meta(&"was"))


func _input(event: InputEvent) -> void:
	if _ended or _t < 0.3:
		return
	if (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) \
			and event.is_pressed() and not event.is_echo():
		get_viewport().set_input_as_handled()
		_end()


func _end() -> void:
	if _ended:
		return
	_ended = true
	var views: Array[PlayerView] = []
	if director != null and director.split != null:
		views = director.split.views()
	for i in views.size():
		views[i].give_back(_cameras[i] if i < _cameras.size() else null)
		if views[i].hud() != null:
			views[i].hud().visible = true
		if views[i].scope() != null:
			views[i].scope().visible = true
	if director != null and director.screen != null:
		director.screen.quiet = false
	_overlay(false)
	if _horse != null:
		_horse.queue_free()
	finished.emit()
