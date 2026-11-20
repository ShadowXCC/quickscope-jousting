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
## [b]These volumes are the model, and the art is fitted to them.[/b] They are
## written as constants in rider-local space so that what you shoot at is what
## you see. The relationship was the other way round until M12: they were taken
## from the greybox transforms in [code]scenes/rider/rider.tscn[/code], which no
## longer exists - [code]tools/gen_art.gd[/code] now builds the figures from
## these constants, and [code]tools/pageant_report.gd[/code] measures every
## drawn vertex back against them. They are constants and not an exported
## resource on purpose: unlike the tuning numbers these are not balance dials,
## they are a description of a model.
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

## --- Seats (M5) ---
##
## [b]Two riders share a horse, and the second sits in front.[/b] A mount
## carries up to two seats: the primary in the saddle and the second over the
## withers, ahead of it. The volumes below are written once, in seat-local
## space, and a seat's own volumes are those constants translated by its offset -
## so there is one description of a rider's body and two places to stand it.
const SEAT_PRIMARY := 0
const SEAT_SECOND := 1
const SEATS := [SEAT_PRIMARY, SEAT_SECOND]
const SEATS_PER_MOUNT := 2

## Where each seat sits, in mount-local metres. Forward is -Z, so the second is
## ahead of the primary - and lower, crouched over the withers.
##
## [b]Both numbers are forced, and the height was forced the hard way.[/b]
## docs/DESIGN.md's M5 decision is that the second screens its primary's chest
## and leaves its head reachable. Two identical bodies in line cannot do that: a
## torso capsule tops out at 2.70 m and a head sphere starts at 2.69 m, so
## anything tall enough to cover the chest covers the head with it. The first
## build of this had the second sitting upright at the same height, and the test
## below found a primary that could not be shot at all from the front.
##
## Dropping the second 0.50 m fixes it, and is what the posture was anyway - a
## spotter crouched forward over the withers behind a plate, not a passenger
## sitting up straight. The silhouette then tops out at 2.53 m:
##
## [br]- the primary's head, 2.69 to 3.03 m, is clear by 0.16 m;
## [br]- its chest is screened from 1.40 m up to 2.53 m;
## [br]- a hand's breadth of its shoulder, 2.53 to 2.70 m, is clear too - about
##   as hard to hit as the head, and a wound rather than a kill.
##
## [b]And the second's own head stays reachable above the horse's neck[/b], whose
## top is 2.135 m at the withers: the crouched head runs 2.19 to 2.53 m, so
## killing the second is a real shot rather than a formality.
##
## X is zero for both, which matters: a seat offset to one side would make the
## screen depend on which side of the tilt the team were riding.
const SEAT_OFFSETS := [Vector3.ZERO, Vector3(0.0, -0.50, -0.70)]

const SEAT_NAMES := {SEAT_PRIMARY: "primary", SEAT_SECOND: "second"}


## A rider's identity: which mount, and which seat on it.
##
## [b]One number, because the rewind needs a total order.[/b]
## [method LagCompensation._resolve] considers targets in ascending order and
## breaks a distance tie in favour of whatever was tested first, so two peers
## resolving the same shot must walk the same sequence. Keying by
## [code]lane * 2 + seat[/code] means an ordinary sort of the keys produces
## mounts in lane order and, within a mount, seats front to back - which is the
## order docs/DESIGN.md fixes.
static func target_id(lane: int, seat: int) -> int:
	return lane * SEATS_PER_MOUNT + seat


static func lane_of_target(target: int) -> int:
	@warning_ignore("integer_division")
	var lane := target / SEATS_PER_MOUNT
	return lane


static func seat_of_target(target: int) -> int:
	return target % SEATS_PER_MOUNT


static func seat_name(seat: int) -> String:
	return SEAT_NAMES.get(seat, "?")


## The head, as a sphere just above the torso capsule. 0.17 m: a 500 m shot has
## to put the ray inside 0.019 degrees of the centre, which is what makes the
## scope matter.
const HEAD_CENTRE := Vector3(0.0, 2.86, 0.1)
const HEAD_RADIUS := 0.17

## The torso: the segment between the cap centres of a capsule of radius 0.32,
## 1.3 tall, centred at y 2.05. Those were the Body mesh's numbers in M1's
## greybox; they are this constant's own now, and the drawn torso is built from
## it.
const TORSO_A := Vector3(0.0, 1.72, 0.1)
const TORSO_B := Vector3(0.0, 2.38, 0.1)
const TORSO_RADIUS := 0.32

