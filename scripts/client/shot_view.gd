extends Node3D
class_name ShotView
## Tracers and impacts: what a shot looks like.
##
## Hung off [MatchSim]'s two shot signals, and the split between them matters.
##
## [br]- [signal MatchSim.shot_fired] fires on the shooter's own machine the
##   instant it pulls the trigger, carrying its own prediction. That is what the
##   tracer and the muzzle report are drawn from, because a shot that flashes a
##   round trip after the trigger does not feel like a rifle.
## [br]- [signal MatchSim.shot_resolved] carries the host's answer, on every
##   peer. That is what the impact and the hit marker are drawn from, because
##   those are claims about what happened, and the only peer entitled to make
##   one is the host.
##
## An opponent's shots arrive only through the second signal, so those get their
## tracer there - which is also honest about what a client knows: you see
## incoming fire when your machine learns of it, not before.
##
## Pooled rather than instanced per shot. A bolt cycle is 900 ms and there are
## two riders, so this never needs to be large; what it must not do is allocate
## meshes and materials in the middle of a pass.

## How long a tracer stays up, in seconds. Short: it is a streak, not a laser.
@export var tracer_time := 0.09
## How long an impact mark stays up, in seconds.
@export var impact_time := 0.6
## Pool size per kind.
@export var pool_size := 12

const TRACER_COLOUR := Color(1.0, 0.86, 0.55)
const IMPACT_RIDER := Color(0.95, 0.25, 0.22)
const IMPACT_WORLD := Color(0.75, 0.72, 0.66)

## Where a hit marker goes, by target id: the scope of the player who fired.
##
## [b]Keyed by chair rather than held as one scope, which is the M6 change.[/b] A
## hit marker is the one thing here that belongs to a [i]player[/i] and not to
## the world - tracers and impacts are things everyone in the arena can see. With
## a splitscreen pair, flashing "the" scope would put the second player's hit
## marker on the first player's screen, which is worse than showing none: it
## would tell somebody they had hit something when they had not fired.
var scopes := {}

## The lanes this machine is riding for, so its own shots can be told from the
## other team's. Empty until a chair is assigned, one lane for an ordinary peer,
## and two for a couch duel - which is why it is a list.
var local_lanes: Array[int] = []

var _tracers: Array[MeshInstance3D] = []
var _impacts: Array[MeshInstance3D] = []
# node -> Vector2(seconds of life left, seconds it started with). The total is
# kept so a tracer and an impact can fade over their own lifetimes rather than
# over a shared one.
var _alive := {}


func _ready() -> void:
	for i in pool_size:
		_tracers.append(_make_tracer())
		_impacts.append(_make_impact())


func attach(sim: MatchSim) -> void:
	sim.shot_fired.connect(_on_shot_fired)
	sim.shot_resolved.connect(_on_shot_resolved)


func _make_tracer() -> MeshInstance3D:
	var mesh := BoxMesh.new()
	# Unit length in Z, scaled to the shot; thin enough to read as a streak and
	# thick enough to be visible at all, which a 1 px line is not.
	mesh.size = Vector3(0.035, 0.035, 1.0)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _glow(TRACER_COLOUR)
	node.visible = false
	add_child(node)
	return node


func _make_impact() -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 8
	mesh.rings = 4
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _glow(IMPACT_WORLD)
	node.visible = false
	add_child(node)
	return node


func _glow(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	# Tracers and impacts are read against the sky as often as against the
	# ground, so they must not be culled by facing or hidden by the horse they
	# just hit.
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Draw a shot that is not arriving from the simulation: the [Killcam] replaying
## the round that ended a round, from the host's own record of it.
##
## Goes through the same tracer and impact as a live shot, because the shot
## dictionary is the same dictionary - the authoritative one, with the origin and
## the impact point the host resolved. A replay that drew its own line would be
## showing a shot nobody fired.
func replay(shot: Dictionary) -> void:
	_tracer(shot)
	_impact(shot)


func _on_shot_fired(shot: Dictionary) -> void:
	_tracer(shot)


func _on_shot_resolved(shot: Dictionary) -> void:
	if shot.get("reject", "") != "":
		return
	# The shooter already drew its own tracer when it pulled the trigger.
	if not local_lanes.has(int(shot.get("lane", -1))):
		_tracer(shot)
	_impact(shot)

	# A rider, or a standing dummy (M7). A dummy is nobody's rider and takes no
	# damage, but it is a body that was hit, and telling the player so is the
	# entire reason to stand one at a known range.
	if int(shot.get("target", -1)) < 0 and int(shot.get("dummy", -1)) < 0:
		return
	# To the chair that fired it, if that chair is at this machine. The host
	# resolved the shot for a seat and not for a team, which is what makes this
	# answerable at all.
	var shooter := int(shot.get("shooter", -1))
	var scope := scopes.get(shooter) as ScopeController
	if scope != null:
		scope.flash_hit()


func _tracer(shot: Dictionary) -> void:
	var origin: Vector3 = shot.get("origin", Vector3.ZERO)
	var point: Vector3 = shot.get("point", origin)
	var span := point - origin
	var length := span.length()
	if length <= 0.01:
		return
	var node := _take(_tracers)
	if node == null:
		return
	# Oriented and stretched in one transform rather than with look_at, which
	# rebuilds the basis from scratch and would throw the length away.
	var forward := span / length
	var up := Vector3.UP if absf(forward.y) < 0.99 else Vector3.RIGHT
	node.global_transform = Transform3D(
		Basis.looking_at(forward, up).scaled(Vector3(1.0, 1.0, length)),
		origin + span * 0.5)
	node.visible = true
	_alive[node] = Vector2(tracer_time, tracer_time)


func _impact(shot: Dictionary) -> void:
	if int(shot.get("zone", Hitboxes.ZONE_NONE)) == Hitboxes.ZONE_NONE:
		return
	var node := _take(_impacts)
	if node == null:
		return
	var on_rider := int(shot.get("target", -1)) >= 0 or int(shot.get("dummy", -1)) >= 0
	(node.material_override as StandardMaterial3D).albedo_color = IMPACT_RIDER if on_rider else IMPACT_WORLD
	node.scale = Vector3.ONE
	node.global_position = shot.get("point", Vector3.ZERO)
	node.visible = true
	_alive[node] = Vector2(impact_time, impact_time)


## Oldest in use is reclaimed when the pool is dry, so a burst of shots degrades
## by cutting one short rather than by dropping the newest - the one being
## looked at.
func _take(pool: Array[MeshInstance3D]) -> MeshInstance3D:
	for node in pool:
		if not _alive.has(node):
			return node
	var oldest: MeshInstance3D = null
	for node in pool:
		if oldest == null or (_alive[node] as Vector2).x < (_alive[oldest] as Vector2).x:
			oldest = node
	return oldest


func _process(delta: float) -> void:
	for node: MeshInstance3D in _alive.keys():
		var life := _alive[node] as Vector2
		var left := life.x - delta
		if left <= 0.0:
			node.visible = false
			_alive.erase(node)
			continue
		_alive[node] = Vector2(left, life.y)
		var material := node.material_override as StandardMaterial3D
		var colour := material.albedo_color
		colour.a = clampf(left / maxf(0.001, life.y), 0.0, 1.0)
		material.albedo_color = colour
