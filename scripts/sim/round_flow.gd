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
## The match is over and nothing further is scheduled. Added in M4.
##
## [b]A phase rather than a flag, because every peer already derives the phase
## from the timeline.[/b] The match ending is exactly like the round ending: a
## decision only the host can make, which every other peer has to agree about at
## the same tick. Putting it on the timeline means it arrives by the path that is
## already idempotent, already survives a late or duplicated message, and which
## M9's migration republishes unchanged - and it means a rider reads "the match
## is over" from the same function it reads "the horses are not moving" from.
const PHASE_MATCH_END := 6

## A new host has taken the match over and the pass is being re-ridden from its
## line (M9).
##
## [b]A phase rather than a pause, for the reason every other decision here is
## one.[/b] A migration is a thing the whole match has to agree about at a tick:
## the riders go back to the line, nobody may shoot, and the charge comes a
## moment later. Scheduling it means the new host says all of that once, in the
## message it already republishes, and every peer derives it from the same
## function of the same tick - including peers that are still dialling in, which
## read it off the timeline the instant they arrive.
##
## [b]It is deliberately not armed.[/b] A migrated host's rewind history is
## empty: it has been recording only the mount it was riding, and the other
## team's samples died with the old host. The reform is as long as the window is
## deep ([member RoundTuning.reform_ms]), so by the time anybody can pull a
## trigger there is a history to resolve it against. The freeze is not a
## courtesy - it is what keeps the first shot after a migration as honest as the
## last one before it.
const PHASE_REFORM := 7

const PHASE_NAMES := {
	PHASE_FORMING: "forming", PHASE_ROUND_START: "round start", PHASE_CHARGE: "charge",
	PHASE_CROSS: "cross", PHASE_TURN: "turn", PHASE_ROUND_END: "round end",
	PHASE_MATCH_END: "match end", PHASE_REFORM: "re-forming",
}

## Phases in which the horse is moving. The turn is in here: it moves the rider
## under a script rather than under the throttle, which is not the same as
## standing still.
const RIDING_PHASES := [PHASE_CHARGE, PHASE_CROSS, PHASE_TURN]

## Phases in which a mount is held on its pass's start line rather than left
## where it stopped.
##
## [b]Both of them place for [member Entry.pass_index], not for pass 0.[/b] A
## round start is always the first pass, so the distinction never mattered until
## M9 put riders back on the line of whichever pass was being ridden.
const LINE_PHASES := [PHASE_ROUND_START, PHASE_REFORM]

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
	## Whether this boundary's side effects were applied before a host migration
	## took the match over (v0.13.2).
	##
	## [b]A re-ridden pass is ridden with the rounds and the wounds the dead host
	## had handed out, not with a fresh pass's allowance.[/b] The host that takes
	## over knows that; every other peer applies a boundary off this timeline for
	## itself, so the fact has to travel with the entry rather than sit in one
	## peer's guard. See [method MatchSim._apply_pass_supply].
	var inherited := false

	static func of(p_tick: int, p_phase: int, p_pass: int, p_round: int,
			p_inherited := false) -> Entry:
		var e := Entry.new()
		e.tick = p_tick
		e.phase = p_phase
		e.pass_index = p_pass
		e.round_number = p_round
		e.inherited = p_inherited
		return e

	func to_array() -> Array:
		return [tick, phase, pass_index, round_number, inherited]

	static func from_array(a: Array) -> Entry:
		if a.size() < 4:
			return null
		# Index 4 is read when it is there and defaulted when it is not, so a
		# four-element entry from an older snapshot still parses.
		return Entry.of(int(a[0]), int(a[1]), int(a[2]), int(a[3]),
			(a as Array).size() > 4 and bool(a[4]))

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
func schedule(tick: int, phase: int, pass_index: int, round_number: int,
		inherited := false) -> void:
	var last := latest()
	if last.tick == tick and last.phase == phase and last.pass_index == pass_index \
			and last.round_number == round_number and last.inherited == inherited:
		return
	while entries.size() > 1 and (entries[entries.size() - 1] as Entry).tick >= tick:
		entries.remove_at(entries.size() - 1)
	entries.append(Entry.of(tick, phase, pass_index, round_number, inherited))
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