## [b]The part of the chest a level shot can actually reach.[/b]
##
## The horse's neck tops out at 2.135 m at the withers and a rifle's sight sits
## at 2.12 m, so a level shot at the capsule's [i]centre[/i] - 2.05 m - is
## stopped by the animal at every separation on the ladder: measured as
## [constant ZONE_HORSE] at 500, 380, 280, 200 and 140 m. The reachable chest is
## the band above the neck, and this is the point in the middle of it.
##
## [b]It is named because two things aim at it[/b] - [AimAssist]'s magnetism and
## M7's bots - and both were aiming at the centre. For the assist that was worse
## than a bot missing: magnetism exists so a thumbstick stays competitive
## (docs/DESIGN.md, "Rifle & quickscoping"), and it was pulling a pad player's
## reticle onto the one part of the target that is cover.
const CHEST_POINT := Vector3(0.0, 2.38, 0.1)

## The arms at rest. Local +X is away from the tilt on both lanes (see
## [RailsPath]), so the +X arm is the one on the rifle side, reaching across the
## horse's neck the way a lance would. Set just outside the torso radius, or they
## would sit inside it and never resolve.
##
## [b]Only a rider without the rifle holds them like this from M29[/b]: a second
## behind its plate, and a practice dummy. The rifle carrier's arms follow its
## rifle - see [method arms_for].
const ARM_RADIUS := 0.12
const ARMS := [
	[Vector3(0.36, 2.26, -0.05), Vector3(0.40, 1.98, -0.52)],
	[Vector3(-0.36, 2.26, -0.05), Vector3(-0.40, 1.98, -0.52)],
]

## --- The rifle in the hands (M29) ---
##
## [b]Other riders hold the rifle at the hip and shoulder it as they scope, and
## the arms follow it.[/b] docs/DESIGN.md's First person: until M29 the drawn rifle
## turned at a chest-height sight through ±170 degrees while the arms stayed laid
## along [constant ARMS], so a rider aiming sideways held a rifle nobody's hands
## were on - and the arm volumes a round resolved against were not where the
## arms were drawn. From M29 [method carry] places the rifle, [method arms_for]
## bends the arms to its grips, the drawn figure is built from the same two
## functions, and the rewind already keeps all three inputs (aim yaw, aim pitch
## and scope time; see [HitboxHistory]).
##
## Seat-local metres, the frame the rest of this file is written in.

## The shoulders the arms turn at, before the twist: the +X one first, as in
## [constant ARMS].
const SHOULDERS := [Vector3(0.26, 2.42, 0.06), Vector3(-0.26, 2.42, 0.06)]
## Shoulder to elbow and elbow to hand. A long reach, because a seated knight's
## hand has to find a fore-end 0.4 m past its face.
const UPPER_ARM := 0.36
const FOREARM := 0.38
## Where the elbows point, per arm: down, and out from the body.
const ELBOW_POLES := [Vector3(0.7, -1.0, 0.25), Vector3(-0.7, -1.0, 0.0)]
## The torso turns with the aim by half, up to 60 degrees (decided at Start M29),
## about its own axis. A torso volume is an upright capsule on that axis and the
## head a sphere on it, so the twist moves nothing a round can tell but the
## shoulders - and through them the arms.
const TWIST_SHARE := 0.5
const TWIST_MAX := PI / 3.0
const TORSO_AXIS_Z := 0.1
## Where the scope's centre rides at the hip, before the aim's yaw carries it
## round the body. Chest height and a little ahead, on the rifle side.
const RIFLE_HIP := Vector3(0.12, 2.15, -0.15)
## The two hands on the rifle, in its own frame (the scope's centre at the
## origin, forward -Z): the pistol grip and the fore-end. See [KitArt].
const GRIP_RIGHT := Vector3(0.0, -0.14, 0.02)
const GRIP_LEFT := Vector3(0.0, -0.09, -0.40)
## The scope blend by which the rifle is at the eye, co-axial with it: 0.625 is
## 160 ms of a 260 ms scope-in, before the snap window opens at 180. The
## camera's [code]position_lead[/code] did this until M29; the rifle does it now.
const SHOULDERED_AT := 0.625


