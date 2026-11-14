extends RefCounted
class_name StaticWorld
## The arena as solid boxes: what stops a shot that is not a rider.
##
## [b]Analytic, not a physics query - a deliberate change from docs/DESIGN.md.[/b]
## The plan has static geometry resolved with an ordinary
## [method PhysicsDirectSpaceState3D.intersect_ray], on the grounds that it does
## not move so it needs no rewinding. That is true, but it buys a dependency on
## the physics world for the one part of hit registration that could do without
## one, and the cost shows up in three places that matter here:
##
## [br]1. [b]The space state is not reliably reachable outside the physics
##    step.[/b] netfox's tick loop is not the physics loop, so a shot resolves
##    in the middle of a frame rather than inside [method Node._physics_process].
## [br]2. [b]It would split the resolution in two.[/b] Riders are resolved
##    analytically and have to be; mixing a physics query into the same shot
##    means two different notions of "nearest" to reconcile, and a unit test
##    that can only cover half of it.
## [br]3. [b]The arena is already data.[/b] [ArenaBuilder] generates the grounds
##    from an [ArenaLayout], so the boxes are known numbers before any node
##    exists. Deriving the occluders from the same resource makes them exact and
##    testable with no scene at all.
##
## The drift this would otherwise invite is closed by inverting the dependency:
## [ArenaBuilder] builds its meshes and collision [i]from this list[/i], so the
## thing you see, the thing you ride into and the thing that stops a bullet are
## one set of numbers. M3's gaps and obstacles get added here and appear in all
## three at once.
##
## Collision shapes are still built by [ArenaBuilder], because riders are not
## the only thing in the world and the ordinary physics world is still what
## anything non-ballistic will use.

## Range marker posts are not in here. They have no collision in [ArenaBuilder]
## either, which is the same decision made twice: they stand at the outer edge
## of the lane purely to make closing speed legible, and a shot clipping one at
## 400 m would be a baffling way to lose a duel.

const ID_GROUND := &"Ground"
const ID_TILT := &"TiltBarrier"
const ID_RAIL_LEFT := &"OuterRailL"
const ID_RAIL_RIGHT := &"OuterRailR"


## One solid box, axis aligned. [member half] is half-extents, matching
## [BoxShape3D] conventions once doubled.
class Box extends RefCounted:
	var id: StringName
	var centre: Vector3
	var half: Vector3

	static func of(p_id: StringName, p_centre: Vector3, p_size: Vector3) -> Box:
		var box := Box.new()
		box.id = p_id
		box.centre = p_centre
		box.half = p_size * 0.5
		return box

	## Full size, for whoever is building a mesh or a collision shape.
	func size() -> Vector3:
		return half * 2.0


var layout: ArenaLayout
## The boxes that never move or change size: the ground and the outer rails.
## The barrier is not among them - see [method tilt_box].
var boxes: Array[Box] = []


static func from_layout(arena: ArenaLayout) -> StaticWorld:
	var world := StaticWorld.new()
	world.layout = arena
	world.boxes = build_boxes(arena)
	return world


## The barrier, at a given length, or null for no barrier at all.
##
## [b]Built on demand rather than kept in the list, because it changes.[/b] The
## tilt is exactly as long as the pass being ridden and is withdrawn altogether
## during a turnaround (see [method RoundFlow.barrier_length_at]), so a shot has
## to be resolved against the barrier as it stood on the tick it was fired. The
## length is therefore an argument to every query here, and the shooter and the
## host derive it from the same shared timeline - the same way they already agree
## about a rider's side and heading.
static func tilt_box(arena: ArenaLayout, length: float) -> Box:
	if length <= 0.0:
		return null
	return Box.of(ID_TILT,
		Vector3(0.0, arena.tilt_height * 0.5, 0.0),
		Vector3(arena.tilt_thickness, arena.tilt_height,
			minf(length, arena.lane_length)))


## The arena's unchanging solid geometry, in the order it is tested. Ground
## first because it is the one almost every stray shot ends up in.
static func build_boxes(arena: ArenaLayout) -> Array[Box]:
	var out: Array[Box] = []

	# The ground, given real thickness rather than left a plane so that a shot
	# into it stops somewhere definite. From M17 it is the whole flat field, a
	# hundred metres past each rail and each end of the lane, in every world: the
	# hills beyond it are scenery, and a round that clears the field flies on.
	var width := (arena.lane_width + arena.ground_margin) * 2.0
	var length := arena.lane_length + arena.ground_margin * 2.0
	out.append(Box.of(ID_GROUND, Vector3(0.0, -0.5, 0.0), Vector3(width, 1.0, length)))

	# The tilt barrier is deliberately absent here: it is as long as the pass
	# and gone during a turnaround, so it is built per query by tilt_box above.

	# Outer rails, so a rider can see where the lane ends without looking down.
	for side: float in [-1.0, 1.0]:
		out.append(Box.of(ID_RAIL_LEFT if side < 0.0 else ID_RAIL_RIGHT,
			Vector3(side * arena.lane_width, 0.45, 0.0),
			Vector3(0.25, 0.9, arena.lane_length)))

	return out


## Keep the nearest solid surface along the ray in [param best], if it is nearer
## than whatever rider is already in there.
##
## Each box hands its own id to the hit (v0.13.3). Every solid here still
## answers [constant Hitboxes.ZONE_WORLD] - a round into the arena stops, and
## that is all the sim needs to know - but which solid it was is the difference
## between stone and wood to the ear, and the ids were being built and then
## dropped on the floor.
##
## [param tilt_length] is how long the barrier was on the tick being resolved;
## zero means there was none, which is the case through a turnaround.
func consider(best: Hitboxes.Hit, origin: Vector3, dir: Vector3, tilt_length: float) -> void:
	for box in boxes:
		Hitboxes.consider(best, RayMath.ray_aabb(origin, dir, box.centre, box.half),
			Hitboxes.ZONE_WORLD, -1, -1, -1, box.id)
	var tilt := tilt_box(layout, tilt_length)
	if tilt != null:
		Hitboxes.consider(best, RayMath.ray_aabb(origin, dir, tilt.centre, tilt.half),
			Hitboxes.ZONE_WORLD, -1, -1, -1, tilt.id)


## Distance to the nearest solid surface, or [constant RayMath.MISS]. For tests
## and for anything that only wants to know whether the line of sight is clear.
func ray(origin: Vector3, dir: Vector3, max_range: float, tilt_length: float) -> float:
	var best := Hitboxes.Hit.new()
	best.distance = max_range
	consider(best, origin, dir, tilt_length)
	return best.distance if best.zone != Hitboxes.ZONE_NONE else RayMath.MISS


## Whether anything solid stands between two points. The tilt-blocks-low-shots
## rule, asked as a question.
func is_clear(from: Vector3, to: Vector3, tilt_length: float) -> bool:
	var span := to - from
	var range_m := span.length()
	if range_m <= 0.0:
		return true
	return not RayMath.is_hit(ray(from, span / range_m, range_m, tilt_length))
