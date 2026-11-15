extends Node
class_name StatsTracker
## Watches a match and writes down what this machine's players did in it.
##
## [b]Every peer records only its own players, from the host's authoritative
## answer.[/b] [signal MatchSim.shot_resolved] fires on every peer with the
## outcome the host decided, so a kill is the same event everywhere - and this
## counts it only when the shooter or the victim is a chair this machine is
## sitting in. That is what keeps two peers from both recording the same kill,
## without a single stat ever crossing the wire.
##
## [b]Nothing here is authoritative and nothing here is in [code]sim/[/code].[/b]
## It is a listener. A stat going uncounted is a cosmetic loss; it cannot change
## who got shot, which is why it is allowed to be this simple.
##
## [b]Committed at every round boundary, not only at the end.[/b] A match
## somebody walks out of halfway should still have counted the rounds it
## finished, so the ledger is folded into the save and flushed when a round ends
## as well as when the match does.
##
## [b]Which bucket a match counts in is latched, not asked per event.[/b] See
## [StatSheet]: a match with a bot in any chair is practice. Bots fill empty
## chairs before the first round forms, so the question is settled by then - but
## it is also sticky, because a bot taking over a seat somebody left mid-match
## makes the rest of that match practice too, and a match cannot be half of each.

## What this match has accrued so far, per local slot, not yet in the save.
var ledgers: Array[StatSheet] = []

var _sim: MatchSim
var _store: ProgressionStore
## Shots already counted, as (shooter, requested) - the same key the shot path
## uses for a prediction. A resolution is only supposed to arrive once; this
## makes "only supposed to" into "only does", for the price of a dictionary that
## is cleared every round.
var _counted := {}
var _saw_bot := false
var _split := StatSheet.DUEL
## Each local slot's record as this match started (M16): a copy, so what the match earned can be
## told once it is over without loading anything while it starts. See [method newly_earned].
var _before: Array[StatSheet] = []


## [param sim] is watched, [param store] is written. Both are required: a
## tracker with no store has nothing to do.
func configure(sim: MatchSim, store: ProgressionStore) -> void:
	_sim = sim
	_store = store
	_reset_ledgers()
	_snapshot()

	sim.shot_resolved.connect(_on_shot_resolved)
	sim.round_started.connect(_on_round_started)
	sim.round_ended.connect(_on_round_ended)
	sim.match_ended.connect(_on_match_ended)
	sim.match_reset.connect(_on_match_reset)
	sim.rules_published.connect(_on_rules_published)
	sim.seat_assigned.connect(_on_seat_assigned)
	_on_rules_published(sim.rules)
	_note_bots()


## Which bucket this match is counting into.
func bucket() -> StringName:
	return StatSheet.PRACTICE if _saw_bot else StatSheet.PEOPLE


func split() -> StringName:
	return _split


## The ledger for one local slot, for a harness or a HUD to read mid-match.
func ledger(slot: int) -> StatSheet:
	if slot < 0 or slot >= ledgers.size():
		return StatSheet.new()
	return ledgers[slot]


func _reset_ledgers() -> void:
	ledgers.clear()
	for _slot in range(ProgressionStore.SLOTS):
		ledgers.append(StatSheet.new())


func _on_rules_published(rules: MatchRules) -> void:
	if rules == null:
		return
	_split = StatSheet.split_for(rules.team_size)
	# The standing dummies are a practice fixture (M7), so a match with the
	# range out is practice whoever is in the chairs.
	if rules.practice_range:
		_saw_bot = true


func _on_seat_assigned(_target: int, peer_id: int) -> void:
	if peer_id == MatchSim.BOT_PEER_ID:
		_saw_bot = true


func _on_round_started(_number: int) -> void:
	_counted.clear()
	_note_bots()


## Catch a bot seated by a path that did not announce itself here - practice
## fills its lane before this node is configured, and a client learns about a
## bot chair from the published seat table rather than from a signal.
func _note_bots() -> void:
	if _sim == null:
		return
	for target: int in SeatTable.TARGETS:
		if _sim.seats.peer_of(target) == MatchSim.BOT_PEER_ID:
			_saw_bot = true
			return


