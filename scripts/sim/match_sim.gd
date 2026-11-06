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
## [b]Lane assignment is dynamic, and has to be.[/b] Godot 4.7's ENet peer ids
## are random (M0 spike finding), so nothing may assume the host is 1 and the
## client is 2. The host owns the lane-to-peer mapping and broadcasts it whole
## and reliably whenever it changes. Broadcasting the whole mapping rather than
## a delta is deliberate: it is idempotent, a late joiner needs no catch-up
## path, and M9's migration can re-publish it as-is from a restored snapshot.

## The local peer now owns [param rider]. This is the cue for the client layer
## to attach input and a camera; it can fire well after the scene is up.
signal local_rider_assigned(rider: Rider)

## A lane changed hands, including to nobody (peer 0).
signal lane_assigned(lane: int, peer_id: int)

## Both lanes are occupied and the duel can be ridden.
signal lanes_filled()

## The charge begins on this tick, on every peer.
signal charge_scheduled(tick: int)

## The host has said what rules the match is played under.
signal rules_published(rules: MatchRules)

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

## Who has declared themselves ready, by lane. Fires on every peer whenever the
## host republishes it.
signal ready_changed(lanes: Dictionary)

## Rounds were handed to both riders at this tick.
signal rounds_chambered(tick: int, rounds: int)

## A shot has just left a rifle. Fires on the peer that pulled the trigger, at
## the moment it pulls it, with that peer's own prediction of where it went -
## which is what a muzzle flash and a tracer have to be hung off, because
## waiting for the host would put them a round trip after the trigger.
signal shot_fired(shot: Dictionary)

## The host has resolved a shot, on every peer including the shooter. The
## authoritative answer: impacts, hit markers and - from M3 - damage.
signal shot_resolved(shot: Dictionary)

const RIDER_SCENE := preload("res://scenes/rider/rider.tscn")
const LANES := [RailsPath.LANE_A, RailsPath.LANE_B]

## Peer id standing for "this lane is filled by the host's own code, not by a
## player". Negative so it can never collide with a real id - Godot 4.7 hands
## those out at random (M0 spike finding), and 0 already means unclaimed.
##
## Used by practice mode now (see [method fill_bot_lane]) and by M7's bots,
## which is the point: a bot-filled lane is a lane with an owner that happens
## not to be a person, so lane filling, the charge and the shot path all work
## without knowing the difference.
const BOT_PEER_ID := -1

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

## lane -> Rider
var riders := {}
## lane -> peer id, 0 meaning unclaimed. Authoritative on the host.
var lane_peers := {RailsPath.LANE_A: 0, RailsPath.LANE_B: 0}

var rails: RailsPath
var local_rider: Rider = null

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

## lane -> whether that rider has declared itself ready. Authoritative on the
## host, broadcast whole for the three reasons the lane mapping is.
var ready_lanes := {RailsPath.LANE_A: false, RailsPath.LANE_B: false}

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


var _synchronizers := {}  # lane -> RollbackSynchronizer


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
	_spawn_riders()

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
func begin(is_server: bool) -> void:
	if not is_server:
		_rpc_request_assignment.rpc_id(_server_peer_id())
		return
	_claim_lane(RailsPath.LANE_A, multiplayer.get_unique_id())
	# Peers that connected before this scene was up still need a lane.
	for peer_id in multiplayer.get_peers():
		if _lane_of(peer_id) < 0:
			var lane := _free_lane()
			if lane >= 0:
				_claim_lane(lane, peer_id)
	_publish_assignment()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_assignment() -> void:
	if not NetClock.is_server:
		return
	var peer_id := multiplayer.get_remote_sender_id()
	if _lane_of(peer_id) < 0:
		var lane := _free_lane()
		if lane < 0:
			push_warning("[sim] peer %d asked for a lane and there is none" % peer_id)
			return
		_claim_lane(lane, peer_id)
	_publish_assignment()


