extends Node
class_name MatchSim
## Root of authority. Owns the riders, decides who rides which lane, and can
## hand out or take back a [MatchState].
##
## docs/DESIGN.md makes this the one simulation every mode runs through -
## online, LAN, splitscreen and practice alike - so that netcode is never
## retrofitted. M1 populated it with two riders, M2 added the shot path below,
## and M3 the round: passes at shrinking separation, the ammunition drip, wounds
## and the kill that ends it. Bots (M7) hang off the same root.
##
## [b]Everything M3 added travels as a tick-stamped event, not as state.[/b] The
## phase timeline, a chambered round, a resolved shot and its damage are all
## decided by the host, broadcast reliably with the tick they happen on, and
## applied identically on every peer. Nothing new goes on the wire per tick.
## That is the same shape as M1's charge tick and M2's shot: a discrete decision
## is cheaper and more exact as an event than as replicated state, and keying it
## to a tick is what makes it idempotent, rollback-safe and re-derivable after a
## host migration.
##
## [b]The shot path, and the one thing it is built to guarantee.[/b] A shot is
## resolved twice: once by the shooter the instant it fires, against the poses
## on its own screen, and once by the host, against where it had told the shooter
## those riders were. Those two answers must be the same zone, because any
## difference between them is a shot that looked like a hit and was not. Three
## decisions make them the same by construction rather than by tolerance:
##
## [br]1. [b]One copy of the maths.[/b] Both resolutions go through
##    [method Rifle.line_for] and [method LagCompensation._resolve], in the same
##    order, with no second implementation anywhere.
## [br]2. [b]Nothing random is sent.[/b] Spread and sway are pure functions of
##    the fire tick (see [Rifle]), so the shooter and the host derive the same
##    line from the same numbers.
## [br]3. [b]Ticks are netfox state labels, not wall clock.[/b] The shooter
##    sends the tick of the state it was [i]looking at[/i] - what netfox calls
##    the last known state for that rider - and the host rewinds its history to
##    exactly that label. The host's sample for a label is the same state it
##    sent the shooter under that label, so "where the shooter saw them" is not
##    an estimate.
##
## Disagreements are counted in [member shot_divergences] and surfaced, never
## swallowed: docs/DESIGN.md asks for exactly that, and tools/shot_check.sh is
## what reads the counter.
##
## [b]Seat assignment is dynamic, and has to be.[/b] Godot 4.7's ENet peer ids
## are random (M0 spike finding), so nothing may assume the host is 1 and the
## client is 2. The host owns the seat-to-peer mapping and broadcasts it whole
## and reliably whenever it changes. Broadcasting the whole mapping rather than
## a delta is deliberate: it is idempotent, a late joiner needs no catch-up
## path, and M9's migration can re-publish it as-is from a restored snapshot.
##
## [b]M5 made that mapping four-seated.[/b] Two players share a horse - a
## primary in the saddle and a second in front of it - so the arena holds two
## [Mount]s and up to four [Rider]s, and a person is identified by a lane
## [i]and[/i] a seat. The mapping is keyed by [method Hitboxes.target_id], one
## number holding both, which is also the order the rewind considers targets in.
## Everything about the geometry stayed where it was: with one horse per team a
## team is still one body, so the pass ladder, the crossing, the ride-out and
## the turnaround are unchanged from M3.

## One of this machine's players now owns [param rider]. This is the cue for the
## client layer to attach input and a camera; it can fire well after the scene is
## up.
##
## [b][param slot] is which of this machine's players, and it is why the signal
## carries two things from M6.[/b] A splitscreen pair is one peer holding two
## chairs, so "the local rider" is no longer a single answer: the client layer
## has to know which half of the screen to wire the rider to. Slot 0 is the
## player who was there first.
signal local_rider_assigned(rider: Rider, slot: int)

## A seat changed hands, including to nobody (peer 0). Carries the target id.
signal seat_assigned(target: int, peer_id: int)

## Every seat the match needs is occupied and it can be ridden.
signal lanes_filled()

## The charge begins on this tick, on every peer.
signal charge_scheduled(tick: int)

## The host has said what rules the match is played under.
signal rules_published(rules: MatchRules)

## The world this match is ridden in changed (M17): the host rolled one, or a client was told.
## Cosmetic - nothing in the simulation reads it - and arriving beside the rules, on their
## cadence. See [member world_pick].
signal world_published(pick: WorldPick)

## The round timeline changed: a new phase has been scheduled. Carries the
## newest entry, whose tick may still be in the future.
signal phase_scheduled(entry: RoundFlow.Entry)

## A round was won. Fires on every peer, with the scores as the host has them.
signal round_ended(winner_lane: int, wins: Dictionary)

## A fresh round has been put on the line.
signal round_started(round_number: int)

## The match is over. Fires on every peer, with the final score. M4's done-when
## is this signal arriving with the same winner on both ends.
signal match_ended(winner_lane: int, wins: Dictionary)

## The score has been put back to nothing for a rematch.
signal match_reset()

## Who has declared themselves ready, by target id. Fires on every peer
## whenever the host republishes it.
signal ready_changed(seats: Dictionary)

## Rounds were handed to both teams at this tick. One chamber count per mount:
## M5 decided a pair share their ammunition rather than passing it across.
signal rounds_chambered(tick: int, rounds: int)

## The trigger was pulled on a chamber that is spent with the scope still up,
## by the rider in [param lane]. The one refusal worth hearing: it is the rule a
## player has not learned yet, and a dry click teaches it faster than a label
## does. Local and advisory - nothing about it is sent, and the host refuses the
## shot on its own account regardless.
signal trigger_refused(lane: int)

## A shot has just left a rifle. Fires on the peer that pulled the trigger, at
## the moment it pulls it, with that peer's own prediction of where it went -
## which is what a muzzle flash and a tracer have to be hung off, because
## waiting for the host would put them a round trip after the trigger.
signal shot_fired(shot: Dictionary)

## The host has resolved a shot, on every peer including the shooter. The
## authoritative answer: impacts, hit markers and - from M3 - damage.
signal shot_resolved(shot: Dictionary)

## What every chair is painted with, by target id (M8). Fires on every peer each
## time the host republishes the table, which is the same cadence as the seat
## mapping and the rules.
##
## [b]Cosmetic, and deliberately the last thing published.[/b] A loadout is two
## camo ids ([Loadout]) and the camos themselves are baked into the build, so
## this is the whole of what the paint costs on the wire. Nothing in
## [code]sim/[/code] reads it and the rewind has never heard of it: a camo is
## never a hitbox, so this signal arriving late, early or never cannot change
## who got shot.
##
## [b]A chair wears the starter paint until its owner's declaration lands, and
## that is later than it looks.[/b] The host seats a joining peer the moment ENet
## reports the connection, and publishes then - but the peer only declares what
## it is wearing in [method begin], which runs after netfox's clock sync has
## completed, and that sync takes samples over a second or more. So there is a
## window, measured here at around three seconds, in which a remote chair is
## drawn in the starter camo. It closes before anybody rides, because a match
## waits to be readied (see [member require_ready]) - but it is why
## tools/armory_check.sh waits for the table to settle rather than for a fixed
## number of ticks after the lanes fill. The first run of that check failed
## exactly here, and the fault was in the check.
signal loadouts_published(table: Dictionary)

## The match is standing still while a new host takes it over (M9), and then
## riding again. [param pass_index] is the pass about to be re-ridden.
signal reform_started(pass_index: int)
signal reform_ended(at_tick: int)

## A rejoining peer has been told what match it is in: the score, the round and
## everybody's condition, as the new host has them.
##
## [b]The moment a survivor becomes answerable for its account of the match.[/b]
## Its session comes up a round trip or more before this lands, and until it does
## the peer is still reading the match it was in before the handover - so
## anything that compares peers has to start here and not at the reconnection.
signal match_restored(at_tick: int)

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const LANES := [RailsPath.LANE_A, RailsPath.LANE_B]
## Every seat in the arena, as target ids, in the order the rewind walks them.
const TARGETS := SeatTable.TARGETS

## Peer id standing for "this seat is filled by the host's own code, not by a
## player". Negative so it can never collide with a real id - Godot 4.7 hands
## those out at random (M0 spike finding), and 0 already means unclaimed.
##
## Used by practice mode now (see [method fill_bot_lane]) and by M7's bots,
## which is the point: a bot-filled seat is a seat with an owner that happens
## not to be a person, so filling the arena, the charge and the shot path all
## work without knowing the difference.
const BOT_PEER_ID := -1

## Peer id standing for "this chair's rider dropped, and may come back" (M24): a matchmade match on
## a dedicated server.
##
## [b]An occupied chair, not an empty one, and that is the point.[/b] Until M24 a departure vacated
## the chair, which made the rider unhittable ([LagCompensation] skips an empty chair) and abandoned
## the lane two seconds later. Between strangers that is a way out of a losing pass. So the rider
## rides on, neutral, and [b]can still be hit[/b]: the host fills its input with nothing, as it does
## for an empty chair, and the seat keeps its token so the player's ticket brings them back to it.
## What happens if they never come back is the server's business - see [DedicatedHost].
const ABSENT_PEER_ID := -2

## A matchmade rider dropped (M24): its chair is [constant ABSENT_PEER_ID] now. Host only.
signal rider_absent(target: int, token: String)
## A matchmade rider came back to its chair, from away or from a knight riding for it. Host only.
signal rider_returned(target: int, token: String)
## A matchmade account signed in again on a new connection, which took its chairs (M24): the old
## connection, [param old_peer], is to be shown out. Host only.
signal peer_replaced(old_peer: int)

## How long a side has to stand empty before it forfeits the match, in ticks. Two
## seconds at 60 Hz.
##
## [b]A delay rather than an immediate call, for three reasons that all point the
## same way.[/b] A chair is legitimately empty for a moment in the ordinary
## course of things: during a host migration while its owner dials back in, and
## after any disconnect that the peer recovers from. Forfeiting on the instant
## would also mean that the normal end of a session - everybody closing their
## windows - awards somebody a match on the way out, which is what it did: the
## first version of this rule fired at teardown and M4's check reported the match
## ending twice, once by being played and once by everyone going home. Two
## seconds is longer than any of those and far shorter than a round.
const ABANDON_GRACE_TICKS := 120

## How long a re-forming host waits for the survivors before riding without them,
## in ticks. Eight seconds at 60 Hz.
##
## [b]Generous on purpose, because what is being waited for is slow.[/b] A
## survivor has to notice the dead host on an ENet timeout, wait out
## [constant HostMigration.DIAL_DELAY], dial, and then complete netfox's clock
## sync - which takes its samples over a second or more. Riding before they
## arrive would mean their rider sits on the line while the pass happens around
## it. Against that, a peer that is never coming back must not hold the match
## up for ever, so there is a bound, and the pass rides on without them when it
## expires - which is just the short-handed rule arriving late.
const REJOIN_GRACE_TICKS := 480

## Predicted shots kept while waiting for the host's answer, keyed by fire tick,
## and how many ticks to keep them for. Three seconds is several round trips at
## any latency worth supporting and a comfortable margin over the bolt cycle.
const PREDICTION_KEEP_TICKS := 180

@export var layout: ArenaLayout
@export var tuning: RiderTuning
@export var rifle_tuning: RifleTuning
@export var round_tuning: RoundTuning

## The rules this match is played under, as opposed to how it feels to play.
##
## The host's choice, broadcast to every client with the lane mapping. A client's
## own copy is overwritten by whatever the host sends, so there is no way for two
## peers to be playing different rules.
@export var rules: MatchRules

## Hand out rounds without regard to the thresholds or the cap.
##
## For tools/shot_check.sh, which measures hit registration and has to keep
## firing at the same target for the length of a run. The economy is M3's own
## business and is checked by tests/sim/ammo_economy_test.gd and
## tools/round_check.sh; leaving it switched on there would mean measuring the
## rewind with two rounds out of every nine.
var unlimited_ammo := false

## Let a resolved shot wound, degrade and kill.
##
## Off for tools/shot_check.sh, for the same reason: a harness that aims at the
## chest and fires every 66 ticks kills its target twice over inside the run,
## and M2's claim is about where the host said the round went, not about what it
## did when it got there.
var damage_enabled := true

## The world the match is ridden in (M17), or null until the host has rolled one or said which.
##
## [b]Rolled by the host when a match begins[/b] - [method begin] and [method restart_match] -
## from [member rules]' four world rows, and published beside the rules on the same cadence, so a
## late joiner is told it for free and a migration successor keeps its last copy, as it keeps the
## rules. [b]Nothing here reads it.[/b] The field a stray round stops on is one size in every
## world, so a roll can never change who got shot.
var world_pick: WorldPick = null
var _world_rng := RandomNumberGenerator.new()
var _world_rng_ready := false
## The last world said out loud, so a republication of the same one stays quiet.
var _world_said := {}

## lane -> Mount
var mounts := {}
## Who is in which chair. Authoritative on the host, broadcast whole. From M6 an
## owner is a peer [i]and[/i] a slot on it, so that one machine's two players can
## be told apart; see [SeatTable], which is where that rule lives.
var seats := SeatTable.new()
## What each chair is painted with, by target id (M8). Every entry is a
## [Loadout] already resolved against [CamoLibrary], so a view can hand one
## straight to a material without checking it.
var loadouts := {}
## Ticks to wait before the paint is exchanged at all.
##
## [b]Cosmetics stay off the match-startup path, and this is the second half of
## keeping them there.[/b] The first half is that nothing loads a camo resource
## while the mounts are being spawned (see [CamoLibrary] and
## [method MountView._ready]). The second is that the loadout table is neither
## declared nor published while the session is coming up: the host republishes
## the seat mapping, the rules, the readiness and the timeline several times
## during a handshake, and adding a cosmetic broadcast to each of those - plus
## the resource load that applying it triggers - is work competing with the one
## exchange in the game that has to be quick.
##
## Half a second, coalesced: every change during the rush produces one table,
## sent once, after it. Nobody can ride before then, so there is nothing to see.
const PAINT_SETTLE_TICKS := 30

## Host only: what each peer said its players were wearing, as peer id -> an
## array of [Loadout] by slot.
##
## [b]Kept apart from the seat table, because the two arrive in either order.[/b]
## A joining peer asks for a chair and declares its paint in the same breath, but
## the declaration is keyed to a slot on a peer and a chair is not assigned yet
## when it lands. Holding it by owner rather than by chair means seating and
## painting cannot race: whichever happens second rebuilds the published table
## from both.
var _declared := {}
## Tick the paint table last changed, or -1 when there is nothing to send. See
## [constant PAINT_SETTLE_TICKS].
var _paint_dirty_tick := -1
## Client only: the tick to declare this machine's paint on, or -1 once it has.
var _paint_declare_tick := -1
## The last table actually broadcast, so an unchanged one is not sent twice.
var _paint_sent := {}

## Host migration: the succession order, the snapshot heartbeat and the handover
## (M9). A child rather than an autoload, because a migration is a thing that
## happens to a match and there is no match outside this node.
var migration: HostMigration

## Host side, during a re-form: the tick the pair were put back on the line, or
## -1. While this is set the host is waiting for the survivors to dial in and
## nothing is scheduled past the hold. See [method assume_authority].
var _reform_at := -1
## The tokens a re-forming host is still waiting for a chair to be claimed by.
var _reform_expecting: Array[String] = []
## Host side: lane -> the tick it was last seen with somebody on it. See
## [constant ABANDON_GRACE_TICKS].
var _occupied_since := {}
## The pass being re-ridden.
var _reform_pass := 0

var rails: RailsPath
## The seats this machine is riding, by slot. Empty until one is assigned, one
## entry long for an ordinary peer, two for a splitscreen pair.
var local_riders: Array[Rider] = []
## The first of them, which is the whole answer on any machine with one player.
##
## [b]Kept as the plain singular it always was, and that is not laziness.[/b]
## Everything that is about [i]this machine[/i] rather than about a particular
## player - the debug overlay's "(you)", the harnesses that drive one chair - is
## asking about slot 0 and should not have to say so. What had to change is
## everything that is about a [i]player[/i]: see [member local_riders].
var local_rider: Rider = null
## The horse under it.
var local_mount: Mount = null

## How many players are sitting at this machine.
##
## Set by the client layer before [method begin], and sent to the host with the
## request for a chair, so a joining pair is seated in one message rather than
## in two round trips. The sim never discovers this for itself: how many people
## are on a sofa is not a thing a simulation can know.
var local_players := 1

## What this machine's players are wearing, by slot, as [Loadout]s (M8).
##
## Set by the client layer before [method begin] for the same reason
## [member local_players] is: what somebody chose in the armory is not a thing a
## simulation can discover, and the save file it came from is read before the
## arena exists. An empty array means the starter paint.
##
## Read once, in [method begin], which is also the only moment a loadout is
## declared. There is deliberately no path for changing paint mid-session: the
## armory is a screen in [Boot] and is not reachable from a match, so a setter
## would be an untested RPC with no caller. If one is ever wanted, it is this
## array plus a second call to [method _accept_loadouts] - the host already
## republishes the whole table whenever anything changes.
var local_loadouts: Array = []

## The round, as a timeline of phases keyed to ticks. Shared by reference with
## every rider: the phase a rider rides under and the phase the host decided are
## the same object, so they cannot drift.
var flow: RoundFlow
## Rounds won, by lane. First to [member MatchRules.rounds_to_win] takes it.
var round_wins := {RailsPath.LANE_A: 0, RailsPath.LANE_B: 0}
## Which round is being ridden, counting from 1.
var round_number := 1

## Whether the first round waits for both riders to say they are ready.
##
## [b]Off by default, which is deliberate and is not laziness.[/b] Readiness is a
## thing a [i]person[/i] declares, and three of this project's four harnesses
## have no person in them: they fill both lanes from a script and expect the
## charge to follow. So the sim's resting behaviour is the one a harness needs -
## a filled arena rides - and the arena scene, which is the only part of the
## program that knows a human is watching, switches this on. A lane filled by a
## bot (M7) or by practice is ready the moment it is claimed, for the same
## reason: there is nobody there to press anything.
var require_ready := false

## target id -> whether that rider has declared itself ready. Authoritative on
## the host, broadcast whole for the three reasons the seat mapping is.
var ready_seats := {0: false, 1: false, 2: false, 3: false}

## [b]The lobby room's three switches (M15, docs/UI_FLOW.md §4.9), all off by default.[/b] The
## room is a page over this arena, and it is the room that decides when a match starts, who may
## sit down and whether a bot makes way - so the sim learns three yes-or-no answers and nothing
## about pages. Off, every harness, the attract joust and a command-line session ride exactly as
## they did at v0.14.0.
##
## [member hold_start]: a filled, ready arena does not form its first round by itself; the host
## presses START and the room calls [method start_held] after its countdown.
var hold_start := false
## [member seating_open]: whether an arriving peer is given a chair, and whether anybody may move.
## Shut while a match rides, which is what makes a late joiner a spectator: it is sent the whole
## match as every late joiner always was, and simply has no horse in it. A migrating survivor
## still gets its own chairs back, by name - that path is [method _reclaim_seats], not this one.
var seating_open := true
## [member bots_yield]: a person who needs a chair and finds none free takes a bot's (decided at
## Start M15). Bots are fillers.
var bots_yield := false
## A matchmade match on a dedicated server (M24): nobody is dealt a chair on arrival, only on a
## ticket that checks out; a departure leaves its rider [constant ABSENT_PEER_ID]; chairs are the
## orders', so nobody changes them. Host only.
var matchmade := false
## Turns a join ticket into the seat token it sits under, or "" to refuse it (M24): set by
## [DedicatedHost], which owns the ticket rules. Called as (ticket, peer_id).
var ticket_gate := Callable()
## Casual (M24): token -> the chair a knight is riding for that player, so the player can have it
## back ("the knight makes way", decided at Start M24).
var _stood_in := {}
## What an absent rider was wearing, by chair, so dropping out does not repaint the horse (M24).
var _absent_paint := {}

## peer id -> how many players are at that machine, as it asked. What re-seats a peer that was
## benched while a match rode, or lost a chair when the team size changed (M15).
var _wanted := {}

