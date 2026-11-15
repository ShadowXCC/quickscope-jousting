extends Node
class_name TourneyCeremony
## The champion's ceremony (M20, decided at Start M20: "in the arena"): the pages lift, the camera
## sweeps round the champion's rider with the stands on their feet, the cup rises over the saddle,
## fanfare and airhorn, and the herald crowns them. Any press skips.
##
## [b]A nod, if it was not you[/b] (decided at planning): the camera sweeps the winner if they are
## in the arena - the knight that beat you in the final - and otherwise the lists from above, under
## a line naming whoever won it.

signal finished()

const SECONDS := 7.0
const NOD_SECONDS := 4.5
const ORBIT_RADIUS := 7.5
const ORBIT_HEIGHT := 3.2
const ORBIT_SPEED := 0.35
const CUP_FROM := 3.0
const CUP_TO := 5.4

var director: TourneyDirector
var _left := 0.0
var _rig: CeremonyRig
var _cup: MeshInstance3D
var _layer: CanvasLayer
var _ended := false
var _t := 0.0


## Put it on: [param p_director]'s tourney is over.
func stage(p_director: TourneyDirector) -> void:
	director = p_director
	var t := director.tourney
	var champion := t.champion()
	var mine := t.is_person(champion)
	var rider := _rider_of(champion)
	_left = SECONDS if mine else NOD_SECONDS
	var view: PlayerView = director.split.views()[0] if director.split != null \
		and not director.split.views().is_empty() else null
	_quiet(true)
	if view != null:
		_rig = CeremonyRig.new()
		_rig.name = "CeremonyRig"
		_rig.sim = director.sim
		_rig.target = rider
		_rig.radius = ORBIT_RADIUS if rider != null else 60.0
		_rig.height = ORBIT_HEIGHT if rider != null else 34.0
		view.use_rig(_rig)
	if rider != null and mine:
		_raise_cup(rider)
	var who := t.name_of(champion, director.people_names())
	var k := t.knight_of(champion)
	var full := k.full_name() if k != null else who
	var line := (Lines.line("tourney", "crowned", "%s — CHAMPION OF %s") if mine \
		else Lines.line("tourney", "nod", "%s TAKES %s")) % [full.to_upper(), t.venue.to_upper()]
	print("[herald] %s" % line)
	print("[tourney] ceremony: %s%s" % [who, "" if mine else " (a nod)"])
	_words(full, line, mine)
	if director.mixer != null:
		director.mixer.play_flat(SoundBank.FANFARE, AudioMixer.HERALD)
		if mine:
			director.mixer.play_flat(SoundBank.AIRHORN, AudioMixer.HERALD, -4.0)
	var crowd := director.arena.get_node_or_null(^"Stands") as ArenaStands if director.arena != null else null
	if crowd != null:
		crowd.on_feet(1.0 if mine else 0.6)


## The rider of entrant [param e] in this arena, if they are riding in it.
func _rider_of(e: int) -> Rider:
	var t := director.tourney
	var sim := director.sim
	if sim == null:
		return null
	if t.is_person(e):
		var player := int(t.entrants[e].player)
		var slot := director.lineup.find(player)
		if slot >= 0 and slot < sim.local_riders.size():
			return sim.local_riders[slot]
		return sim.rider_for_target(Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY))
	var k := t.knight_of(e)
	if k == null:
		return null
	for target: Variant in sim.rules.chair_bots:
		if String(sim.rules.chair_bots[target]) == k.id:
			return sim.rider_for_target(int(target))
	return null


func _raise_cup(rider: Rider) -> void:
	var t := director.tourney
	if CupArt.mesh_for(t.config.size) == null:
		return
	_cup = MeshInstance3D.new()
	_cup.name = "Cup"
	CupArt.dress(_cup, t.config.size, t.config.grade, true, true)
	_cup.scale = Vector3.ONE * 2.6
	var light := OmniLight3D.new()
	light.name = "Glint"
	light.light_color = Color(1.0, 0.92, 0.7)
	light.light_energy = 2.0
	light.omni_range = 4.0
	light.position = Vector3(0.0, 0.6, 0.9)
	_cup.add_child(light)
	rider.add_child(_cup)
	_cup.position = Vector3(0, CUP_FROM, 0)


func _words(who: String, line: String, mine: bool) -> void:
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
		if mine:
			l.add_theme_color_override(&"font_color", UiKit.SPLASH.lerp(UiKit.PARCHMENT, 0.3))
		root.add_child(l)


func _process(delta: float) -> void:
	if _ended:
		return
	_t += delta
	if _cup != null:
		var k := clampf(_t / 1.6, 0.0, 1.0)
		_cup.position.y = lerpf(CUP_FROM, CUP_TO, 1.0 - pow(1.0 - k, 3.0))
		_cup.rotation.y += delta * 1.4
	_left -= delta
	if _left <= 0.0:
		_end()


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
	_quiet(false)
	finished.emit()


## The match's own words off the screen while the champion is crowned: the HUDs, the report and
## the room's banner.
func _quiet(on: bool) -> void:
	if director.split != null:
		for view: PlayerView in director.split.views():
			if view.hud() != null:
				view.hud().visible = not on
	if director.screen != null:
		director.screen.quiet = on
	var overlay := director.grounds.get_node_or_null(^"DebugOverlay") as CanvasLayer \
		if director.grounds != null else null
	if overlay != null:
		if on:
			overlay.set_meta(&"was", overlay.visible)
			overlay.visible = false
		elif overlay.has_meta(&"was"):
			overlay.visible = bool(overlay.get_meta(&"was"))