func _spawn_riders() -> void:
	for lane: int in LANES:
		var rider: Rider = RIDER_SCENE.instantiate()
		rider.name = "Rider%s" % RailsPath.lane_name(lane)
		rider.configure(lane, rails, tuning, rifle_tuning, round_tuning, flow)
		add_child(rider)
		# The rider itself stays the host's for its whole life, because it
		# carries the authoritative state. Only its input node changes hands.
		# See RiderInput for why those cannot be the same node.
		rider.set_multiplayer_authority(_server_peer_id())
		# Until the host says otherwise the host also fills in the input, which
		# is the right resting state for an unclaimed lane and for a bot-filled
		# one later (M7).
		rider.input.set_multiplayer_authority(_server_peer_id())
		rider.place_for_pass(layout.separation_for_pass(0))
		riders[lane] = rider
		_synchronizers[lane] = _attach_netfox(rider)
		# Connected on every peer, though only the host has anything to rewind.
		# A client simulates only the rider it owns, so that is all it ever
		# records, and it never asks: its view of the rider it is shooting at is
		# the latest authoritative state, sitting on the node. Gating this on
		# NetClock.is_server would be wrong anyway - riders are spawned before the
		# session exists, which is the ordering NetClock.request_host requires.
		rider.simulated.connect(_on_rider_simulated.bind(rider))


## Record a rider's pose for the tick just simulated.
##
## [b]Recorded under [code]tick + 1[/code], and that is not an off-by-one.[/b]
## netfox labels state by the tick it is the input to, not the tick that
## produced it: simulating tick N yields the state it records for N + 1, and
## [method RollbackSynchronizer.get_last_known_state] speaks the same language.
## Since a client tells the host its view time in exactly that label, the
## history has to be keyed the same way or every rewind lands one tick out - a
## third of a metre at a gallop, which at 500 m is most of a head.
func _on_rider_simulated(tick: int, rider: Rider) -> void:
	lag.record(rider.lane, tick + 1, rider)


## Godot's MultiplayerAPI always reports the server as 1, whatever ENet handed
## out for everyone else.
func _server_peer_id() -> int:
	return 1


## Predict a rider only on a peer that actually receives its input.
##
## Prediction means carrying the last known input forward when none has arrived
## for the tick yet. That is right for the host, which receives everyone's
## input and must never stall, and right for a peer's own rider, which is what
## client-side prediction is. It is actively wrong for a client's view of a
## remote rider: input is sent to the host only, so the client has none to carry
## forward, and predicting from nothing means inventing a rider that gallops
## straight and level while the real one brakes and weaves - then snapping it
## back every time authoritative state lands.
##
## The first ride check measured that as the remote rider repeatedly jumping
## about 21 m. With prediction off for those riders they are pure authoritative
## state, smoothed by the interpolator, which is what docs/DESIGN.md's data flow
## describes: predict your own rider, interpolate the others.
func _set_prediction(sync: RollbackSynchronizer, rider: Rider) -> void:
	sync.enable_prediction = NetClock.is_server or rider.input.is_multiplayer_authority()


func _attach_netfox(rider: Rider) -> RollbackSynchronizer:
	var sync := RollbackSynchronizer.new()
	sync.name = "RollbackSynchronizer"
	sync.root = rider
	# Input goes to the host only. Clients learn what a remote rider did from
	# authoritative state, which is the model in docs/DESIGN.md and saves
	# sending every rider's input to everyone.
	sync.enable_input_broadcast = false
	rider.add_child(sync)
	for property: String in Rider.STATE_PROPERTIES:
		sync.add_state(rider, property)
	for property: String in RiderInput.PROPERTIES:
		sync.add_input(rider.input, property)
	_set_prediction(sync, rider)
	sync.process_settings()

	# Interpolates the derived transform, not the rails scalars, so no frame has
	# to re-derive it after the fact.
	var interpolator := TickInterpolator.new()
	interpolator.name = "TickInterpolator"
	interpolator.root = rider
	rider.add_child(interpolator)
	for property: String in Rider.INTERPOLATED_PROPERTIES:
		interpolator.add_property(rider, property)
	interpolator.process_settings()

	return sync


# --- Lane assignment, host side ---

