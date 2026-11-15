extends RefCounted
class_name RiderFall
## A killed rider leaving the horse: slumped, toppled, on the ground (v0.18.2).
##
## [b]Why it exists.[/b] docs/DESIGN.md's handoff reads "the corpse falls and
## the survivor slides back into the saddle", and until v0.18.2 only the second
## half was built: the dead primary stayed slumped in the saddle and the
## survivor reseated into the same space. Every dead rider now falls, in 1v1
## too, so a death reads the same whichever chair it was.
##
## [b]Drawing only, and a function of time since the death.[/b] A dead rider has
## no hitboxes ([LagCompensation] skips the dead), so nothing here can
## change a shot. It is written as a pure function of the seconds since the
## death tick rather than integrated per frame, so the killcam replays the same
## fall the match drew, and a client that learns of a death late joins it in
## progress instead of starting it over.
##
## [b]Paced off the reseat delay.[/b] The phases are fractions of
## [member RoundTuning.reseat_ms], so the saddle is empty before the survivor
## arrives however that netcode number is retuned.
##
## Directions are the mount's: +X points away from the tilt, -Z is forward. A
## [param side] of +1 falls outward, -1 toward the tilt.

## How far the body folds over at the hips, in radians, and how much of that
## leans it toward the side it will fall.
const SLUMP := 0.6
const SLUMP_LEAN := 0.7

## The phases, as fractions of the reseat delay: slumped in the saddle until
## [constant TOPPLE_AT], on the ground at [constant LANDED_AT].
const TOPPLE_AT := 0.3
const LANDED_AT := 0.8

## Where the hip comes to rest, from the line of the saddle, in metres: far
## enough out that the feet, which point back toward the horse, clear its hooves.
const REST_LATERAL := 1.5
## The torso's radius ([constant Hitboxes.TORSO_RADIUS]), so it lies on the
## ground rather than in it.
const REST_HEIGHT := 0.3
## How far the head is swung back from straight out, radians.
const REST_TRAIL := deg_to_rad(50.0)
## Seconds the body skids before it stops.
const SKID_S := 1.0

## How far past the saddle line the fallen figure reaches, to the top of its
## head, in metres. Used only to keep it off the barriers.
const REACH := 2.5
## Clear air between a fallen body and a barrier, in metres.
const BARRIER_MARGIN := 0.3
## The outer rails' thickness: see [StaticWorld].
const RAIL_THICKNESS := 0.25


## Seconds after the death the body leaves the saddle.
static func topple_at(reseat_s: float) -> float:
	return TOPPLE_AT * reseat_s


## How far folded the body is at [param t] seconds after the death, radians.
##
## Eased in over the slump, then let go through the topple so that it lands
## straight. [b]The first build held the fold all the way down,[/b] and on the
## ground the bent torso pointed a third of a radian into the lists: the render
## showed a pair of boots and nothing else.
static func slump_at(t: float, reseat_s: float) -> float:
	var t0 := topple_at(reseat_s)
	var t1 := LANDED_AT * reseat_s
	if t <= 0.0:
		return 0.0
	if t < t0:
		var u := t / t0
		return SLUMP * (1.0 - (1.0 - u) * (1.0 - u))
	if t < t1:
		return SLUMP * (1.0 - smoothstep(t0, t1, t))
	return 0.0


## The fold's rotation for [param amount] of slump, leaning toward [param side].
static func fold_rotation(amount: float, side: float) -> Vector3:
	return Vector3(-amount, 0.0, -side * amount * SLUMP_LEAN)


