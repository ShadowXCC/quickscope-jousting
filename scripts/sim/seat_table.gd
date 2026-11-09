extends RefCounted
class_name SeatTable
## Who is in which chair: a target id to an owner, and an owner is a peer
## [i]and[/i] a slot on it.
##
## [b]This exists because of splitscreen, and it is the whole of what M6 changed
## about ownership.[/b] Until M6 a seat was keyed to a peer id and that was
## enough, because a peer was a player: [code]_seat_of(peer)[/code] returned the
## one chair a machine was sitting in, the fire RPC derived the shooter from the
## sender, and readiness was something a machine declared. Two players on one
## machine makes every one of those ambiguous - and ambiguous in the worst way,
## because the first answer is always a valid-looking one. So the owner becomes a
## pair: the peer that sends the input, and which of that peer's players it
## belongs to.
##
## [b]The slot is the local player's index, not a role.[/b] Slot 0 is the player
## who was there first; slot 1 is the one who pressed a button to join. It says
## nothing about primary or second - a pair may sit in any two free chairs
## (docs/DESIGN.md) - and it exists only so that one machine's two players can be
## told apart by every part of the program that used to be able to assume there
## was one.
##
## Kept apart from [MatchSim] so the rule can be tested without a window, a
## session or four processes. The host is the only writer; clients apply what it
## publishes.

## Nobody is in this chair. Zero rather than -1 because that is what an
## unassigned entry decodes to, and because Godot never hands out peer id 0.
const NOBODY := 0

## What stands in a chair's token when the host is filling it itself - a bot, or
## practice (M9). Angle brackets so it can never collide with a minted one.
##
## [b]Declared here rather than in [HostMigration], for the reason [constant
## LANES] is declared here.[/b] This class is where a chair's owner is written
## down and both [MatchSim] and the migration read it; a constant owned by either
## of them would make the three a parse-time cycle.
const BOT_TOKEN := "<bot>"

## The lanes and every chair in the arena, as target ids.
##
## [b]Declared here rather than taken from [MatchSim], which is deliberate.[/b]
## This class is the one place the seating rule is written and the sim is its
## caller, so depending back on the sim's constants would make the pair of them
## a parse-time cycle - and would make the rule untestable without the whole
## simulation. [MatchSim] takes its own [code]TARGETS[/code] from here instead.
const LANES := [RailsPath.LANE_A, RailsPath.LANE_B]
const TARGETS := [0, 1, 2, 3]

## target id -> peer id. [constant NOBODY] for an empty chair, and negative for
## a chair filled by the host's own code - see [constant MatchSim.BOT_PEER_ID].
var peers := {}
## target id -> slot on that peer. Meaningless where the chair is empty, and
## always 0 for a bot, which has no local players to tell apart.
var slots := {}
## target id -> what the occupant calls itself, which outlives its peer id (M9).
##
## [b]A third name for an owner, because the first two do not survive a host
## migration.[/b] A peer id is issued by the session - Godot 4.7 draws them at
## random, and a reconnection draws fresh ones - so the moment the host changes,
## every id in this table names nobody. The token is minted by the machine
## itself and presented again on the way back in, which is what lets a migrated
## host put people back on the horses they were already riding instead of
## dealing the arena out again. See [member NetClock.player_token].
##
## Empty for an empty chair and [constant BOT_TOKEN] for one the
## host is filling itself, so a bot-held chair is as recognisable after a
## handover as a person's.
var tokens := {}


func _init(targets: Array = TARGETS) -> void:
	for target: int in targets:
		peers[target] = NOBODY
		slots[target] = 0
		tokens[target] = ""


## Put [param peer] in [param target]. A seat is claimed outright, so this is
## also how a chair is emptied - with [constant NOBODY].
func claim(target: int, peer: int, slot: int = 0, token: String = "") -> void:
	if target < 0 or not peers.has(target):
		return
	peers[target] = peer
	slots[target] = slot if peer != NOBODY else 0
	tokens[target] = token if peer != NOBODY else ""


func vacate(target: int) -> void:
	claim(target, NOBODY)