func _on_peer_joined(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	if _lane_of(peer_id) >= 0:
		return
	var lane := _free_lane()
	if lane < 0:
		push_warning("[sim] peer %d joined with no free lane" % peer_id)
		return
	_claim_lane(lane, peer_id)
	_publish_assignment()


func _on_peer_left(peer_id: int) -> void:
	if not NetClock.is_server:
		return
	for lane: int in LANES:
		if lane_peers[lane] == peer_id:
			_claim_lane(lane, 0)
	_publish_assignment()


func _free_lane() -> int:
	for lane: int in LANES:
		if lane_peers[lane] == 0:
			return lane
	return -1


## Whether both lanes currently have an owner.
func _is_filled() -> bool:
	for lane: int in LANES:
		if (riders[lane] as Rider).peer_id == 0:
			return false
	return true


## Lane a peer already holds, or -1.
func _lane_of(peer_id: int) -> int:
	for lane: int in LANES:
		if lane_peers[lane] == peer_id:
			return lane
	return -1


func _claim_lane(lane: int, peer_id: int) -> void:
	lane_peers[lane] = peer_id
	# Readiness belongs to whoever is sitting in the lane, so it goes when they
	# do - and a lane filled by a bot or by practice mode has nobody to press
	# anything, so it arrives ready. See [member require_ready].
	ready_lanes[lane] = peer_id == BOT_PEER_ID


func _publish_assignment() -> void:
	# Reliable: a lost assignment would leave a client riding nothing, with no
	# later message to correct it.
	_rpc_assign_lanes.rpc(lane_peers)
	_apply_assignment(lane_peers)
	# Sent on the same cadence, which is every time the arena's population
	# changes, so a late joiner is told the rules without needing a path of its
	# own. Idempotent, like the mapping: it is the whole choice, not a delta.
	_publish_rules()
	# And who is ready, for the same reason and in the same shape: a lane that
	# just changed hands has lost whatever readiness its last occupant declared,
	# and the peer that took it needs to be told what it is waiting for.
	_publish_ready()


## Tell everyone what match this is. Host only.
func _publish_rules() -> void:
	_rpc_rules.rpc(rules.to_dict())
	print("[sim] %s" % rules.describe())
	rules_published.emit(rules)


@rpc("authority", "call_remote", "reliable")
func _rpc_rules(data: Dictionary) -> void:
	rules = MatchRules.from_dict(data)
	_economy.rules = rules
	print("[sim] %s" % rules.describe())
	rules_published.emit(rules)


@rpc("authority", "call_remote", "reliable")
func _rpc_assign_lanes(mapping: Dictionary) -> void:
	_apply_assignment(mapping)


func _apply_assignment(mapping: Dictionary) -> void:
	var was_filled := _is_filled()
	var filled := true
	for lane: int in LANES:
		var peer_id := int(mapping.get(lane, 0))
		lane_peers[lane] = peer_id
		var rider: Rider = riders[lane]
		if rider.peer_id == peer_id:
			if peer_id == 0:
				filled = false
			continue

		rider.peer_id = peer_id
		# The input node changes hands; the rider does not. An unclaimed lane
		# falls back to the host, so somebody is always filling in its input.
		# A lane nobody owns, and a lane a bot owns, both fall back to the host,
		# so somebody is always filling in its input - and BOT_PEER_ID never
		# reaches the multiplayer API, which refuses a negative id.
		rider.input.set_multiplayer_authority(peer_id if peer_id > 0 else _server_peer_id())
		var sync := _synchronizers[lane] as RollbackSynchronizer
		sync.process_authority()
		# Authority just changed hands, so whether this peer should predict this
		# rider may have changed with it.
		_set_prediction(sync, rider)
		print("[sim] lane %s -> peer %d" % [RailsPath.lane_name(lane), peer_id])
		lane_assigned.emit(lane, peer_id)

		if peer_id > 0 and peer_id == multiplayer.get_unique_id():
			local_rider = rider
			local_rider_assigned.emit(rider)
		if peer_id == 0:
			filled = false

	# Only on the transition. The host republishes the whole mapping whenever
	# anything changes, which is idempotent by design, so emitting on every
	# application would fire this repeatedly at anything listening.
	if filled and not was_filled:
		lanes_filled.emit()
		# The host names the ticks and everyone obeys them, so no peer has to
		# catch up to another's progress. See RoundFlow.
		_try_start()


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
	_place_riders(0)
	for lane: int in LANES:
		(riders[lane] as Rider).clear_condition()
	if NetClock.is_server:
		_economy.begin_pass(layout.separation_for_pass(0))
		_armed_pass = 0
	print("[sim] round %d on the line" % entry.round_number)
	round_started.emit(entry.round_number)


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
	var supply: Array = rules.pass_start_supply(entry.pass_index)
	var rounds := int(supply[0])
	var replace := bool(supply[1])
	if rounds <= 0 and not replace:
		return
	for lane: int in LANES:
		(riders[lane] as Rider).rifle.chamber(entry.tick, rounds, rifle_tuning.ammo_cap, replace)
	print("[sim] pass %d: %d round(s) %s" % [
		entry.pass_index + 1, rounds, "in the chamber" if replace else "handed over"])


func _place_riders(pass_index: int) -> void:
	var separation_m := layout.separation_for_pass(pass_index)
	for lane: int in LANES:
		var rider: Rider = riders[lane]
		rider.place_for_pass(separation_m, pass_index)
		var interpolator := rider.get_node_or_null("TickInterpolator") as TickInterpolator
		if interpolator != null:
			# Otherwise the placement is interpolated and the rider slides the
			# length of the arena to its new place.
			interpolator.teleport()


func _on_after_tick_loop() -> void:
	_apply_round_boundary()
	_apply_pass_supply()
	if NetClock.is_server:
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
			(riders[RailsPath.LANE_A] as Rider).distance,
			(riders[RailsPath.LANE_A] as Rider).side,
			(riders[RailsPath.LANE_B] as Rider).distance,
			(riders[RailsPath.LANE_B] as Rider).side])