## Whether a resolved shot is worth anything to anybody.
##
## [b]A refused shot and a dummy are both nothing.[/b] A refusal never happened,
## and a standing dummy gives a zone and a range and no consequence at all (M7)
## - so neither is a hit anybody should be credited with.
static func counts_for_nothing(shot: Dictionary) -> bool:
	if shot.get("reject", "") != "":
		return true
	if int(shot.get("dummy", -1)) >= 0:
		return true
	return int(shot.get("damage", Damage.OUTCOME_NONE)) == Damage.OUTCOME_NONE


## Which counters the shooter earns from [param shot], given where the snap
## window starts.
##
## [b]Static and pure, so it can be tested without a session.[/b] This is the
## whole of what a stat means, and some of it is unreachable from a real match
## in a harness: a no-scope kill needs a round from the hip to land, and the hip
## cone is 6 degrees, which at the ranges this game is played at is 40 metres of
## scatter. Shooting at a bot until one connects would be a test measuring a
## seed. So the classification is a function and the arithmetic is tested here;
## the net check proves the path from this to the file.
static func shooter_credits(shot: Dictionary, snap_start_seconds: float) -> Array[StringName]:
	var credits: Array[StringName] = []
	if counts_for_nothing(shot):
		return credits
	match int(shot.get("damage", Damage.OUTCOME_NONE)):
		Damage.OUTCOME_HORSE:
			credits.append(StatSheet.HORSE_HITS)
		Damage.OUTCOME_SHIELD:
			credits.append(StatSheet.SHIELDS_BROKEN)
		Damage.OUTCOME_KILL:
			credits.append(StatSheet.KILLS)
			if int(shot.get("zone", Hitboxes.ZONE_NONE)) == Hitboxes.ZONE_HEAD:
				credits.append(StatSheet.HEADSHOTS)
			# [b]Before the snap window opens, not merely outside it.[/b] This
			# game's whole accuracy curve is the window at 180-280 ms (see
			# [RifleTuning]), so there are three ways to shoot: at the hip with
			# the full cone, inside the window, or past it into the sway. A kill
			# from the hip is the trick shot worth counting; one taken after the
			# window closed is a patient shot, not a no-scope.
			if float(shot.get("scope", 0.0)) < snap_start_seconds:
				credits.append(StatSheet.NOSCOPES)
	return credits


## One resolved shot, as the host decided it.
func _on_shot_resolved(shot: Dictionary) -> void:
	if _store == null or counts_for_nothing(shot):
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	var shooter := int(shot.get("shooter", -1))
	var key := Vector2i(shooter, int(shot.get("requested", 0)))
	if _counted.has(key):
		return
	_counted[key] = true

	var shooter_slot := _slot_of(shooter)
	if shooter_slot >= 0:
		for credit: StringName in shooter_credits(shot, _snap_start()):
			_add(shooter_slot, credit)

	# The victim's own machine records the death, which is the same chair from
	# the other side. A rider shot by their own team-mate still died, so this is
	# deliberately not conditional on the shooter.
	if outcome == Damage.OUTCOME_KILL:
		var victim_slot := _slot_of(_victim_of(shot))
		if victim_slot >= 0:
			_add(victim_slot, StatSheet.DEATHS)


## Where the snap window opens, in seconds, from the rifle this match is played
## with. Zero if there is no tuning, which makes every shot a scoped one rather
## than every shot a no-scope - the conservative way round for a counter.
func _snap_start() -> float:
	if _sim == null or _sim.rifle_tuning == null:
		return 0.0
	return _sim.rifle_tuning.snap_start_seconds()


## The chair a shot landed in, as a target id, or -1 if it hit no seat.
func _victim_of(shot: Dictionary) -> int:
	var lane := int(shot.get("target", -1))
	var seat := int(shot.get("seat", -1))
	if lane < 0 or seat < 0:
		return -1
	return Hitboxes.target_id(lane, seat)


