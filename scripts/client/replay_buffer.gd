extends RefCounted
class_name ReplayBuffer
## The last few seconds of a rider's ride, kept so the killcam can play it back.
##
## [b]Rails scalars, not transforms - the same decision [HitboxHistory] makes and
## for a sharper reason here.[/b] A rider's pose is derived from six numbers
## ([member Rider.distance], lateral, side, lean, heading and the aim), so
## storing those lets the replay rebuild the rider through the same
## [method Hitboxes.pose_of] the shot was resolved against. Store transforms
## instead and the killcam becomes a second opinion about where a rider was,
## which is the one thing a replay of a disputed shot must never be.
##
## [b]Recorded by every peer from its own view, and not sent.[/b] This is the one
## piece of M4 that is deliberately [i]not[/i] authoritative. A killcam is a
## picture, not a claim: the host already resolved the shot, broadcast its answer
## and applied the damage, so nothing about the match depends on what the replay
## shows. Shipping a replay buffer over the wire would add a per-tick message to
## carry information every peer already has - a client knows both riders'
## replicated state at every tick, because that is what it has been drawing.
##
## [b]A ring, because the interesting ticks are always the most recent ones.[/b]
## A kill is announced within a round trip of the shot that caused it, so the
## buffer only ever has to reach back far enough to cover the lead-in. Sized in
## ticks by the caller; at 60 Hz and eight floats a rider, four seconds of two
## riders is about 15 kB and no allocation during a pass.

## One team at one tick: everything [method Hitboxes.pose_of], [MountView] and
## [RiderView] need to put the pair back exactly where they were.
##
## [b]One sample for the horse and both riders, as the rewind history is.[/b]
## Two riders on one mount share a transform, so only the aim, the scope, the
## plate and the pulse differ between them - see [SeatSample].
class Sample extends RefCounted:
	var tick := -1
	var distance := 0.0
	var lateral := 0.0
	var side := RailsPath.LANE_A
	var lean := 0.0
	var heading := 0.0
	var seats: Array[SeatSample] = []

	func _init() -> void:
		for _i in Hitboxes.SEATS_PER_MOUNT:
			seats.append(SeatSample.new())

	func read_from(mount: Mount, p_tick: int) -> void:
		tick = p_tick
		distance = mount.distance
		lateral = mount.lateral
		side = mount.side
		lean = mount.lean
		heading = mount.heading
		for seat: int in Hitboxes.SEATS:
			(seats[seat] as SeatSample).read_from(mount.seat_at(seat), p_tick)

	## Write this sample onto a mount that is not part of the simulation - a
	## replay ghost - and derive its transform the way the sim does.
	##
	## [b]At [param at], the tick being replayed (v0.18.2).[/b] A seat's offset
	## depends on the tick - a survivor reseats - and this used to let the mount
	## read the live clock, which was harmless only while a ghost could not die.
	## Defaults to the tick this sample was recorded at.
	func apply_to(mount: Mount, at: int = -1) -> void:
		mount.distance = distance
		mount.lateral = lateral
		mount.side = side
		mount.lean = lean
		mount.heading = heading
		for seat: int in Hitboxes.SEATS:
			(seats[seat] as SeatSample).apply_to(mount.seat_at(seat))
		if mount.rails != null:
			mount.apply_transform(at if at >= 0 else tick)

	func seat(index: int) -> SeatSample:
		return seats[index] if index >= 0 and index < seats.size() else null

	## Whether anybody on the horse was still up. What the replay dims.
	func alive() -> bool:
		for sample in seats:
			if sample.occupied and sample.alive:
				return true
		return false


## One rider on the horse at one tick.
class SeatSample extends RefCounted:
	var occupied := false
	## Whether the rider was still up. The replay dims a body rather than
	## pretending it is still riding.
	var alive := true
	var aim_yaw := 0.0
	var aim_pitch := 0.0
	var scope_time := 0.0
	var shield_yaw := 0.0
	var shield_pitch := 0.0

	func read_from(rider: Node, p_tick: int) -> void:
		if rider == null:
			occupied = false
			return
		occupied = rider.is_occupied()
		alive = rider.is_alive_at(p_tick)
		aim_yaw = rider.aim_yaw
		aim_pitch = rider.aim_pitch
		scope_time = rider.scope_time
		shield_yaw = rider.shield_yaw
		shield_pitch = rider.shield_pitch

	func apply_to(rider: Node) -> void:
		if rider == null:
			return
		rider.aim_yaw = aim_yaw
		rider.aim_pitch = aim_pitch
		rider.scope_time = scope_time
		rider.shield_yaw = shield_yaw
		rider.shield_pitch = shield_pitch


