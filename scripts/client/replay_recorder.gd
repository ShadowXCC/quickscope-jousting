extends Node
class_name ReplayRecorder
## Keeps the last few seconds of every team, for the killcam to replay.
##
## One [ReplayBuffer] a lane - which from M5 is one a mount, both riders
## included - written once a tick loop from whatever this peer currently
## believes: for the local team its own prediction, and for the other the newest
## authoritative state, exactly as both are being drawn.
## That is the right thing to record: a killcam should show what was on this
## screen, not a reconstruction of what the host would have drawn if it had a
## screen.
##
## [b]Recorded after the tick loop, with the live mounts, and that is the whole
## job.[/b] It is deliberately separate from the killcam that reads it, because
## recording has to run every tick of every pass while a killcam runs for three
## seconds after a kill. Keeping them apart also means the recorder has nothing
## to say about when a replay starts, so it cannot accidentally become a second
## opinion about who died.

## Seconds kept per rider. Has to cover the killcam's lead-in plus the round trip
## a kill is announced within, with room over - a late message must not cost the
## start of the replay.
@export var seconds := 4.0

## lane -> ReplayBuffer
var _buffers := {}
var _sim: MatchSim


func setup(sim: MatchSim) -> void:
	_sim = sim
	var capacity := maxi(1, roundi(seconds * NetworkTime.tickrate))
	for lane: int in MatchSim.LANES:
		_buffers[lane] = ReplayBuffer.with_capacity(capacity)
	# After the rollback has run and the mounts carry the state netfox labels
	# with this tick - the same moment MatchSim records its hitbox history and
	# the same label a shot is resolved under. A recording keyed to any other
	# moment would replay the kill a tick off the shot that caused it.
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


func _exit_tree() -> void:
	if NetworkTime.after_tick_loop.is_connected(_on_after_tick_loop):
		NetworkTime.after_tick_loop.disconnect(_on_after_tick_loop)


func _on_after_tick_loop() -> void:
	if _sim == null:
		return
	var tick := NetworkTime.tick
	for lane: int in MatchSim.LANES:
		var mount := _sim.mount_for_lane(lane)
		if mount != null and mount.rails != null:
			(_buffers[lane] as ReplayBuffer).record(mount, tick)


## A team's pose at a tick, or the nearest one before it.
##
## Nearest-before rather than exact, because the recorder runs once a frame and
## a frame can span several ticks: the gaps that leaves are held across rather
## than flickered through. See [ReplayBuffer.record].
func sample(lane: int, tick: int) -> ReplayBuffer.Sample:
	var buffer := _buffers.get(lane) as ReplayBuffer
	if buffer == null:
		return null
	return buffer.at_or_before(tick)


## The oldest tick every lane can still be replayed from. A killcam's lead-in is
## trimmed to this rather than opening on a frozen frame.
func earliest_tick() -> int:
	var earliest := -1
	for lane: Variant in _buffers:
		var buffer := _buffers[lane] as ReplayBuffer
		if buffer.is_empty():
			return NetworkTime.tick
		earliest = maxi(earliest, buffer.first_tick())
	return earliest if earliest >= 0 else NetworkTime.tick


func has_any() -> bool:
	for lane: Variant in _buffers:
		if not (_buffers[lane] as ReplayBuffer).is_empty():
			return true
	return false