## Which of this machine's players is sitting in [param target], or -1.
func _slot_of(target: int) -> int:
	if _sim == null or target < 0:
		return -1
	for slot in range(_sim.local_riders.size()):
		var rider: Rider = _sim.local_riders[slot]
		if rider != null and rider.target_id() == target:
			return slot
	return -1


func _add(slot: int, key: StringName, amount: int = 1) -> void:
	if slot < 0 or slot >= ledgers.size():
		return
	ledgers[slot].add(bucket(), _split, key, amount)


func _on_round_ended(winner_lane: int, _wins: Dictionary) -> void:
	# A pair both sitting on the winning horse each won the round, which is why
	# this is per local rider rather than per machine.
	if winner_lane >= 0:
		for slot in range(_sim.local_riders.size()):
			var rider: Rider = _sim.local_riders[slot]
			if rider != null and rider.lane == winner_lane:
				_add(slot, StatSheet.ROUNDS_WON)
	_save()


func _on_match_ended(winner_lane: int, _wins: Dictionary) -> void:
	for slot in range(_sim.local_riders.size()):
		var rider: Rider = _sim.local_riders[slot]
		if rider == null:
			continue
		_add(slot, StatSheet.MATCHES_PLAYED)
		if rider.lane == winner_lane:
			_add(slot, StatSheet.MATCHES_WON)
		_note_knights(slot, rider.lane, winner_lane)
	_save()


## The record against the field (M19): every knight in a chair this match, met or ridden beside,
## and beaten or lost to. Once a match, like the matches played.
func _note_knights(slot: int, lane: int, winner_lane: int) -> void:
	if _store == null or _sim.rules == null:
		return
	for target: int in SeatTable.TARGETS:
		if _sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
			continue
		var k := _sim.rules.knight_for(target)
		if k == null:
			continue
		for field: String in knight_fields(lane, Hitboxes.lane_of_target(target), winner_lane):
			_store.note_knight(slot, k.id, field)


## What a match with a knight in lane [param theirs] adds to the record of a rider in lane
## [param mine]. Static and pure, for the unit test.
static func knight_fields(mine: int, theirs: int, winner_lane: int) -> Array[String]:
	if mine == theirs:
		return ["with"]
	if winner_lane == mine:
		return ["met", "beaten"]
	if winner_lane == theirs:
		return ["met", "lost"]
	return ["met"]


## A rematch is a new match, so the ledger starts again - but whatever the last
## one earned has already been committed and flushed, so nothing is lost.
func _on_match_reset() -> void:
	_counted.clear()
	_reset_ledgers()
	_snapshot()
	_note_bots()


func _snapshot() -> void:
	_before.clear()
	for slot in range(ProgressionStore.SLOTS):
		_before.append(StatSheet.from_dict(_store.stats(slot).to_dict()) if _store != null else StatSheet.new())


## The camos and titles local slot `slot` earned this match (M16), for the results page. Asked
## once the match is over and its ledger is in the save.
func newly_earned(slot: int) -> Array[StringName]:
	if _store == null or slot < 0 or slot >= _before.size():
		return []
	return _store.earned_since(slot, _before[slot])


## Fold the ledger into the save and write it.
##
## [b]Then clear it, so a second save cannot count the same round twice.[/b]
## [method ProgressionStore.commit] adds, it does not replace, which makes
## double-committing the obvious way to double every number in the file.
func _save() -> void:
	if _store == null:
		return
	for slot in range(ledgers.size()):
		_store.commit(slot, ledgers[slot])
	_reset_ledgers()
	var err := _store.flush()
	if err != OK:
		# Said out loud rather than swallowed: "stats persisting" is M8's
		# done-when, and a save that quietly failed is the one way to fail it
		# without anybody noticing.
		print("[progression] save failed: error %d" % err)
