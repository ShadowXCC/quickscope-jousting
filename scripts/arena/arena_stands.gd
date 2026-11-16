extends Node3D
class_name ArenaStands
## The stands and the people in them (M20, docs/DESIGN.md "The crowd"): seen, beside the pavilions,
## as full as the rules' crowd says - none in a Duel or the Training Yard, a gallery online, on the
## couch and behind the menus, the most in a tourney.
##
## [b]Its own node, outside the dressing[/b] (decided at planning), so tools/ground_check.sh's
## counts of the dressing do not move. It goes up behind the world's veil with everything else.
##
## [b]Two batches a stand[/b]: the timber, and one MultiMesh of spectators per side of the lists, so
## a side's hats take its lane's colour with one material. The crowd's excitement is one number,
## eased toward what the last reaction asked for and set on every spectator material each frame.

## How fast excitement falls back, per second.
const SETTLE := 0.55
const SEEN_M := 900.0

var level := 0
## How full the level is (M21), see [method CrowdSpec.filled].
var fill_scale := 1.0
var excite := 0.0
var spectators := 0

var _layout: ArenaLayout
var _materials: Array[ShaderMaterial] = []
var _held := 0.0
var _target := 0.0
var _batches: Array[Node3D] = []
var _said := false


func _init() -> void:
	name = "Stands"


func setup(layout: ArenaLayout) -> void:
	_layout = layout


## Put the stands up for crowd [param p_level] (0 none .. 3 a final), [param p_scale] full, or
## take them down.
func set_level(p_level: int, p_scale := 1.0) -> void:
	p_level = clampi(p_level, 0, CrowdSpec.FILL.size() - 1)
	p_scale = clampf(p_scale, 0.1, 1.0)
	# Said once even when nobody is watching: the checks read "stands: none" off a Duel.
	if _said and p_level == level and is_equal_approx(p_scale, fill_scale):
		return
	_said = true
	level = p_level
	fill_scale = p_scale
	for node in _batches:
		node.queue_free()
	_batches.clear()
	_materials.clear()
	spectators = 0
	if level == 0 or _layout == null:
		print("[crowd] stands: none")
		return
	if not ArtLibrary.available():
		# Nothing to draw (a headless peer, the greybox), but the count is still said: the checks
		# read how full the stands are off this line.
		var stands_at := CrowdSpec.stands(_layout.lane_length * 0.5, _layout.lane_width)
		for i in stands_at.size():
			for j in CrowdSpec.seats(stands_at[i][0], stands_at[i][1]).size():
				if CrowdSpec.filled(i, j, level, fill_scale):
					spectators += 1
		print("[crowd] stands: level %d · %d spectators in %d stands" % [level, spectators,
			stands_at.size()])
		return
	var stand_mesh := _load(CrowdSpec.STAND)
	var person := _load(CrowdSpec.SPECTATOR)
	if stand_mesh == null or person == null:
		return
	_paint_stand(stand_mesh)
	var timber: Array[Transform3D] = []
	var by_side := {-1.0: [], 1.0: []}
	var stands := CrowdSpec.stands(_layout.lane_length * 0.5, _layout.lane_width)
	for i in stands.size():
		var centre: Vector3 = stands[i][0]
		var side: float = stands[i][1]
		timber.append(Transform3D(Basis.IDENTITY if side > 0.0 else Basis(Vector3.UP, PI), centre))
		var seats := CrowdSpec.seats(centre, side)
		for j in seats.size():
			if CrowdSpec.filled(i, j, level, fill_scale):
				(by_side[side] as Array).append([seats[j], CrowdSpec.clothes_for(i, j), i * 1000 + j])
	_batch("StandTimber", stand_mesh, timber, [], null)
	for side: float in by_side:
		var lane := RailsPath.LANE_A if side < 0.0 else RailsPath.LANE_B
		var people: Array = by_side[side]
		spectators += people.size()
		_batch("Crowd%s" % RailsPath.lane_name(lane), person, [], people, lane)
	print("[crowd] stands: level %d · %d spectators in %d stands" % [level, spectators, stands.size()])


func _load(part: StringName) -> ArrayMesh:
	var path := "res://resources/art/generated/tourney/%s.tres" % part
	return load(path) as ArrayMesh if ResourceLoader.exists(path) else null


func _paint_stand(mesh: ArrayMesh) -> void:
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, ArtLibrary.scenery(DressingSpec.TIMBER))
	if mesh.get_surface_count() > 1:
		mesh.surface_set_material(1, ArtLibrary.scenery(DressingSpec.CANVAS))


func _batch(id: String, mesh: Mesh, poses: Array[Transform3D], people: Array, lane: Variant) -> void:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	var crowd := lane != null
	multi.use_colors = crowd
	multi.use_custom_data = crowd
	multi.mesh = mesh
	multi.instance_count = people.size() if crowd else poses.size()
	if crowd:
		for i in people.size():
			var seat: Array = people[i]
			multi.set_instance_transform(i, seat[0] as Transform3D)
			multi.set_instance_color(i, seat[1] as Color)
			var h := CrowdSpec._hash(int(seat[2]))
			multi.set_instance_custom_data(i, Color(float(h % 997) / 997.0,
				float((h >> 10) % 101) / 101.0, float(lane), 0.0))
	else:
		for i in poses.size():
			multi.set_instance_transform(i, poses[i])
	var node := MultiMeshInstance3D.new()
	node.name = id
	node.multimesh = multi
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = SEEN_M
	if crowd:
		var clothes := _crowd_material(true, Color.WHITE)
		var hat := _crowd_material(false, CrowdSpec.hat_for(int(lane)))
		node.material_override = null
		# One mesh, two surfaces: clothes from the instance, the hat in the side's colour.
		var dressed := (mesh as ArrayMesh).duplicate() as ArrayMesh
		dressed.surface_set_material(0, clothes)
		if dressed.get_surface_count() > 1:
			dressed.surface_set_material(1, hat)
		multi.mesh = dressed
	add_child(node)
	_batches.append(node)


func _crowd_material(clothed: bool, colour: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/crowd.gdshader")
	m.set_shader_parameter(&"albedo", colour)
	m.set_shader_parameter(&"clothed", 1.0 if clothed else 0.0)
	m.set_shader_parameter(&"shoulder", CrowdSpec.SHOULDER)
	_materials.append(m)
	return m


## Something happened: the crowd gets at least this excited, for a moment.
func cheer(amount: float, hold := 1.2) -> void:
	_target = maxf(_target, clampf(amount, 0.0, 1.0))
	_held = maxf(_held, hold)


## On their feet and staying there (the ceremony).
func on_feet(amount: float) -> void:
	cheer(amount, 30.0)


func _process(delta: float) -> void:
	if _held > 0.0:
		_held -= delta
	else:
		_target = maxf(0.0, _target - SETTLE * delta)
	excite = lerpf(excite, _target, 1.0 - exp(-6.0 * delta))
	for m in _materials:
		m.set_shader_parameter(&"excite", excite)
