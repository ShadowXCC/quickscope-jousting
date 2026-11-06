extends RefCounted
class_name HitboxHistory
## A rider's recent past, as the few numbers its hitboxes can be rebuilt from.
##
## docs/DESIGN.md asks for "a per-rider ring buffer of hitbox transforms for the
## last 250 ms". This stores the rails scalars instead and rebuilds the volumes
## on demand through [method Hitboxes.pose_of]. Same answer, and better for the
## two reasons the rails design exists at all: a sample is six floats rather
## than six transforms, and it cannot disagree with where the rider was drawn,
## because the drawn transform is derived from exactly these numbers too.
##
## [b]Recorded from inside the simulation, not from a frame.[/b] Samples are
## written as part of [method Rider._rollback_tick], so a tick that gets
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


## One tick of a rider, enough to rebuild its pose and its shot line.
class Sample extends RefCounted:
	var tick := -1
	var distance := 0.0
	var lateral := 0.0
	var lean := 0.0
	var aim_yaw := 0.0
	var aim_pitch := 0.0
	var scope_time := 0.0
	var speed := 0.0
	## Which way the rider was facing, and which side of the tilt it was on.
	## Stored rather than derived from the lane: from M3 riders swap sides at
	## every turnaround, and one part-way through a turn is on the tilt plane
	## itself, facing neither way down the arena.
	var heading := 0.0
	var side := RailsPath.LANE_A
	## What the rider was carrying, so a shot fired at this tick is resolved
	## with the sway and the bolt it was really fired with. See [Damage].
	var wounds := 0
	var graze_tick := -1

	func copy_from(rider: Rider, at_tick: int) -> void:
		tick = at_tick
		distance = rider.distance
		lateral = rider.lateral
		lean = rider.lean
		aim_yaw = rider.aim_yaw
		aim_pitch = rider.aim_pitch
		scope_time = rider.scope_time
		speed = rider.speed
		heading = rider.heading
		side = rider.side
		wounds = rider.wounds_at(at_tick)
		graze_tick = rider.graze_tick

	## [param lane] is unused for the geometry - the stored side is what places
	## the rider - and kept only so callers read the same way as the rest of the
	## rewind path, which is keyed by lane throughout.
	func pose(rails: RailsPath, _lane: int) -> Transform3D:
		return Hitboxes.pose_of(rails, side, distance, lateral, lean, heading)


## Pre-allocated and mutated in place: recording happens every tick for every
## rider, and a rewind that allocates is a rewind that stutters.
var _ring: Array[Sample] = []
var _newest := -1


func _init() -> void:
	_ring.resize(CAPACITY)
	for i in CAPACITY:
		_ring[i] = Sample.new()


func record(tick: int, rider: Rider) -> void:
	if tick < 0:
		return
	_ring[tick % CAPACITY].copy_from(rider, tick)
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