## When a closing pair earns its next round. Host-side: only the host knows both
## riders' authoritative positions, so only the host can decide.
var _economy: AmmoEconomy
## Pass the host has already re-armed for, so a pass boundary is noticed once.
var _armed_pass := -1
## Tick of the round start this peer has already put on the line, so a boundary
## is noticed once. Every peer applies it from the timeline rather than from a
## message. Keyed to the tick rather than the round number so that restarting
## the same round - which the playtest does with a key - still places riders.
var _placed_start_tick := -2
## Tick of the CHARGE entry this peer has already supplied riders for, so a pass
## boundary hands out ammunition once. See [method _apply_pass_supply].
var _supplied_tick := -2

## The arena as solid boxes, for shots that stop on the tilt or the ground.
var world: StaticWorld
## Rewind and the analytic ray tests. Present on every peer: the host resolves
## through its history, a client predicts through [method
## LagCompensation.resolve_live], and both use the same accumulation.
var lag: LagCompensation

# Shot bookkeeping. Counters rather than logs, because what matters about hit
# registration is a rate, and tools/shot_check.sh asserts on these.
## Shots this peer pulled the trigger on.
var shots_fired := 0
## Authoritative resolutions this peer has seen, for any rider.
var shots_resolved := 0
## Shots where this peer predicted one zone and the host resolved another, with
## nothing to explain it. The number M2 exists to keep at zero.
var shot_divergences := 0
## Shots that disagreed because the host cut the rewind short at the 250 ms
## window. Counted apart from the above because these are the fairness bound
## working rather than hit registration failing: the host deliberately resolved
## against a newer target than the shooter saw.
var shot_clamped_divergences := 0
## Shots the host refused: no lane, or the bolt was not clear.
var shot_rejections := 0
## Shots the host refused because the rifle was empty.
##
## Not a fault and counted apart from the above: a client's ammunition count
## reaches it half a round trip after the host's, so a player who fires on the
## very tick their last round went is refused by the clock rather than by the
## rules. The bolt makes at most one such shot possible at a time.
var shots_dry := 0
## Wounds, grazes, horse hits and kills this peer has applied.
var hits_applied := 0
var kills_applied := 0
## Shots whose rewind was cut short by the 250 ms window - a high-ping shooter
## being made to lead rather than being handed a kill behind cover.
var shot_clamps := 0
## Shots the host had no exact history sample for and resolved against the
## nearest. Should be zero; above zero means the window or the buffer is
## mis-sized.
var shot_approximations := 0
## Shots where the shooter's report of its own scope state was too far from the
## host's record to be accepted.
var scope_mismatches := 0
## Worst gap, in metres, between where a shooter thought it was firing from and
## where the host had it. Host-side, and the number the whole agreement argument
## rests on: if this grows, predictions stop matching resolutions.
var worst_origin_mismatch := 0.0

## Shots that arrived too late to resolve at all: fired on a tick the history no
## longer holds. Reported rather than treated as a fault - a shot lost to a
## stalled link is the link's doing, not the shot path's.
var shots_too_late := 0

## Shots where the shooter's description of its own state at the fire tick was
## outside what the host could allow, and the host used its own instead. Should
## be zero: the bounds are sized by how far the state could have changed in the
## ticks the host has not simulated yet, so exceeding one means a desynced or
## dishonest client. See [method _resolve_authoritatively].
var claims_refused := 0
## How far, in metres, the worst refused claim exceeded what the host allowed.
## Zero while every claim is inside its bound.
var worst_origin_excess := 0.0

## (shooter lane, fire tick) -> what that shooter predicted, awaiting the host's
## answer.
##
## [b]Keyed by lane as well as tick, which is not belt and braces.[/b] Two riders
## can pull the trigger on the same tick - routinely, once both are quickscoping
## on a rhythm - and the host answers both. Keyed by tick alone, the first answer
## to arrive is matched against whichever prediction sits under that tick,
## regardless of who fired it, and a shot resolved exactly as predicted is
## reported as a divergence because it was compared with somebody else's shot.
## Found by tools/round_check.sh, where both riders fire for the length of a
## round rather than one peer at a time.
var _predicted := {}

## Tick the charge begins on, -1 until the host has named it.
var start_tick := -1


## target id -> RollbackSynchronizer. One a rider; see [method _attach_netfox].
var _synchronizers := {}


func _ready() -> void:
	if layout == null:
		layout = ArenaLayout.new()
	if tuning == null:
		tuning = RiderTuning.new()
	if rifle_tuning == null:
		rifle_tuning = RifleTuning.new()
	if round_tuning == null:
		round_tuning = RoundTuning.new()
	if rules == null:
		# The host's command line may have named one before the arena existed;
		# see NetClock.requested_rules. A client's copy is replaced by the
		# host's as soon as the assignment arrives.
		rules = NetClock.requested_rules if NetClock.requested_rules != null else MatchRules.new()
	flow = RoundFlow.new()
	_economy = AmmoEconomy.with_thresholds(rifle_tuning.chamber_thresholds_m, rules)
	rails = RailsPath.with_layout(layout)
	# Built from the layout, so the boxes a shot stops on are the same numbers
	# ArenaBuilder raises the grounds from. See StaticWorld.
	world = StaticWorld.from_layout(layout)
	lag = LagCompensation.create(rails, world, rifle_tuning)
	_apply_practice_range()
	_spawn_mounts()
	apply_gear()

	migration = HostMigration.new()
	migration.sim = self
	add_child(migration)

	NetClock.peer_joined.connect(_on_peer_joined)
	NetClock.peer_left.connect(_on_peer_left)
	# After the rollback has run, so the host decides on fresh positions and a
	# round boundary lands between ticks rather than inside one.
	NetworkTime.after_tick_loop.connect(_on_after_tick_loop)


func _exit_tree() -> void:
	if NetworkTime.after_tick_loop.is_connected(_on_after_tick_loop):
		NetworkTime.after_tick_loop.disconnect(_on_after_tick_loop)


## Called once the session is up and this scene is in the tree.
##
## The host claims a lane here rather than in _ready, because before the session
## exists there is no peer id to claim it with. A client asks instead of waiting
## to be told, which removes an ordering race: the host may well have assigned
## the lane before the client had a MatchSim in the tree to hear about it, and
## that RPC would have gone nowhere.
## Build the arena: one mount a lane, each carrying both its seats.
##
## [b]Both seats always exist, whatever the team size.[/b] netfox addresses
## replicated state by node path, so the tree has to be identical on every peer -
## and a client's [MatchRules] is only overwritten by the host's after this has
## run. Spawning seats to suit a team size the client has not been told yet would
## leave two peers with different trees and nothing to say so. So the shape is
## fixed and [member MatchRules.team_size] decides only whether anybody is given
## the second chair. See [method Mount.seats].
func _spawn_mounts() -> void:
	for lane: int in LANES:
		var mount: Mount = MOUNT_SCENE.instantiate()
		mount.name = "Mount%s" % RailsPath.lane_name(lane)
		mount.configure(lane, rails, tuning, rifle_tuning, round_tuning, flow)
		add_child(mount)
		# The mount and its seats stay the host's for their whole lives, because
		# they carry the authoritative state. Only the input nodes change hands.
		# See RiderInput for why those cannot be the same node.
		mount.set_multiplayer_authority(_server_peer_id())
		for rider: Node in mount.seats():
			rider.set_multiplayer_authority(_server_peer_id())
			# Until the host says otherwise the host also fills in the input,
			# which is the right resting state for an empty chair and for a
			# bot-filled one later (M7).
			(rider.input as Node).set_multiplayer_authority(_server_peer_id())
		mount.place_for_pass(layout.separation_for_pass(0))
		mounts[lane] = mount
		for seat: int in Hitboxes.SEATS:
			_synchronizers[Hitboxes.target_id(lane, seat)] = _attach_netfox(mount, seat)
		# Connected on every peer, though only the host has anything to rewind.
		# A client simulates only the mount it rides, so that is all it ever
		# records, and it never asks: its view of what it is shooting at is the
		# latest authoritative state, sitting on the nodes. Gating this on
		# NetClock.is_server would be wrong anyway - mounts are spawned before the
		# session exists, which is the ordering NetClock.request_host requires.
		mount.simulated.connect(_on_mount_simulated.bind(mount))


## Record a mount's pose, and both its riders', for the tick just simulated.
##
## [b]Recorded under [code]tick + 1[/code], and that is not an off-by-one.[/b]
## netfox labels state by the tick it is the input to, not the tick that
## produced it: simulating tick N yields the state it records for N + 1, and
## [method RollbackSynchronizer.get_last_known_state] speaks the same language.
## Since a client tells the host its view time in exactly that label, the
## history has to be keyed the same way or every rewind lands one tick out - a
## third of a metre at a gallop, which at 500 m is most of a head.
func _on_mount_simulated(tick: int, mount: Mount) -> void:
	lag.record(mount.lane, tick + 1, mount)


## Godot's MultiplayerAPI always reports the server as 1, whatever ENet handed
## out for everyone else.
func _server_peer_id() -> int:
	return 1


## Whether this peer predicts the rider in [param target].
##
## [b]Predict a rider only on a peer that actually receives its input.[/b]
## Prediction means carrying the last known input forward when none has arrived
## for the tick yet. That is right for the host, which receives everyone's
## input and must never stall, and right for a peer's own rider, which is what
## client-side prediction is. It is actively wrong for a client's view of an
## opposing rider: input is sent to the host only, so the client has none to
## carry forward, and predicting from nothing means inventing a horse that
## gallops straight and level while the real one brakes and weaves - then
## snapping it back every time authoritative state lands.
##
## The first ride check measured that as the remote rider repeatedly jumping
## about 21 m. With prediction off for those riders they are pure authoritative
## state, smoothed by the interpolator, which is what docs/DESIGN.md's data flow
## describes: predict your own, interpolate the others.
func _set_prediction(sync: RollbackSynchronizer, rider: Node) -> void:
	sync.enable_prediction = NetClock.is_server \
		or (rider.input as Node).is_multiplayer_authority()


## One synchronizer per [b]rider[/b], not per horse.
##
## [b]A synchronizer's input history holds one owner's input, and the sixth
## netfox fault of this project was finding that out.[/b] M5 began with a single
## synchronizer a mount carrying the horse's state, both riders' state and both
## riders' input - which netfox looks built for, since
## [code]_submit_input[/code] decodes an arriving packet against
## [code]get_properties_owned_by(sender)[/code] and
## [code]get_owned_properties()[/code] filters per node. It is not.
##
## [code]_RollbackHistoryRecorder.record_input[/code] extracts the properties the
## [i]local[/i] peer owns and writes them with
## [code]_input_history.set_snapshot(tick, input)[/code] - a replace, not a
## merge, though the buffer has a [code]merge[/code] the author wrote for
## something. So on the host, recording its own input for the empty second chair
## overwrote, every tick, the snapshot the client's [code]_submit_input[/code]
## had just stored for the primary. The host then simulated that whole team from
## nothing.
##
## It presented exactly as M1's first fault did, and is worth measuring the same
## way: the client's horse rode a flat gallop on the host at
## [b]14.000 m/s and lean 0.0000[/b], passing d=117.500, 145.500, 173.500 at
## 120-tick intervals, while on its own screen it was weaving and braking. No
## warning, no divergence counter, nothing in either log. Two players on one
## authoritative body is simply outside what one synchronizer does.
##
## So each rider gets its own, and the split is by what each of them decides:
##
## [br]- [b]The primary's[/b] carries the horse's rails state as well as its own
##   aim, scope and plate, because the rails are what a driver's input moves and
##   the resimulation window for them should be the driver's.
## [br]- [b]The second's[/b] carries only its own. Its aim moves a plate that
##   stops bullets, so a late input has to resimulate it - and now it does,
##   governed by its own input history rather than by its teammate's.
##
## Both are rooted at the mount, so both have it in their node list and both
## offer it every tick; [method Mount._rollback_tick] takes the first offer and
## drops the second. That is also why a [Rider] is not rollback-aware - under two
## synchronizers it would be simulated twice.
func _attach_netfox(mount: Mount, seat: int) -> RollbackSynchronizer:
	var rider := mount.seat_at(seat)
	var sync := RollbackSynchronizer.new()
	sync.name = "Rollback%s" % Hitboxes.seat_name(seat).capitalize()
	sync.root = mount
	# Input goes to the host only. Clients learn what a remote team did from
	# authoritative state, which is the model in docs/DESIGN.md and saves
	# sending every rider's input to everyone.
	sync.enable_input_broadcast = false
	mount.add_child(sync)
	if seat == Hitboxes.SEAT_PRIMARY:
		for property: String in Mount.STATE_PROPERTIES:
			sync.add_state(mount, property)
	for property: String in Rider.STATE_PROPERTIES:
		sync.add_state(rider, property)
	for property: String in RiderInput.PROPERTIES:
		sync.add_input(rider.input, property)
	_set_prediction(sync, rider)
	sync.process_settings()

	if seat == Hitboxes.SEAT_PRIMARY:
		# Interpolates the derived transform, not the rails scalars, so no frame
		# has to re-derive it after the fact. One a mount: it is the horse that
		# moves, and the seats ride its transform.
		var interpolator := TickInterpolator.new()
		interpolator.name = "TickInterpolator"
		interpolator.root = mount
		mount.add_child(interpolator)
		for property: String in Mount.INTERPOLATED_PROPERTIES:
			interpolator.add_property(mount, property)
		interpolator.process_settings()

	return sync


# --- Seat assignment, host side ---

