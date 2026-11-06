extends RefCounted
class_name Hitboxes
## Where a rider can be hit, and what hitting there means.
##
## docs/DESIGN.md's damage table is by zone: head kills, torso wounds, a limb
## grazes, the horse blocks and the second's shield blocks once. So the hit
## zones are the gameplay, not decoration, and they are defined here as numbers
## rather than as colliders - see [RayMath] for why nothing here is a physics
## body.
##
## [b]The volumes mirror scenes/rider/rider.tscn.[/b] They are written as
## constants in rider-local space, taken from the greybox mesh transforms, so
## that what you shoot at is what you see. They are constants and not an
## exported resource on purpose: unlike the tuning numbers, these are not
## balance dials - they are a description of a model, and when M11 replaces the
## greybox with real art the model and these move together or the game lies.
##
## [b]A rider's pose is derived, not stored.[/b] Everything here takes a
## [Transform3D] built by [method pose_of] from the rails scalars - distance,
## lateral, lean - which is the whole replicated movement state. That is what
## makes rewinding cheap: [HitboxHistory] stores five floats a tick and rebuilds
## the hitboxes on demand, rather than keeping six transforms per rider per tick.
##
## [b]The legs are deliberately unreachable.[/b] A rider's legs sit inside the
## horse's capsule, so a ray reaches the horse first and resolves as
## [constant ZONE_HORSE]. That is not an oversight: docs/DESIGN.md has the horse
## body block shots and protect the rider, and a leg tucked against the flank is
## exactly that case. The reachable limbs are the arms, which sit outside the
## torso capsule above the saddle.

const ZONE_NONE := 0
const ZONE_HEAD := 1
const ZONE_TORSO := 2
const ZONE_LIMB := 3
const ZONE_HORSE := 4
## M5, when the second gets a plate to swing. Declared so the wire format and
## the damage table do not have to grow a case later.
const ZONE_SHIELD := 5
## Static arena geometry: the tilt barrier, the ground, the rails. Not a rider
## zone, but a shot has to be able to come back "stopped by the world".
const ZONE_WORLD := 6

const ZONE_NAMES := {
	ZONE_NONE: "nothing", ZONE_HEAD: "head", ZONE_TORSO: "torso",
	ZONE_LIMB: "limb", ZONE_HORSE: "horse", ZONE_SHIELD: "shield",
	ZONE_WORLD: "world",
}

## The head, as a sphere just above the torso capsule. 0.17 m: a 500 m shot has
## to put the ray inside 0.019 degrees of the centre, which is what makes the
## scope matter.
const HEAD_CENTRE := Vector3(0.0, 2.86, 0.1)
const HEAD_RADIUS := 0.17

## The torso, matching the Body capsule in rider.tscn (radius 0.32, 1.3 tall,
## centred at y 2.05): the segment between its cap centres.
const TORSO_A := Vector3(0.0, 1.72, 0.1)
const TORSO_B := Vector3(0.0, 2.38, 0.1)
const TORSO_RADIUS := 0.32

## The arms. Local +X is away from the tilt on both lanes (see [RailsPath]), so
## the +X arm is the one on the rifle, reaching across the horse's neck the way
## a lance would. Set just outside the torso radius, or they would sit inside it
## and never resolve.
const ARM_RADIUS := 0.12
const ARMS := [
	[Vector3(0.36, 2.26, -0.05), Vector3(0.40, 1.98, -0.52)],
	[Vector3(-0.36, 2.26, -0.05), Vector3(-0.40, 1.98, -0.52)],
]

## The horse: the body capsule lying along the lane, and the neck, both taken
## from rider.tscn. This is the volume that makes leaning worth its cost.
const HORSE_BODY_A := Vector3(0.0, 1.05, -0.8)
const HORSE_BODY_B := Vector3(0.0, 1.05, 0.8)
const HORSE_BODY_RADIUS := 0.55
const HORSE_NECK_A := Vector3(0.0, 1.125, -1.465)
const HORSE_NECK_B := Vector3(0.0, 1.875, -0.835)
const HORSE_NECK_RADIUS := 0.26

## The banner has no hitbox. It is a spotting aid (docs/DESIGN.md, "Spotting at
## range"), and cloth on a pole stops nothing, so shooting it has to pass
## through to whatever is behind.