## Whether both riders have withdrawn as far as the next pass's start line.
##
## [b]What ends a pass.[/b] The riders do their own withdrawing, at a gallop, and
## the turnaround that follows has only to wheel them round - so the gap between
## passes is as short as it can be and the player is riding for nearly all of it.
## Host-side: it is a question about the pair.
func _at_next_line(pass_index: int) -> bool:
	var reach := layout.separation_for_pass(pass_index + 1) * 0.5 - layout.line_tolerance
	for lane: int in LANES:
		if _from_crossing(riders[lane] as Rider) < reach:
			return false
	return true


## How far a rider is from the crossing, in metres, whichever side it is on.
func _from_crossing(rider: Rider) -> float:
	return absf(rider.distance - rails.start_distance(0.0))


## How far the furthest rider has to be brought back to reach the next pass's
## start line, in metres. What the turnaround's length is sized from.
func _haul_for(pass_index: int) -> float:
	var line := rails.start_distance(layout.separation_for_pass(pass_index + 1))
	var furthest := 0.0
	for lane: int in LANES:
		var rider: Rider = riders[lane]
		# A rider measures from the far end once it has swapped sides, so the
		# haul is from its mirrored distance to the line.
		furthest = maxf(furthest, absf(rails.mirrored_distance(rider.distance) - line))
	return furthest


## Metres of rail left ahead of whichever rider has least.
func _lane_remaining() -> float:
	var least := INF
	for lane: int in LANES:
		var rider: Rider = riders[lane]
		least = minf(least, rider.lane_remaining())
	return least


## Hand both riders their next round when the gap falls through a threshold.
## Host only; see [AmmoEconomy].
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
	for lane: int in LANES:
		(riders[lane] as Rider).rifle.chamber(tick, rounds, rifle_tuning.ammo_cap)
	rounds_chambered.emit(tick, rounds)


## End the round. Host only; the result is broadcast with the phase.
##
## [b]The first kill decides it, and a later one in the same round changes
## nothing.[/b] Two riders can kill each other a tick apart - measured, at a
## closing pass where both had a round left - and the guard this replaced looked
## at the phase [i]in force[/i], which is still CHARGE or CROSS because the end
## is scheduled a little ahead. So both kills were credited and the score moved
## for both riders: a draw by another name, and docs/DESIGN.md's whole reason for
## the repeating 140 m pass is that no draw is reachable. Checking the newest
## [i]scheduled[/i] entry closes it.
##
## The second rider still dies - the body is on the ground and
## [method Damage.outcome] already declines to do anything to it - but the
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
		ready_lanes[lane] = lane_peers[lane] == BOT_PEER_ID
	round_number = 1
	flow.schedule(NetworkTime.tick + round_tuning.phase_lead_ticks(),
		RoundFlow.PHASE_FORMING, 0, 1)
	_publish_timeline()
	_rpc_match_reset.rpc(round_wins)
	_apply_match_reset(round_wins)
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