## How far the torso has turned for an aim of [param aim_yaw], radians.
static func twist_for(aim_yaw: float) -> float:
	return clampf(aim_yaw * TWIST_SHARE, -TWIST_MAX, TWIST_MAX)


## How far the rifle has come up to the eye, 0 at the hip to 1 at the eye, for a
## scope blend of [param blend]. Eased, so it leaves the hip and settles on the
## eye rather than starting and stopping dead.
static func shoulder_for(blend: float) -> float:
	var t := clampf(blend / SHOULDERED_AT, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## The rifle carrier's rifle, seat-local: the basis is the aim and the origin is
## the scope's centre, which a shouldered rifle puts on [param eye].
##
## [b]The hip turns round the body with the aim[/b], so a rider aiming across or
## behind holds the rifle there rather than through its own chest.
static func carry(aim_yaw: float, aim_pitch: float, blend: float, eye: Vector3) -> Transform3D:
	var aim := Basis.from_euler(Vector3(aim_pitch, aim_yaw, 0.0))
	var axis := Vector3(0.0, 0.0, TORSO_AXIS_Z)
	var hip := axis + Basis(Vector3.UP, aim_yaw) * (RIFLE_HIP - axis)
	return Transform3D(aim, hip.lerp(eye, shoulder_for(blend)))


## The arm volumes for a rider, seat-local, as [code][from, to][/code] segments:
## for each arm, the upper arm then the forearm, the +X arm first.
##
## [b]A rider not holding the rifle keeps the rest pose[/b], [constant ARMS],
## each arm cut in two at its middle - the same volume, so a second's arms and a
## dummy's resolve as they always did.
static func arms_for(aim_yaw: float, aim_pitch: float, blend: float, eye: Vector3,
		holds_rifle: bool) -> Array:
	var out := []
	if not holds_rifle:
		for arm: Array in ARMS:
			var a: Vector3 = arm[0]
			var b: Vector3 = arm[1]
			var mid := a.lerp(b, 0.5)
			out.append([a, mid])
			out.append([mid, b])
		return out
	var rifle := carry(aim_yaw, aim_pitch, blend, eye)
	var twist := Basis(Vector3.UP, twist_for(aim_yaw))
	var axis := Vector3(0.0, 0.0, TORSO_AXIS_Z)
	var hands := [rifle * GRIP_RIGHT, rifle * GRIP_LEFT]
	for i in 2:
		var shoulder: Vector3 = axis + twist * ((SHOULDERS[i] as Vector3) - axis)
		var hand: Vector3 = hands[i]
		var elbow := elbow_for(shoulder, hand, twist * (ELBOW_POLES[i] as Vector3))
		out.append([shoulder, elbow])
		out.append([elbow, hand])
	return out


## Where an elbow goes between [param shoulder] and [param hand], bending toward
## [param pole]. A hand out of reach straightens the arm and stretches it, which
## the drawn arm does too, rather than leaving the hand off the grip.
static func elbow_for(shoulder: Vector3, hand: Vector3, pole: Vector3) -> Vector3:
	var span := hand - shoulder
	var d := span.length()
	if d < 0.0001:
		return shoulder + pole.normalized() * UPPER_ARM
	var dir := span / d
	if d >= UPPER_ARM + FOREARM:
		return shoulder + dir * (d * UPPER_ARM / (UPPER_ARM + FOREARM))
	d = maxf(d, absf(UPPER_ARM - FOREARM) + 0.001)
	var along := (UPPER_ARM * UPPER_ARM - FOREARM * FOREARM + d * d) / (2.0 * d)
	var up := sqrt(maxf(0.0, UPPER_ARM * UPPER_ARM - along * along))
	var side := pole - dir * pole.dot(dir)
	if side.length() < 0.0001:
		side = Vector3.DOWN - dir * Vector3.DOWN.dot(dir)
	return shoulder + dir * along + side.normalized() * up

## The horse: the body capsule lying along the lane, and the neck. This is the
## volume that makes leaning worth its cost.
const HORSE_BODY_A := Vector3(0.0, 1.05, -0.8)
const HORSE_BODY_B := Vector3(0.0, 1.05, 0.8)
const HORSE_BODY_RADIUS := 0.55
const HORSE_NECK_A := Vector3(0.0, 1.125, -1.465)
const HORSE_NECK_B := Vector3(0.0, 1.875, -0.835)
const HORSE_NECK_RADIUS := 0.26

## The second's plate (M5): a one-shot shield swung through an arc.
##
## docs/DESIGN.md: ~1.2 x 1.0 m, swingable through a +/-60 degree arc, blocks
## exactly one shot and is then ripped away. It hangs off the second's shoulder
## and its facing follows that rider's own aim, clamped to the arc - so it is one
## plate with one job per shot, and the second chooses every pass whether it
## covers its primary's exposed head or its own chest.
##
## Thin on purpose: a plate is a plate, and giving it depth would let a shot
## clip its edge from behind.
## Held high, because the plate has to be able to reach either of two things: a
## crouched second's own chest, or the head of the primary sitting up behind it.
## Seat-local, so for the second this is 1.95 m off the ground.
const SHIELD_PIVOT := Vector3(0.0, 2.45, -0.35)
const SHIELD_REACH := 0.55
const SHIELD_HALF := Vector3(0.6, 0.5, 0.04)
## How far off the rider's own heading the plate can be swung, in radians.
const SHIELD_ARC := PI / 3.0


## The plate's basis and centre, in world space, for a seat at [param pose].
##
## [param yaw] and [param pitch] are the second's aim, which this clamps to the
## arc rather than trusting - the same discipline [method Rider.clamped_aim]
## applies to the rifle, and for the same reason: the shooter's prediction and
## the host's resolution have to derive the plate from one function.
##
## [b]The plate moves; it does not turn.[/b] The arc carries it up, down and
## across on the second's arm, and its face stays toward the enemy throughout.
## That is not a simplification - it is the only model that works. A plate
## [i]tilted[/i] 60 degrees up presents its edge to a level shot and stops
## nothing, which is exactly what the first version of this did: swung at the
## primary's head it let the round straight past. A shield is held flat to what
## is coming.
##
## Returns [code][basis, centre][/code].
static func shield_plate(pose: Transform3D, yaw: float, pitch: float) -> Array:
	var swing := Basis.from_euler(Vector3(
		clampf(pitch, -SHIELD_ARC, SHIELD_ARC),
		clampf(yaw, -SHIELD_ARC, SHIELD_ARC),
		0.0))
	var pivot := pose * SHIELD_PIVOT
	return [pose.basis, pivot + pose.basis * (swing * Vector3(0.0, 0.0, -SHIELD_REACH))]


## The Buckler (M22, decided at Start M22): a round plate on the off arm, held across the chest
## toward whoever it is facing while the rifle is down, stopping one shot a round. Seat-local, like
## the second's plate, and like it the plate moves and does not turn: it rides the rider's aim yaw
## through the arc, its face held flat to what is coming. The chest's reachable band (above the
## horse's neck, [constant CHEST_POINT]) is what it covers; the head stays bare above it.
const BUCKLER_PIVOT := Vector3(-0.08, 2.32, 0.0)
const BUCKLER_REACH := 0.40
const BUCKLER_HALF := Vector3(0.27, 0.27, 0.03)


## The Buckler's basis and centre, in world space, for a seat at [param pose] aiming [param yaw].
static func buckler_plate(pose: Transform3D, yaw: float) -> Array:
	var swing := Basis.from_euler(Vector3(0.0, clampf(yaw, -SHIELD_ARC, SHIELD_ARC), 0.0))
	var pivot := pose * BUCKLER_PIVOT
	return [pose.basis, pivot + pose.basis * (swing * Vector3(0.0, 0.0, -BUCKLER_REACH))]


## Keep a hit on a Buckler in [param best] (M22): a plate like the second's, so a shot on it is
## [constant ZONE_SHIELD] and costs the rider the plate for the round.
static func consider_buckler(best: Hit, origin: Vector3, dir: Vector3, pose: Transform3D,
		lane: int, seat: int, yaw: float) -> void:
	var plate := buckler_plate(pose, yaw)
	consider(best, RayMath.ray_obb(origin, dir, plate[0] as Basis, plate[1] as Vector3, BUCKLER_HALF),
		ZONE_SHIELD, lane, seat)


## The banner has no hitbox. It is a spotting aid (docs/DESIGN.md, "Spotting at
## range"), and cloth on a pole stops nothing, so shooting it has to pass
## through to whatever is behind.


## One resolved hit. Allocated once per shot, not once per test, so the rewind
## itself stays allocation-free.
class Hit extends RefCounted:
	var zone := ZONE_NONE
	## Lane of the mount hit, or -1 for the world and for a miss.
	var lane := -1
	## Seat hit (M5), or -1 when the volume belongs to the mount itself - the
	## horse - or to the world. A horse hit degrades the horse, which the pair
	## share, so it is deliberately nobody's seat.
	var seat := -1
	## Which [PracticeRange] dummy was hit (M7), or -1 for anything else.
	##
	## [b]A dummy is deliberately not a lane.[/b] It has a rider's volumes and a
	## rider's zones, so "head at 280 m" means on the range what it means in a
	## duel - but it has nobody's condition, so [method Hit.is_rider] stays false
	## and [method MatchSim._outcome_for] has nothing to apply the hit to. That is
	## the whole of why a zeroing target cannot be killed, wounded or scored.
	var dummy := -1
	## Which solid the round stopped in (v0.13.3), named by [StaticWorld] -
	## [constant StaticWorld.ID_TILT] and the rest - or [code]&""[/code] for a
	## rider, a dummy and a miss.
	##
	## [b]Carried beside [member zone] rather than folded into it.[/b] A new
	## zone for the stone and another for the wood would reach the audio for
	## free, since the zone already crosses the wire - and would also walk into
	## every [code]match zone[/code] in the damage and scoring paths, where a
	## case nobody added means a world hit quietly reading as something else.
	## [constant ZONE_WORLD] keeps meaning exactly what it meant.
	var surface := &""
	var distance := INF
	var point := Vector3.ZERO

	func is_hit() -> bool:
		return zone != ZONE_NONE

	## Whether this is a hit on a rider or its horse, as opposed to the world or
	## nothing.
	func is_rider() -> bool:
		return lane >= 0

	## Whether this landed on a standing dummy (M7): a body with zones and no
	## consequences.
	func is_dummy() -> bool:
		return dummy >= 0

	## Whether a particular person was hit, as opposed to the horse under them.
	func is_seat() -> bool:
		return lane >= 0 and seat >= 0

	func zone_name() -> String:
		return ZONE_NAMES.get(zone, "?")

	func describe() -> String:
		if zone == ZONE_NONE:
			return "miss"
		if dummy >= 0:
			return "dummy %d %s at %.1f m" % [dummy, zone_name(), distance]
		if lane < 0:
			return "%s at %.1f m" % [zone_name(), distance]
		if seat < 0:
			return "lane %s %s at %.1f m" % [RailsPath.lane_name(lane), zone_name(), distance]
		return "lane %s %s %s at %.1f m" % [
			RailsPath.lane_name(lane), Hitboxes.seat_name(seat), zone_name(), distance]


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


## Nearest hit on one lone rider and its horse, or a miss. The standalone form,
## for tests and for a client resolving against a live pose.
static func resolve_rider(origin: Vector3, dir: Vector3, pose: Transform3D, lane: int, max_range: float) -> Hit:
	var best := Hit.new()
	best.distance = max_range
	consider_mount(best, origin, dir, pose, lane)
	consider_seat(best, origin, dir, pose, lane, SEAT_PRIMARY)
	return settle(best, origin, dir)


## Keep the nearest hit on the [b]horse[/b] in [param best].
##
## Split from the seats in M5 because the horse is shared: two riders on one
## mount have one set of these volumes between them, and a hit here degrades the
## animal rather than touching either person. So it resolves to no seat at all.
static func consider_mount(best: Hit, origin: Vector3, dir: Vector3, pose: Transform3D, lane: int) -> void:
	consider(best, RayMath.ray_capsule(origin, dir, pose * HORSE_BODY_A, pose * HORSE_BODY_B, HORSE_BODY_RADIUS),
		ZONE_HORSE, lane, -1)
	consider(best, RayMath.ray_capsule(origin, dir, pose * HORSE_NECK_A, pose * HORSE_NECK_B, HORSE_NECK_RADIUS),
		ZONE_HORSE, lane, -1)


## Keep the nearest hit on the rider in [param seat] in [param best], which may
## already hold a nearer hit on another target or on the world.
##
## [param pose] is the [b]mount's[/b] transform and [param seat_offset] moves the
## body to its own saddle, so one description of a rider serves both seats. In
## 1v1, and for a survivor who has reseated after a handoff, that offset is zero
## and the volumes are exactly the ones M1 to M4 were tuned against.
##
## The volumes are tested in a fixed order and ties go to the first, so two
## volumes touched at exactly the same distance always resolve the same way on
## every peer. Head first is also the right priority on its own terms: a ray
## grazing the join between head and torso should be the headshot.
## [param dummy] is how [PracticeRange] reuses this (M7): a standing target has
## a rider's body and a rider's zones but no lane and no seat, so it passes -1
## for both and names itself here instead. One description of a body, two things
## wearing it - which is the same reason a seat offset is an argument rather than
## a second copy of the volumes.
##
## [param arms] are the segments [method arms_for] gives, seat-local; empty for
## the rest pose, which is what a dummy and a second hold.
##
## [b]An arm only catches a round that would otherwise miss the body (decided at
## Start M29).[/b] Once the arms followed the rifle they hung in front of the
## chest, and shouldered, the support hand stood in front of the face: measured
## from straight ahead they covered 51% of the reachable chest at the hip, and 40%
## of the head and 50% of the chest scoped, where v0.28's arms out to the sides
## covered 0% and 9%. A round on an arm is only a graze, so that was most of the
## game's wounds and kills turned into grazes. So a ray through this rider's head
## or torso is resolved against them and never against its arms; the arms take
## what passes beside the body, where they are drawn.
static func consider_seat(best: Hit, origin: Vector3, dir: Vector3, pose: Transform3D,
		lane: int, seat: int, seat_offset: Vector3 = Vector3.ZERO, dummy: int = -1,
		arms: Array = []) -> void:
	var head := RayMath.ray_sphere(origin, dir, pose * (seat_offset + HEAD_CENTRE), HEAD_RADIUS)
	consider(best, head, ZONE_HEAD, lane, seat, dummy)

	var torso := RayMath.ray_capsule(origin, dir, pose * (seat_offset + TORSO_A),
		pose * (seat_offset + TORSO_B), TORSO_RADIUS)
	consider(best, torso, ZONE_TORSO, lane, seat, dummy)

	if RayMath.is_hit(head) or RayMath.is_hit(torso):
		return
	if arms.is_empty():
		arms = arms_for(0.0, 0.0, 0.0, Vector3.ZERO, false)
	for arm: Array in arms:
		consider(best, RayMath.ray_capsule(origin, dir,
			pose * (seat_offset + (arm[0] as Vector3)),
			pose * (seat_offset + (arm[1] as Vector3)), ARM_RADIUS), ZONE_LIMB, lane, seat, dummy)


## Keep a hit on the second's plate in [param best] (M5).
##
## Attributed to the seat holding it, because a blocked round is that rider's
## plate being ripped away and nobody else's. The caller only calls this while
## the plate is intact at the tick being resolved - see
## [method Rider.shield_intact_at], which is a tick and not a flag for the same
## reason a wound is.
static func consider_shield(best: Hit, origin: Vector3, dir: Vector3, pose: Transform3D,
		lane: int, seat: int, yaw: float, pitch: float) -> void:
	var plate := shield_plate(pose, yaw, pitch)
	consider(best, RayMath.ray_obb(origin, dir, plate[0] as Basis, plate[1] as Vector3, SHIELD_HALF),
		ZONE_SHIELD, lane, seat)


## Keep [param candidate] if it is nearer than what is already in [param best].
## Strictly nearer, so the order volumes are tested in decides ties.
## [param dummy] defaults to -1, which is what makes every call that predates
## M7 correct without being touched: a nearer hit on a rider or on the world
## clears the dummy index as it overwrites the rest, so a stale one cannot
## survive into an answer about something else.
static func consider(best: Hit, candidate: float, zone: int, lane: int, seat: int = -1,
		dummy: int = -1, surface: StringName = &"") -> void:
	if not RayMath.is_hit(candidate) or candidate >= best.distance:
		return
	best.distance = candidate
	best.zone = zone
	best.lane = lane
	best.seat = seat
	best.dummy = dummy
	best.surface = surface


## Finish a hit: fill in the impact point, or make a miss unmistakable.
##
## Until this runs, [member Hit.distance] holds the range the ray was tested
## out to rather than a hit distance, and reading it as one is how a miss turns
## into a phantom hit at exactly maximum range.
static func settle(best: Hit, origin: Vector3, dir: Vector3) -> Hit:
	if best.zone == ZONE_NONE:
		best.distance = INF
		best.lane = -1
		best.seat = -1
		best.dummy = -1
		best.surface = &""
	else:
		best.point = origin + dir * best.distance
	return best
