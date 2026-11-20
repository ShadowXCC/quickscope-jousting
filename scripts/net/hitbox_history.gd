extends RefCounted
class_name HitboxHistory
## A team's recent past, as the few numbers its hitboxes can be rebuilt from.
##
## docs/DESIGN.md asks for "a per-rider ring buffer of hitbox transforms for the
## last 250 ms". This stores the rails scalars instead and rebuilds the volumes
## on demand through [method Hitboxes.pose_of]. Same answer, and better for the
## two reasons the rails design exists at all: a sample is a handful of floats
## rather than six transforms, and it cannot disagree with where the riders were
## drawn, because the drawn transform is derived from exactly these numbers too.
##
## [b]One ring a mount from M5, not one a person.[/b] Two riders on one horse
## share a transform, so what varies per rider is only their aim, their scope,
## their condition and their plate - see [SeatSample].
##
## [b]Recorded from inside the simulation, not from a frame.[/b] Samples are
## written as part of [method Mount._rollback_tick], so a tick that gets
## resimulated when late input arrives overwrites its own old sample rather than
## leaving the history describing a past the host no longer believes in. A
## per-frame recorder would see only the newest tick of a resimulated run and
## keep the rest.
##
## [b]Host-side only, by construction.[/b] A client does not simulate the rider
## it is shooting at, so it has no history to record - but it does not need one.
## Its view of that rider [i]is[/i] the latest authoritative state it received,
## sitting on the node right now, and the tick that state belongs to is what it
## sends the host as its view time. See [MatchSim]'s shot path.

## Ticks kept. 64 at 60 Hz is a little over a second: four times the 250 ms
## rewind window, so a late shot still finds its sample after jitter, a clamped
## rewind still lands on a real one, and the whole buffer is under 4 KB a rider.
const CAPACITY := 64


## One tick of a mount and both its riders, enough to rebuild their poses, their
## volumes and the shot line either of them could have fired.
##
## [b]One sample for the pair, because they share a transform.[/b] Two riders on
## one horse have one set of rails scalars between them, and the seat volumes are
## those constants offset along local Z - so what has to be stored per rider is
## only what differs: the aim, the scope, the condition and the plate. That is
## what keeps the ring cheap enough to hold a second of history for every rider
## in the arena.
class Sample extends RefCounted:
	var tick := -1
	var distance := 0.0
	var lateral := 0.0
	var lean := 0.0
	var speed := 0.0
	## Which way the mount was facing, and which side of the tilt it was on.
	## Stored rather than derived from the lane: from M3 mounts swap sides at
	## every turnaround, and one part-way through a turn is on the tilt plane
	## itself, facing neither way down the arena.
	var heading := 0.0
	var side := RailsPath.LANE_A
	## Hits the horse had taken, which is the pair's and not either rider's.
	var horse_hits := 0
	## Both seats, in seat order. Fixed size, allocated once with the sample.
	var seats: Array[SeatSample] = []

	func _init() -> void:
		for _i in Hitboxes.SEATS_PER_MOUNT:
			seats.append(SeatSample.new())

	func copy_from(mount: Mount, at_tick: int) -> void:
		tick = at_tick
		distance = mount.distance
		lateral = mount.lateral
		lean = mount.lean
		speed = mount.speed
		heading = mount.heading
		side = mount.side
		horse_hits = mount.horse_hits_at(at_tick)
		for seat: int in Hitboxes.SEATS:
			(seats[seat] as SeatSample).copy_from(mount.seat_at(seat), at_tick)

	## [param lane] is unused for the geometry - the stored side is what places
	## the mount - and kept only so callers read the same way as the rest of the
	## rewind path, which is keyed by lane throughout.
	func pose(rails: RailsPath, _lane: int) -> Transform3D:
		return Hitboxes.pose_of(rails, side, distance, lateral, lean, heading)

	func seat(index: int) -> SeatSample:
		return seats[index] if index >= 0 and index < seats.size() else null

	## Where the rider in [param index] was sitting, which a handoff moves.
	func seat_offset(index: int) -> Vector3:
		var sample := seat(index)
		return sample.seat_offset if sample != null else Vector3.ZERO

	## Where that rider's eye was, which a reseat moves.
	func sight_offset(index: int) -> Vector3:
		var sample := seat(index)
		return sample.sight_offset if sample != null else Vector3.ZERO

	func scope_time_of(index: int) -> float:
		var sample := seat(index)
		return sample.scope_time if sample != null else 0.0

	func wounds_of(index: int) -> int:
		var sample := seat(index)
		return sample.wounds if sample != null else 0

	func graze_tick_of(index: int) -> int:
		var sample := seat(index)
		return sample.graze_tick if sample != null else -1