## Say that the player on this machine is ready to ride.
##
## Called by the client layer, which is the only part of the program that knows
## a key was pressed. On the host it is applied directly; on a client it is a
## request, because readiness is scored by lane and only the host knows which
## lane a peer holds.
func set_local_ready(ready: bool = true) -> void:
	if NetClock.is_server:
		var lane := _lane_of(multiplayer.get_unique_id()) if multiplayer.multiplayer_peer != null else RailsPath.LANE_A
		_set_ready(lane, ready)
		return
	_rpc_declare_ready.rpc_id(_server_peer_id(), ready)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_declare_ready(ready: bool) -> void:
	if not NetClock.is_server:
		return
	_set_ready(_lane_of(multiplayer.get_remote_sender_id()), ready)


func _set_ready(lane: int, ready: bool) -> void:
	if lane < 0 or bool(ready_lanes.get(lane, false)) == ready:
		return
	ready_lanes[lane] = ready
	print("[sim] lane %s is %s" % [RailsPath.lane_name(lane), "ready" if ready else "not ready"])
	_publish_ready()
	_try_start()


## Whether this lane's rider has declared itself ready.
func is_ready(lane: int) -> bool:
	return bool(ready_lanes.get(lane, false))


## Whether the local player still has to press anything before the first round.
## False once the match is under way, so a HUD prompt does not come back between
## rounds.
func awaiting_local_ready() -> bool:
	if not require_ready or local_rider == null:
		return false
	if flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING:
		return false
	return not is_ready(local_rider.lane)


func _publish_ready() -> void:
	if not NetClock.is_server:
		return
	_rpc_ready.rpc(ready_lanes)
	_apply_ready(ready_lanes)


@rpc("authority", "call_remote", "reliable")
func _rpc_ready(lanes: Dictionary) -> void:
	_apply_ready(lanes)


func _apply_ready(lanes: Dictionary) -> void:
	for lane: Variant in lanes:
		ready_lanes[int(lane)] = bool(lanes[lane])
	ready_changed.emit(ready_lanes)