## One resolved hit. Allocated once per shot, not once per test, so the rewind
## itself stays allocation-free.
class Hit extends RefCounted:
	var zone := ZONE_NONE
	## Lane of the rider hit, or -1 for the world and for a miss.
	var lane := -1
	var distance := INF
	var point := Vector3.ZERO

	func is_hit() -> bool:
		return zone != ZONE_NONE

	## Whether this is a hit on a rider, as opposed to the world or nothing.
	func is_rider() -> bool:
		return lane >= 0

	func zone_name() -> String:
		return ZONE_NAMES.get(zone, "?")

	func describe() -> String:
		if zone == ZONE_NONE:
			return "miss"
		if lane < 0:
			return "%s at %.1f m" % [zone_name(), distance]
		return "lane %s %s at %.1f m" % [RailsPath.lane_name(lane), zone_name(), distance]


## The transform a rider's hitboxes hang off, rebuilt from the rails scalars.
##
## Identical by construction to what [method Rider.apply_transform] writes onto
## the node, because a disagreement between where a rider is drawn and where it
## can be shot is the one bug this whole system exists to avoid. Lean is the
## roll, so leaning swings the rider's body down toward the tilt and brings the
## horse between them - and moves the muzzle with it.
##
## [b]Takes a side and a heading, not a lane[/b], because from M3 a rider does
## not stay on one side of the tilt: it swaps at every turnaround (see
## [method RailsPath.side_for]), and for three seconds of each one it is facing
## neither way down the lane. A rider mid-spin is a different silhouette from one
## facing down the arena, so both numbers have to be the ones the rider really
## had at that tick - which is why [HitboxHistory] stores them with the sample
## instead of deriving them again later.
static func pose_of(rails: RailsPath, side: int, distance: float, lateral: float,
		lean: float, heading: float) -> Transform3D:
	return Transform3D(
		Basis.from_euler(Vector3(0.0, heading, lean)),
		rails.position_at(side, distance, lateral),
	)


## Nearest hit on one rider, or a miss. The standalone form, for tests and for
## a client resolving against a live pose.
static func resolve_rider(origin: Vector3, dir: Vector3, pose: Transform3D, lane: int, max_range: float) -> Hit:
	var best := Hit.new()
	best.distance = max_range
	consider_rider(best, origin, dir, pose, lane)
	return settle(best, origin, dir)


## Keep the nearest hit on one rider in [param best], which may already hold a
## nearer hit on another rider or on the world.
##
## The volumes are tested in a fixed order and ties go to the first, so two
## volumes touched at exactly the same distance always resolve the same way on
## every peer. Head first is also the right priority on its own terms: a ray
## grazing the join between head and torso should be the headshot.
static func consider_rider(best: Hit, origin: Vector3, dir: Vector3, pose: Transform3D, lane: int) -> void:
	consider(best, RayMath.ray_sphere(origin, dir, pose * HEAD_CENTRE, HEAD_RADIUS), ZONE_HEAD, lane)

	consider(best, RayMath.ray_capsule(origin, dir, pose * TORSO_A, pose * TORSO_B, TORSO_RADIUS),
		ZONE_TORSO, lane)

	for arm: Array in ARMS:
		consider(best, RayMath.ray_capsule(origin, dir,
			pose * (arm[0] as Vector3), pose * (arm[1] as Vector3), ARM_RADIUS), ZONE_LIMB, lane)

	consider(best, RayMath.ray_capsule(origin, dir, pose * HORSE_BODY_A, pose * HORSE_BODY_B, HORSE_BODY_RADIUS),
		ZONE_HORSE, lane)
	consider(best, RayMath.ray_capsule(origin, dir, pose * HORSE_NECK_A, pose * HORSE_NECK_B, HORSE_NECK_RADIUS),
		ZONE_HORSE, lane)


## Keep [param candidate] if it is nearer than what is already in [param best].
## Strictly nearer, so the order volumes are tested in decides ties.
static func consider(best: Hit, candidate: float, zone: int, lane: int) -> void:
	if not RayMath.is_hit(candidate) or candidate >= best.distance:
		return
	best.distance = candidate
	best.zone = zone
	best.lane = lane


## Finish a hit: fill in the impact point, or make a miss unmistakable.
##
## Until this runs, [member Hit.distance] holds the range the ray was tested
## out to rather than a hit distance, and reading it as one is how a miss turns
## into a phantom hit at exactly maximum range.
static func settle(best: Hit, origin: Vector3, dir: Vector3) -> Hit:
	if best.zone == ZONE_NONE:
		best.distance = INF
		best.lane = -1
	else:
		best.point = origin + dir * best.distance
	return best