## How long the phase in force at [param tick] lasts, in ticks, or -1 if nothing
## is scheduled after it yet.
##
## [b]The turnaround's length lives here rather than in [RoundTuning].[/b] A turn
## has to carry each rider from wherever its pass ended to the exact start of the
## next one, and how far that is depends on how the pass was ridden - so the host
## sizes the turn when it schedules it and puts both ticks on the timeline. Every
## peer then reads the same duration off the same two entries, which is what lets
## the scripted turn be a pure function of the tick on all of them.
func span_at(tick: int) -> int:
	var found := -1
	for i in entries.size():
		var entry := entries[i] as Entry
		if entry.tick <= tick:
			found = i
		else:
			break
	if found < 0 or found + 1 >= entries.size():
		return -1
	return (entries[found + 1] as Entry).tick - (entries[found] as Entry).tick


## Whether the horses are moving at [param tick].
func rides_at(tick: int) -> bool:
	return RIDING_PHASES.has(phase_at(tick))


## Whether a mount is held on its pass's start line at [param tick].
##
## Asked inside [method Mount._rollback_tick], so it has to be a pure function
## of the tick: a placement written between tick loops is discarded the moment a
## rollback spans it. See [method Mount.hold_on_the_line].
func holds_line_at(tick: int) -> bool:
	return LINE_PHASES.has(phase_at(tick))


## Whether the match is over at [param tick]: nothing more will be scheduled
## until a rematch forms a fresh round.
##
## Terminal, and the only phase that is. Everything else has a successor on the
## timeline, so [method span_at] answers for it; this one is answered by asking
## the question directly.
func over_at(tick: int) -> bool:
	return phase_at(tick) == PHASE_MATCH_END


## Whether a rider may work the trigger at [param tick]. The turn is
## deliberately included: docs/DESIGN.md keeps the aim live through the
## turnaround so a held shot can punish an exposed back.
func armed_at(tick: int) -> bool:
	return rides_at(tick)


## How long the tilt barrier is at [param tick], in metres.
##
## [b]The barrier is as long as the pass, and the lists are reset between
## passes.[/b] Through a pass it spans exactly that pass's separation, so riders
## begin level with its ends and close alongside it. Through a turnaround it is
## withdrawn altogether and then re-laid at the next pass's shorter length:
## riders swap sides at the turn, and a rider stopped early by the ride-out cap
## can be well inside where the new barrier will stand, so there has to be a
## stretch of the turn with no barrier at all for it to cross.
##
## [b]A pure function of the tick and the shared timeline, because a shot is
## resolved against it.[/b] The shooter predicts and the host resolves through
## the same length for the same tick, the same way they already agree about a
## rider's side and heading - see [MatchSim]'s shot path. Nothing about the
## barrier is sent.
##
## It also means the turnaround has no cover in it whatsoever, which is what
## docs/DESIGN.md wants from the phase: aim stays live and a back is exposed.
func barrier_length_at(tick: int, layout: ArenaLayout, tuning: RoundTuning) -> float:
	var entry := at(tick)
	if entry.phase != PHASE_TURN:
		return layout.barrier_length_for_pass(entry.pass_index)

	# Withdrawn while the horses are being hauled up, nothing standing while
	# they are wheeled across, and re-laid at the next pass's length through the
	# settle at the end. See RoundTuning for the four movements.
	var elapsed := tick - entry.tick
	var span := span_at(tick)
	var clear_by := tuning.barrier_clear_ticks()
	if elapsed < clear_by:
		var from := layout.barrier_length_for_pass(entry.pass_index)
		return lerpf(from, 0.0, float(elapsed) / maxf(1.0, float(clear_by)))
	if span <= 0:
		return 0.0
	var lay_from := span - tuning.settle_ticks()
	if elapsed < lay_from:
		return 0.0
	var to := layout.barrier_length_for_pass(entry.pass_index + 1)
	return lerpf(0.0, to, clampf(float(elapsed - lay_from)
		/ maxf(1.0, float(tuning.settle_ticks())), 0.0, 1.0))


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


## Whether the ride-out after a crossing is finished.
##
## [br]1. [b]Both riders have reached the next pass's start line.[/b] The
##    ordinary end, and the reason the turnaround is only a wheel: by the time
##    the game takes over there is nothing left to reposition, so the riders do
##    their own withdrawing at a gallop instead of being cantered back out under
##    a script. Measured, that is both the shorter gap between passes and the one
##    with more riding in it.
## [br]2. [b]A rider is running out of rail.[/b] The backstop that makes a draw
##    unreachable - a rider pinned against the end of its rail cannot ride any
##    further, so without this a pass could ride out forever.
##
## There is no time cap. A rider at its slowest still reaches the line, so the
## ride-out always ends; capping it only moved ground from the player's gallop
## into the turnaround's canter, which made the gap between passes longer.
static func turn_due(both_at_line: bool, lane_remaining: float, margin: float) -> bool:
	return both_at_line or lane_remaining <= margin