func _on_peer_joined(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	# A matchmade arrival is seated on its ticket, never before (M24): see _admit_ticket.
	if matchmade:
		return
	if not seats.seats_of(peer_id).is_empty():
		return
	# [b]Nothing is dealt out while a re-form is pending.[/b] The chairs are being
	# held for people who are dialling back in, by name, and this handler runs
	# before the arriving peer has said which name is its own - so a chair given
	# here is a guess, and a guess that has to be taken back a moment later. The
	# request itself seats them; see _reclaim_seats.
	if _reform_at >= 0:
		return
	# A match is riding behind a lobby room (M15): the arrival watches it, and is seated when the
	# room opens again. See [member seating_open].
	if not seating_open:
		return
	# One chair on arrival, because that is all the host knows to give: how many
	# players are at the far end is something only that machine can say, and it
	# says so in [method _rpc_request_assignment]. A pair therefore lands in one
	# chair for as long as the request is in flight, and is topped up when it
	# arrives - which is the same ordering a single player has always had.
	var target := _chair_for_person(-1)
	if target < 0:
		push_warning("[sim] peer %d joined with no free seat" % peer_id)
		return
	_claim_seat(target, peer_id, 0)
	_publish_assignment()


## A peer left, so its chair is empty again.
##
## [b]The round carries on without it.[/b] docs/DESIGN.md's short-handed rule is
## that a 2v2 a rider short rides 2v1 - an empty chair is an empty chair - so
## this vacates the seat and republishes, and nothing stops. A team that has lost
## its last occupant is a different matter, and is handled where a round ends.
func _on_peer_left(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	if matchmade:
		_mark_absent(peer_id)
		return
	# Every chair the peer held, which is the splitscreen half of this. A pair
	# that pulls its cable would otherwise leave its second player on the horse
	# for the rest of the match, driving nothing and blocking the chair.
	var held := seats.vacate_peer(peer_id)
	_wanted.erase(peer_id)
	# Its paint goes with its chairs. Left behind, the next peer to be handed one
	# of those chairs would ride in the departed player's camo until it declared
	# its own - and a peer that never declares one would keep it for the match.
	_declared.erase(peer_id)
	_publish_loadouts()
	if held.is_empty():
		return
	_publish_assignment()


func begin(is_server: bool) -> void:
	if not is_server:
		# Identity travels with the request for a chair rather than in a
		# handshake of its own (M9). The host seats a peer the moment ENet
		# reports the connection, so a token that arrived separately could land
		# before or after the seating and the two would race; sent here they
		# cannot, because this is the first thing a joining peer says.
		# A matchmade client presents its ticket rather than its token (M24): NetClock.credential.
		_rpc_request_assignment.rpc_id(_server_peer_id(), local_players,
			NetClock.credential(), NetClock.migration_port())
		# Scheduled, not sent: a chair is the match and paint is paint, and only
		# one of them belongs in a handshake. See
		# [constant PAINT_SETTLE_TICKS].
		_paint_declare_tick = NetworkTime.tick + PAINT_SETTLE_TICKS
		return
	_accept_loadouts(_own_peer_id(), _loadout_wire())
	# The world, rolled before anything is published so the first word every peer hears carries it.
	_roll_world()
	# A host with nobody at it - the menus' attract joust (M14) - takes no chair: both are the
	# bots'. _seat_local_players clamps to one, because that number usually arrives over the wire.
	if local_players > 0:
		_wanted[_own_peer_id()] = local_players
		_seat_local_players(_own_peer_id(), local_players)
	# Peers that connected before this scene was up still need a seat. One each:
	# a pair among them asks for its second chair itself, and has not been able
	# to yet.
	for peer_id in multiplayer.get_peers():
		if seats.seats_of(peer_id).is_empty() and seating_open and not matchmade:
			var target := _chair_for_person(-1)
			if target >= 0:
				_claim_seat(target, peer_id, 0)
	_publish_assignment()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_assignment(wanted: int = 1, token: String = "", migrate_port: int = 0) -> void:
	if not NetClock.is_server:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	# On a dedicated server the token is a ticket, and the ticket decides (M24).
	if matchmade:
		_admit_ticket(peer_id, token)
		return
	# [b]Over Steam a token belongs to the account that first claimed it (M23).[/b] Another
	# account presenting it - after a migration, to take somebody else's horse - is seated as a
	# newcomer under a token of its own instead. See HostMigration.claim.
	token = migration.claim(token, peer_id)
	# Noted before the seating, so a chair claimed below is stamped with the
	# token that claimed it.
	migration.note_peer(peer_id, token, migrate_port)
	# [b]A rejoining peer is given the chairs its token already holds, not the
	# next free ones.[/b] This is the whole of the re-handshake after a
	# migration: the new host has already re-seated the arena from the snapshot,
	# so the chairs are sitting there with the right tokens on them and no
	# occupant, waiting for the ids to be filled in.
	_wanted[peer_id] = clampi(wanted, 1, Hitboxes.SEATS_PER_MOUNT)
	if not _reclaim_seats(peer_id, token):
		# Its name goes on whatever it was dealt on arrival, and then it is
		# topped up to as many chairs as it has players - unless a match is riding
		# behind a lobby room, when it watches instead (M15).
		_stamp_token(peer_id, token)
		if seating_open:
			_seat_local_players(peer_id, wanted)
	_publish_assignment()
	# After the mapping, so a peer told what it is riding is told in the same
	# breath what has already happened to it.
	_publish_restored_state(peer_id)


## Write [param token] onto every chair [param peer_id] already holds, so the
## seat table and every snapshot taken from it name their occupants. Host only.
##
## [b]Needed because a chair is dealt out before its occupant has said what it is
## called.[/b] The host seats an arriving peer the moment ENet reports the
## connection, which is necessarily before the message carrying that peer's token
## has arrived - and the handler for that message tops a peer up rather than
## re-seating it, so without this the chair would stay nameless for the whole
## match. Found by killing a host and watching the survivor hand both horses to
## nobody: its own chair had no name in the snapshot, so the re-seating could not
## tell that the chair was its own. And an arena where nobody is sitting anywhere
## has no empty lane to award the match to either, so the match did not end
## either - one missing line, two silent failures.
func _stamp_token(peer_id: int, token: String) -> void:
	if token.is_empty():
		return
	for target: int in seats.seats_of(peer_id):
		if seats.token_of(target) != token:
			seats.claim(target, peer_id, seats.slot_of(target), token)


## Put [param peer_id] back in whatever chairs [param token] was in, and say
## whether there were any. Host only.
##
## [b]The peer id is the only thing that changes.[/b] The chair, the slot and the
## token are the ones the snapshot restored, so a splitscreen pair comes back to
## its own two chairs on its own team, and a rider comes back to the horse it was
## already wounded on.
func _reclaim_seats(peer_id: int, token: String) -> bool:
	if token.is_empty() or token == SeatTable.BOT_TOKEN:
		return false
	var owed: Array[int] = []
	# Connections this one replaces (M24), to be shown out once their chairs are handed over.
	var stale: Array[int] = []
	for target: int in seats.seats_of_token(token):
		var held_by := seats.peer_of(target)
		if held_by == SeatTable.NOBODY or held_by == ABSENT_PEER_ID:
			owed.append(target)
		elif matchmade and held_by > 0 and held_by != peer_id:
			# [b]The same account on a new connection, before this server has noticed the old one go
			# (M24).[/b] A client killed and started again can be back inside ENet's timeout. The
			# ticket says who it is, so the new connection takes the chair and the old one is shown
			# out - otherwise the player waits out the timeout on a server that thinks they are
			# still riding.
			owed.append(target)
			if not stale.has(held_by):
				stale.append(held_by)
	if owed.is_empty():
		return false
	# [b]And it gives back whatever it was dealt on arrival.[/b] The host seats
	# an arriving peer before that peer has said what it is called, so a
	# rejoining player is holding a chair picked for a stranger as well as the
	# ones being kept for it by name. Left in place, that is a peer riding three
	# horses: M6's check found exactly that, because its own teardown migrated a
	# match and the pair came back to its two chairs plus the one it had been
	# handed at the door.
	for target: int in seats.seats_of(peer_id):
		if not owed.has(target):
			seats.vacate(target)
			ready_seats[target] = false
	for target: int in owed:
		var returning := seats.peer_of(target) != SeatTable.NOBODY
		seats.claim(target, peer_id, seats.slot_of(target), token)
		_absent_paint.erase(target)
		# Readiness is not asked for again: these people were already riding. A matchmade chair
		# keeps whatever it had (M24) - a first arrival has a ready-up to do.
		if not matchmade:
			ready_seats[target] = true
		print("[sim] %s returns to %s %s" % [token,
			RailsPath.lane_name(Hitboxes.lane_of_target(target)),
			Hitboxes.seat_name(Hitboxes.seat_of_target(target))])
		if returning:
			rider_returned.emit(target, token)
	for old: int in stale:
		_wanted.erase(old)
		print("[sim] peer %d is replaced by peer %d and shown out" % [old, peer_id])
		# Told why before the door closes, or a client that was only slow would dial straight back
		# in on the same ticket and take the chair back - and the two would trade it every two
		# seconds. See DedicatedHost.
		peer_replaced.emit(old)
	return true


## Give [param peer_id] a chair for each of its [param wanted] players, host
## side, keeping whatever it already holds.
##
## [b]The chairs a pair is given are beside each other, and that is a decision
## rather than an accident of ordering.[/b] See
## [method SeatTable.free_seat_beside]: the balanced order hands out primaries
## before seconds, which would seat two people on one sofa on opposite teams.
##
## Idempotent, like every other seating path here: a repeated request from a peer
## that is already seated changes nothing, which is what lets this be the
## reply-to-anything handler it is.
func _seat_local_players(peer_id: int, wanted: int) -> void:
	# Clamped, because this number arrives over the wire. A peer claiming four
	# players would otherwise fill the arena on its own and lock everybody else
	# out of a match it is not even hosting.
	for slot in range(clampi(wanted, 1, Hitboxes.SEATS_PER_MOUNT)):
		if seats.seat_of(peer_id, slot) >= 0:
			continue
		var target := _chair_for_person(seats.seat_of(peer_id, 0))
		if target < 0:
			# Named rather than ignored: a pair that could only be half seated
			# has a player holding a controller that does nothing, and the one
			# thing worse than telling them is not telling them.
			push_warning("[sim] peer %d asked for %d chair(s); the arena has %d free" % [
				peer_id, wanted, slot])
			return
		_claim_seat(target, peer_id, slot)


## A chair for a person: a free one beside [param beside] if there is one, else the balanced
## order's next - and, behind a lobby room, a bot's when every chair is taken (M15, decided at
## Start M15: bots are fillers). The bot is moved out here, so the caller claims an empty chair.
## -1 when there is nothing to give.
func _chair_for_person(beside: int) -> int:
	var target := seats.free_seat_beside(beside, rules.team_size) if beside >= 0 \
		else seats.free_seat(rules.team_size)
	if target >= 0 or not bots_yield:
		return target
	var bots := bot_seats()
	if bots.is_empty():
		return -1
	# Beside the asker first, for the reason free_seat_beside gives; then primaries before
	# seconds, so the arena stays balanced the way a free chair would have.
	var pick := -1
	if beside >= 0:
		for bot_chair: int in bots:
			if Hitboxes.lane_of_target(bot_chair) == Hitboxes.lane_of_target(beside):
				pick = bot_chair
				break
	if pick < 0:
		bots.sort_custom(func(a: int, b: int) -> bool:
			return Hitboxes.seat_of_target(a) < Hitboxes.seat_of_target(b) \
				or (Hitboxes.seat_of_target(a) == Hitboxes.seat_of_target(b) and a < b))
		pick = bots[0]
	_unseat_bot(pick)
	print("[sim] the bot in lane %s %s makes way" % [
		RailsPath.lane_name(Hitboxes.lane_of_target(pick)), Hitboxes.seat_name(Hitboxes.seat_of_target(pick))])
	return pick


func _unseat_bot(target: int) -> void:
	seats.vacate(target)
	ready_seats[target] = false
	rules.chair_bots.erase(target)


## Ask to move to a particular seat. Called by the lobby roster.
##
## [b]Players pick from a roster, and the host still seats a joiner first.[/b]
## M5 decided the four chairs are claimed rather than dealt out - but an arena
## nobody has sat down in cannot ride, and three of this project's harnesses have
## no person in them to do the claiming. So a joining peer is given the first
## balanced seat going, and this is how anybody moves afterwards. First come
## wins: a seat already taken refuses the request rather than evicting its
## occupant, and the asker is told by the republished mapping that nothing moved.
func request_seat(target: int, slot: int = 0) -> void:
	if NetClock.is_server:
		_take_seat(_own_peer_id(), target, slot)
		return
	_rpc_request_seat.rpc_id(_server_peer_id(), target, slot)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_seat(target: int, slot: int = 0) -> void:
	if not NetClock.is_server:
		return
	_take_seat(multiplayer.get_remote_sender_id(), target, slot)


## Move [param peer_id]'s player [param slot] into [param target], if it is free
## and offered. Host only.
##
## [b]It is the slot that moves, not the machine.[/b] Before M6 this vacated
## whatever chair the peer held - the only one it could hold - and that is
## exactly the line that would have thrown a splitscreen player's team-mate out
## of the arena every time they changed chairs. A move now empties the chair
## belonging to the player who asked, and leaves the other one alone.
func _take_seat(peer_id: int, target: int, slot: int = 0) -> void:
	# A matchmade match's chairs are its orders' (M24).
	if matchmade:
		return
	if not TARGETS.has(target) or not _seat_is_offered(target) or not seating_open:
		return
	if not seats.is_free(target):
		# A person may take a bot's chair behind a lobby room, as an arrival does (M15).
		if not (bots_yield and seats.peer_of(target) == BOT_PEER_ID and peer_id != BOT_PEER_ID):
			return
		_unseat_bot(target)
	slot = clampi(slot, 0, Hitboxes.SEATS_PER_MOUNT - 1)
	var held := seats.seat_of(peer_id, slot)
	if held == target:
		return
	if held >= 0:
		seats.vacate(held)
		ready_seats[held] = false
	_claim_seat(target, peer_id, slot)
	_publish_assignment()


## Whether a seat is part of this match at all.
##
## A second's chair is only offered in a 2v2, which is the whole of what
## [member MatchRules.team_size] does: the nodes exist either way, and this is
## what decides whether anybody may sit in them.
func _seat_is_offered(target: int) -> bool:
	return SeatTable.is_offered(target, rules.team_size)


## Whether the match has everybody it needs to ride.
##
## [b]One living rider a side is enough, and that is docs/DESIGN.md's
## short-handed rule.[/b] "The round rides 2v1": an empty second's chair is an
## empty chair, so what a match waits for is a team on each side of the tilt and
## never a full complement. A leaver therefore does not end anybody's match
## either - the round carries on a rider short.
##
## [b]Read off the seats and not off [member seats], which is not
## pedantry.[/b] The host mutates the mapping in [method _claim_seat] and only
## then publishes it, so a question asked of the mapping is already answered
## "yes" by the time [method _apply_assignment] runs - which made the
## before-and-after comparison there always equal, and
## [signal lanes_filled] never fire. The seats carry what has actually been
## applied, on every peer, which is what that transition is about.
func _is_filled() -> bool:
	for lane: int in LANES:
		if _occupants(lane) == 0:
			return false
	return true


## How many of a lane's chairs have somebody in them, as applied.
func _occupants(lane: int) -> int:
	var mount: Mount = mounts.get(lane)
	if mount == null:
		return 0
	var count := 0
	for seat: int in Hitboxes.SEATS:
		if mount.occupant(seat) != null:
			count += 1
	return count


## This peer's own id, or 1 where there is no session - which is how three of
## this project's harnesses and every unit test run.
func _own_peer_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1


func _claim_seat(target: int, peer_id: int, slot: int = 0) -> void:
	if target < 0:
		return
	seats.claim(target, peer_id, slot, migration.token_of_peer(peer_id))
	# Readiness belongs to whoever is sitting in the chair, so it goes when they
	# do - and a seat filled by a bot or by practice mode has nobody to press
	# anything, so it arrives ready. See [member require_ready].
	ready_seats[target] = peer_id == BOT_PEER_ID


func _publish_assignment() -> void:
	# Reliable: a lost assignment would leave a client riding nothing, with no
	# later message to correct it.
	#
	# Both halves of the table travel, because from M6 an owner is a peer and a
	# slot: sent without the slots, a pair's two chairs arrive looking like one
	# player sitting in two places, and the far end would wire both halves of its
	# screen to the same rider.
	var wire := seats.to_dicts()
	_rpc_assign_seats.rpc(wire[0], wire[1], wire[2])
	_apply_assignment(wire[0], wire[1], wire[2])
	# Sent on the same cadence, which is every time the arena's population
	# changes, so a late joiner is told the rules without needing a path of its
	# own. Idempotent, like the mapping: it is the whole choice, not a delta.
	_publish_rules()
	# And who is ready, for the same reason and in the same shape: a seat that
	# just changed hands has lost whatever readiness its last occupant declared,
	# and the peer that took it needs to be told what it is waiting for.
	_publish_ready()
	# And the paint, for the same reason again: a chair that changed hands is
	# wearing the wrong camo until somebody says otherwise. See
	# [member loadouts].
	_publish_loadouts()
	# [b]And the round timeline, which is what makes "a late joiner needs no
	# catch-up path" actually true.[/b] The timeline has always been broadcast
	# whole rather than as deltas, for exactly this reason - but it was only sent
	# when it [i]changed[/i], and a peer that arrives after a round has started
	# sees no change. It therefore sat in FORMING for the rest of the match while
	# everyone else rode, which M5's four-process check found the moment a third
	# peer joined a round already under way. Idempotent, like the rest of this.
	if flow != null and flow.entries.size() > 1:
		_rpc_timeline.rpc(flow.to_array())


## Tell everyone what match this is, and where it is ridden. Host only.
##
## [b]The world rides in the same message as the rules (M17)[/b], so it needs no path of its own:
## whenever a peer is told the rules - a late joiner, a rule change, a migration successor
## re-publishing - it is told the world too.
func _publish_rules() -> void:
	var where := world_pick.to_dict() if world_pick != null else {}
	_rpc_rules.rpc(rules.to_dict(), where)
	print("[sim] %s" % rules.describe())
	rules_published.emit(rules)
	_say_world()


@rpc("authority", "call_remote", "reliable")
func _rpc_rules(data: Dictionary, where: Dictionary = {}) -> void:
	if not where.is_empty():
		var pick := WorldPick.from_dict(where)
		if world_pick == null or not world_pick.equals(pick):
			world_pick = pick
	rules = MatchRules.from_dict(data)
	_economy.rules = rules
	apply_gear()
	# [b]The dummies are part of what a shot is resolved against, so they have to
	# arrive with the rules and not after them.[/b] A client that built its shot
	# path before the host told it what match this was would predict against an
	# arena with no range in it, and every shot at a dummy would come back from
	# the host as a hit the shooter had called a miss. See PracticeRange.
	_apply_practice_range()
	print("[sim] %s" % rules.describe())
	rules_published.emit(rules)
	_say_world()


# --- The world (M17) ---

## Roll a world from the rules' four rows. Host only.
##
## [b]Every match gets a new one[/b] (decided at planning, v0.16.3): Ride Again, a lobby rematch
## and every attract rematch roll again. [code]--world-seed[/code] seeds the sequence rather than
## fixing one world, so a check that rides a rematch still sees the world change - just the same
## change every run.
func _roll_world() -> void:
	if not NetClock.is_server:
		return
	if not _world_rng_ready:
		if NetClock.requested_world_seed != 0:
			_world_rng.seed = NetClock.requested_world_seed
		else:
			_world_rng.randomize()
		_world_rng_ready = true
	# A world the host decided already (M20: a tourney's venue and this match's sky) is used as it
	# is. The generator is not touched, so nothing after it moves.
	if rules.has_pin():
		world_pick = WorldPick.from_dict(rules.pin)
		return
	world_pick = WorldPick.resolve(StringName(rules.landscape), StringName(rules.terrain),
		StringName(rules.weather), StringName(rules.time_of_day), _world_rng)


## A new world, published. For [method restart_match], which publishes nothing else that carries
## it.
func _publish_world() -> void:
	_roll_world()
	_publish_rules()


## Signal and print the world once per change.
func _say_world() -> void:
	if world_pick == null:
		return
	var said := world_pick.to_dict()
	if said == _world_said:
		return
	_world_said = said
	print("[world] %s · seed %d" % [world_pick.describe(), world_pick.seed])
	world_published.emit(world_pick)


# --- Paint (M8) ---

## What one chair is wearing. Never null, so a view can use it unguarded.
func loadout_of(target: int) -> Loadout:
	var choice: Loadout = loadouts.get(target, null)
	return choice if choice != null else Loadout.starter()


## [member local_loadouts] as it goes on the wire: one dictionary of two strings
## per local player.
func _loadout_wire() -> Array:
	var wire := []
	for entry: Variant in local_loadouts:
		if entry is Loadout:
			wire.append((entry as Loadout).to_dict())
	return wire


@rpc("any_peer", "call_remote", "reliable")
func _rpc_declare_loadouts(wire: Array) -> void:
	if not NetClock.is_server:
		return
	_accept_loadouts(multiplayer.get_remote_sender_id(), wire)


## Record what a peer says its players are wearing, and republish. Host only.
##
## [b]Everything here came off the wire, so nothing here is trusted.[/b] The
## array is clamped to the chairs a machine could possibly hold, and every id
## goes through [method CamoLibrary.resolve] - so a peer sending four hundred
## entries, or an id naming a camo this build does not have, changes nothing but
## its own paint. That is the whole reason a loadout is an id rather than a
## colour or a texture: there is no value a peer can send that this end has to
## believe.
func _accept_loadouts(peer_id: int, wire: Array) -> void:
	if not NetClock.is_server:
		return
	var list: Array[Loadout] = []
	for index in range(mini(wire.size(), Hitboxes.SEATS_PER_MOUNT)):
		var entry: Variant = wire[index]
		if entry is Dictionary:
			list.append(Loadout.from_dict(entry as Dictionary).resolved())
	_declared[peer_id] = list
	print("[sim] peer %d wears %s" % [peer_id, ", ".join(
		list.map(func(one: Loadout) -> String: return one.describe()))])
	_publish_loadouts()


## Send the whole table to everybody. Host only.
##
## Whole rather than as a delta, like the seat mapping and the rules it travels
## with: a late joiner is then told what every chair is wearing by the next
## publication, without a catch-up path of its own.
func _publish_loadouts() -> void:
	if not NetClock.is_server:
		return
	# Noted, not sent. [method _flush_paint] does the sending, once the rush is
	# over - see [constant PAINT_SETTLE_TICKS].
	_paint_dirty_tick = NetworkTime.tick


## Send the paint table if one is due. Called once a tick on every peer.
##
## [b]Coalescing is what makes this cheap, and skipping an unchanged table is
## what keeps it cheap.[/b] A handshake moves the seat mapping several times and
## each move would otherwise be its own broadcast of the same four camos.
func _flush_paint() -> void:
	if _paint_declare_tick >= 0 and NetworkTime.tick >= _paint_declare_tick:
		_paint_declare_tick = -1
		if not NetClock.is_server and multiplayer.multiplayer_peer != null:
			_rpc_declare_loadouts.rpc_id(_server_peer_id(), _loadout_wire())
	if not NetClock.is_server or _paint_dirty_tick < 0:
		return
	if NetworkTime.tick - _paint_dirty_tick < PAINT_SETTLE_TICKS:
		return
	_paint_dirty_tick = -1
	var table := {}
	for target: int in TARGETS:
		table[target] = _seat_loadout(target).to_dict()
	if table == _paint_sent:
		return
	_paint_sent = table.duplicate(true)
	_rpc_loadouts.rpc(table)
	_apply_loadouts(table)


## What the chair [param target] should be wearing, from who is sitting in it.
## A chair nobody has declared for - an empty one, or one a bot is filling -
## wears the starter paint.
func _seat_loadout(target: int) -> Loadout:
	var peer_id := seats.peer_of(target)
	var slot := seats.slot_of(target)
	# An absent rider keeps the paint it rode in on (M24).
	if peer_id == ABSENT_PEER_ID and _absent_paint.has(target):
		return _absent_paint[target] as Loadout
	var list: Variant = _declared.get(peer_id, null)
	if list is Array and slot >= 0 and slot < (list as Array).size():
		return (list as Array)[slot] as Loadout
	# A knight wears its own camo (M19), on this same deferred path as everyone's paint.
	if peer_id == BOT_PEER_ID and rules != null:
		var k := rules.knight_for(target)
		if k != null:
			return k.loadout()
	return Loadout.starter()


@rpc("authority", "call_remote", "reliable")
func _rpc_loadouts(table: Dictionary) -> void:
	_apply_loadouts(table)


func _apply_loadouts(table: Dictionary) -> void:
	loadouts.clear()
	for key: Variant in table:
		var target := int(key)
		if not TARGETS.has(target):
			continue
		var entry: Variant = table[key]
		if entry is Dictionary:
			# Resolved again at this end, not merely on the host's. Two builds
			# with different camo lists would otherwise leave a client looking
			# up an id it has never heard of, and the fallback belongs wherever
			# the material is about to be built.
			loadouts[target] = Loadout.from_dict(entry as Dictionary).resolved()
	loadouts_published.emit(loadouts)


# --- Seating ---

## The third dictionary is the tokens, added in M9. Sent on the same cadence and
## for the same reason as the slots: without it a client's seat table names its
## chairs by ids that will not survive a migration, and the one peer that needs
## those names most is the one that has just become the host.
@rpc("authority", "call_remote", "reliable")
func _rpc_assign_seats(mapping: Dictionary, slot_mapping: Dictionary,
		token_mapping: Dictionary = {}) -> void:
	_apply_assignment(mapping, slot_mapping, token_mapping)


func _apply_assignment(mapping: Dictionary, slot_mapping: Dictionary,
		token_mapping: Dictionary = {}) -> void:
	var was_filled := _is_filled()
	seats.apply(mapping, slot_mapping, token_mapping)
	# [b]Collected, not announced as they are found.[/b] One application of the
	# mapping can move several chairs - a pair arriving moves two at once - and a
	# listener told about the first while the rest are still being applied is
	# looking at a half-reseated arena. M6's split check found exactly that: the
	# harness readies every chair this machine holds when the arena fills, was
	# told the last chair had been claimed before [member local_riders] had been
	# rebuilt, and so readied one of a pair's two players. The round then waited
	# for ever for a key nobody could press.
	var changed: Array[int] = []
	for target: int in TARGETS:
		var peer_id := seats.peer_of(target)
		var rider := rider_for_target(target)
		if rider == null or rider.peer_id == peer_id:
			continue

		rider.peer_id = peer_id
		# The input node changes hands; the seat does not. A chair nobody owns,
		# and a chair a bot owns, both fall back to the host, so somebody is
		# always filling in its input - and BOT_PEER_ID never reaches the
		# multiplayer API, which refuses a negative id.
		rider.input.set_multiplayer_authority(peer_id if peer_id > 0 else _server_peer_id())
		var lane := Hitboxes.lane_of_target(target)
		var sync := _synchronizers[target] as RollbackSynchronizer
		sync.process_authority()
		# Authority just changed hands, so whether this peer should predict this
		# rider may have changed with it.
		_set_prediction(sync, rider)
		print("[sim] lane %s %s -> peer %d" % [
			RailsPath.lane_name(lane), Hitboxes.seat_name(Hitboxes.seat_of_target(target)), peer_id])
		changed.append(target)

	# [b]Every synchronizer, every time, and not only the seats that changed
	# hands.[/b] Prediction is "does this peer receive this rider's input", and
	# the answer at spawn is a lie on a client: the arena is built before the
	# session exists, [code]multiplayer.get_unique_id()[/code] is 1 until then,
	# and every seat's input authority is 1 - so every seat looks locally owned
	# and every synchronizer starts out predicting.
	#
	# Correcting only the seats whose peer id moved left the ones that never move
	# predicting for the life of the match: an unclaimed second's chair is
	# [i]always[/i] peer 0, so in a 1v1 its synchronizer kept predicting the
	# opposing mount - and since both synchronizers on a mount offer the same
	# node, that was enough to advance the opponent four ticks past the state the
	# client had actually been sent. It cost one quickscope in thirteen: the
	# client resolved a chest hit against a rider the host had half a metre
	# further back, and the host answered "nothing". M1's second netfox fault,
	# re-entering through a stale initial value rather than through the wiring.
	for target: int in TARGETS:
		var sync := _synchronizers.get(target) as RollbackSynchronizer
		var seated := rider_for_target(target)
		if sync != null and seated != null:
			_set_prediction(sync, seated)

	_apply_local_seats()

	# Announced once the whole table, the authorities and the prediction are
	# settled, so anything that asks the sim a question in a handler gets the
	# answer the match has arrived at.
	for target: int in changed:
		seat_assigned.emit(target, seats.peer_of(target))

	# Only on the transition. The host republishes the whole mapping whenever
	# anything changes, which is idempotent by design, so emitting on every
	# application would fire this repeatedly at anything listening.
	if _is_filled() and not was_filled:
		lanes_filled.emit()
		# The host names the ticks and everyone obeys them, so no peer has to
		# catch up to another's progress. See RoundFlow.
		_try_start()


## Work out which riders this machine's players are in, and tell the client
## layer about any that moved.
##
## [b]Rebuilt from the table rather than patched where a seat changes hands, and
## that is the M6 lesson about this function.[/b] The old version set
## [member local_rider] inside the per-seat loop, which was right while a machine
## could own one chair: the seat that changed hands was the only seat it could
## have been. With two players a single application of the mapping can move both
## of them - a pair swapping chairs with each other does exactly that - and a
## loop that assigns as it goes would leave slot 1 reading whichever of the two
## happened to be visited last.
func _apply_local_seats() -> void:
	var before := local_riders.duplicate()
	local_riders.clear()
	var me := _own_peer_id()
	for slot in Hitboxes.SEATS_PER_MOUNT:
		var target := seats.seat_of(me, slot)
		if target < 0:
			break
		var rider := rider_for_target(target)
		if rider == null:
			break
		local_riders.append(rider)
	local_rider = local_riders[0] if not local_riders.is_empty() else null
	local_mount = local_rider.mount if local_rider != null else null

	# Announced after the whole table is applied, so a listener that asks the sim
	# a question in the handler gets the answer the match has settled on rather
	# than one from half way through a reseating.
	for slot in local_riders.size():
		if slot >= before.size() or before[slot] != local_riders[slot]:
			local_rider_assigned.emit(local_riders[slot], slot)


# --- The round ---

## Put a round on the timeline: the riders on the line, and the charge after
## [member RoundTuning.round_start_ms]. Host only.
##
## [b]Announced ahead, like every other transition.[/b] Scheduling the round
## start for [i]now[/i] leaves a client reading the previous phase until the
## message arrives - two or three ticks at 80 ms - and a round start is the one
## transition where that is visible: it puts the riders back on their own sides
## of the tilt, so for those ticks the two peers disagree about which half of the
## arena each rider is on. Measured as exactly one disagreeing sample tick in
## 320 by tools/round_check.sh, which is one more than a shot resolved in that
## window could afford.
func _form_round(number: int) -> void:
	var at := NetworkTime.tick + round_tuning.phase_lead_ticks()
	round_number = number
	flow.schedule(at, RoundFlow.PHASE_ROUND_START, 0, number)
	flow.schedule(at + round_tuning.round_start_ticks(), RoundFlow.PHASE_CHARGE, 0, number)
	_publish_timeline()


## Send the whole timeline, as [MatchSim] sends the whole lane mapping and for
## the same three reasons: it is idempotent, a late joiner needs no catch-up
## path, and M9's migration can republish it unchanged.
func _publish_timeline() -> void:
	_rpc_timeline.rpc(flow.to_array())
	_apply_timeline(flow.to_array())


@rpc("authority", "call_remote", "reliable")
func _rpc_timeline(data: Array) -> void:
	_apply_timeline(data)


func _apply_timeline(data: Array) -> void:
	if not flow.from_array(data):
		push_warning("[sim] rejected a malformed round timeline")
		return
	var latest := flow.latest()
	print("[sim] %s (now %d)" % [latest.describe(), NetworkTime.tick])
	phase_scheduled.emit(latest)

	# M1's charge tick, still published under its own name: it is the moment the
	# riders are let go, and the test harnesses measure their runs from it.
	for entry in flow.entries:
		if entry.phase == RoundFlow.PHASE_CHARGE and entry.round_number == flow.latest().round_number \
				and entry.pass_index == 0:
			if start_tick != entry.tick:
				start_tick = entry.tick
				charge_scheduled.emit(entry.tick)
			break


## Every peer, every tick: has a round boundary arrived?
##
## [b]Derived from the timeline rather than sent.[/b] The round start's tick is
## already agreed, and placing riders on the line is a pure function of it, so
## each peer does it for itself at the same tick - including a client, whose own
## rider is predicted and so has to be placed locally anyway.
func _apply_round_boundary() -> void:
	var entry := flow.at(NetworkTime.tick)
	if entry.phase != RoundFlow.PHASE_ROUND_START or entry.tick == _placed_start_tick:
		return
	_placed_start_tick = entry.tick
	round_number = entry.round_number
	# Adopted rather than applied: clear_condition below would erase the wounds a
	# migration has just restored. See RoundFlow.Entry.inherited.
	if entry.inherited:
		return
	_place_riders(0)
	for lane: int in LANES:
		var mount := mounts[lane] as Mount
		if entry.round_number <= 1:
			# A new joust: the once-a-joust gear is whole again (M22).
			for rider: Rider in mount.seats():
				rider.clear_joust()
		if rules.carry and entry.round_number > 1:
			# The Long Road (M21): the living keep their wounds and the horse its hits.
			carry_condition(mount, rules)
			continue
		# Wounds, the horse's degrade, the bodies and both plates. A fresh plate
		# every round is docs/DESIGN.md's "one per round, restored at round
		# start".
		mount.clear_condition()
		if rules.carry:
			bring_condition(mount, entry.tick)
	if NetClock.is_server:
		_economy.begin_pass(layout.separation_for_pass(0))
		_armed_pass = 0
	print("[sim] round %d on the line" % entry.round_number)
	round_started.emit(entry.round_number)


## A round boundary under [member MatchRules.carry] (M21, docs/DESIGN.md "Carried condition is a
## rule"): a rider who lived keeps their wounds into the next round, and a fallen one comes back
## fresh, with the horse they fell from (decided at Start M21: "a death freshens the fallen rider
## and the horse; the survivor keeps their own wound"). Every rider's graze and the second's plate
## are the round's, as they always were.
##
## [b]Derived, like the boundary itself[/b]: every peer holds the same ticks, so every peer keeps
## the same wounds without a message. Static on the mount, for the unit test.
##
## [b]M22:[/b] a rider back on after a Remount keeps only what landed since; Heavy plate's graze is a
## round's; and a Field dressing in the chair ([param rules]) mends one wound a living rider carries.
static func carry_condition(mount: Mount, rules: MatchRules = null) -> void:
	var fell := false
	for rider: Rider in mount.seats():
		if rider.is_alive_at(0x3FFFFFFF):
			if rider.remount_tick >= 0:
				var kept := PackedInt32Array()
				for at: int in rider.wound_ticks:
					if at >= rider.remount_tick:
						kept.append(at)
				rider.wound_ticks = kept
				rider.death_tick = -1
				rider.remount_tick = -1
				rider.final_death_tick = -1
				rider.shield_rebroken_tick = -1
			rider.graze_tick = -1
			rider.shield_broken_tick = -1
			rider.heavy_tick = -1
			if rules != null and not rider.wound_ticks.is_empty() \
					and rider.dressings_used < rules.dressings_for(rider.target_id()):
				rider.wound_ticks.remove_at(rider.wound_ticks.size() - 1)
				rider.dressings_used += 1
				print("[sim] field dressing on %s" % rider.describe())
		else:
			fell = true
			rider.clear_condition()
	if fell:
		mount.horse_hit_ticks = PackedInt32Array()


## Round 1 of a match under [member MatchRules.carry]: what the rules say each rider and horse rode
## in with, stamped at the round's own start so a rewind inside the round counts it.
func bring_condition(mount: Mount, at_tick: int) -> void:
	for rider: Rider in mount.seats():
		for _i in rules.carried_wounds(rider.target_id()):
			rider.take_wound(at_tick)
	for _i in rules.carried_hits(mount.lane):
		mount.take_horse_hit(at_tick)


## What a pass begins with in the chamber, applied on every peer.
##
## [b]Derived rather than sent.[/b] A pass begins on a CHARGE entry whose tick
## every peer already holds, and what the rule hands over there is a pure
## function of the rule and the pass - so each peer applies it for itself and
## arrives at the same count, with no message and nothing to lose. Only the
## drip's thresholds depend on where the riders actually are, and those are the
## only awards the host broadcasts (see [method _chamber_rounds]).
##
## Keyed to the entry's tick so a pass boundary is noticed once, and so the
## rifle's own tick guard cannot be tripped twice by the same pass.
func _apply_pass_supply() -> void:
	var entry := flow.at(NetworkTime.tick)
	if entry.phase != RoundFlow.PHASE_CHARGE or entry.tick == _supplied_tick:
		return
	_supplied_tick = entry.tick
	# Adopted rather than applied: the rounds this pass began with were handed out
	# by the host that has since died. See RoundFlow.Entry.inherited.
	if entry.inherited:
		return
	for lane: int in LANES:
		var bonus := chamber_bonus(lane, entry.tick)
		var supply: Array = rules.pass_start_supply(entry.pass_index, bonus)
		var rounds := int(supply[0])
		var replace := bool(supply[1])
		if rounds <= 0 and not replace:
			continue
		(mounts[lane] as Mount).rifle.chamber(entry.tick, rounds, chamber_size(lane, entry.tick), replace)
		if lane == RailsPath.LANE_A or bonus > 0:
			print("[sim] pass %d: %d round(s) %s%s" % [entry.pass_index + 1, rounds,
				"in the chamber" if replace else "handed over",
				" (lane %s, +%d)" % [RailsPath.lane_name(lane), bonus] if bonus > 0 else ""])


func _place_riders(pass_index: int) -> void:
	var separation_m := layout.separation_for_pass(pass_index)
	for lane: int in LANES:
		var mount: Mount = mounts[lane]
		mount.place_for_pass(separation_m, pass_index)
		var interpolator := mount.get_node_or_null("TickInterpolator") as TickInterpolator
		if interpolator != null:
			# Otherwise the placement is interpolated and the horse slides the
			# length of the arena to its new place.
			interpolator.teleport()


func _on_after_tick_loop() -> void:
	_apply_round_boundary()
	_apply_pass_supply()
	_flush_paint()
	if NetClock.is_server:
		# Before the flow, because while a re-form is pending there is nothing
		# for the flow to decide: the pair are being held on a line and the
		# charge is named by the re-form itself, once the match is whole.
		_advance_reform()
		_watch_for_abandonment()
		_advance_flow()
		_chamber_rounds()


## The host's decisions, once a tick. Nothing here mutates the sim: it only
## schedules phases, which the riders then read as a function of the tick.
##
## Every transition is named for a tick a little ahead
## ([member RoundTuning.phase_lead_ms]) so that a client hears about it before
## it happens. The one exception is the charge after a turnaround, which is
## scheduled at the same moment as the turn itself, because a turnaround's
## length is known the instant it starts.
func _advance_flow() -> void:
	if _reform_at >= 0:
		# A migration is being waited out. The hold is open-ended by design - the
		# charge is scheduled by _advance_reform when the survivors are back -
		# so there is deliberately nothing on the timeline after it for this to
		# read, and nothing here to decide.
		return
	var now := NetworkTime.tick
	var entry := flow.at(now)
	# A transition is already on its way; nothing to decide until it lands.
	if flow.latest().tick > now:
		return

	var lead := round_tuning.phase_lead_ticks()
	match entry.phase:
		RoundFlow.PHASE_FORMING:
			# [b]The arena is between matches, so ask whether it can start.[/b]
			# Every other caller of _try_start is an event - a lane filled,
			# somebody declaring themselves ready - and a rematch is neither:
			# restart_match schedules FORMING a little ahead, like every
			# transition, so when it calls _try_start the phase in force is
			# still the match that just ended and the call does nothing. Asking
			# again here is what actually forms the next match's first round.
			_try_start()
		RoundFlow.PHASE_CHARGE:
			if RoundFlow.has_crossed(signed_separation()):
				flow.schedule(now + lead, RoundFlow.PHASE_CROSS,
					entry.pass_index, entry.round_number)
				_publish_timeline()
		RoundFlow.PHASE_CROSS:
			if RoundFlow.turn_due(_at_next_line(entry.pass_index),
					_lane_remaining(), round_tuning.turn_lane_margin):
				var turn_at := now + lead
				# Sized to the haul: the turn has to carry whichever rider is
				# furthest out back to the next pass's start line at a
				# believable pace, and both ticks go on the timeline so every
				# peer reads the same duration. See RoundTuning.turn_ticks_for.
				var span := round_tuning.turn_ticks_for(_haul_for(entry.pass_index))
				flow.schedule(turn_at, RoundFlow.PHASE_TURN,
					entry.pass_index, entry.round_number)
				flow.schedule(turn_at + span, RoundFlow.PHASE_CHARGE,
					entry.pass_index + 1, entry.round_number)
				_publish_timeline()
		RoundFlow.PHASE_ROUND_END:
			# The hold after a kill is what the killcam plays in, so the match
			# is declared over at the end of it rather than the instant the
			# round resolves: the last kill of a match gets the same replay as
			# every other one.
			if now - entry.tick >= round_tuning.round_end_ticks():
				if rules.is_decided(round_wins):
					_end_match(rules.winner_of(round_wins))
				else:
					_form_round(entry.round_number + 1)

	# RE-ARM: the thresholds come back for a pass the riders have begun.
	var current := flow.at(NetworkTime.tick)
	if current.phase == RoundFlow.PHASE_CHARGE and current.pass_index != _armed_pass:
		_armed_pass = current.pass_index
		_economy.begin_pass(separation())
		print("[sim] pass %d: re-armed at %.0f m (A d=%.1f side %d, B d=%.1f side %d)" % [
			current.pass_index + 1, separation(),
			(mounts[RailsPath.LANE_A] as Mount).distance,
			(mounts[RailsPath.LANE_A] as Mount).side,
			(mounts[RailsPath.LANE_B] as Mount).distance,
			(mounts[RailsPath.LANE_B] as Mount).side])


## Whether both riders have withdrawn as far as the next pass's start line.
##
## [b]What ends a pass.[/b] The riders do their own withdrawing, at a gallop, and
## the turnaround that follows has only to wheel them round - so the gap between
## passes is as short as it can be and the player is riding for nearly all of it.
## Host-side: it is a question about the pair.
func _at_next_line(pass_index: int) -> bool:
	var reach := layout.separation_for_pass(pass_index + 1) * 0.5 - layout.line_tolerance
	for lane: int in LANES:
		if _from_crossing(mounts[lane] as Mount) < reach:
			return false
	return true


## How far a mount is from the crossing, in metres, whichever side it is on.
func _from_crossing(mount: Mount) -> float:
	return absf(mount.distance - rails.start_distance(0.0))


## How far the furthest rider has to be brought back to reach the next pass's
## start line, in metres. What the turnaround's length is sized from.
func _haul_for(pass_index: int) -> float:
	var line := rails.start_distance(layout.separation_for_pass(pass_index + 1))
	var furthest := 0.0
	for lane: int in LANES:
		var mount: Mount = mounts[lane]
		# A mount measures from the far end once it has swapped sides, so the
		# haul is from its mirrored distance to the line.
		furthest = maxf(furthest, absf(rails.mirrored_distance(mount.distance) - line))
	return furthest


## Metres of rail left ahead of whichever rider has least.
func _lane_remaining() -> float:
	var least := INF
	for lane: int in LANES:
		least = minf(least, (mounts[lane] as Mount).lane_remaining())
	return least


## Hand both teams their next round when the gap falls through a threshold.
##
## One chamber count a mount, not one a rider: M5 decided a pair sharing a horse
## share their ammunition rather than passing rounds across, which is why the
## second's "pass a chambered round" is not a mechanic. Host only; see
## [AmmoEconomy].
func _chamber_rounds() -> void:
	if not flow.rides_at(NetworkTime.tick):
		return
	var rounds := _economy.take(separation())
	if rounds <= 0:
		return
	_rpc_chamber.rpc(NetworkTime.tick, rounds)
	_apply_chamber(NetworkTime.tick, rounds)


@rpc("authority", "call_remote", "reliable")
func _rpc_chamber(tick: int, rounds: int) -> void:
	_apply_chamber(tick, rounds)


func _apply_chamber(tick: int, rounds: int) -> void:
	_mark_dirty()
	for lane: int in LANES:
		(mounts[lane] as Mount).rifle.chamber(tick, rounds, chamber_size(lane, tick))
	rounds_chambered.emit(tick, rounds)


## Whether a kill has settled the round, and who won it. Host only.
##
## [b]A round ends when a team is wiped out, which in 1v1 is one body and in 2v2
## is two.[/b] docs/DESIGN.md's M5 decision: the second inherits the rifle when
## its primary dies, so the round runs on until nobody on one side is up. That is
## what makes the endgame the already-tuned duel rather than a new ruleset -
## [method Mount.carrier_seat_at] hands the rifle over and nothing else changes.
##
## Returns the winning lane, or -1 if the round is still being ridden. The winner
## is the surviving team rather than whoever fired, because a round can also end
## with a team's last rider dying to its own side of the arithmetic - and because
## crediting the shooter would credit it twice when both of a pair fall to the
## same pass.
func _round_decided_at(tick: int) -> int:
	for lane: int in LANES:
		if _occupants(lane) == 0:
			continue
		if not (mounts[lane] as Mount).is_alive_at(tick):
			return RailsPath.opposing_lane(lane)
	return -1


## End the round. Host only; the result is broadcast with the phase.
##
## [b]The first wipe decides it, and a later kill in the same round changes
## nothing.[/b] Two teams can wipe each other a tick apart - measured in 1v1, at
## a closing pass where both had a round left - and the guard this replaced looked
## at the phase [i]in force[/i], which is still CHARGE or CROSS because the end
## is scheduled a little ahead. So both were credited and the score moved for
## both lanes: a draw by another name, and docs/DESIGN.md's whole reason for
## the repeating 140 m pass is that no draw is reachable. Checking the newest
## [i]scheduled[/i] entry closes it.
##
## The losing riders still die - the bodies are on the ground and
## [method Damage.outcome] already declines to do anything to them - but the
## scoreboard is not a function of how many bodies.
func _end_round(winner_lane: int, at_tick: int) -> void:
	var entry := flow.at(at_tick)
	if entry.phase == RoundFlow.PHASE_ROUND_END \
			or flow.latest().phase == RoundFlow.PHASE_ROUND_END:
		return
	if winner_lane >= 0:
		round_wins[winner_lane] = int(round_wins.get(winner_lane, 0)) + 1
	flow.schedule(maxi(at_tick, NetworkTime.tick) + round_tuning.phase_lead_ticks(),
		RoundFlow.PHASE_ROUND_END, entry.pass_index, entry.round_number)
	_publish_timeline()
	_rpc_round_ended.rpc(winner_lane, round_wins)
	_apply_round_ended(winner_lane, round_wins)


@rpc("authority", "call_remote", "reliable")
func _rpc_round_ended(winner_lane: int, wins: Dictionary) -> void:
	_apply_round_ended(winner_lane, wins)


func _apply_round_ended(winner_lane: int, wins: Dictionary) -> void:
	_mark_dirty()
	for lane: Variant in wins:
		round_wins[int(lane)] = int(wins[lane])
	print("[sim] round %d to lane %s - %d:%d" % [
		round_number, RailsPath.lane_name(winner_lane) if winner_lane >= 0 else "-",
		int(round_wins[RailsPath.LANE_A]), int(round_wins[RailsPath.LANE_B])])
	round_ended.emit(winner_lane, round_wins)


# --- The match ---

## Declare the match over. Host only; the result travels with the phase.
##
## [b]Scheduled rather than applied, like every other transition.[/b] The score
## is already on every peer - it went out with the round result - so what this
## adds is the tick the match stops on, which has to be the same tick everywhere
## or one peer rides on for a round trip after the other has stopped. See
## [RoundFlow.PHASE_MATCH_END].
func _end_match(winner_lane: int) -> void:
	var entry := flow.at(NetworkTime.tick)
	if flow.latest().phase == RoundFlow.PHASE_MATCH_END:
		return
	flow.schedule(NetworkTime.tick + round_tuning.phase_lead_ticks(),
		RoundFlow.PHASE_MATCH_END, entry.pass_index, entry.round_number)
	_publish_timeline()
	_rpc_match_ended.rpc(winner_lane, round_wins)
	_apply_match_ended(winner_lane, round_wins)


@rpc("authority", "call_remote", "reliable")
func _rpc_match_ended(winner_lane: int, wins: Dictionary) -> void:
	_apply_match_ended(winner_lane, wins)


func _apply_match_ended(winner_lane: int, wins: Dictionary) -> void:
	for lane: Variant in wins:
		round_wins[int(lane)] = int(wins[lane])
	print("[sim] match to lane %s - %d:%d (%s)" % [
		RailsPath.lane_name(winner_lane) if winner_lane >= 0 else "-",
		int(round_wins[RailsPath.LANE_A]), int(round_wins[RailsPath.LANE_B]),
		rules.describe()])
	match_ended.emit(winner_lane, round_wins)


## Whether the match has been decided, as the score stands.
##
## Asks the rule rather than the timeline, so it is true from the moment the
## winning round resolves rather than from the tick the arena stops on - which
## is what a HUD wants to put a banner up on, and what the host reads to decide
## there is no next round to form.
func match_over() -> bool:
	return rules.is_decided(round_wins)


func match_winner() -> int:
	return rules.winner_of(round_wins)


## Play the whole thing again at nought all. Host only.
##
## Readiness is cleared along with the score, so a rematch waits for both riders
## exactly as the first round did. That is the point of asking: a player who has
## just lost a match may be reaching for the door, and a host who can restart the
## match out from under them has taken the choice away.
func restart_match() -> void:
	if not NetClock.is_server:
		return
	for lane: int in LANES:
		round_wins[lane] = 0
	for target: int in TARGETS:
		ready_seats[target] = seats.peer_of(target) == BOT_PEER_ID
	round_number = 1
	flow.schedule(NetworkTime.tick + round_tuning.phase_lead_ticks(),
		RoundFlow.PHASE_FORMING, 0, 1)
	_publish_timeline()
	_rpc_match_reset.rpc(round_wins)
	_apply_match_reset(round_wins)
	# A new match, a new world (M17). After the reset, so a peer rebuilding behind a fade does it
	# with the score already back at nothing.
	_publish_world()
	_publish_ready()
	_try_start()


@rpc("authority", "call_remote", "reliable")
func _rpc_match_reset(wins: Dictionary) -> void:
	_apply_match_reset(wins)


func _apply_match_reset(wins: Dictionary) -> void:
	for lane: Variant in wins:
		round_wins[int(lane)] = int(wins[lane])
	round_number = 1
	print("[sim] rematch: score back to nothing")
	match_reset.emit()


# --- Ready ---

## Say that one of this machine's players is ready to ride.
##
## Called by the client layer, which is the only part of the program that knows
## a key was pressed. On the host it is applied directly; on a client it is a
## request, because readiness is scored by seat and the host is the arbiter of
## who is sitting where.
##
## [b]A machine with two players is two chairs not ready, and that is the whole
## of the M6 change here.[/b] Readiness was something a machine declared, which
## means a pair would have put one chair on the line and left the other waiting
## for a key nobody could press - and the round would never have formed.
func set_local_ready(ready: bool = true, slot: int = 0) -> void:
	var target := seats.seat_of(_own_peer_id(), slot)
	if target < 0:
		return
	if NetClock.is_server:
		_set_ready(target, ready)
		return
	_rpc_declare_ready.rpc_id(_server_peer_id(), ready, target)


## [param target] is named by the asker and checked here, rather than derived
## from the sender. A pair's two chairs are both "the sender's", so deriving it
## would have made one player's key press land in whichever chair the host looked
## at first.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_declare_ready(ready: bool, target: int = -1) -> void:
	if not NetClock.is_server:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if not seats.holds(peer_id, target):
		push_warning("[sim] peer %d declared ready for a chair it is not in (%d)" % [
			peer_id, target])
		return
	_set_ready(target, ready)


func _set_ready(target: int, ready: bool) -> void:
	if target < 0 or bool(ready_seats.get(target, false)) == ready:
		return
	ready_seats[target] = ready
	print("[sim] lane %s %s is %s" % [
		RailsPath.lane_name(Hitboxes.lane_of_target(target)),
		Hitboxes.seat_name(Hitboxes.seat_of_target(target)),
		"ready" if ready else "not ready"])
	_publish_ready()
	_try_start()


## Whether the rider in this seat has declared itself ready.
func is_ready(target: int) -> bool:
	return bool(ready_seats.get(target, false))


## How many riders a lane has, as applied. What the HUD dims a pennant on.
func occupants_of(lane: int) -> int:
	return _occupants(lane)


## Whether every occupied chair on a lane has declared itself ready, and there is
## at least one. An empty chair has nobody in it to press anything.
func lane_is_ready(lane: int) -> bool:
	var seated := false
	for seat: int in Hitboxes.SEATS:
		var target := Hitboxes.target_id(lane, seat)
		if seats.is_free(target):
			continue
		seated = true
		if not is_ready(target):
			return false
	return seated


## Whether the player in [param slot] still has to press anything before the
## first round. False once the match is under way, so a HUD prompt does not come
## back between rounds.
func awaiting_ready(slot: int = 0) -> bool:
	if not require_ready or slot >= local_riders.size():
		return false
	if flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING:
		return false
	return not is_ready(local_riders[slot].target_id())


## Whether anybody at this machine still has to press something. What a shared
## prompt asks; a HUD on one half of a splitscreen asks [method awaiting_ready]
## about its own player instead, because the two answers differ for as long as
## one of them has pressed and the other has not.
func awaiting_local_ready() -> bool:
	for slot in local_riders.size():
		if awaiting_ready(slot):
			return true
	return false


## The one chair at this machine still waiting to be readied, or -1 when none is
## waiting or more than one is.
##
## [b]What makes "press anything" safe to offer.[/b] An [InputEvent] arriving at
## the arena has lost which device sent it, so a keypress cannot be routed to a
## player - which is why readiness is read off each device in
## [SplitscreenManager]. But when exactly one chair here is waiting there is
## nothing to route: the press can only have meant that chair. Two chairs
## waiting and the question is ambiguous again, so the prompt goes back to
## naming a key. See [code]TournamentGrounds._unhandled_input[/code].
func sole_awaiting_slot() -> int:
	var found := -1
	for slot in local_riders.size():
		if not awaiting_ready(slot):
			continue
		if found >= 0:
			return -1
		found = slot
	return found


func _publish_ready() -> void:
	if not NetClock.is_server:
		return
	_rpc_ready.rpc(ready_seats)
	_apply_ready(ready_seats)


@rpc("authority", "call_remote", "reliable")
func _rpc_ready(seats: Dictionary) -> void:
	_apply_ready(seats)


func _apply_ready(seats: Dictionary) -> void:
	for target: Variant in seats:
		ready_seats[int(target)] = bool(seats[target])
	ready_changed.emit(ready_seats)


## Form the first round, if there is nothing in the way. Host only.
##
## Three things have to be true: this peer is the host, the arena is between
## matches rather than mid-round, and both sides of the tilt have somebody on
## them who is ready. Called from every event that could make the last of those true, and
## harmless when it is not - which is what lets the callers stay ignorant of
## each other.
func _try_start() -> void:
	if not NetClock.is_server or hold_start:
		return
	if can_start():
		_form_round(1)


## Whether the first round could form now: the arena is between matches, both sides of the tilt
## have somebody on them, and (when readiness is asked for) every occupied chair is ready.
func can_start() -> bool:
	if flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING \
			or flow.latest().phase != RoundFlow.PHASE_FORMING:
		return false
	if not _is_filled():
		return false
	if require_ready:
		# Every occupied chair, not every chair: an empty one has nobody in it to
		# press anything, and a 2v2 a rider short still rides.
		for target: int in TARGETS:
			if not seats.is_free(target) and not is_ready(target):
				return false
	return true


## The room's START, once its countdown has run (M15). Host only; false if the arena is not in a
## state to ride, which the room reports rather than forcing.
func start_held() -> bool:
	if not NetClock.is_server or not can_start():
		return false
	_form_round(1)
	return true


# --- Shots ---

## Pull the trigger for a rider this peer is riding.
##
## [b]Call this from a callback on [signal _NetworkTime.after_tick_loop], not
## from a frame and not from before the tick loop.[/b] By then the rollback has
## simulated up to [code]NetworkTime.tick - 1[/code] and the rider is carrying
## the state netfox labels [code]NetworkTime.tick[/code] - the same label the
## host files that state under in its history. Fire from anywhere else and the
## shooter resolves against one tick of the rider's life and the host against
## another, which is a third of a metre at a gallop and most of a head at 500 m.
##
## Returns false if the shot cannot be taken, so the caller can play the right
## sound without having to ask twice.
##
## [b][param aim] is the aim the player was drawing (M29)[/b]: [LocalPlayer]
## latches it with the trigger, because the view leads the tick and the rider's
## simulated aim is two ticks of input delay behind it. The host already takes a
## shooter's aim and only clamps it ([method _resolve_authoritatively]), so this
## changes nothing it checks: the fire tick's scope time, origin and speed are
## the rider's as before. Left out, it is the rider's own aim, which is what a
## bot and every harness fire along.
func fire(rider: Rider, aim: Vector2 = Vector2.INF) -> bool:
	if rider == null or lag == null or rider.mount == null or rider.mount.rails == null:
		return false
	var tick := NetworkTime.tick
	if not can_fire(rider, tick):
		# Only the spent-and-scoped refusal is announced. A bolt that is already
		# cycling is audible as itself and the rider is unscoped watching the
		# field, so a click there would be noise; this one is the rule.
		if rider.spent_and_scoped():
			trigger_refused.emit(rider.lane)
		return false

	var mount := rider.mount
	# [b]The mount's pose, not the rider's.[/b] Rider.sight_offset_at already
	# carries the seat offset, and Rider.pose_at carries it too - so handing
	# both to line_for counted it twice and started the shot from a point the
	# host would never derive. The host counts it once (see host_origin in
	# _resolve_authoritatively, off the bare sample pose), and so does the camera,
	# which is the agreement the whole rig exists to keep. Latent until now only
	# because a primary's seat offset is zero and a second does not carry the
	# rifle; a reseated survivor would have made it a live origin mismatch.
	if not aim.is_finite():
		aim = Vector2(rider.aim_yaw, rider.aim_pitch)
	aim = rider.clamped_aim(aim.x, aim.y)
	var line := mount.rifle.line_for(mount.heading, mount.pose(), tick,
		aim.x, aim.y, rider.scope_time, mount.speed, tuning,
		rider.wounds_at(tick), rider.graze_tick, rider.sight_offset_at(tick), rider.mods,
		rider.separation_at(tick))
	var origin: Vector3 = line[0]
	var dir: Vector3 = line[1]

	# The shooter's own answer, against the poses on its own screen. This is
	# what the host's answer gets compared to.
	var predicted := lag.resolve_live(mount.lane, mounts, origin, dir, barrier_length_at(tick), tick)
	shots_fired += 1

	var view_tick := _view_tick_for(mount.lane, tick)
	_predicted[Vector2i(rider.target_id(), tick)] = {
		"zone": predicted.zone, "target": predicted.lane, "seat": predicted.seat,
		"range": predicted.distance, "origin": origin, "dir": dir, "view": view_tick}
	_forget_stale_predictions(tick)

	var shot := _shot_info(rider.target_id(), tick, tick, view_tick, origin, dir, predicted)
	shot["predicted"] = true
	shot["scope"] = rider.scope_time
	shot_fired.emit(shot)

	if NetClock.is_server:
		# The authoritative path charges the bolt itself, and would refuse the
		# shot as "still cycling" if this peer had already charged it here.
		_resolve_authoritatively(rider.target_id(), tick, view_tick,
			aim.x, aim.y, rider.scope_time, mount.speed, origin)
	else:
		# Charged locally so the next trigger pull is gated without waiting a
		# round trip. The host charges the same tick, so the two agree without
		# the cooldown ever being sent.
		mount.rifle.note_shot(tick)
		_rpc_fire.rpc_id(_server_peer_id(), rider.target_id(), tick, view_tick,
			aim.x, aim.y, rider.scope_time, mount.speed, origin)
	return true


## Whether a rider may fire at [param tick]: armed by the round, alive, bolt
## clear and a round in the chamber.
##
## [b]The one place the ammunition gate lives.[/b] [Rifle] deliberately knows
## nothing about whether the economy is switched on, so this is where
## [member unlimited_ammo] is honoured and where a client's trigger and the
## host's validation ask the same question.
func can_fire(rider: Rider, tick: int) -> bool:
	if not flow.armed_at(tick) or not rider.is_alive_at(tick):
		return false
	# A second is not carrying the rifle, and nothing it does with the trigger
	# should reach the shot path. The glass and the plate are its instruments;
	# see Rider.holds_rifle_at, which is also what a handoff changes.
	if not rider.holds_rifle_at(tick):
		return false
	var rifle := rider.mount.rifle
	# The bolt is worked with the rifle down, so this is the seat's question as
	# much as the rifle's: see Rider.bolt_clear_at.
	if not rider.bolt_clear_at(tick):
		return false
	return ammo_is_free() or rifle.has_round()


## Whether the supply is lifted, so the trigger never comes up empty.
##
## [b]Two switches, one question, and neither may clobber the other.[/b]
## [member unlimited_ammo] belongs to the harnesses, which turn the economy off
## to measure something else; [member MatchRules.free_ammunition] belongs to the
## host, who chose it in the panel and broadcast it. Deriving one from the other
## would mean the rules arriving over the wire quietly overwriting what a check
## had set, or a check's assignment surviving into a match that never asked for
## it - so they are read together here instead, at the three places the gate is
## actually applied.
func ammo_is_free() -> bool:
	return unlimited_ammo or (rules != null and rules.free_ammunition)


## The most a rider holds in this match: a full pass, five by default (v0.20.2,
## [method MatchRules.full_chamber]). Every award is capped here rather than at
## [member RifleTuning.ammo_cap], which is the ceiling the Long Road's gear may raise a chair to.
## The HUD draws this many pips.
##
## [param lane] (M22): that lane's, with the chamber gear of whoever holds its rifle at [param tick]
## (now, when -1). With no lane, the plain size every chair without gear has.
func chamber_size(lane: int = -1, tick: int = -1) -> int:
	var cap := rifle_tuning.ammo_cap if rifle_tuning != null else MatchRules.ROUNDS_MAX
	var marks := rifle_tuning.chamber_thresholds_m.size() if rifle_tuning != null else 0
	return (rules if rules != null else MatchRules.new()).full_chamber(marks, cap,
		chamber_bonus(lane, tick) if lane >= 0 else 0)


## The chamber gear of whoever holds lane [param lane]'s rifle at [param tick] (M22): the rifle is
## the horse's, so its chamber is the carrier's.
func chamber_bonus(lane: int, tick: int = -1) -> int:
	var mount: Mount = mounts.get(lane)
	if mount == null:
		return 0
	var carrier := mount.carrier_at(tick if tick >= 0 else NetworkTime.tick) as Rider
	return carrier.mods.chamber if carrier != null else 0


## The tick of the state this peer was looking at when it fired: the newest
## authoritative state it holds for anything it might hit.
##
## On a client that is however far behind the host's broadcast has left it,
## which is exactly the amount the host has to rewind to be fair to it. On the
## host it is the present - and that case is a special one, for a reason worth
## writing down.
##
## [b]netfox's [method RollbackSynchronizer.get_last_known_state] does not
## return the current tick for a peer that owns the state, whatever its
## documentation says.[/b] State is not broadcast for a predicted tick:
##
##     if _is_predicted_tick and not _input_property_config...is_empty():
##         # Don't transmit anything if we're predicting
##         return
##
## and the latest-state tick is only advanced past that guard. A predicted tick
## is one the host had no input for and carried the last one forward through -
## routine for a client's rider at any latency at all. So on the host that call
## returns the last tick it had [i]real input[/i] for, which trails the present
## by however late the input is: measured here at 1 to 5 ticks over an 80 ms
## link, and it grows with latency. netfox is right not to broadcast guesses;
## it just means this is not a view time.
##
## Using it as one made the host disagree with itself. It fired at what was on
## its screen, then resolved the shot against the rider as it had been up to
## five ticks earlier, and three shots in nine came back as a different zone -
## at every latency except zero. Hence the skip below: if this peer owns the
## target's state, the node is carrying the live simulation, the screen is
## showing the present, and there is nothing to rewind.
##
## The host therefore resolves its own shots against its own prediction of a
## client's rider, which may be corrected moments later. That is the right
## trade: the alternative is a host that has to lead its own extrapolation
## error to hit what it can plainly see.
##
## The oldest across all targets, which with one mount per team is just the one
## opposing horse - the pair on it share a transform, so there is one view time
## for both of them. Taking the oldest never rewinds a target further than the
## shooter's own view justifies.
func _view_tick_for(shooter_lane: int, fire_tick: int) -> int:
	var oldest := -1
	for lane: int in LANES:
		if lane == shooter_lane:
			continue
		var target: Mount = mounts.get(lane)
		if target == null or target.is_multiplayer_authority():
			continue
		# The primary's, because that is the synchronizer carrying the rails -
		# and a pair share a transform, so one view time covers both of them.
		var sync := _synchronizers.get(Hitboxes.target_id(lane, Hitboxes.SEAT_PRIMARY)) \
			as RollbackSynchronizer
		if sync == null:
			continue
		var known := sync.get_last_known_state()
		if known >= 0 and (oldest < 0 or known < oldest):
			oldest = known
	if oldest < 0:
		return fire_tick
	return mini(oldest, fire_tick)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_fire(target: int, fire_tick: int, view_tick: int, aim_yaw: float, aim_pitch: float,
		scope_time: float, claimed_speed: float, claimed_origin: Vector3) -> void:
	if not NetClock.is_server:
		return
	# [b]The shot names its seat, and the host checks the sender owns it.[/b]
	# This used to derive the seat from the sender, which was sound while a peer
	# could only be in one chair - and would have been a quiet disaster with two:
	# a splitscreen pair's second player's shots would all have been resolved
	# from the first player's rifle, with the first player's aim, at the first
	# player's position. Both halves of the screen would have looked plausible.
	var peer_id := multiplayer.get_remote_sender_id()
	if not seats.holds(peer_id, target):
		# A peer shooting from a chair it is not in. Counted rather than ignored:
		# it means seat assignment and firing have got out of step, or somebody
		# is firing somebody else's rifle.
		shot_rejections += 1
		push_warning("[sim] peer %d fired from a chair it is not in (%d)" % [peer_id, target])
		return
	_resolve_authoritatively(target, fire_tick, view_tick, aim_yaw, aim_pitch, scope_time,
		claimed_speed, claimed_origin)


## The authoritative resolution. Host only.
##
## [b]What is taken from the shooter and what is not.[/b]
##
## [br]- [b]The aim is the shooter's[/b], clamped only to the limits the sim
##   enforces anyway. It is not checked against the aim the host recorded for
##   that tick, because aim is player input: a client reporting an aim it really
##   had and one running an aimbot send byte-identical messages, so a tolerance
##   here would buy nothing and cost honest players their flicks. Aim validation
##   is behavioural and belongs with ranked.
## [br]- [b]The scope state is the host's[/b], unless the shooter's is within
##   [member RifleTuning.max_scope_mismatch_ms] of it. This one is worth
##   checking: the scope is held across many ticks, so claiming a snap window
##   you never entered is detectable, while the tolerance absorbs a lost input
##   tick.
## [br]- [b]The origin is the host's[/b], rebuilt from its own history. Position
##   is simulated, not reported, so there is nothing to favour the shooter with.
##   What the shooter claimed is still measured, in
##   [member worst_origin_mismatch], because the shooter's prediction matching
##   the host's resolution depends on those two being the same point.
func _resolve_authoritatively(shooter: int, fire_tick: int, view_tick: int,
		aim_yaw: float, aim_pitch: float, scope_time: float, claimed_speed: float,
		claimed_origin: Vector3) -> void:
	var rider := rider_for_target(shooter)
	if rider == null or rider.mount == null:
		return
	var shooter_lane := Hitboxes.lane_of_target(shooter)
	var shooter_seat := Hitboxes.seat_of_target(shooter)
	var mount: Mount = rider.mount
	var rifle: Rifle = mount.rifle

	var now := NetworkTime.tick
	var limit := lag.rewind_limit()

	# [b]A client's fire tick is normally in the host's future, and must be kept
	# anyway.[/b] netfox syncs a client to the host's time plus about half the
	# round trip, so that input stamped ahead arrives in time to be applied -
	# which puts a client's current tick several ticks past the host's, measured
	# here at 4 to 5 over an 80 ms link. The shot message then takes a one-way
	# delay to arrive and still lands before the host gets there.
	#
	# Clamping such a tick down to the present looks harmless and is not: the fire
	# tick seeds the spread and the sway, so the host would derive a different
	# shot line from the shooter outside the snap window - a fault invisible to a
	# test that only fires inside it, where both are zero. The tick is therefore
	# kept as sent, and only refused when it is further ahead than any clock
	# offset explains.
	if fire_tick - now > limit:
		shot_rejections += 1
		_refuse(shooter, fire_tick, "fired %d ticks ahead of the host" % (fire_tick - now))
		return

	# [b]A shot older than the history is refused, not rewritten.[/b]
	#
	# How late a shot message may arrive and how stale a shooter's view of the
	# target may be are two different quantities, and conflating them produced a
	# fault worth recording. The rewind window bounds the second - it is the
	# victim's protection - and an earlier version clamped the fire tick to it
	# too. A reliable shot message stuck behind ENet's retransmissions then
	# arrived 230 ticks late, nearly four seconds, and was resolved at the oldest
	# tick the window allowed: a shot fabricated from a position its shooter was
	# never at, with the wrong seed, and so the wrong spread. Measured as a 64 m
	# gap between the shooter's account of itself and the host's.
	#
	# The honest answer is that the shot is gone. The tick is therefore kept
	# exactly as sent, and only refused when the history no longer reaches it -
	# which the ring buffer makes about a second, four times the rewind window.
	# Arriving late buys nothing either: the bolt is measured from this tick and
	# [method Rifle.note_shot] only ever moves forward, so an old tick cannot
	# unspend a shot already taken.
	var history := lag.history_for(shooter_lane)
	var oldest := history.oldest_tick()
	if oldest >= 0 and fire_tick < oldest:
		shots_too_late += 1
		_refuse(shooter, fire_tick, "arrived %d ticks late, past the %d the history holds"
			% [now - fire_tick, now - oldest])
		return

	var tick := fire_tick
	if not flow.armed_at(tick) or not rider.is_alive_at(tick):
		shot_rejections += 1
		_refuse(shooter, fire_tick, "no shooting between passes")
		return
	# Whoever was holding the rifle at the fire tick, which a handoff changes.
	# A second's trigger pull is refused here as well as at its own end, because
	# the host trusts nothing about a shooter's role that it cannot derive.
	if not rider.holds_rifle_at(tick):
		shot_rejections += 1
		_refuse(shooter, fire_tick, "not carrying the rifle")
		return
	# Asked with the carrier's scope pair as the host holds it now, which is
	# sound whether that is older or newer than the fire tick - Rifle.can_fire
	# carries the argument.
	if not rider.bolt_clear_at(tick):
		shot_rejections += 1
		_refuse(shooter, fire_tick, "bolt still cycling")
		return
	# Counted apart from a rejection: a client's count trails the host's by half
	# a round trip, so a shot taken on the tick the last round went is refused by
	# the clock rather than by the rules. See [member shots_dry].
	if not ammo_is_free() and not rifle.has_round():
		shots_dry += 1
		_refuse(shooter, fire_tick, "empty")
		return

	# How many ticks short of the fire tick the host's own record is. Zero once a
	# shot has had time to arrive; a few ticks while the shooter's clock is ahead.
	# It is what sizes the bounds below.
	var lead := maxi(0, fire_tick - history.newest_tick())
	var sample := history.at(mini(tick, history.newest_tick()))
	var approximated := sample == null
	if sample == null:
		sample = history.nearest(tick)
	if sample == null:
		shot_rejections += 1
		_refuse(shooter, fire_tick, "no history for tick %d" % tick)
		return

	# [b]The shooter describes its own state at the tick it fired, and the host
	# bounds each part of that description by how far it could have changed in the
	# ticks the host has not simulated.[/b]
	#
	# This is what favouring the shooter means for position, and it is forced: the
	# shooter's state at its own fire tick is not yet knowable to the host, so the
	# alternatives are to trust it within a bound or to resolve the shot against a
	# stale one. The bounds shrink to nothing as the lead does, so on a clean link
	# nothing is being taken on trust at all.
	#
	# The alternative considered and rejected was to make the host wait until its
	# clock reached the fire tick. That is exact, and it inflates the rewind by the
	# clock lead - at 250 ms round trip it would consume the entire 250 ms
	# fairness window and start denying shots at the top latency the design
	# supports. Waiting buys exactness with the victim's protection.
	# [b]The clock lead plus netfox's input delay, read rather than written
	# down.[/b] Input is timestamped [member _NetworkRollback.input_delay] ticks
	# into the future, so that many ticks of the shooter's description are
	# unsimulated here on top of the lead. This was the literal 2 - the project's
	# current setting - until v0.13.2. Every harness in tests/net already derives
	# the same quantity from the setting, so raising it would have left both
	# bounds below too tight and refused honest claims, and lowering it would
	# have left them too loose and widened what a client may claim about its own
	# position - with the tests passing either way.
	var unsimulated := float(lead + NetworkRollback.input_delay)
	var slack := unsimulated * (tuning.max_speed + tuning.lateral_speed) / NetworkTime.tickrate
	# The shooter's own seat, as the host recorded it: a survivor who has
	# reseated is in a different chair, and one standing in the stirrups over a
	# second has a sight most of a metre higher. Both are read off the sample
	# rather than off the rider as it stands now.
	var shooter_sight: Vector3 = sample.sight_offset(shooter_seat)
	var host_origin: Vector3 = rifle.origin_of(sample.pose(rails, shooter_lane), shooter_sight)
	var origin := claimed_origin
	var gap := claimed_origin.distance_to(host_origin)
	worst_origin_mismatch = maxf(worst_origin_mismatch, gap)
	if gap > slack:
		origin = host_origin
		claims_refused += 1
		worst_origin_excess = maxf(worst_origin_excess, gap - slack)

	# Speed only feeds the sway amplitude, but sway is added to the direction, so
	# a disagreement about it is a disagreement about where the round went. Bounded
	# by what the rider's own acceleration limits allow over the lead.
	var speed := sample.speed
	var speed_slack := maxf(tuning.accel, tuning.brake) * unsimulated / NetworkTime.tickrate
	if absf(claimed_speed - sample.speed) <= speed_slack:
		speed = claimed_speed
	else:
		claims_refused += 1

	# Scope state is bounded one-sidedly, which is the only check here with an
	# anti-cheat edge left in it. A rifle can always have been dropped to the hip,
	# so there is no floor; but it cannot have come up faster than real time, so a
	# client claiming a snap window the host never saw it enter is caught, and the
	# catch tightens as the lead falls.
	var scope: float = sample.scope_time_of(shooter_seat)
	var scope_ceiling: float = scope + float(lead) / NetworkTime.tickrate \
		+ rifle_tuning.max_scope_mismatch_ms * 0.001
	if scope_time >= 0.0 and scope_time <= scope_ceiling:
		scope = scope_time
	else:
		scope_mismatches += 1

	var aim := rider.clamped_aim(aim_yaw, aim_pitch)
	# Only the direction is taken from this - the origin was settled above - but it
	# goes through the same line_for the shooter predicted with, which is what
	# makes the two derivations one derivation. The direction never depends on the
	# pose, only on the heading, the aim and the deterministic seed, so the host
	# owns it outright and the spread stays honest.
	# The shooter's condition at the fire tick, from the host's own history: a
	# wound changes the sway, and a shot fired within half a round trip of one
	# landing has to be derived from the condition the shooter really had then.
	var dir: Vector3 = rifle.line_for(sample.heading, sample.pose(rails, shooter_lane), tick,
		aim.x, aim.y, scope, speed, tuning, sample.wounds_of(shooter_seat),
		sample.graze_tick_of(shooter_seat), shooter_sight, rider.mods, rider.separation_at(tick))[1]

	var resolution := lag.resolve_at(shooter_lane, tick, view_tick, origin, dir,
		barrier_length_at(tick))
	rifle.note_shot(tick)

	var shot := _shot_info(shooter, fire_tick, tick, resolution.rewound_to,
		origin, dir, resolution.hit)
	shot["rewind"] = resolution.rewind_ticks
	# The scope time the host resolved with, which is the claim only when the
	# claim survived the ceiling above. Carried so a listener can tell a shot
	# from the hip from one inside the snap window without re-deriving any of
	# this; M8's no-scope counter is the caller. See StatsTracker.
	shot["scope"] = scope
	shot["clamped"] = resolution.clamped
	shot["approx"] = resolution.approximated or approximated
	# [b]The host decides what the hit did, not each peer.[/b] Whether a torso
	# round wounds or kills depends on what the target was already carrying, so
	# working it out twice is an invitation for two peers to disagree about who
	# is alive. It is computed once, here, and carried with the shot.
	shot["damage"] = _outcome_for(resolution.hit)
	_rpc_shot_resolved.rpc(shot)

	# A kill may or may not have settled the round: in 2v2 the first of a pair to
	# fall hands the rifle to the other and the round carries on. So the question
	# is asked of the arena rather than of the shot.
	if Damage.is_lethal(int(shot["damage"])):
		var winner := _round_decided_at(tick)
		if winner >= 0:
			_end_round(winner, tick)


## What a resolved hit does, given the target's condition now. Host only.
##
## [b]Now, not at the fire tick, and deliberately unlike the bolt.[/b] The bolt a
## shot was fired with is read at the tick it was fired on, because that is a
## question about the shooter's own rifle and the shooter has already answered
## it. Whether a torso hit wounds or kills is a question about the victim, and
## reading it at the fire tick would let two rounds fired on the same tick both
## be a first wound - so a rider could absorb two chest hits and ride on. The
## host therefore answers from the condition it holds when it resolves.
func _outcome_for(hit: Hitboxes.Hit) -> int:
	if not damage_enabled or not hit.is_rider():
		return Damage.OUTCOME_NONE
	# A hit on the horse belongs to no seat: the pair share the animal, so the
	# outcome is about the mount and there is no condition to consult.
	if not hit.is_seat():
		return Damage.OUTCOME_NONE if mounts.get(hit.lane) == null else Damage.OUTCOME_HORSE
	var target := rider_for_target(Hitboxes.target_id(hit.lane, hit.seat))
	if target == null:
		return Damage.OUTCOME_NONE
	return Damage.outcome_with(hit.zone, target.wounds(), target.is_alive(), guard_of(target))


## What [param rider]'s gear can still turn as things stand (M22): a guard for each piece it carries
## that has not been spent this joust (Heavy plate: this round).
static func guard_of(rider: Rider) -> Damage.Guard:
	var m := rider.mods
	if m.is_plain():
		return null
	var g := Damage.Guard.new()
	g.helm = m.has(Gear.GREAT_HELM) and rider.helm_tick < 0
	g.breastplate = m.has(Gear.BREASTPLATE) and rider.breastplate_tick < 0
	g.heavy = m.has(Gear.HEAVY_PLATE) and rider.heavy_tick < 0
	g.iron_will = m.has(Gear.IRON_WILL) and rider.iron_will_tick < 0
	g.glass = m.has(Gear.GLASS_CANNON)
	return g


## Tell the shooter its shot did not happen. Only the shooter: nobody else has
## anything to draw, and the host's own refusals never leave the process.
func _refuse(shooter: int, fire_tick: int, reason: String) -> void:
	var shot := _shot_info(shooter, fire_tick, fire_tick, fire_tick,
		Vector3.ZERO, Vector3.FORWARD, Hitboxes.Hit.new())
	shot["reject"] = reason
	var peer := seats.peer_of(shooter)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_shot_refused.rpc_id(peer, shot)
	else:
		_apply_resolution(shot)


@rpc("authority", "call_local", "reliable")
func _rpc_shot_resolved(shot: Dictionary) -> void:
	_apply_resolution(shot)


@rpc("authority", "call_remote", "reliable")
func _rpc_shot_refused(shot: Dictionary) -> void:
	_apply_resolution(shot)


## The authoritative answer, on every peer.
##
## The shooter also compares it to what it predicted. A disagreement is counted
## and printed rather than quietly accepted: docs/DESIGN.md asks for exactly
## that, and it is the only way a hit-registration fault announces itself
## instead of just feeling wrong.
func _apply_resolution(shot: Dictionary) -> void:
	shots_resolved += 1
	var shooter := int(shot.get("shooter", -1))
	var rider := rider_for_target(shooter)
	if rider != null and rider.mount != null and shot.get("reject", "") == "":
		# Keyed to the fire tick, so this is the same shot the shooter already
		# charged itself for rather than a second one.
		rider.mount.rifle.note_shot(int(shot.get("tick", 0)))
		# And the round it spent. Only here, never at the trigger: a refused
		# shot has to leave the count alone. See [method Rifle.spend].
		if not ammo_is_free():
			rider.mount.rifle.spend(int(shot.get("tick", 0)))
		# The chamber is part of what a migration owes, so a round leaving it is
		# a reason to carry the match over at once rather than at the next
		# cadence. Measured first by the check: a host killed between heartbeats
		# handed its successor a rifle with the round still in it.
		_mark_dirty()

	var requested := int(shot.get("requested", 0))
	var key := Vector2i(shooter, requested)
	if _predicted.has(key):
		var mine: Dictionary = _predicted[key]
		_predicted.erase(key)
		if shot.get("reject", "") != "":
			print("[shot] refused: %s" % shot["reject"])
		elif int(mine["zone"]) != int(shot.get("zone", 0)) \
				or int(mine["target"]) != int(shot.get("target", -1)) \
				or int(mine["seat"]) != int(shot.get("seat", -1)):
			if shot.get("clamped", false):
				shot_clamped_divergences += 1
			else:
				shot_divergences += 1
			print("[shot] DIVERGED at tick %d: predicted %s on %s, host resolved %s on %s%s" % [
				requested,
				Hitboxes.ZONE_NAMES.get(int(mine["zone"]), "?"),
				_name_target(int(mine["target"]), int(mine["seat"])),
				Hitboxes.ZONE_NAMES.get(int(shot.get("zone", 0)), "?"),
				_name_target(int(shot.get("target", -1)), int(shot.get("seat", -1))),
				" (rewind clamped)" if shot.get("clamped", false) else "",
			])
			# Both accounts of the same shot, because a zone name alone never
			# says whether the two peers disagreed about the line or about what
			# was standing in it.
			print("[shot]   mine: range %.3f view %d origin %v dir %v" % [
				float(mine.get("range", 0.0)), int(mine.get("view", -1)),
				mine.get("origin", Vector3.ZERO), mine.get("dir", Vector3.ZERO)])
			print("[shot]   host: range %.3f view %d rewind %d origin %v dir %v" % [
				float(shot.get("range", 0.0)), int(shot.get("view", -1)),
				int(shot.get("rewind", 0)), shot.get("origin", Vector3.ZERO),
				shot.get("dir", Vector3.ZERO)])

	if shot.get("clamped", false):
		shot_clamps += 1
	if shot.get("approx", false):
		shot_approximations += 1

	_apply_damage(shot)
	shot_resolved.emit(shot)


## Apply the outcome the host worked out, on every peer.
##
## Keyed to the tick the shot was fired on, because that is what the effects are
## measured from: the sway spike of a graze fades from it, and a wound changes
## the speed and the bolt of the ticks after it and not of the ones before. It
## Tell [HostMigration] that a snapshot taken now would say something new.
##
## [b]Cadence alone is not enough for the things that decide a match.[/b] A wound
## that lands a tenth of a second before the host dies would be lost by a
## heartbeat that goes out twice a second, and docs/DESIGN.md's done-when is
## precisely that the wounds come through a migration identical. Damage, a round
## won and a chambered round are rare and decisive, so each one forces a
## heartbeat out and the window closes to nothing. The cadence is then only there
## for what drifts, which is why it can be slow.
func _mark_dirty() -> void:
	if migration != null:
		migration.mark_dirty()


## is also what makes this safe to apply twice.
func _apply_damage(shot: Dictionary) -> void:
	var result := int(shot.get("damage", Damage.OUTCOME_NONE))
	if result == Damage.OUTCOME_NONE:
		return
	var lane := int(shot.get("target", -1))
	var mount: Mount = mounts.get(lane)
	if mount == null:
		return
	var tick := int(shot.get("tick", 0))
	hits_applied += 1
	# Something a snapshot would now answer differently, and the one kind that a
	# cadence alone could lose. See _mark_dirty.
	_mark_dirty()
	# The horse is the pair's, so its degrade is applied to the mount and needs
	# no seat. Everything else is one person's.
	if result == Damage.OUTCOME_HORSE:
		mount.take_horse_hit(tick)
		print("[shot] horse on lane %s at tick %d" % [RailsPath.lane_name(lane), tick])
		return
	var seat := int(shot.get("seat", -1))
	var target := rider_for_target(Hitboxes.target_id(lane, seat)) if seat >= 0 else null
	if target == null:
		return
	match result:
		Damage.OUTCOME_GRAZE:
			target.take_graze(tick)
		Damage.OUTCOME_WOUND:
			target.take_wound(tick)
		Damage.OUTCOME_SHIELD:
			# One shot and the plate is gone for the round. Keyed to the tick, so
			# "was it there when this shot was fired" keeps one answer however
			# often a resimulation asks. See Rider.shield_broken_tick.
			target.break_shield(tick)
		Damage.OUTCOME_KILL:
			target.take_wound(tick)
			target.die(tick)
			kills_applied += 1
			_remount_if_owed(target, tick)
			# A team wiped while its second was still getting up stays wiped: that Remount never lands.
			for other: Rider in mount.seats():
				if other != target and other.remounting_at(tick):
					other.remount_tick = -1
					other.remounts_used = maxi(0, other.remounts_used - 1)
		# The gear's (M22): the hit lands as what the gear turned it into, and the guard is spent.
		Damage.OUTCOME_HELM:
			target.take_wound(tick)
			if target.helm_tick < 0:
				target.helm_tick = tick
		Damage.OUTCOME_IRON_WILL:
			target.take_wound(tick)
			if target.iron_will_tick < 0:
				target.iron_will_tick = tick
		Damage.OUTCOME_BREASTPLATE:
			target.take_graze(tick)
			if target.breastplate_tick < 0:
				target.breastplate_tick = tick
		Damage.OUTCOME_HEAVY:
			target.take_graze(tick)
			if target.heavy_tick < 0:
				target.heavy_tick = tick
	print("[shot] %s on %s at tick %d" % [
		Damage.outcome_name(result), _name_target(lane, seat), tick])


## A Remount (M22, decided at Start M22): a second who falls while the primary rides on climbs back
## on [constant Gear.REMOUNT_SECONDS] later, fresh, with a whole plate, if the chair holds one it has
## not spent this joust. Derived from the kill and the rules on every peer, as the death is, so it
## needs no message. The death has still happened: the life it costs is the road's to count.
func _remount_if_owed(target: Rider, tick: int) -> void:
	if target.seat != Hitboxes.SEAT_SECOND or rules == null:
		return
	if target.remounts_used >= rules.remounts_for(target.target_id()) or target.remount_tick >= 0:
		return
	var primary := target.mount.occupant(Hitboxes.SEAT_PRIMARY) as Rider if target.mount != null else null
	if primary == null or not primary.is_alive_at(tick):
		return
	target.remount(tick, roundi(Gear.REMOUNT_SECONDS * NetworkTime.tickrate))
	print("[shot] %s remounts at tick %d" % [_name_target(target.lane, target.seat), target.remount_tick])


## Put each chair's gear and each horse's on the riders (M22): every peer, whenever the rules change.
## Never state and never sent - every peer derives the same mods from the same rules.
func apply_gear() -> void:
	for lane: int in LANES:
		var mount: Mount = mounts.get(lane)
		if mount == null:
			continue
		mount.horse_mods = rules.horse_gear_for(lane) if rules != null else Gear.NONE
		for rider: Rider in mount.seats():
			rider.mods = rules.gear_for(rider.target_id()) if rules != null else Gear.NONE


## A target in the form the logs and the divergence report read.
func _name_target(lane: int, seat: int) -> String:
	if lane < 0:
		return "-"
	if seat < 0:
		return "lane %s horse" % RailsPath.lane_name(lane)
	return "lane %s %s" % [RailsPath.lane_name(lane), Hitboxes.seat_name(seat)]


## One shot, in the shape that goes over the wire and out through the signals.
##
## [param requested] is the tick the shooter asked for and [param tick] is the
## tick the host used - the same number unless the rewind window clamped it.
## Both are carried because the shooter matches the answer to its prediction by
## the tick it asked for, and would otherwise fail to match exactly the shots
## most worth looking at.
func _shot_info(shooter: int, requested: int, tick: int, view_tick: int,
		origin: Vector3, dir: Vector3, hit: Hitboxes.Hit) -> Dictionary:
	var info := {
		# Who fired, as a target id, and the lane it fired for. Both, because
		# the client layer wants a team and the shot path wants a person.
		"shooter": shooter,
		"lane": Hitboxes.lane_of_target(shooter),
		"seat_of": Hitboxes.seat_of_target(shooter),
		"requested": requested,
		"tick": tick,
		"view": view_tick,
		"origin": origin,
		"dir": dir,
		"zone": hit.zone,
		"target": hit.lane,
		"seat": hit.seat,
		# Which standing dummy, or -1 (M7). Carried separately from the lane
		# because a dummy is nobody's rider: it gives a zone and a range and no
		# consequence at all, which is exactly what a zeroing target is.
		"dummy": hit.dummy,
		"point": hit.point if hit.is_hit() else origin + dir * rifle_tuning.max_range_m,
		"range": hit.distance if hit.is_hit() else rifle_tuning.max_range_m,
		"rewind": 0,
		# How long the rifle had been coming up when this was fired, in seconds.
		# Overwritten by both ends of the shot path; present here so a refused
		# shot has the key too. See [StatsTracker] for what reads it.
		"scope": 0.0,
		"clamped": false,
		"approx": false,
		"reject": "",
		"predicted": false,
		"damage": Damage.OUTCOME_NONE,
	}
	# Which solid the round stopped in, for a world hit only (v0.13.3). The
	# ear wants it - the lists are stone and the rails are wood, and until this
	# was carried both thudded like turf - but nothing else does, so it is left
	# off every rider hit and every miss rather than spending a key on every
	# shot in the match. This whole dictionary goes out over the wire reliably.
	# Read it with shot.get("surface", &""), which is what its absence means.
	if hit.zone == Hitboxes.ZONE_WORLD and hit.surface != &"":
		info["surface"] = hit.surface
	return info


## Predictions the host can no longer be answering, dropped so the dictionary
## does not grow for the length of a match.
func _forget_stale_predictions(now: int) -> void:
	for key: Vector2i in _predicted.keys():
		if now - key.y > PREDICTION_KEEP_TICKS:
			_predicted.erase(key)


# --- Practice ---

## Fill a lane with something that is not a player, so a lone host can ride a
## real pass against a real target.
##
## Host only, and deliberately routed through the ordinary lane mapping rather
## than around it: the lane gets an owner ([constant BOT_PEER_ID]), which fills
## the arena, which schedules the charge, exactly as a second player joining
## would. docs/DESIGN.md insists practice is "host a match with one player and a
## bot" and never a separate code path, and this is where that starts being
## true. M7 replaces what drives the rider, not any of this.
func fill_bot_lane() -> int:
	if not NetClock.is_server:
		return -1
	var target := seats.free_seat(rules.team_size)
	if target < 0:
		return -1
	if not rules.chair_bots.has(target):
		_name_the_bot(target, rules.bot_key)
	_claim_seat(target, BOT_PEER_ID)
	_publish_assignment()
	return Hitboxes.lane_of_target(target)


## Put the standing dummies in the shot path, or take them out, to match the
## rules this peer now holds (M7).
##
## [b]Every peer, not just the host.[/b] The shooter predicts its own shot and
## the host resolves it, and M2's done-when is that the two answer with the same
## zone on the same target rather than within a tolerance - so a target one of
## them cannot see is a divergence by construction. Derived from
## [ArenaLayout] on both sides rather than sent, because it is a function of
## numbers they already share.
func _apply_practice_range() -> void:
	if lag == null:
		return
	if rules != null and rules.practice_range:
		lag.practice = PracticeRange.from_layout(layout)
	else:
		lag.practice = null


## Every chair with nobody in it, filled. Returns how many.
##
## [b]Every chair, not one.[/b] In a duel that is the other lane and nothing
## else; in a 2v2 it is three riders - the second beside you and the pair
## opposite - and filling only the first would leave a lone host riding a 2v2
## with no screen of its own and half an enemy team. docs/DESIGN.md insists
## practice is "host a match with one player and a bot" rather than a separate
## code path, and a match with three empty chairs is a different match.
func fill_bot_seats() -> int:
	var filled := 0
	while fill_bot_lane() >= 0:
		filled += 1
	return filled


## The chairs a bot is sitting in, as target ids. A bot is an owner like any
## other, so this is the ordinary question asked of the ordinary mapping.
func bot_seats() -> Array[int]:
	return seats.seats_of(BOT_PEER_ID)


# --- The lobby room's hands on the match (M15, docs/UI_FLOW.md §4.9) ---

## The host changes the rules between matches. Host only.
##
## [b]Everybody is un-readied, and that is the rule rather than a side effect[/b]: a player who
## said yes to first-to-3 has not said yes to first-to-10. Chairs the new team size no longer
## offers are emptied - people and bots alike - and anybody that leaves short is topped back up to
## as many chairs as it has players, so a couch pair dropped from a 2v2 to a duel ends up on both
## horses rather than one of them on none. Published whole, with the mapping, as every rule change
## always was.
func set_rules(new_rules: MatchRules) -> void:
	if not NetClock.is_server or new_rules == null:
		return
	if not seating_open:
		push_warning("[sim] the rules cannot change while a match rides")
		return
	var kept := rules.chair_bots
	rules = new_rules
	# Whose bot sits where is the chairs' business, not the rules page's.
	if rules.chair_bots.is_empty():
		rules.chair_bots = kept.duplicate()
	_economy.rules = rules
	apply_gear()
	_apply_practice_range()
	# A pinned world row is honoured at once, so the room's arena shows what will be ridden; the
	# rows still Random keep what they rolled (M17).
	if rules.has_pin():
		world_pick = WorldPick.from_dict(rules.pin)
	elif world_pick == null or not world_pick.fits(rules):
		if not _world_rng_ready:
			_roll_world()
		world_pick = WorldPick.satisfying(rules, world_pick, _world_rng)
	var short: Array[int] = []
	for target: int in TARGETS:
		if _seat_is_offered(target):
			continue
		rules.chair_bots.erase(target)
		var occupant := seats.peer_of(target)
		if occupant == SeatTable.NOBODY:
			continue
		seats.vacate(target)
		if occupant > 0 and not short.has(occupant):
			short.append(occupant)
	for peer_id: int in short:
		_seat_local_players(peer_id, int(_wanted.get(peer_id, 1)))
	for target: int in TARGETS:
		ready_seats[target] = seats.peer_of(target) == BOT_PEER_ID
	_publish_assignment()


## Put a bot of [param key] in [param target]: an empty chair, or a bot's whose tier changes. Host
## only. A person's chair is theirs; false if anything stops it.
func seat_bot(target: int, key: String) -> bool:
	if not NetClock.is_server or not TARGETS.has(target) or not _seat_is_offered(target):
		return false
	if not MatchRules.is_bot_key(key) or not seating_open:
		return false
	if Roster.is_key(key) and not Roster.has(key):
		return false
	var occupant := seats.peer_of(target)
	if occupant != SeatTable.NOBODY and occupant != BOT_PEER_ID:
		return false
	rules.chair_bots[target] = key
	_name_the_bot(target, key)
	if occupant != BOT_PEER_ID:
		_claim_seat(target, BOT_PEER_ID)
	_publish_assignment()
	return true


## Draws a knight for a chair (M19), when the menus asked for named knights: called with a
## [enum BotDifficulty.Tier], a style (-1 for any) and the ids already riding, it returns a knight's
## id. Boot sets it so the draw favours knights the host's seat 1 has not met; left unset, every
## matching knight is as likely.
static var knight_drawer := Callable()


## Turn [param key], a tier, into a named knight in [param target]'s chair, if the rules ask for
## knights (M19). Host only. The id goes in [member MatchRules.chair_bots], so it travels with the
## rules and a migration successor rides on with the same knights.
func _name_the_bot(target: int, key: String) -> void:
	if rules.bot_style == "" or not MatchRules.is_duel_tier(key):
		return
	var tier: int = (BotDifficulty.KEYS[key] as Array)[1]
	var style := BotStyle.from_name(rules.bot_style)
	var riding: Array = []
	for other: int in rules.chair_bots:
		if other != target:
			riding.append(String(rules.chair_bots[other]))
	var id := ""
	if knight_drawer.is_valid():
		id = String(knight_drawer.call(tier, style, riding))
	else:
		var k := Roster.draw(tier, style, null, Callable(), riding)
		id = k.id if k != null else ""
	if Roster.has(id):
		rules.chair_bots[target] = id


## Seat this machine's players in [param targets], slot by slot, and nowhere else (M20): a
## tourney's next match decides who rides where, and a couch player who is not in it has no chair.
## Host only. Anybody - a bot or this machine's own last seating - in one of those chairs makes way;
## the chairs this machine leaves are refilled by [method fill_bot_seats] from the rules.
func seat_locals(targets: Array[int]) -> void:
	if not NetClock.is_server:
		return
	var me := _own_peer_id()
	for target: int in seats.seats_of(me):
		seats.vacate(target)
		ready_seats[target] = false
	for target: int in targets:
		var occupant := seats.peer_of(target)
		if occupant == BOT_PEER_ID:
			_unseat_bot(target)
		elif occupant != SeatTable.NOBODY:
			seats.vacate(target)
	local_players = targets.size()
	_wanted[me] = maxi(1, targets.size())
	for slot in targets.size():
		_claim_seat(targets[slot], me, slot)
	_publish_assignment()


## Take the bot out of [param target]. Host only; a person's chair is not the host's to empty.
func clear_chair(target: int) -> bool:
	if not NetClock.is_server or seats.peer_of(target) != BOT_PEER_ID or not seating_open:
		return false
	_unseat_bot(target)
	_publish_assignment()
	return true


## Seat everybody who is short of chairs: whoever watched the last match from the bench, and any
## machine the arena could not fit before. Host only; called by the room when it opens again.
## Returns how many chairs it filled.
func seat_waiting() -> int:
	if not NetClock.is_server or not seating_open:
		return 0
	var before := 0
	for target: int in TARGETS:
		if seats.peer_of(target) > 0:
			before += 1
	var ids: Array = [_own_peer_id()]
	ids.append_array(multiplayer.get_peers() if multiplayer.multiplayer_peer != null else [])
	for peer_id: int in ids:
		var wanted := int(_wanted.get(peer_id, 0))
		if wanted > 0 and seats.seats_of(peer_id).size() < wanted:
			_seat_local_players(peer_id, wanted)
	var after := 0
	for target: int in TARGETS:
		if seats.peer_of(target) > 0:
			after += 1
	if after != before:
		_publish_assignment()
	return after - before


## How many players [param peer_id] said it has, or 0 for a peer that has not asked.
func players_at(peer_id: int) -> int:
	return int(_wanted.get(peer_id, 0))


# --- A dedicated server's match (M24, docs/DESIGN.md "Online play") ---

## Hold each chair for the seat token the orders name for it, with nobody in it yet. Host only.
##
## [b]M9's held chair, used for a first arrival.[/b] A migrated host holds chairs open under the
## names of the people dialling back in, and [method _reclaim_seats] hands each one to whoever
## presents its name. A dedicated server knows from its orders who is coming and where they sit,
## so the same two pieces seat them: nobody is dealt a chair, and nobody can sit in another's.
func seat_people(table: Dictionary) -> void:
	if not NetClock.is_server:
		return
	for target: int in TARGETS:
		seats.vacate(target)
		ready_seats[target] = false
	for token: Variant in table:
		# A chair, or a couch pair's two in slot order (M28): one ticket, two players.
		var chairs: Array = table[token] if table[token] is Array else [table[token]]
		for slot in mini(chairs.size(), Hitboxes.SEATS_PER_MOUNT):
			var target := int(chairs[slot])
			if TARGETS.has(target) and _seat_is_offered(target):
				seats.hold(target, slot, String(token))
	_publish_assignment()


## A Grand Tourney's next match (M27): [param table] is seat token -> chair for the people who ride
## it, and [param present] seat token -> peer for those connected now. A person here sits down at
## once; one who is away rides absent, neutral and hittable, until they are back or a knight takes
## their place (M24's rule). Every other chair is emptied for the rules' knights. Host only.
func seat_tourney(table: Dictionary, present: Dictionary) -> void:
	if not NetClock.is_server:
		return
	for target: int in TARGETS:
		seats.vacate(target)
		ready_seats[target] = false
	_absent_paint.clear()
	_stood_in.clear()
	for token: Variant in table:
		# A chair, or a couch pair's two in slot order (M28).
		var chairs: Array = table[token] if table[token] is Array else [table[token]]
		for slot in mini(chairs.size(), Hitboxes.SEATS_PER_MOUNT):
			var target := int(chairs[slot])
			if not TARGETS.has(target) or not _seat_is_offered(target):
				continue
			var peer := int(present.get(token, ABSENT_PEER_ID))
			seats.claim(target, peer, slot, String(token))
	_publish_assignment()


## A matchmade peer asked for a chair with [param ticket]. Host only.
func _admit_ticket(peer_id: int, ticket: String) -> void:
	var token := String(ticket_gate.call(ticket, peer_id)) if ticket_gate.is_valid() else ""
	if token.is_empty():
		# Refused: the gate has said why to the peer and shows it out. Nothing here changes.
		return
	# Known by its seat token from here on, which is what every snapshot and the room key it by.
	migration.note_peer(peer_id, token, 0)
	# One account, one chair - or a couch pair's two (M28), held for its token in slots 0 and 1.
	_wanted[peer_id] = clampi(seats.seats_of_token(token).size(), 1, Hitboxes.SEATS_PER_MOUNT)
	if not _reclaim_seats(peer_id, token) and not _take_back_from_knight(peer_id, token):
		print("[sim] %s has no chair here" % token)
	_publish_assignment()
	_publish_restored_state(peer_id)


## A matchmade peer went: its riders stay on their horses, neutral and hittable (M24).
func _mark_absent(peer_id: int) -> void:
	_wanted.erase(peer_id)
	var gone := seats.seats_of(peer_id)
	if gone.is_empty():
		return
	for target: int in gone:
		_absent_paint[target] = _seat_loadout(target)
		seats.claim(target, ABSENT_PEER_ID, seats.slot_of(target), seats.token_of(target))
		print("[sim] lane %s %s is away: %s" % [RailsPath.lane_name(Hitboxes.lane_of_target(target)),
			Hitboxes.seat_name(Hitboxes.seat_of_target(target)), seats.token_of(target)])
	_publish_assignment()
	for target: int in gone:
		rider_absent.emit(target, seats.token_of(target))


## Casual (M24): a knight of [param key] rides an absent player's chair, so the other player can
## finish. Host only. The player may still come back and the knight makes way (decided at Start
## M24); see [method _take_back_from_knight].
func stand_in(target: int, key: String) -> bool:
	if not NetClock.is_server or seats.peer_of(target) != ABSENT_PEER_ID:
		return false
	if not MatchRules.is_bot_key(key) or (Roster.is_key(key) and not Roster.has(key)):
		return false
	var token := seats.token_of(target)
	# By chair and slot: a couch pair's two chairs (M28) are one token, and both may be stood in for.
	if not _stood_in.has(token):
		_stood_in[token] = []
	(_stood_in[token] as Array).append([target, seats.slot_of(target)])
	_absent_paint.erase(target)
	rules.chair_bots[target] = key
	_claim_seat(target, BOT_PEER_ID)
	print("[sim] %s rides for %s in lane %s %s" % [key, token,
		RailsPath.lane_name(Hitboxes.lane_of_target(target)), Hitboxes.seat_name(Hitboxes.seat_of_target(target))])
	_publish_assignment()
	return true


## The knight riding for [param token] makes way for them. Host only; false if none is.
func _take_back_from_knight(peer_id: int, token: String) -> bool:
	if not _stood_in.has(token):
		return false
	var back := false
	for pair: Variant in (_stood_in[token] as Array):
		var target := int((pair as Array)[0])
		var slot := int((pair as Array)[1])
		if seats.peer_of(target) != BOT_PEER_ID:
			continue
		rules.chair_bots.erase(target)
		seats.claim(target, peer_id, slot, token)
		ready_seats[target] = true
		print("[sim] the knight makes way: %s is back in lane %s %s" % [token,
			RailsPath.lane_name(Hitboxes.lane_of_target(target)), Hitboxes.seat_name(Hitboxes.seat_of_target(target))])
		rider_returned.emit(target, token)
		back = true
	_stood_in.erase(token)
	return back


## The knight riding for [param token] keeps the chair even if they come back (M27: a Grand Tourney's
## stand-in rides the place for the rest). Host only.
func keep_knight(token: String) -> void:
	_stood_in.erase(token)


## Whether a knight is riding for [param token] (M24, casual).
func knight_rides_for(token: String) -> bool:
	return _stood_in.has(token) and (_stood_in[token] as Array).any(func(pair: Variant) -> bool:
		return seats.peer_of(int((pair as Array)[0])) == BOT_PEER_ID)


## Every occupied chair ready (M24): a dedicated server's ready cap ran out. An absent rider counts -
## it rides anyway, neutral. Host only.
func ready_everyone() -> void:
	if not NetClock.is_server:
		return
	for target: int in TARGETS:
		if not seats.is_free(target) and not is_ready(target):
			_set_ready(target, true)


## An absent rider's chair emptied for good (M24, ranked 2v2: the side rides a rider short). Host
## only.
func drop_absent(target: int) -> void:
	if not NetClock.is_server or seats.peer_of(target) != ABSENT_PEER_ID:
		return
	_absent_paint.erase(target)
	seats.vacate(target)
	ready_seats[target] = false
	_publish_assignment()


## [param loser_lane] forfeits the match (M24, ranked: a rider gone longer than the server holds the
## chair). Host only; false if the match is already decided.
func forfeit(loser_lane: int) -> bool:
	if not NetClock.is_server or match_over():
		return false
	var winner: int = RailsPath.LANE_B if loser_lane == RailsPath.LANE_A else RailsPath.LANE_A
	print("[sim] lane %s forfeits; the match goes to lane %s" % [RailsPath.lane_name(loser_lane),
		RailsPath.lane_name(winner)])
	round_wins[winner] = rules.rounds_to_win
	_end_match(winner)
	return true


# --- State ---

## The mount riding a lane.
func mount_for_lane(lane: int) -> Mount:
	return mounts.get(lane)


## The rider in a seat, by target id, whether or not anybody is in it.
func rider_for_target(target: int) -> Rider:
	var mount: Mount = mounts.get(Hitboxes.lane_of_target(target))
	if mount == null:
		return null
	return mount.seat_at(Hitboxes.seat_of_target(target))


## A lane's rifle carrier as things stand: in 1v1 its only rider, and in 2v2
## whichever of the pair is holding the rifle now.
func rider_for_lane(lane: int) -> Rider:
	var mount: Mount = mounts.get(lane)
	if mount == null:
		return null
	var carrier := mount.carrier_at(NetworkTime.tick)
	return carrier if carrier != null else mount.seat_at(Hitboxes.SEAT_PRIMARY)


## How long the barrier is at [param tick], and so what a shot fired then was
## resolved against. A pure function of the shared timeline, so the shooter's
## prediction and the host's resolution are built from the same arena.
func barrier_length_at(tick: int) -> float:
	return flow.barrier_length_at(tick, layout, round_tuning)


## Metres of ground between the two teams, whichever side of each other they
## are on and whichever way they are riding.
##
## [b]Measured between each team's foremost rider, which with one horse per team
## is the horse.[/b] That was the M5 decision, and this is where it collapses to
## nothing: a pair share a transform, so a team's foremost rider is at the
## mount's distance and the ladder, the crossing and the ammunition thresholds
## read exactly the two numbers they read in M3. Had the second ridden its own
## horse, this is the function that would have had to grow a maximum.
func separation() -> float:
	return rails.gap_between(
		(mounts[RailsPath.LANE_A] as Mount).distance,
		(mounts[RailsPath.LANE_B] as Mount).distance,
	)


## The same gap, signed along the outbound direction: what the round flow reads
## to find the crossing. See [method RailsPath.separation_between].
func signed_separation() -> float:
	return rails.separation_between(
		(mounts[RailsPath.LANE_A] as Mount).distance,
		(mounts[RailsPath.LANE_B] as Mount).distance,
	)


## The phase being ridden right now, for the overlay and for M4's HUD.
func phase() -> int:
	return flow.phase_at(NetworkTime.tick)


func pass_index() -> int:
	return flow.pass_at(NetworkTime.tick)


func snapshot() -> MatchState:
	var state := MatchState.capture(NetworkTime.tick, mounts, seats.to_owners())
	state.round_number = round_number
	state.pass_index = pass_index()
	state.round_wins = round_wins.duplicate()
	state.timeline = flow.to_array()
	# The world's seed, which is what MatchState kept a field for (M17). A successor keeps its whole
	# pick anyway, as it keeps the rules; this is for a reader of the snapshot alone.
	state.rng_seed = world_pick.seed if world_pick != null else 0
	return state


func restore(state: MatchState) -> void:
	state.restore(mounts)
	round_number = state.round_number
	round_wins = state.round_wins.duplicate()
	if not state.timeline.is_empty():
		flow.from_array(state.timeline)


# --- Host migration (M9) ---

## Take over a match this peer was only playing in, from the newest snapshot it
## was sent. Called by [HostMigration] once this peer is listening.
##
## [b]Everything here is in one of two groups, and telling them apart is the
## whole job.[/b]
##
## [br]- [b]What the match has done[/b] - the score, the round, the pass, the
##   chambered rounds, every wound and every ripped plate - comes from the
##   snapshot, because it is the departed host's own account and nothing else
##   is. docs/DESIGN.md's done-when is precisely that these come through
##   identical.
## [br]- [b]What the match is doing[/b] - where the horses are and how fast they
##   are going - is thrown away, because the pass is re-ridden from its line.
##   Restoring a position would put the pair back wherever they were when the old
##   host died, which is a quarter of a second of staleness and a jump; putting
##   them on the line is a thing a player can see the sense of.
##
## [b]And every tick in the snapshot is moved into this peer's epoch first.[/b]
## netfox restarted its counter at zero when this peer began hosting, and every
## condition in the game is remembered as the tick it landed on. See
## [method MatchState.rebase].
func assume_authority(state: MatchState) -> void:
	if not NetClock.is_server:
		return
	var now := NetworkTime.tick
	_reset_for_migration()

	if state == null:
		# No heartbeat ever arrived: the host died inside the first half-second
		# of the round. Nothing is owed, because nothing had happened yet - put a
		# fresh round on the line and let the survivors ready up.
		push_warning("[sim] taking over with no snapshot; forming a fresh round")
		_publish_assignment()
		_form_round(round_number)
		return

	state.rebase(now - state.tick)
	round_number = state.round_number
	round_wins = state.round_wins.duplicate()
	if not state.timeline.is_empty():
		flow.from_array(state.timeline)
	_adopt_boundary_guards()
	# Condition and ammunition, not position. See the note above.
	state.restore(mounts, false)
	_reseat_from(state)

	var phase := flow.phase_at(now)
	print("[sim] taking over at %s, round %d, score %d:%d · %s" % [
		flow.describe_at(now), round_number,
		round_wins[RailsPath.LANE_A], round_wins[RailsPath.LANE_B], seats.describe()])

	match phase:
		RoundFlow.PHASE_CHARGE:
			_begin_reform(state.pass_index)
		RoundFlow.PHASE_CROSS, RoundFlow.PHASE_TURN:
			# The pair were on their way to the next line when the host died, so
			# that is the line to re-form on: a ride-out or a turnaround cannot
			# be re-ridden, since neither starts anywhere in particular.
			_begin_reform(state.pass_index + 1)
		RoundFlow.PHASE_ROUND_START:
			# Already on the line, so the round simply starts again. The score
			# is what the snapshot restored, which is the part that matters.
			_publish_assignment()
			_form_round(round_number)
		_:
			# FORMING, ROUND_END or MATCH_END: nothing is being ridden, and the
			# restored timeline already says what happens next. The flow picks it
			# up from where the old host left it.
			_publish_assignment()
			_publish_timeline()


## Treat the phase this peer has just inherited as one whose boundary has already
## been dealt with - because it has, by the host that is gone.
##
## [b]Without this a migration hands out a fresh pass's ammunition and can wipe
## the wounds it just restored.[/b] The guards that make a boundary happen once
## are keyed to the tick of the entry that caused it, and a migration resets them
## because those ticks were from the old epoch. But the restored timeline's
## newest entry is normally in the [i]past[/i] - the pair were mid-pass - so for
## the handful of ticks before the re-form is scheduled, the phase in force is an
## inherited CHARGE whose boundary now looks unvisited. [method _apply_pass_supply]
## duly supplied it: the check caught a rifle coming out of a migration with the
## round it had just fired back in the chamber. An inherited ROUND_START is the
## same fault with worse consequences, since that boundary calls
## [method Mount.clear_condition] and would have erased every wound in the match.
##
## A boundary the [i]new[/i] host schedules has a different tick and is therefore
## unaffected.
func _adopt_boundary_guards() -> void:
	var in_force := flow.at(NetworkTime.tick)
	_supplied_tick = in_force.tick
	_placed_start_tick = in_force.tick
	_armed_pass = in_force.pass_index


## Put the pair back on a pass's line and hold them there until the survivors
## have dialled in. Host only.
func _begin_reform(p_pass_index: int) -> void:
	_reform_pass = maxi(0, p_pass_index)
	# [b]This tick, not a tick ahead, and it is the one transition in the game
	# that is scheduled for now.[/b] Every other one is announced
	# [member RoundTuning.phase_lead_ms] early so a client hears about it before
	# it happens - but here there are no clients: they are all dialling in, and
	# they will read this off the timeline when they arrive.
	#
	# The lead was actively harmful. The phase in force until it elapsed was the
	# [i]inherited[/i] one - a CHARGE from hundreds of ticks ago, whose boundary
	# the dead host had long since dealt with - and for those dozen ticks this
	# host was a host riding a pass it had never started. It supplied the pass
	# again, which the check caught as a rifle coming out of a migration with the
	# round it had just fired back in the chamber, and it would have let the
	# ammunition drip award against a separation from the old epoch too.
	var at := NetworkTime.tick
	flow.schedule(at, RoundFlow.PHASE_REFORM, _reform_pass, round_number)
	_reform_at = at
	# Once, for the teleport: the hold inside the tick function is what makes the
	# placement survive a rollback, but it would be interpolated into from
	# wherever the horse was, which is most of the arena. See _place_riders.
	_place_riders(_reform_pass)
	# The ammunition the placement just reset. Done in this order deliberately:
	# Mount.place_for_pass empties the rifle, and what a migrated match owes is
	# the rounds the old host had handed out.
	if migration.snapshot != null:
		migration.snapshot.restore(mounts, false)
	# Nothing is supplied and nothing is re-armed for the re-ridden pass: the pair
	# ride it again with what they had, not with a fresh pass's allowance. The
	# guard for the pass's own CHARGE is set where that CHARGE is named - see
	# [method _advance_reform] - and the guard against the inherited one is
	# already in place from [method _adopt_boundary_guards].
	_armed_pass = _reform_pass
	_reform_expecting = _owed_tokens()
	# The clock has restarted, so the ticks this was counting from are gone.
	_occupied_since.clear()
	_publish_assignment()
	_publish_timeline()
	print("[sim] re-forming on pass %d; waiting for %s" % [
		_reform_pass + 1,
		", ".join(_reform_expecting) if not _reform_expecting.is_empty() else "nobody"])
	reform_started.emit(_reform_pass)


## The chairs the snapshot says belong to peers that are expected back.
##
## The old host's own chairs are not in here, and that is the point: it is the
## one peer that cannot return, so waiting for it would hold the match up for the
## whole grace period every single time.
func _owed_tokens() -> Array[String]:
	var owed: Array[String] = []
	for target: int in TARGETS:
		var token := seats.token_of(target)
		if seats.peer_of(target) != SeatTable.NOBODY:
			continue
		if migration.expects(token) and not owed.has(token):
			owed.append(token)
	return owed


## Re-seat the arena from a snapshot: the chairs and their tokens as the old host
## had them, with the peer ids left blank for everyone but this machine.
##
## [b]A chair is held open rather than reassigned.[/b] The token stays on it, so
## when its owner dials in [method _reclaim_seats] hands it straight back. A
## chair whose token nobody will present again - the old host's - is emptied, and
## docs/DESIGN.md's short-handed rule takes over: an empty chair is an empty
## chair, and the round rides a rider short.
func _reseat_from(state: MatchState) -> void:
	var me := _own_peer_id()
	var mine := NetClock.player_token
	for target: int in TARGETS:
		var owner := state.owner_of(target)
		var token := String(owner.get("token", ""))
		var slot := int(owner.get("slot", 0))
		if token.is_empty() or not _seat_is_offered(target):
			seats.vacate(target)
			ready_seats[target] = false
		elif token == SeatTable.BOT_TOKEN:
			# A bot was riding it and a bot rides it still: the chair is this
			# host's to fill now, and the arena builds the rider off the
			# assignment signal exactly as it did for the old host.
			_claim_seat(target, BOT_PEER_ID, 0)
		elif token == mine:
			seats.claim(target, me, slot, token)
			ready_seats[target] = true
		else:
			# Held open under its owner's name, with nobody in it yet. See
			# SeatTable.hold for why this is not a claim by NOBODY.
			seats.hold(target, slot, token)
			ready_seats[target] = false


## Everything a session change invalidates, which is more than it looks.
func _reset_for_migration() -> void:
	# The rewind history is keyed by ticks from an epoch that has just ended, and
	# this peer only ever recorded the mount it was riding. Both reasons to
	# start again: a stale sample under a fresh label is worse than none.
	if lag != null:
		for lane: int in LANES:
			lag.history_for(lane).clear()
	# Shots this peer predicted and was waiting on an answer for. The host that
	# owed the answers is gone, and under the new epoch their fire ticks name
	# other moments entirely.
	_predicted.clear()
	# Guards keyed to ticks from the old epoch, which would otherwise swallow the
	# first boundary of the new one.
	_placed_start_tick = -2
	_supplied_tick = -2
	_armed_pass = -1
	start_tick = -1
	# The bolt, which is also a tick: a rifle fired a moment before the handover
	# would otherwise hold a cycle that expires thousands of ticks into the new
	# epoch, and refuse every shot of the re-ridden pass. Zeroes the ammunition
	# too, which the snapshot restores afterwards on both sides of the wire.
	for lane: int in LANES:
		var mount: Mount = mounts.get(lane)
		if mount != null and mount.rifle != null:
			mount.rifle.reset()
	# netfox's own state and input buffers, for the same reason: they are keyed
	# by tick, and every tick they hold is from before the handover.
	for target: int in TARGETS:
		var sync := _synchronizers.get(target) as RollbackSynchronizer
		if sync == null:
			continue
		sync.process_settings()
		sync.process_authority()
		var seated := rider_for_target(target)
		if seated != null:
			_set_prediction(sync, seated)


## Rejoin the handshake under whatever this peer has become. Called by
## [HostMigration] once the new session is up.
##
## [b]The same two paths [method begin] has, and deliberately not that
## function.[/b] What differs is everything about the second time: a host does
## not seat itself, because [method assume_authority] has already put it back in
## its own chairs from the snapshot, and a client has an epoch's worth of stale
## tick-keyed state to throw away first.
func resume_session(as_host: bool) -> void:
	if as_host:
		# Its own paint, which the published table is rebuilt from. The chairs
		# themselves are assume_authority's business.
		_accept_loadouts(_own_peer_id(), _loadout_wire())
		return
	_reset_for_migration()
	_rpc_request_assignment.rpc_id(_server_peer_id(), local_players,
		NetClock.credential(), NetClock.migration_port())
	_paint_declare_tick = NetworkTime.tick + PAINT_SETTLE_TICKS


## Send a rejoining peer the match as it now stands. Host only.
##
## [b]Reliable and whole, because a client cannot derive any of this.[/b] The
## condition on a survivor's riders is remembered as ticks from an epoch that
## ended when the old host did, so on its own screen every wound is thousands of
## ticks in the future and both riders look unhurt - a divergence from the host
## that nothing else would correct, and one that decides who dies in the pass
## about to be ridden. The score and the round number go the same way: they are
## broadcast when they [i]change[/i], and they have not changed, so a peer that
## has just rebuilt its session has no other way to be told.
##
## Positions are deliberately not in it. The pair are held on the line by a
## function of the shared timeline, which this peer applies for itself the moment
## it has the timeline. See [method Mount.hold_on_the_line].
func _publish_restored_state(peer_id: int) -> void:
	if not NetClock.is_server or flow.phase_at(NetworkTime.tick) == RoundFlow.PHASE_FORMING:
		return
	_rpc_restored.rpc_id(peer_id, snapshot().to_bytes())


@rpc("authority", "call_remote", "reliable")
func _rpc_restored(bytes: PackedByteArray) -> void:
	var state := MatchState.from_bytes(bytes)
	if state == null:
		push_warning("[sim] a restored match this build cannot read")
		return
	# Already in the host's epoch, which is this peer's epoch too: both clocks
	# were started by the same session. Nothing to rebase.
	state.restore(mounts, false)
	round_number = state.round_number
	round_wins = state.round_wins.duplicate()
	if not state.timeline.is_empty():
		_apply_timeline(state.timeline)
	# Every peer applies a boundary off the timeline for itself, so every peer
	# needs the same guard against the inherited one. See _adopt_boundary_guards.
	_adopt_boundary_guards()
	match_restored.emit(NetworkTime.tick)
	print("[sim] match restored: round %d, score %d:%d, %s" % [
		round_number, round_wins[RailsPath.LANE_A], round_wins[RailsPath.LANE_B],
		flow.describe_at(NetworkTime.tick)])


## Host side, once a tick while a re-form is pending: is the match whole enough
## to ride again?
func _advance_reform() -> void:
	if _reform_at < 0 or not NetClock.is_server:
		return
	var waited := NetworkTime.tick - _reform_at
	# The hold is never shorter than the rewind window, whoever has arrived: a
	# migrated host's hitbox history starts empty, and the first shot of the
	# re-ridden pass has to be resolvable against a past it actually holds. See
	# RoundTuning.reform_ms.
	if waited < round_tuning.reform_ticks():
		return
	if not _everybody_back() and waited < REJOIN_GRACE_TICKS:
		return
	var at := NetworkTime.tick + round_tuning.phase_lead_ticks()
	# [b]Marked inherited, so that no peer supplies the pass the pair are about to
	# ride again:[/b] what a migration owes is the rounds they had. The guard below
	# is this host's alone - every client applies this boundary off the published
	# timeline for itself, and before the flag existed they all re-supplied it,
	# handing back a round that had already been fired and erasing a wound with it
	# (v0.13.2). See RoundFlow.Entry.inherited.
	flow.schedule(at, RoundFlow.PHASE_CHARGE, _reform_pass, round_number, true)
	_supplied_tick = at
	_armed_pass = _reform_pass
	# The drip's thresholds, though, do have to be put back - this host has never
	# begun a pass, having been a client until a moment ago, so without this the
	# economy would be answering questions about a pass nobody told it about.
	_economy.begin_pass(layout.separation_for_pass(_reform_pass))
	_publish_timeline()
	print("[sim] re-formed after %d ticks; pass %d rides again at %d%s" % [
		waited, _reform_pass + 1, at,
		"" if _everybody_back() else " without %s" % ", ".join(_missing_tokens())])
	_reform_at = -1
	_reform_expecting.clear()
	reform_ended.emit(at)


func _everybody_back() -> bool:
	return _missing_tokens().is_empty()


func _missing_tokens() -> Array[String]:
	var missing: Array[String] = []
	for token: String in _reform_expecting:
		if seats.seats_of_token(token).any(func(t: int) -> bool:
				return seats.peer_of(t) != SeatTable.NOBODY):
			continue
		missing.append(token)
	return missing


## Watch for a side that has been left empty, once a tick. Host only.
##
## [b]Deliberately not driven off the disconnect that caused it.[/b] A departure
## is a moment and an abandonment is a state: the chair has to still be empty
## [constant ABANDON_GRACE_TICKS] later, which is what distinguishes a team that
## has gone from one whose player is dialling back in after a migration, or from
## everybody closing their windows at the end of a session.
func _watch_for_abandonment() -> void:
	# A re-form is the one time chairs are expected to be empty: their owners are
	# being waited for by name. See _advance_reform.
	if _reform_at >= 0:
		return
	var now := NetworkTime.tick
	for lane: int in LANES:
		if _occupants(lane) > 0:
			_occupied_since[lane] = now
		elif not _occupied_since.has(lane):
			_occupied_since[lane] = now
	for lane: int in LANES:
		if now - int(_occupied_since.get(lane, now)) >= ABANDON_GRACE_TICKS:
			_award_abandoned()
			return


## A side with nobody on it loses the match. Host only.
##
## [b]The rule docs/DESIGN.md implies and the code did not have.[/b] The
## short-handed rule says a 2v2 a rider short rides 2v1, and that is right - but
## a side with [i]nobody[/i] on it is not short-handed, it is absent, and
## [method _round_decided_at] skips an empty lane rather than deciding against
## it. So a 1v1 whose only opponent quit would have ridden on for ever: nobody
## left to kill, nothing to end the round, no result and no record of the match.
##
## Awarding it is the honest outcome, and it is also what makes a migrated 1v1 a
## finished match rather than a lap of an empty arena: the survivor's save file
## gains the win it was on course for (M8). Deliberately not called while a
## re-form is pending, because a chair whose owner is still dialling in is not
## empty yet.
func _award_abandoned() -> void:
	if not NetClock.is_server or match_over():
		return
	# Nothing to award before a round is on the line, and nothing to award twice:
	# the terminal phase may be scheduled a little ahead, so the newest entry is
	# the one to ask - the same guard [method _end_round] keeps, for the same
	# reason.
	#
	# [b]And nothing between one match and the next (v0.23.1).[/b] A rematch
	# schedules its forming a few ticks ahead, so for those ticks the clock still
	# reads the last match's end while the newest entry already reads forming - and
	# the guard above, asking about only one of them, let the lone rider be handed
	# a match nobody rode. In a room that is a result, a rematch and the same again
	# for ever, a new world each time: a 1v1 whose host died (M9) or whose
	# opponent left. Both are asked now.
	var phase := flow.phase_at(NetworkTime.tick)
	var latest := flow.latest().phase
	if phase in [RoundFlow.PHASE_FORMING, RoundFlow.PHASE_MATCH_END] \
			or latest in [RoundFlow.PHASE_FORMING, RoundFlow.PHASE_MATCH_END]:
		return
	var standing := []
	for lane: int in LANES:
		if _occupants(lane) > 0:
			standing.append(lane)
	if standing.size() != 1:
		return
	var winner: int = standing[0]
	print("[sim] %s is alone in the lists; the match goes to them" % RailsPath.lane_name(winner))
	round_wins[winner] = rules.rounds_to_win
	_end_match(winner)


## Start the whole round again from the first pass. Host only - the key the
## playtest uses, and what M4's lobby will call between matches.
func restart_round() -> void:
	if not NetClock.is_server:
		return
	_form_round(round_number)
