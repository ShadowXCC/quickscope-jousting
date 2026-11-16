extends Node
class_name RoadCeremony
## The capital's ceremony (M21, docs/UI_FLOW.md §4.12, "At the capital, after a win"): the
## tourney's, for the road. The pages lift, a camera sweeps round your rider with the stands on
## their feet, a trophy rises over the saddle, fanfare and airhorn, and the herald crowns you. Any
## press skips. Then RIDE ON or REST HERE.
##
## The trophy is the key to the capital in the grade's metal (M22), which then stands on the Shelf.

signal finished()

const SECONDS := 7.0
const RADIUS := 7.5
const HEIGHT := 3.2
const SPEED := 0.35
const CUP_FROM := 3.0
const CUP_TO := 4.3

var director: RoadDirector
var _cameras: Array[Camera3D] = []
var _rider: Rider
var _cup: MeshInstance3D
var _layer: CanvasLayer
var _t := 0.0
var _angle := 0.6
var _ended := false


func stage(p_director: RoadDirector) -> void:
	director = p_director
	var sim := director.sim
	_rider = sim.local_riders[0] if not sim.local_riders.is_empty() \
		else sim.rider_for_target(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY))
	if director.split != null:
		for view: PlayerView in director.split.views():
			var cam := Camera3D.new()
			cam.name = "CeremonyCamera"
			cam.fov = 55.0
			view.lend(cam)
			_cameras.append(cam)
			if view.hud() != null:
				view.hud().visible = false
			if view.scope() != null:
				view.scope().visible = false
	if director.screen != null:
		director.screen.quiet = true
	_overlay(true)
	if _rider != null and KeyArt.mesh() != null:
		# The key to the capital, in the grade's metal (M22, decided at Start M22).
		_cup = MeshInstance3D.new()
		_cup.name = "Trophy"
		KeyArt.dress(_cup, director.run.road.config.grade, true, true)
		_cup.scale = Vector3.ONE * 2.6
		_rider.add_child(_cup)
		_cup.position = Vector3(0, CUP_FROM, 0)
	var who := String(director.people_names()[0]).to_upper()
	var line := Lines.line("road", "crowned", "%s — CHAMPION OF %s") % [who,
		director.run.road.capital.to_upper()]
	print("[herald] %s" % line)
	_words(who, line)
	if director.mixer != null:
		director.mixer.play_flat(SoundBank.FANFARE, AudioMixer.HERALD)
		director.mixer.play_flat(SoundBank.AIRHORN, AudioMixer.HERALD, -4.0)
	var crowd := director.arena.get_node_or_null(^"Stands") as ArenaStands if director.arena != null else null
	if crowd != null:
		crowd.on_feet(1.0)
	if not Vista.available():
		_end.call_deferred()


func _words(who: String, line: String) -> void:
	_layer = CanvasLayer.new()
	_layer.name = "Ceremony"
	_layer.layer = RoomScreen.LAYER
	add_child(_layer)
	var root := VBoxContainer.new()
	root.theme = UiKit.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	root.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.offset_bottom = -UiKit.px(90)
	root.alignment = BoxContainer.ALIGNMENT_END
	_layer.add_child(root)
	for pair: Array in [[who, &"Title"], [line.split(" — ")[1] if line.contains(" — ") else line, &"Heading"]]:
		var l := UiKit.label(String(pair[0]), pair[1] as StringName)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_constant_override(&"outline_size", 8)
		l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
		l.add_theme_color_override(&"font_color", UiKit.SPLASH.lerp(UiKit.PARCHMENT, 0.3))
		root.add_child(l)


func _process(delta: float) -> void:
	if _ended:
		return
	_t += delta
	_angle += delta * SPEED
	var pivot := _rider.global_position if _rider != null and is_instance_valid(_rider) else Vector3.ZERO
	for cam in _cameras:
		cam.global_position = pivot + Vector3(cos(_angle) * RADIUS, HEIGHT, sin(_angle) * RADIUS)
		cam.look_at(pivot + Vector3.UP * 2.2, Vector3.UP)
	if _cup != null:
		var k := clampf(_t / 1.6, 0.0, 1.0)
		_cup.position.y = lerpf(CUP_FROM, CUP_TO, 1.0 - pow(1.0 - k, 3.0))
		_cup.rotation.y += delta * 1.4
	if _t >= SECONDS:
		_end()


func _overlay(hide: bool) -> void:
	var overlay := director.grounds.get_node_or_null(^"DebugOverlay") as CanvasLayer \
		if director.grounds != null else null
	if overlay == null:
		return
	if hide:
		overlay.set_meta(&"was", overlay.visible)
		overlay.visible = false
	elif overlay.has_meta(&"was"):
		overlay.visible = bool(overlay.get_meta(&"was"))


func _input(event: InputEvent) -> void:
	if _ended or _t < 0.4:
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
	if director.split != null:
		views = director.split.views()
	for i in views.size():
		views[i].give_back(_cameras[i] if i < _cameras.size() else null)
		if views[i].hud() != null:
			views[i].hud().visible = true
		if views[i].scope() != null:
			views[i].scope().visible = true
	if director.screen != null:
		director.screen.quiet = false
	_overlay(false)
	if _cup != null:
		_cup.queue_free()
	if _layer != null:
		_layer.queue_free()
	finished.emit()