## Empty the chair but keep its owner's name and slot on it (M9).
##
## [b]The difference between a chair whose occupant has gone and one whose
## occupant is on their way back.[/b] After a host migration the new host knows
## from the snapshot who was in every chair, but not yet which peer id any of
## them will arrive as - so the chairs are held: unoccupied, so a short-handed
## round rides without them, and still named, so
## [method MatchSim._reclaim_seats] can hand each one back to the person who was
## in it rather than dealing the arena out again.
##
## [method claim] cannot do this: it drops the slot and the token when the peer
## is [constant NOBODY], which is right for a chair somebody left and wrong for
## one being kept warm. A splitscreen pair is the case that proves it - both of
## its chairs carry the same token and differ only by slot, so a hold that lost
## the slot would put both players back in one chair.
func hold(target: int, slot: int, token: String) -> void:
	if target < 0 or not peers.has(target):
		return
	peers[target] = NOBODY
	slots[target] = slot
	tokens[target] = token


## Empty every chair [param peer] is sitting in, and say which they were.
##
## [b]Every chair, which is the splitscreen half of a peer leaving.[/b] Before
## M6 a disconnect vacated one seat because a peer could only hold one; a pair
## that pulled its network cable would have left its second player on the horse
## for the rest of the match, driving nothing and blocking the chair.
func vacate_peer(peer: int) -> Array[int]:
	var emptied := seats_of(peer)
	for target: int in emptied:
		vacate(target)
	return emptied


func peer_of(target: int) -> int:
	return int(peers.get(target, NOBODY))


func slot_of(target: int) -> int:
	return int(slots.get(target, 0))


func token_of(target: int) -> String:
	return String(tokens.get(target, ""))


## The chair [param token] held for [param slot], or -1. The post-migration
## equivalent of [method seat_of]: same question, asked by a name that lasted.
func seat_of_token(token: String, slot: int = 0) -> int:
	if token.is_empty():
		return -1
	for target: Variant in peers:
		if token_of(int(target)) == token and slot_of(int(target)) == slot:
			return int(target)
	return -1


## Every chair [param token] holds, in ascending target order.
func seats_of_token(token: String) -> Array[int]:
	var found: Array[int] = []
	if token.is_empty():
		return found
	for target: Variant in peers:
		if token_of(int(target)) == token:
			found.append(int(target))
	found.sort()
	return found


func is_free(target: int) -> bool:
	return peer_of(target) == NOBODY


## Every chair [param peer] holds, in ascending target order.
func seats_of(peer: int) -> Array[int]:
	var found: Array[int] = []
	if peer == NOBODY:
		return found
	for target: Variant in peers:
		if peer_of(int(target)) == peer:
			found.append(int(target))
	found.sort()
	return found


## The chair [param peer] holds for [param slot], or -1.
##
## [b]The one lookup that replaces the old [code]_seat_of(peer)[/code].[/b] Every
## caller of that had a particular player in mind and could not say so; this is
## where they say so.
func seat_of(peer: int, slot: int = 0) -> int:
	if peer == NOBODY:
		return -1
	for target: Variant in peers:
		if peer_of(int(target)) == peer and slot_of(int(target)) == slot:
			return int(target)
	return -1


## How many local players [param peer] is sitting with.
func slots_of(peer: int) -> int:
	return seats_of(peer).size()


## Whether [param peer] is the owner of [param target]. What the host asks before
## it believes a shot or a readiness claim.
func holds(peer: int, target: int) -> bool:
	return peer != NOBODY and peer_of(target) == peer


## Whether a chair is part of this match at all.
##
## A second's chair is only offered in a 2v2, which is the whole of what
## [member MatchRules.team_size] does: the nodes exist either way, and this is
## what decides whether anybody may sit in them.
static func is_offered(target: int, team_size: int) -> bool:
	return target >= 0 and Hitboxes.seat_of_target(target) < team_size