## Form the first round, if there is nothing in the way. Host only.
##
## Three things have to be true: this peer is the host, the arena is between
## matches rather than mid-round, and both lanes are filled by someone who is
## ready. Called from every event that could make the last of those true, and
## harmless when it is not - which is what lets the callers stay ignorant of
## each other.
func _try_start() -> void:
	if not NetClock.is_server:
		return
	if flow.phase_at(NetworkTime.tick) != RoundFlow.PHASE_FORMING \
			or flow.latest().phase != RoundFlow.PHASE_FORMING:
		return
	if not _is_filled():
		return
	if require_ready:
		for lane: int in LANES:
			if not is_ready(lane):
				return
	_form_round(1)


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
func fire(rider: Rider) -> bool:
	if rider == null or lag == null or rider.rails == null:
		return false
	var tick := NetworkTime.tick
	if not can_fire(rider, tick):
		return false

	var line := rider.rifle.line_for(rider.heading, rider.pose(), tick,
		rider.aim_yaw, rider.aim_pitch, rider.scope_time, rider.speed, tuning,
		rider.wounds_at(tick), rider.graze_tick)
	var origin: Vector3 = line[0]
	var dir: Vector3 = line[1]

	# The shooter's own answer, against the poses on its own screen. This is
	# what the host's answer gets compared to.
	var predicted := lag.resolve_live(rider.lane, riders, origin, dir, barrier_length_at(tick))
	shots_fired += 1

	var view_tick := _view_tick_for(rider.lane, tick)
	_predicted[Vector2i(rider.lane, tick)] = {"zone": predicted.zone, "target": predicted.lane}
	_forget_stale_predictions(tick)

	var shot := _shot_info(rider.lane, tick, tick, view_tick, origin, dir, predicted)
	shot["predicted"] = true
	shot_fired.emit(shot)

	if NetClock.is_server:
		# The authoritative path charges the bolt itself, and would refuse the
		# shot as "still cycling" if this peer had already charged it here.
		_resolve_authoritatively(rider.lane, tick, view_tick,
			rider.aim_yaw, rider.aim_pitch, rider.scope_time, rider.speed, origin)
	else:
		# Charged locally so the next trigger pull is gated without waiting a
		# round trip. The host charges the same tick, so the two agree without
		# the cooldown ever being sent.
		rider.rifle.note_shot(tick)
		_rpc_fire.rpc_id(_server_peer_id(), tick, view_tick,
			rider.aim_yaw, rider.aim_pitch, rider.scope_time, rider.speed, origin)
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
	if not rider.rifle.can_fire(tick, rider.wounds_at(tick)):
		return false
	return unlimited_ammo or rider.rifle.has_round()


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
## The oldest across all targets, which in a duel is just the one. M5's 2v2 may
## want a view time per target rather than one for the shot; taking the oldest
## is the conservative reading until then, and never rewinds a target further
## than the shooter's own view justifies.
func _view_tick_for(shooter_lane: int, fire_tick: int) -> int:
	var oldest := -1
	for lane: int in LANES:
		if lane == shooter_lane:
			continue
		var target: Rider = riders.get(lane)
		if target == null or target.is_multiplayer_authority():
			continue
		var sync := _synchronizers.get(lane) as RollbackSynchronizer
		if sync == null:
			continue
		var known := sync.get_last_known_state()
		if known >= 0 and (oldest < 0 or known < oldest):
			oldest = known
	if oldest < 0:
		return fire_tick
	return mini(oldest, fire_tick)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_fire(fire_tick: int, view_tick: int, aim_yaw: float, aim_pitch: float,
		scope_time: float, claimed_speed: float, claimed_origin: Vector3) -> void:
	if not NetClock.is_server:
		return
	var lane := _lane_of(multiplayer.get_remote_sender_id())
	if lane < 0:
		# A peer with no lane has nothing to shoot with. Counted rather than
		# ignored: it would mean lane assignment and firing had got out of step.
		shot_rejections += 1
		push_warning("[sim] peer %d fired without a lane" % multiplayer.get_remote_sender_id())
		return
	_resolve_authoritatively(lane, fire_tick, view_tick, aim_yaw, aim_pitch, scope_time,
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
func _resolve_authoritatively(shooter_lane: int, fire_tick: int, view_tick: int,
		aim_yaw: float, aim_pitch: float, scope_time: float, claimed_speed: float,
		claimed_origin: Vector3) -> void:
	var rider: Rider = riders.get(shooter_lane)
	if rider == null:
		return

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
		_refuse(shooter_lane, fire_tick, "fired %d ticks ahead of the host" % (fire_tick - now))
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
		_refuse(shooter_lane, fire_tick, "arrived %d ticks late, past the %d the history holds"
			% [now - fire_tick, now - oldest])
		return

	var tick := fire_tick
	if not flow.armed_at(tick) or not rider.is_alive_at(tick):
		shot_rejections += 1
		_refuse(shooter_lane, fire_tick, "no shooting between passes")
		return
	if not rider.rifle.can_fire(tick, rider.wounds_at(tick)):
		shot_rejections += 1
		_refuse(shooter_lane, fire_tick, "bolt still cycling")
		return
	# Counted apart from a rejection: a client's count trails the host's by half
	# a round trip, so a shot taken on the tick the last round went is refused by
	# the clock rather than by the rules. See [member shots_dry].
	if not unlimited_ammo and not rider.rifle.has_round():
		shots_dry += 1
		_refuse(shooter_lane, fire_tick, "empty")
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
		_refuse(shooter_lane, fire_tick, "no history for tick %d" % tick)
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
	var slack := float(lead + 2) * (tuning.max_speed + tuning.lateral_speed) / NetworkTime.tickrate
	var host_origin: Vector3 = rider.rifle.origin_of(sample.pose(rails, shooter_lane))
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
	var speed_slack := maxf(tuning.accel, tuning.brake) * float(lead + 2) / NetworkTime.tickrate
	if absf(claimed_speed - sample.speed) <= speed_slack:
		speed = claimed_speed
	else:
		claims_refused += 1

	# Scope state is bounded one-sidedly, which is the only check here with an
	# anti-cheat edge left in it. A rifle can always have been dropped to the hip,
	# so there is no floor; but it cannot have come up faster than real time, so a
	# client claiming a snap window the host never saw it enter is caught, and the
	# catch tightens as the lead falls.
	var scope := sample.scope_time
	var scope_ceiling := sample.scope_time + float(lead) / NetworkTime.tickrate \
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
	var dir: Vector3 = rider.rifle.line_for(sample.heading, sample.pose(rails, shooter_lane), tick,
		aim.x, aim.y, scope, speed, tuning, sample.wounds, sample.graze_tick)[1]

	var resolution := lag.resolve_at(shooter_lane, tick, view_tick, origin, dir,
		barrier_length_at(tick))
	rider.rifle.note_shot(tick)

	var shot := _shot_info(shooter_lane, fire_tick, tick, resolution.rewound_to,
		origin, dir, resolution.hit)
	shot["rewind"] = resolution.rewind_ticks
	shot["clamped"] = resolution.clamped
	shot["approx"] = resolution.approximated or approximated
	# [b]The host decides what the hit did, not each peer.[/b] Whether a torso
	# round wounds or kills depends on what the target was already carrying, so
	# working it out twice is an invitation for two peers to disagree about who
	# is alive. It is computed once, here, and carried with the shot.
	shot["damage"] = _outcome_for(resolution.hit)
	_rpc_shot_resolved.rpc(shot)

	if Damage.is_lethal(int(shot["damage"])):
		_end_round(shooter_lane, tick)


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
	var target: Rider = riders.get(hit.lane)
	if target == null:
		return Damage.OUTCOME_NONE
	return Damage.outcome(hit.zone, target.wounds(), target.is_alive())


## Tell the shooter its shot did not happen. Only the shooter: nobody else has
## anything to draw, and the host's own refusals never leave the process.
func _refuse(shooter_lane: int, fire_tick: int, reason: String) -> void:
	var shot := _shot_info(shooter_lane, fire_tick, fire_tick, fire_tick,
		Vector3.ZERO, Vector3.FORWARD, Hitboxes.Hit.new())
	shot["reject"] = reason
	var peer := int(lane_peers.get(shooter_lane, 0))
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
	var lane := int(shot.get("lane", -1))
	var rider: Rider = riders.get(lane)
	if rider != null and shot.get("reject", "") == "":
		# Keyed to the fire tick, so this is the same shot the shooter already
		# charged itself for rather than a second one.
		rider.rifle.note_shot(int(shot.get("tick", 0)))
		# And the round it spent. Only here, never at the trigger: a refused
		# shot has to leave the count alone. See [method Rifle.spend].
		if not unlimited_ammo:
			rider.rifle.spend(int(shot.get("tick", 0)))

	var requested := int(shot.get("requested", 0))
	var key := Vector2i(lane, requested)
	if _predicted.has(key):
		var mine: Dictionary = _predicted[key]
		_predicted.erase(key)
		if shot.get("reject", "") != "":
			print("[shot] refused: %s" % shot["reject"])
		elif int(mine["zone"]) != int(shot.get("zone", 0)) or int(mine["target"]) != int(shot.get("target", -1)):
			if shot.get("clamped", false):
				shot_clamped_divergences += 1
			else:
				shot_divergences += 1
			print("[shot] DIVERGED at tick %d: predicted %s on lane %s, host resolved %s on lane %s%s" % [
				requested,
				Hitboxes.ZONE_NAMES.get(int(mine["zone"]), "?"),
				RailsPath.lane_name(int(mine["target"])) if int(mine["target"]) >= 0 else "-",
				Hitboxes.ZONE_NAMES.get(int(shot.get("zone", 0)), "?"),
				RailsPath.lane_name(int(shot.get("target", -1))) if int(shot.get("target", -1)) >= 0 else "-",
				" (rewind clamped)" if shot.get("clamped", false) else "",
			])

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
## is also what makes this safe to apply twice.
func _apply_damage(shot: Dictionary) -> void:
	var result := int(shot.get("damage", Damage.OUTCOME_NONE))
	if result == Damage.OUTCOME_NONE:
		return
	var target: Rider = riders.get(int(shot.get("target", -1)))
	if target == null:
		return
	var tick := int(shot.get("tick", 0))
	hits_applied += 1
	match result:
		Damage.OUTCOME_HORSE:
			target.take_horse_hit(tick)
		Damage.OUTCOME_GRAZE:
			target.take_graze(tick)
		Damage.OUTCOME_WOUND:
			target.take_wound(tick)
		Damage.OUTCOME_KILL:
			target.take_wound(tick)
			target.die(tick)
			kills_applied += 1
	print("[shot] %s on lane %s at tick %d" % [
		Damage.outcome_name(result), RailsPath.lane_name(target.lane), tick])


## One shot, in the shape that goes over the wire and out through the signals.
##
## [param requested] is the tick the shooter asked for and [param tick] is the
## tick the host used - the same number unless the rewind window clamped it.
## Both are carried because the shooter matches the answer to its prediction by
## the tick it asked for, and would otherwise fail to match exactly the shots
## most worth looking at.
func _shot_info(lane: int, requested: int, tick: int, view_tick: int,
		origin: Vector3, dir: Vector3, hit: Hitboxes.Hit) -> Dictionary:
	return {
		"lane": lane,
		"requested": requested,
		"tick": tick,
		"view": view_tick,
		"origin": origin,
		"dir": dir,
		"zone": hit.zone,
		"target": hit.lane,
		"point": hit.point if hit.is_hit() else origin + dir * rifle_tuning.max_range_m,
		"range": hit.distance if hit.is_hit() else rifle_tuning.max_range_m,
		"rewind": 0,
		"clamped": false,
		"approx": false,
		"reject": "",
		"predicted": false,
		"damage": Damage.OUTCOME_NONE,
	}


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
	var lane := _free_lane()
	if lane < 0:
		return -1
	_claim_lane(lane, BOT_PEER_ID)
	_publish_assignment()
	return lane


# --- State ---

func rider_for_lane(lane: int) -> Rider:
	return riders.get(lane)


## How long the barrier is at [param tick], and so what a shot fired then was
## resolved against. A pure function of the shared timeline, so the shooter's
## prediction and the host's resolution are built from the same arena.
func barrier_length_at(tick: int) -> float:
	return flow.barrier_length_at(tick, layout, round_tuning)


## Metres of ground between the two riders, whichever side of each other they
## are on and whichever way they are riding.
func separation() -> float:
	return rails.gap_between(
		(riders[RailsPath.LANE_A] as Rider).distance,
		(riders[RailsPath.LANE_B] as Rider).distance,
	)


## The same gap, signed along the outbound direction: what the round flow reads
## to find the crossing. See [method RailsPath.separation_between].
func signed_separation() -> float:
	return rails.separation_between(
		(riders[RailsPath.LANE_A] as Rider).distance,
		(riders[RailsPath.LANE_B] as Rider).distance,
	)


## The phase being ridden right now, for the overlay and for M4's HUD.
func phase() -> int:
	return flow.phase_at(NetworkTime.tick)


func pass_index() -> int:
	return flow.pass_at(NetworkTime.tick)


func snapshot() -> MatchState:
	var state := MatchState.capture(NetworkTime.tick, riders)
	state.round_number = round_number
	state.pass_index = pass_index()
	state.round_wins = round_wins.duplicate()
	state.timeline = flow.to_array()
	return state


func restore(state: MatchState) -> void:
	state.restore(riders)
	round_number = state.round_number
	round_wins = state.round_wins.duplicate()
	if not state.timeline.is_empty():
		flow.from_array(state.timeline)


## Start the whole round again from the first pass. Host only - the key the
## playtest uses, and what M4's lobby will call between matches.
func restart_round() -> void:
	if not NetClock.is_server:
		return
	_form_round(round_number)
