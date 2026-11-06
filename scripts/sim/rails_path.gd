extends RefCounted
class_name RailsPath
## Turns a rider's rails state into a place in the world.
##
## The horse is on rails (docs/DESIGN.md, "Horse control"), so a rider's
## position is not simulated as free movement - it is three scalars sampled
## along a lane. That is what makes the netcode cheap: the whole movement state
## is a handful of floats, and prediction is exact rather than approximate.
##
## Geometry, matching [ArenaLayout]: the tilt runs along Z at x = 0. Lane A is
## at x < 0 riding toward +Z, lane B is at x > 0 riding toward -Z, so each
## rider keeps the tilt on their left.
##
## [b]distance[/b] is metres ridden from that lane's own start, 0..lane_length.
## [b]lateral[/b] is metres from the tilt plane, always positive, so the two
## lanes are mirror images and one set of numbers describes both.

const LANE_A := 0
const LANE_B := 1

var layout: ArenaLayout


static func with_layout(arena: ArenaLayout) -> RailsPath:
	var p := RailsPath.new()
	p.layout = arena
	return p


## Which side of the tilt a lane rides on: -1 for lane A, +1 for lane B.
static func lane_x_sign(lane: int) -> float:
	return -1.0 if lane == LANE_A else 1.0


## Which way along Z a lane rides: +1 for lane A, -1 for lane B.
static func lane_z_dir(lane: int) -> float:
	return 1.0 if lane == LANE_A else -1.0


## The other lane. The arena is a duel, so this is always well defined.
static func opposing_lane(lane: int) -> int:
	return LANE_B if lane == LANE_A else LANE_A


static func lane_name(lane: int) -> String:
	return "A" if lane == LANE_A else "B"


## Where a lane's rail begins, in world Z.
func start_z(lane: int) -> float:
	return -lane_z_dir(lane) * layout.lane_length * 0.5


## World position of a rider at [param distance] along [param lane], sitting
## [param lateral] metres from the tilt. Y is the ground; riders sit on it.
func position_at(lane: int, distance: float, lateral: float) -> Vector3:
	return Vector3(
		lane_x_sign(lane) * lateral,
		0.0,
		start_z(lane) + lane_z_dir(lane) * distance,
	)


## Yaw a rider faces while riding a lane, in radians. Godot's forward is -Z, so
## lane A - which rides toward +Z - is turned around.
func heading_yaw(lane: int) -> float:
	return PI if lane == LANE_A else 0.0


## Clamp a lateral offset into the lane: no closer to the tilt than the rider's
## clearance, no further out than the lane is wide.
func clamp_lateral(lateral: float) -> float:
	return clampf(lateral, layout.rider_clearance, layout.lane_width)


func clamp_distance(distance: float) -> float:
	return clampf(distance, 0.0, layout.lane_length)


## Where each rider starts so that they are [param separation] metres apart,
## centred on the arena. Both lanes start at the same distance by symmetry.
func start_distance(separation: float) -> float:
	return maxf(0.0, (layout.lane_length - separation) * 0.5)


## Metres still between two riders closing on each other. Negative once they
## have crossed, which is what the CROSS and TURN phases (M3) key off.
func separation_between(distance_a: float, distance_b: float) -> float:
	return layout.lane_length - distance_a - distance_b