## The next free chair, primaries before seconds so a partly-filled arena is
## always balanced: two players meet as 1v1 rather than as one team of two.
func free_seat(team_size: int) -> int:
	for seat: int in Hitboxes.SEATS:
		for lane: int in LANES:
			var target := Hitboxes.target_id(lane, seat)
			if is_offered(target, team_size) and is_free(target):
				return target
	return -1


## The free chair to seat a second local player in, given where the first is
## sitting.
##
## [b]A couch pair rides together by default, and that is a decision rather than
## an accident of ordering.[/b] M6 lets a local pair take any two free chairs, so
## the plain [method free_seat] would be defensible - but it hands out primaries
## before seconds, which in a half-filled 2v2 would seat the two people on one
## sofa on [i]opposite teams[/i], one of them as the enemy's second. So a joining
## slot prefers the chair beside the player it joined, and falls back to the
## balanced order when there is no such chair.
##
## In a duel there is no chair beside anybody - a second's seat is not offered -
## so the fallback puts the second player in the other lane, which is the couch
## duel and is also the only thing a 1v1 could mean.
func free_seat_beside(target: int, team_size: int) -> int:
	if target >= 0:
		var lane := Hitboxes.lane_of_target(target)
		for seat: int in Hitboxes.SEATS:
			var beside := Hitboxes.target_id(lane, seat)
			if beside != target and is_offered(beside, team_size) and is_free(beside):
				return beside
	return free_seat(team_size)


## How many of a lane's chairs are claimed.
func occupants(lane: int) -> int:
	var count := 0
	for seat: int in Hitboxes.SEATS:
		if not is_free(Hitboxes.target_id(lane, seat)):
			count += 1
	return count


## The lanes [param peer] has somebody on, ascending. A pair in a couch duel is
## on both.
func lanes_of(peer: int) -> Array[int]:
	var found: Array[int] = []
	for target: int in seats_of(peer):
		var lane := Hitboxes.lane_of_target(target)
		if not found.has(lane):
			found.append(lane)
	found.sort()
	return found


## Both halves, for the wire. Published whole rather than as deltas, for the
## three reasons [method MatchSim._publish_assignment] gives.
func to_dicts() -> Array[Dictionary]:
	return [peers.duplicate(), slots.duplicate(), tokens.duplicate()]


func apply(p_peers: Dictionary, p_slots: Dictionary, p_tokens: Dictionary = {}) -> void:
	for target: Variant in peers:
		peers[target] = int(p_peers.get(target, NOBODY))
		slots[target] = int(p_slots.get(target, 0))
		# Nothing off the wire is trusted: anything that is not a string reads as
		# no token, which is an unnamed chair rather than a crash. The same rule
		# M8's loadouts arrive under.
		var token: Variant = p_tokens.get(target, "")
		tokens[target] = token if token is String else ""


## What [MatchState] records about every chair: who, and which of their players.
## See [method MatchState.capture].
func to_owners() -> Dictionary:
	var owners := {}
	for target: Variant in peers:
		owners[int(target)] = {
			"token": token_of(int(target)), "slot": slot_of(int(target)),
		}
	return owners


func describe() -> String:
	var parts := PackedStringArray()
	for target: Variant in peers:
		var peer := peer_of(int(target))
		if peer == NOBODY:
			# A chair held open for somebody on their way back is worth printing
			# even though nobody is in it; an ordinary empty one is not. See
			# [method hold].
			if not token_of(int(target)).is_empty():
				parts.append("%s %s: held for %s/%d" % [
					RailsPath.lane_name(Hitboxes.lane_of_target(int(target))),
					Hitboxes.seat_name(Hitboxes.seat_of_target(int(target))),
					token_of(int(target)), slot_of(int(target))])
			continue
		parts.append("%s %s: peer %d/%d%s" % [
			RailsPath.lane_name(Hitboxes.lane_of_target(int(target))),
			Hitboxes.seat_name(Hitboxes.seat_of_target(int(target))),
			peer, slot_of(int(target)),
			" %s" % token_of(int(target)) if not token_of(int(target)).is_empty() else ""])
	return "empty" if parts.is_empty() else ", ".join(parts)