## Ticks held. Four seconds at 60 Hz, which comfortably covers the killcam's
## lead-in plus the round trip a kill is announced within.
const DEFAULT_CAPACITY := 240

var capacity := DEFAULT_CAPACITY
var _samples: Array[Sample] = []
## Where the next write goes.
var _next := 0
## First and newest ticks ever recorded, -1 when empty. Kept rather than
## scanned: the killcam asks whether a window is in range before it starts, and
## that question must not cost a walk of the ring.
var _first := -1
var _newest := -1


static func with_capacity(ticks: int) -> ReplayBuffer:
	var buffer := ReplayBuffer.new()
	buffer.capacity = maxi(1, ticks)
	return buffer


func _init() -> void:
	clear()


func clear() -> void:
	_samples = []
	_samples.resize(capacity)
	for i in capacity:
		_samples[i] = Sample.new()
	_next = 0
	_first = -1
	_newest = -1


## Record a team as it stands at [param tick].
##
## Out-of-order and repeated ticks are ignored rather than stored: netfox
## resimulates, so the same tick can come round twice, and a replay that held two
## different answers for one tick would stutter at exactly the moment it is being
## watched. The newest answer for a tick already recorded is dropped because the
## earlier one is the one that was drawn, and the killcam is a picture of what
## was on screen.
##
## [b]A skipped tick costs a slot, which is what keeps the lookup arithmetic
## honest.[/b] The recorder runs once a frame, and a frame at 50 fps runs the
## tick loop more than once - so [param tick] routinely arrives two or three
## past the last one. The ring addresses a tick by counting back from the write
## head, so it only works while one slot means one tick: a gap therefore has to
## be walked past rather than closed up, leaving slots that answer for nothing.
## Without this, every sample older than the first gap is addressed one slot out
## and the replay plays somebody else's pose.
func record(mount: Mount, tick: int) -> void:
	if tick <= _newest:
		return
	if _newest >= 0:
		# Capped: a gap longer than the ring has emptied it anyway, and walking
		# a million slots to discover that would stall the frame.
		var gap := mini(tick - _newest - 1, capacity)
		for i in gap:
			(_samples[_next] as Sample).tick = -1
			_next = (_next + 1) % capacity
	(_samples[_next] as Sample).read_from(mount, tick)
	if _first < 0:
		_first = tick
	_newest = tick
	_next = (_next + 1) % capacity


## The sample for [param tick], or null if the ring no longer holds it.
func at(tick: int) -> Sample:
	if _newest < 0 or tick > _newest or tick < first_tick():
		return null
	var sample := _samples[_index_of(tick)] as Sample
	# A gap - a tick the recorder never saw, because the peer was not running a
	# tick loop that frame - reads as the wrong tick rather than as a wrong pose.
	return sample if sample.tick == tick else null


## The nearest sample at or before [param tick], so a replay frame that lands on
## a gap holds the last pose instead of flickering.
func at_or_before(tick: int) -> Sample:
	var want := mini(tick, _newest)
	var floor_tick := first_tick()
	while want >= floor_tick:
		var sample := at(want)
		if sample != null:
			return sample
		want -= 1
	return null


## Oldest tick the ring can still answer for.
func first_tick() -> int:
	if _newest < 0:
		return -1
	return maxi(_first, _newest - capacity + 1)


func last_tick() -> int:
	return _newest


func is_empty() -> bool:
	return _newest < 0


## Whether the window from [param from] to [param to] is inside what the ring
## can still answer for.
##
## What the killcam asks before it starts, so it can shorten its lead-in to what
## was actually recorded rather than opening on a frozen frame. It is a question
## about range, not about holes: a recorder running slower than the tick rate
## leaves gaps all through the window, and [method at_or_before] is what carries
## a replay frame across one.
func covers(from: int, to: int) -> bool:
	if _newest < 0 or from > to:
		return false
	return from >= first_tick() and to <= _newest


func _index_of(tick: int) -> int:
	# The ring is written strictly in tick order, so the newest sample sits one
	# behind the write head and everything else is addressed back from it.
	return ((_next - 1 - (_newest - tick)) % capacity + capacity) % capacity
