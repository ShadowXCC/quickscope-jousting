extends RefCounted
class_name RailsPath
## Turns a rider's rails state into a place in the world.
##
## The horse is on rails (docs/DESIGN.md, "Horse control"), so a rider's
## position is not simulated as free movement - it is three scalars sampled
## along a lane. That is what makes the netcode cheap: the whole movement state
## is a handful of floats, and prediction is exact rather than approximate.
##
## [b]Two things are numbered 0 and 1 here, and keeping them apart is the whole
## of M3's geometry.[/b]
##
## [br]- A [b]lane[/b] is who you are. It is handed out with a peer id, seeds the
##   rifle's sway, keys the rewind history and never changes for the life of a
##   rider.
## [br]- A [b]side[/b] is where you are: which half of the arena you are riding,
##   and therefore which way you are pointing. It changes at every turnaround.
##
## On the first pass they are the same number, which is why
## [method side_for] is the identity at pass 0 and why nothing about M1 or M2 had
## to know the difference.
##
## Side geometry, matching [ArenaLayout]: the tilt runs along Z at x = 0. Side A
## is at x < 0 riding toward +Z, side B is at x > 0 riding toward -Z. [b]A side
## is only ever ridden in one direction[/b], so the tilt is on the rider's left
## on every pass, and the local frame's +X always points away from it - which is
## what the hitboxes, the sight offset and the lean sign are all written in
## terms of.
##
## [b]distance[/b] is metres ridden from that side's own start, 0..lane_length.
## [b]lateral[/b] is metres from the tilt plane, always positive, so the two
## sides are mirror images and one set of numbers describes both.

const LANE_A := 0
const LANE_B := 1

var layout: ArenaLayout


static func with_layout(arena: ArenaLayout) -> RailsPath:
	var p := RailsPath.new()
	p.layout = arena
	return p


## Which side of the tilt a rider rides on a given pass.
##
## [b]Riders swap sides at every turnaround[/b], wheeling around the end of the
## tilt (docs/DESIGN.md, "Lane geometry": they pass left shoulder to left
## shoulder, and that holds on every pass only if the barrier changes hands).
## Both riders swap at once, so the two are always on opposite sides and the
## pair of them occupy the same two strips of ground whichever pass it is.
##
## The alternative - ride back down your own side - puts the barrier on the
## rider's right on return passes, which means mirroring the rider's local frame
## and with it the hitboxes, the sight offset and the lean. This way the frame
## never changes and only the mapping does.
static func side_for(lane: int, pass_index: int) -> int:
	return (lane + maxi(0, pass_index)) % 2


## Which half of the arena a side occupies: -1 for side A, +1 for side B.
static func side_x_sign(side: int) -> float:
	return -1.0 if side == LANE_A else 1.0


## Which way along Z a side is ridden: +1 for side A, -1 for side B.
static func side_z_dir(side: int) -> float:
	return 1.0 if side == LANE_A else -1.0


## The other lane, or the other side. The arena is a duel, so this is always
## well defined.
static func opposing_lane(lane: int) -> int:
	return LANE_B if lane == LANE_A else LANE_A


static func lane_name(lane: int) -> String:
	return "A" if lane == LANE_A else "B"


## Where a side's rail begins, in world Z.
func start_z(side: int) -> float:
	return -side_z_dir(side) * layout.lane_length * 0.5


## World position of a rider at [param distance] along [param side], sitting
## [param lateral] metres from the tilt. Y is the ground; riders sit on it.
func position_at(side: int, distance: float, lateral: float) -> Vector3:
	return Vector3(
		side_x_sign(side) * lateral,
		0.0,
		start_z(side) + side_z_dir(side) * distance,
	)


## Yaw a rider faces while riding a side, in radians. Godot's forward is -Z, so
## side A - which rides toward +Z - is turned around.
func heading_yaw(side: int) -> float:
	return PI if side == LANE_A else 0.0


## The distance on the far side that stands at the same place on the ground.
##
## [b]What a turnaround does to the number.[/b] A rider that has ridden
## [param distance] up one side is, after swapping to the other, the same
## distance from the far end - so the world position is unchanged and only the
## coordinate it is expressed in has moved. The two sides start from opposite
## ends, which is what makes this its own inverse.
func mirrored_distance(distance: float) -> float:
	return layout.lane_length - distance


## Clamp a lateral offset into the lane: no closer to the tilt than the rider's
## clearance, no further out than the lane is wide.
func clamp_lateral(lateral: float) -> float:
	return clampf(lateral, layout.rider_clearance, layout.lane_width)


func clamp_distance(distance: float) -> float:
	return clampf(distance, 0.0, layout.lane_length)


## Where each rider starts so that they are [param separation] metres apart,
## centred on the arena. Both sides start at the same distance by symmetry.
func start_distance(separation: float) -> float:
	return maxf(0.0, (layout.lane_length - separation) * 0.5)


## Metres still between two riders closing on each other. Negative once they
## have crossed, which is what [method RoundFlow.has_crossed] keys off.
##
## [b]One formula for every pass.[/b] The two riders are always on opposite
## sides, and each measures its distance from its own side's start, so the sum
## of the two distances is how much of the arena they have used up between them
## - whichever pass it is and whichever way round they swapped.
func separation_between(distance_a: float, distance_b: float) -> float:
	return layout.lane_length - distance_a - distance_b


## Metres of ground between two riders, whichever side of each other they are.
##
## What a player means by "the gap", and what the ammo thresholds and the turn
## are measured in. The sign above says which side of the crossing the pair are
## on; this says how far apart they are.
func gap_between(distance_a: float, distance_b: float) -> float:
	return absf(separation_between(distance_a, distance_b))