## Which way the rider in [param target_id] falls when it dies at
## [param death_tick]: +1 away from the tilt, -1 toward it.
##
## [b]Rolled, but rolled the same everywhere.[/b] A hash of the death rather
## than a random number, so both peers, both halves of a splitscreen and the
## killcam all see the body go the same way. If the rolled side would land it
## in the tilt or on the outer rail, it falls the other way.
static func side_for(death_tick: int, target_id: int, lateral: float,
		layout: ArenaLayout) -> float:
	var rolled := 1.0 if _roll(death_tick, target_id) else -1.0
	if layout == null:
		return rolled
	var tilt_ok := lateral - REACH >= layout.tilt_thickness * 0.5 + BARRIER_MARGIN
	var rail_ok := lateral + REACH <= layout.lane_width - RAIL_THICKNESS * 0.5 - BARRIER_MARGIN
	if rolled < 0.0 and not tilt_ok and rail_ok:
		return 1.0
	if rolled > 0.0 and not rail_ok and tilt_ok:
		return -1.0
	return rolled


static func _roll(death_tick: int, target_id: int) -> bool:
	# Knuth's multiplicative hash, so neighbouring ticks do not alternate.
	var h := (death_tick * 2654435761 + target_id * 40503) & 0xffffffff
	return ((h >> 16) & 1) == 1


## Where the figure is drawn [param t] seconds after the death, in world space,
## once it has left the saddle.
##
## [param start] is the figure's transform at the moment it toppled, slump
## included, and [param velocity] the horse's at that moment. The hip - the
## fold's pivot, [constant FigureSpec.RIDER_HIP] - falls under gravity to the
## ground beside the horse while the body rolls over; then it skids to a stop.
## Before [method topple_at] this is [param start].
static func pose(start: Transform3D, velocity: Vector3, side: float, t: float,
		reseat_s: float) -> Transform3D:
	var t0 := topple_at(reseat_s)
	if t <= t0:
		return start
	var t1 := LANDED_AT * reseat_s
	var hip0 := start * FigureSpec.RIDER_HIP
	var heading := heading_basis(start.basis)
	var flat := Vector3(velocity.x, 0.0, velocity.z)

	var u := clampf((t - t0) / maxf(t1 - t0, 0.001), 0.0, 1.0)
	# Out over the flank first, and down faster as it goes: a topple, then a drop.
	var out := heading.x * side * REST_LATERAL * smoothstep(0.0, 1.0, u)
	var drop := Vector3(0.0, (REST_HEIGHT - hip0.y) * u * u, 0.0)
	var carried := flat * (minf(t, t1) - t0)
	if t > t1:
		var skid := minf(t - t1, SKID_S)
		carried += flat * (skid - skid * skid / (2.0 * SKID_S))
	var hip := hip0 + out + drop + carried

	var rest := rest_basis(heading, side)
	var turned := start.basis.get_rotation_quaternion().slerp(
		rest.get_rotation_quaternion(), u * u)
	var basis := Basis(turned)
	return Transform3D(basis, hip - basis * FigureSpec.RIDER_HIP)


## How a fallen body lies: face down, its head out to [param side] and swung a
## little back, in the frame of a horse heading along [param heading].
##
## [b]Face down, because of what the figure is.[/b] It is authored in the
## saddle: the arms reach forward for the rifle and the legs straddle a horse.
## Face down, the arms go under the chest and the straddle lies flat on the
## ground. On its side one leg stood in the air, and face up both arms did.
## From upright this is a roll off the side and a twist onto the front, 120
## degrees in all, so the turn between the two has one obvious path.
static func rest_basis(heading: Basis, side: float) -> Basis:
	var head := (heading.x * side * cos(REST_TRAIL) + heading.z * sin(REST_TRAIL)).normalized()
	# The figure's back (+Z) faces the sky and its chest the ground.
	var back := Vector3.UP
	return Basis(head.cross(back), head, back)


## [param basis] with its lean and pitch taken out: the way the horse was
## pointing, level.
static func heading_basis(basis: Basis) -> Basis:
	var forward := -basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		return Basis.IDENTITY
	var back := -forward.normalized()
	var right := Vector3.UP.cross(back)
	return Basis(right, Vector3.UP, back)