## What differed between the two people on the horse, at one tick.
class SeatSample extends RefCounted:
	## Whether anybody was in the chair. An empty one has no volumes at all,
	## which is what makes docs/DESIGN.md's short-handed 2v1 free.
	var occupied := false
	var alive := false
	var aim_yaw := 0.0
	var aim_pitch := 0.0
	var scope_time := 0.0
	## What the rider was carrying, so a shot fired at this tick is resolved
	## with the sway and the bolt it was really fired with. See [Damage].
	var wounds := 0
	var graze_tick := -1
	## Where the body was and where its eye was, both of which move when a
	## survivor reseats after a handoff. Stored rather than re-derived, for the reason
	## the side is: they are answers about a past tick, and deriving them later
	## would ask a question about now.
	var seat_offset := Vector3.ZERO
	var sight_offset := Vector3.ZERO
	## Whether this rider had the rifle (M29): its arms follow it, and anyone else's are at rest.
	var has_rifle := false
	## The plate, and where it was pointing. Only ever true for a second.
	var has_shield := false
	var shield_yaw := 0.0
	var shield_pitch := 0.0
	## A Buckler up (M22): the rifle down and the plate whole. It rides [member aim_yaw].
	var has_buckler := false

	func copy_from(rider: Rider, at_tick: int) -> void:
		if rider == null:
			occupied = false
			alive = false
			has_shield = false
			has_buckler = false
			has_rifle = false
			return
		occupied = rider.is_occupied()
		alive = rider.is_alive_at(at_tick)
		aim_yaw = rider.aim_yaw
		aim_pitch = rider.aim_pitch
		scope_time = rider.scope_time
		wounds = rider.wounds_at(at_tick)
		graze_tick = rider.graze_tick
		seat_offset = rider.seat_offset_at(at_tick)
		sight_offset = rider.sight_offset_at(at_tick)
		has_rifle = rider.holds_rifle_at(at_tick)
		has_shield = rider.holds_shield_at(at_tick)
		has_buckler = rider.buckler_up_at(at_tick)
		shield_yaw = rider.shield_yaw
		shield_pitch = rider.shield_pitch

	## Whether this rider can be hit at all: somebody is in the chair and they
	## were still up. A body stops being a target the tick it dies, which is
	## what [method Damage.outcome] already says about shooting one.
	func is_target() -> bool:
		return occupied and alive


## Pre-allocated and mutated in place: recording happens every tick for every
## rider, and a rewind that allocates is a rewind that stutters.
var _ring: Array[Sample] = []
var _newest := -1


func _init() -> void:
	_ring.resize(CAPACITY)
	for i in CAPACITY:
		_ring[i] = Sample.new()


func record(tick: int, mount: Mount) -> void:
	if tick < 0:
		return
	_ring[tick % CAPACITY].copy_from(mount, tick)
	# Not max(): a resimulation legitimately records older ticks after newer
	# ones, and the newest tick recorded is still the newest tick known.
	if tick > _newest:
		_newest = tick


## The sample for [param tick], or null if it is outside what is kept. The
## stored tick is checked rather than trusted, because the slot a tick maps to
## is reused every [constant CAPACITY] ticks.
func at(tick: int) -> Sample:
	if tick < 0 or _newest < 0:
		return null
	var sample: Sample = _ring[tick % CAPACITY]
	return sample if sample.tick == tick else null


## The sample for [param tick], or the nearest one still kept.
##
## A shot resolved against the wrong tick is still a better answer than a shot
## that silently fails to resolve, and the caller is told what it got: see
## [member LagCompensation.Resolution.rewound_to].
func nearest(tick: int) -> Sample:
	var exact := at(tick)
	if exact != null:
		return exact
	var best: Sample = null
	for sample in _ring:
		if sample.tick < 0:
			continue
		if best == null or absi(sample.tick - tick) < absi(best.tick - tick):
			best = sample
	return best


func newest_tick() -> int:
	return _newest


func oldest_tick() -> int:
	var oldest := -1
	for sample in _ring:
		if sample.tick < 0:
			continue
		if oldest < 0 or sample.tick < oldest:
			oldest = sample.tick
	return oldest


func clear() -> void:
	for sample in _ring:
		sample.tick = -1
	_newest = -1
