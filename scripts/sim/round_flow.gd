extends RefCounted
class_name RoundFlow
## The round, as a timeline of phases keyed to ticks.
##
## docs/DESIGN.md's round is a sequence of passes at shrinking separation:
## spawn, then for each pass charge, cross, turn and re-arm, until a kill ends
## the round. This holds that sequence and answers one question for any tick:
## which phase was the match in, on which pass, in which round.
##
## [b]A timeline rather than a current phase, because of rollback.[/b] netfox
## resimulates a tick whenever late input arrives, so anything the simulation
## reads has to give the same answer the second time it is asked about the same
## tick. A mutable "current phase" cannot: it has already moved on. So the host
## [i]schedules[/i] phases - always for a tick a little in the future, see
## [member RoundTuning.phase_lead_ms] - and every peer derives the phase from
## the schedule. Resimulation, prediction and the host's own simulation then all
## read the same function of the same tick.
##
## [b]Broadcast whole, not as deltas.[/b] The entries are sent as one array
## whenever they change, for the reasons [MatchSim] broadcasts the whole lane
## mapping: it is idempotent, a late joiner needs no catch-up path, and M9's
## host migration can republish it unchanged from a restored snapshot.
##
## Nothing in here touches a node, a clock or a tick rate, so the whole round
## flow is unit-testable with no window and no network - which is what
## docs/DESIGN.md's verification list asks for.

const PHASE_FORMING := 0
const PHASE_ROUND_START := 1
const PHASE_CHARGE := 2
const PHASE_CROSS := 3
const PHASE_TURN := 4
const PHASE_ROUND_END := 5

const PHASE_NAMES := {
	PHASE_FORMING: "forming", PHASE_ROUND_START: "round start", PHASE_CHARGE: "charge",
	PHASE_CROSS: "cross", PHASE_TURN: "turn", PHASE_ROUND_END: "round end",
}

## Phases in which the horse is moving. The turn is in here: it moves the rider
## under a script rather than under the throttle, which is not the same as
## standing still.
const RIDING_PHASES := [PHASE_CHARGE, PHASE_CROSS, PHASE_TURN]

## Entries kept. A round of five passes schedules about a dozen, and only the
## last few can ever be asked about - a rewind reaches back a quarter of a
## second. Bounded so a long match cannot grow the message.
const KEEP := 16


## One scheduled phase change.
class Entry extends RefCounted:
	var tick := 0
	var phase := PHASE_FORMING
	var pass_index := 0
	var round_number := 1

	static func of(p_tick: int, p_phase: int, p_pass: int, p_round: int) -> Entry:
		var e := Entry.new()
		e.tick = p_tick
		e.phase = p_phase
		e.pass_index = p_pass
		e.round_number = p_round
		return e

	func to_array() -> Array:
		return [tick, phase, pass_index, round_number]

	static func from_array(a: Array) -> Entry:
		if a.size() < 4:
			return null
		return Entry.of(int(a[0]), int(a[1]), int(a[2]), int(a[3]))

	func describe() -> String:
		return "%s (round %d pass %d) at tick %d" % [
			PHASE_NAMES.get(phase, "?"), round_number, pass_index + 1, tick]


## Ascending by tick. Never empty: the first entry is the arena standing idle.
var entries: Array[Entry] = []


func _init() -> void:
	clear()


func clear() -> void:
	entries = [Entry.of(-1, PHASE_FORMING, 0, 1)]


## Add a phase change at [param tick].
##
## Scheduling the same phase for the same tick twice is a no-op, so a timeline
## rebroadcast costs nothing. An entry at or before the newest one replaces the
## tail rather than being inserted: the host is the only scheduler, and a
## correction it issues is the truth.
func schedule(tick: int, phase: int, pass_index: int, round_number: int) -> void:
	var last := latest()
	if last.tick == tick and last.phase == phase and last.pass_index == pass_index \
			and last.round_number == round_number:
		return
	while entries.size() > 1 and (entries[entries.size() - 1] as Entry).tick >= tick:
		entries.remove_at(entries.size() - 1)
	entries.append(Entry.of(tick, phase, pass_index, round_number))
	while entries.size() > KEEP:
		entries.remove_at(0)


## The entry in force at [param tick] - the last one scheduled for that tick or
## earlier. Never null.
func at(tick: int) -> Entry:
	var found: Entry = entries[0]
	for entry in entries:
		if entry.tick <= tick:
			found = entry
		else:
			break
	return found


## The newest entry scheduled, whether or not its tick has arrived.
func latest() -> Entry:
	return entries[entries.size() - 1]


func phase_at(tick: int) -> int:
	return at(tick).phase


func pass_at(tick: int) -> int:
	return at(tick).pass_index


func round_at(tick: int) -> int:
	return at(tick).round_number


## Ticks since the phase in force at [param tick] began. Zero on its first tick.
func elapsed_at(tick: int) -> int:
	return maxi(0, tick - at(tick).tick)


## Whether the horses are moving at [param tick].
func rides_at(tick: int) -> bool:
	return RIDING_PHASES.has(phase_at(tick))


## Whether a rider may work the trigger at [param tick]. The turn is
## deliberately included: docs/DESIGN.md keeps the aim live through the
## turnaround so a held shot can punish an exposed back.
func armed_at(tick: int) -> bool:
	return rides_at(tick)


## The whole timeline, for the wire.
func to_array() -> Array:
	var out := []
	for entry in entries:
		out.append(entry.to_array())
	return out


## Replace the timeline with one received from the host. Rejects a malformed
## message rather than half-applying it.
func from_array(data: Array) -> bool:
	var rebuilt: Array[Entry] = []
	for item: Variant in data:
		if item is not Array:
			return false
		var entry := Entry.from_array(item)
		if entry == null:
			return false
		rebuilt.append(entry)
	if rebuilt.is_empty():
		return false
	entries = rebuilt
	return true


func describe_at(tick: int) -> String:
	var entry := at(tick)
	return "%s +%d" % [PHASE_NAMES.get(entry.phase, "?"), tick - entry.tick]


# --- The decisions ---
#
# Pure functions of the situation, host-side. Kept here rather than in
# [MatchSim] so that docs/DESIGN.md's "pass separations descend as specified and
# clamp at 140 m; no draw state is reachable" is a unit test rather than an
# argument about two processes.

## Whether the pair have passed each other, given the signed gap between them.
##
## [b]The same test on every pass, because riders swap sides rather than
## directions.[/b] Each rider always rides its own side one way only, measuring
## from that side's start, so the gap begins a pass positive and is negative once
## they are past each other - whichever pass it is. It needs no memory of how far
## they have come and is therefore safe to ask during a resimulation.
static func has_crossed(signed_gap: float) -> bool:
	return signed_gap <= 0.0


## Whether the ride-out after a crossing is finished: the pair have opened to
## the next pass's separation, or a rider is running out of rail.
static func turn_due(gap: float, next_separation: float, lane_remaining: float,
		margin: float) -> bool:
	return gap >= next_separation or lane_remaining <= margin
