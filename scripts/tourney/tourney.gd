extends RefCounted
class_name Tourney
## One tourney (M20, docs/DESIGN.md "The tourney"): a single-elimination draw of 4 to 32 against
## the field, the bracket as it stands, the rolls, the day, and each person's road through it.
##
## [b]Plain data with no nodes[/b] (decided at planning), so a test can draw a thousand of these in
## a second, the save is [method to_dict], and a multiplayer host can later publish one whole.
## [TourneyDirector] is what rides it.
##
## [b]Each purpose has its own seeded generator[/b] ([method rng_for]): the draw, the venue, the
## season, each match's sky, each bot match's roll. A generator is made fresh from the seed and a
## name every time it is asked for, so nothing depends on the order things were asked in - a code
## gives the same draw in two processes, and a resumed tourney rolls the same round it would have.
##
## [b]Starting from the bottom is a ramp, with mixing[/b] (decided at planning). The bracket is
## seen from the first person's slot: the entrants they would meet in round [i]d[/i] fill the
## subtree at distance [i]d[/i], and each knight's tier is drawn from a spread centred on a point
## that climbs the grade's band from its foot (round 1) to its head (the final's other half). About
## one knight in six steps a tier outside the band, on the side its subtree leans to (decided at
## Start M20, "Lively"). The bots' own matches are rolled on [TourneyOdds].
##
## [b]The bracket's shape:[/b] the leaves are [member slots]; match [i]m[/i] of round [i]r[/i] is
## between the winners of round [i]r-1[/i]'s matches [i]2m[/i] and [i]2m+1[/i] (round 0: slots
## [i]2m[/i] and [i]2m+1[/i]). A match is keyed "r:m"; the third-place match is "third".

const VERSION := 1
## How far a knight's tier strays from its subtree's point on the ramp, in tiers.
const SPREAD := 0.8
## How often a knight steps one tier outside the grade's band (Lively: about one in six).
const OUTSIDE := 1.0 / 6.0
const THIRD := "third"
## The round names, from the final back (docs/UI_FLOW.md §4.11).
const ROUND_KEYS := ["final", "sf", "qf", "r16", "r32"]

var config := TourneyConfig.new()
## 24 bits: what the code carries.
var seed := 0
var code := ""
var venue := ""
## Each: {"kind": "person"|"knight", "player": 0|1 (a person), "knights": [ids] (a knight entrant's
## one or two; a person's partner), "second": "couch" when the second player rides as the person's
## second, "rank", "style"}. A 2v2 Grand Tourney's (M28) person entrant is a team: "mate" {player,
## account, name} for a second person, "guest" for a couch pair's second, "seat": "second" when its
## person rides second behind a knight, and "left" [{player, account, name, placing}] for teammates a
## knight replaced.
var entrants: Array[Dictionary] = []
## Entrant index at each leaf.
var slots: Array[int] = []
## Match key -> {"sides": [a, b], "winner": entrant, "score": [a's, b's], "rolled", "upset",
## "yield"}.
var results := {}
## Player (0 or 1) -> the matches they rode, in order: {"key", "opponent", "score" [mine,
## theirs], "won", "world", "kills", "headshots", "noscopes", "yield"}.
var road := {}
## Whether the tourney was given up from the tile (NEW DRAW), which counts as a yield.
var abandoned := false
## Whether the record has counted it as entered: once, the first time the draw is revealed.
var entered := false
## The players whose finish is in the record already, so a resumed tourney never counts one twice.
var noted: Array[int] = []
## The profile each player rides as, by id, as the draw was made: a match puts its riders in the
## local seats in its own order ([method lineup_for]), and this is what puts them back.
var profiles: Array[String] = []


# --- Drawing one ---

## A fresh tourney for [param p_config], drawn from [param p_seed].
static func draw(p_config: TourneyConfig, p_seed: int) -> Tourney:
	var t := Tourney.new()
	t.config = p_config.copy()
	t.config.settle()
	t.seed = p_seed & (TourneyCode.SEED_RANGE - 1)
	t.code = TourneyCode.encode(t.config, t.seed)
	t._draw()
	t.venue = Venue.name_for(t)
	return t


## The same tourney a code describes, or null for a code that does not read.
static func from_code(p_code: String) -> Tourney:
	var read := TourneyCode.decode(p_code)
	if read.is_empty():
		return null
	return draw(read[0] as TourneyConfig, int(read[1]))


## A seed for a new draw: any 24 bits.
static func fresh_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi() & (TourneyCode.SEED_RANGE - 1)


## A generator for one purpose: the same seed and name always give the same numbers.
func rng_for(purpose: String, key: String = "") -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	var bytes := ("%d|%s|%s" % [seed, purpose, key]).sha256_buffer()
	rng.seed = bytes.decode_s64(0)
	rng.state = bytes.decode_s64(8)
	return rng


func _draw() -> void:
	var rng := rng_for("draw")
	var used := {}
	entrants.clear()
	# The people first: they take their slots before anything is placed around them.
	var people := config.person_entrants()
	for player in people:
		var e := {"kind": "person", "player": player, "knights": [], "rank": TourneyOdds.PERSON_RANK,
			"style": -1}
		if config.is_teams():
			if player == 0 and config.partner == TourneyConfig.PARTNER_COUCH:
				e["second"] = "couch"
			else:
				var partner := _partner(rng, used)
				if partner != "":
					e.knights = [partner]
		entrants.append(e)
	var n := config.size
	var rounds := config.round_count()
	slots.clear()
	slots.resize(n)
	slots.fill(-1)
	var home := rng.randi_range(0, n - 1)
	slots[home] = 0
	if people > 1:
		var other := rng.randi_range(0, n - 2)
		slots[other if other < home else other + 1] = 1
	# The free leaves, nearest the first person's first, each distance's leaves in a shuffled order.
	var free: Array[int] = []
	for s in n:
		if slots[s] < 0:
			free.append(s)
	_shuffle(free, rng)
	free.sort_custom(func(a: int, b: int) -> bool: return distance(a, home) < distance(b, home))
	var band := config.band()
	for s: int in free:
		var d := distance(s, home)
		var rank := _rank_at(d, rounds, int(band[0]), int(band[1]), rng)
		var first := _take(rank, rng, used)
		if first == null:
			push_error("[tourney] the roster ran out of knights")
			return
		var team := [first.id]
		if config.is_teams():
			# A bot team is two knights of one tier (decided at Start M20), so the pair has one rank.
			var second := _take(BotDifficulty.rank_of(first.tier), rng, used)
			if second != null:
				team.append(second.id)
		entrants.append({"kind": "knight", "knights": team, "rank": BotDifficulty.rank_of(first.tier),
			"style": int(first.style)})
		slots[s] = entrants.size() - 1


# --- The Grand Tourney (M27, docs/DESIGN.md "Online play") ---

## A Grand Tourney: [param people] are {account, name}, in the order the service listed them, and
## each becomes person entrant and player [i]i[/i]. The draw seeds them apart (decided at planning:
## "into different quarters, so they meet as late as possible"), and the knights' ramp climbs from
## whichever person is nearest.
static func draw_grand(p_config: TourneyConfig, p_seed: int, people: Array) -> Tourney:
	var t := Tourney.new()
	t.config = p_config.copy()
	t.config.online = clampi(people.size(), 1, TourneyConfig.GRAND_SIZE * clampi(t.config.teams, 1, 2))
	t.config.settle()
	t.seed = p_seed & (TourneyCode.SEED_RANGE - 1)
	t.code = TourneyCode.encode(t.config, t.seed)
	t._draw_grand(people)
	t.venue = Venue.name_for(t)
	return t


func _draw_grand(people: Array) -> void:
	# A generator of its own, so a single-player draw never moves because this one exists.
	var rng := rng_for("grand")
	var used := {}
	entrants.clear()
	if config.is_teams():
		_grand_teams(people, rng, used)
	else:
		for i in mini(people.size(), config.size):
			var p: Dictionary = people[i] if people[i] is Dictionary else {}
			entrants.append({"kind": "person", "player": i, "account": str(p.get("account", "")),
				"name": Room.clean_name(str(p.get("name", "Rider %d" % (i + 1)))), "knights": [],
				"rank": TourneyOdds.PERSON_RANK, "style": -1})
	var count := entrants.size()
	var n := config.size
	var rounds := config.round_count()
	slots.clear()
	slots.resize(n)
	slots.fill(-1)
	var leaves: Array[int] = []
	for s in n:
		leaves.append(s)
	var order: Array[int] = []
	for i in count:
		order.append(i)
	_shuffle(order, rng)
	var homes := spread(leaves, count, rng)
	for i in homes.size():
		slots[homes[i]] = order[i]
	var free: Array[int] = []
	for s in n:
		if slots[s] < 0:
			free.append(s)
	_shuffle(free, rng)
	free.sort_custom(func(a: int, b: int) -> bool: return nearest(a, homes) < nearest(b, homes))
	var band := config.band()
	for s: int in free:
		var rank := _rank_at(nearest(s, homes), rounds, int(band[0]), int(band[1]), rng)
		var k := _take(rank, rng, used)
		if k == null:
			push_error("[tourney] the roster ran out of knights")
			return
		var team := [k.id]
		# A 2v2's knight entrant is a pair of one tier (M28), as single player's are (M20).
		if config.is_teams():
			var second := _take(BotDifficulty.rank_of(k.tier), rng, used)
			if second != null:
				team.append(second.id)
		entrants.append({"kind": "knight", "knights": team, "rank": BotDifficulty.rank_of(k.tier),
			"style": int(k.style)})
		slots[s] = entrants.size() - 1


## A 2v2 Grand Tourney's teams (M28, settled at Start M28), in the service's order: each person names
## their team and seat. Two people are a team; a couch pair is one account and its guest; a lone solo
## gets a knight in the seat they did not take, of the grade's band.
func _grand_teams(people: Array, rng: RandomNumberGenerator, used: Dictionary) -> void:
	var teams := {}
	var order: Array[int] = []
	for i in people.size():
		var p: Dictionary = people[i] if people[i] is Dictionary else {}
		var t := int(p.get("team", i)) if p.get("team") is int or p.get("team") is float else i
		if not teams.has(t):
			if order.size() >= config.size:
				continue
			teams[t] = {}
			order.append(t)
		var seat := "second" if p.get("seat") is String and str(p.seat) == "second" else "primary"
		if (teams[t] as Dictionary).has(seat):
			continue
		teams[t][seat] = i
		# Only a name: the service sends null for everyone but a couch pair, and str(null) is "<null>".
		var guest: Variant = p.get("guest", null)
		if guest is String and (guest as String) != "":
			teams[t]["guest"] = Room.clean_name(guest as String)
	for t: int in order:
		var team: Dictionary = teams[t]
		var main := int(team.get("primary", team.get("second", -1)))
		var p: Dictionary = people[main] if people[main] is Dictionary else {}
		var e := {"kind": "person", "player": main, "account": str(p.get("account", "")),
			"name": Room.clean_name(str(p.get("name", "Rider %d" % (main + 1)))), "knights": [],
			"rank": TourneyOdds.PERSON_RANK, "style": -1}
		if team.has("primary") and team.has("second"):
			var q := int(team.second)
			var pq: Dictionary = people[q] if people[q] is Dictionary else {}
			e["mate"] = {"player": q, "account": str(pq.get("account", "")),
				"name": Room.clean_name(str(pq.get("name", "Rider %d" % (q + 1))))}
		elif team.has("guest"):
			e["second"] = "couch"
			e["guest"] = str(team.guest)
		else:
			if not team.has("primary"):
				e["seat"] = "second"
			var band := config.band()
			var k := _take(rng.randi_range(int(band[0]), int(band[1])), rng, used)
			if k != null:
				e.knights = [k.id]
		entrants.append(e)


## Leaves for [param count] people among [param leaves] (a whole subtree, in bracket order), as far
## apart as the bracket allows: half on each side, the odd one to a side picked at random, all the way
## down. Two people share a quarter only when there are more people than quarters.
static func spread(leaves: Array[int], count: int, rng: RandomNumberGenerator) -> Array[int]:
	var out: Array[int] = []
	count = mini(count, leaves.size())
	if count <= 0:
		return out
	if leaves.size() == 1:
		out.append(leaves[0])
		return out
	@warning_ignore("integer_division")
	var half := leaves.size() / 2
	var left: Array[int] = []
	var right: Array[int] = []
	for i in leaves.size():
		if i < half:
			left.append(leaves[i])
		else:
			right.append(leaves[i])
	@warning_ignore("integer_division")
	var small := count / 2
	var big := count - small
	if rng.randi_range(0, 1) == 0:
		out.append_array(spread(left, big, rng))
		out.append_array(spread(right, small, rng))
	else:
		out.append_array(spread(left, small, rng))
		out.append_array(spread(right, big, rng))
	return out


## The round leaf [param s] would meet the nearest of [param homes] in.
static func nearest(s: int, homes: Array[int]) -> int:
	var best := 1 << 20
	for h in homes:
		if h != s:
			best = mini(best, distance(s, h))
	return best


## The fewest rounds two of [param count] people may meet after, in a bracket of [param size]: the
## final for two, a semi-final for up to four in an 8, and so on. What the seeding is checked against.
static func best_apart(count: int, size: int) -> int:
	var rounds := TourneyConfig.round_count_of(size)
	var d := rounds
	var room := 2
	while d > 1 and count > room:
		d -= 1
		room *= 2
	return d


## Player [param player] is gone for good (M27): a knight rides their place for the rest, rolled
## against other knights like any knight, and they keep the placing they had reached. False when there
## is nothing to stand in for: they are out with nothing left to ride, or replaced already.
func stand_in(player: int, knight_id: String, second_id := "") -> bool:
	var e := entrant_of(player)
	if e < 0 or is_finished(player):
		return false
	var k := Roster.knight(knight_id)
	if k == null:
		return false
	var entry: Dictionary = entrants[e]
	# A 2v2 team with someone left (M28, settled at Start M28): the knight rides that person's own
	# chair, and the team rides on as theirs.
	if config.is_grand() and config.is_teams() and entry.has("mate"):
		var mate: Dictionary = entry.mate
		var gone := {"player": player, "placing": reached(e)}
		if int(mate.player) == player:
			gone["account"] = str(mate.get("account", ""))
			gone["name"] = str(mate.get("name", ""))
			entry.knights = [knight_id]
		else:
			gone["account"] = str(entry.get("account", ""))
			gone["name"] = str(entry.get("name", ""))
			entry.player = int(mate.player)
			entry.account = str(mate.get("account", ""))
			entry.name = str(mate.get("name", ""))
			entry.seat = "second"
			entry.knights = [knight_id]
		entry.erase("mate")
		var left: Array = entry.get("left", [])
		left.append(gone)
		entry["left"] = left
		return true
	var team: Array = [knight_id]
	if config.is_teams():
		# A team of knights rides on: the knight partner who was there, or a second for a couch pair.
		var partner: Array = entry.get("knights", [])
		if not partner.is_empty():
			team = [knight_id, String(partner[0])] if str(entry.get("seat", "")) != "second" else [String(partner[0]), knight_id]
		elif second_id != "" and Roster.has(second_id):
			team = [knight_id, second_id]
	entrants[e] = {"kind": "knight", "knights": team, "rank": BotDifficulty.rank_of(k.tier),
		"style": int(k.style), "for": {"player": player, "account": str(entry.get("account", "")),
			"name": str(entry.get("name", "")), "placing": reached(e)}}
	if entry.has("left"):
		entrants[e]["left"] = entry.left
	return true


## The placing entrant [param e] has reached while still in: the round of the next match it rides
## ("Top 4" in a semi-final, 2 in the final, 4 in the third-place match), or where it finished.
func reached(e: int) -> int:
	for key in keys():
		if results.has(key) or not sides_of(key).has(e):
			continue
		if key == THIRD:
			return 4
		return 1 << (round_count() - round_of(key, round_count()))
	return placing(e)


## The entrant a knight rides for player [param player], or -1.
func stood_in_for(player: int) -> int:
	for i in entrants.size():
		var f: Variant = entrants[i].get("for", null)
		if f is Dictionary and int((f as Dictionary).get("player", -1)) == player:
			return i
		# A 2v2 teammate a knight replaced (M28).
		for gone: Variant in entrants[i].get("left", []):
			if gone is Dictionary and int((gone as Dictionary).get("player", -1)) == player:
				return i
	return -1


## What [method stood_in_for]'s entrant holds of player [param player]: {player, account, name,
## placing}, or empty.
func _gone_of(player: int) -> Dictionary:
	var i := stood_in_for(player)
	if i < 0:
		return {}
	var f: Variant = entrants[i].get("for", null)
	if f is Dictionary and int((f as Dictionary).get("player", -1)) == player:
		return f as Dictionary
	for gone: Variant in entrants[i].get("left", []):
		if gone is Dictionary and int((gone as Dictionary).get("player", -1)) == player:
			return gone as Dictionary
	return {}


## Where player [param player] finished, or 0 while still in. A person a knight stood in for keeps the
## placing they had reached (decided at planning).
func placing_of_player(player: int) -> int:
	var e := entrant_of(player)
	if e >= 0:
		return placing(e)
	return int(_gone_of(player).get("placing", 0))


## "Champion", "Top 4 of 8" for player [param player], as [method placing_text] says it.
func placing_text_of_player(player: int) -> String:
	var e := entrant_of(player)
	return placing_text(e) if e >= 0 else text_for_placing(placing_of_player(player))


## The player an account rides as, or was before a knight took their place; -1 for none.
func player_of(account: String) -> int:
	if account == "":
		return -1
	for entry: Dictionary in entrants:
		if str(entry.get("kind", "")) == "person" and str(entry.get("account", "")) == account:
			return int(entry.player)
		var mate: Variant = entry.get("mate", null)
		if mate is Dictionary and str((mate as Dictionary).get("account", "")) == account:
			return int((mate as Dictionary).get("player", -1))
		var f: Variant = entry.get("for", null)
		if f is Dictionary and str((f as Dictionary).get("account", "")) == account:
			return int((f as Dictionary).get("player", -1))
		for gone: Variant in entry.get("left", []):
			if gone is Dictionary and str((gone as Dictionary).get("account", "")) == account:
				return int((gone as Dictionary).get("player", -1))
	return -1


func account_of(player: int) -> String:
	var e := entrant_of(player)
	if e >= 0:
		var mate: Variant = entrants[e].get("mate", null)
		if mate is Dictionary and int((mate as Dictionary).get("player", -1)) == player:
			return str((mate as Dictionary).get("account", ""))
		return str(entrants[e].get("account", ""))
	return str(_gone_of(player).get("account", ""))


## Player [param player]'s own name (M28: in a 2v2 team, theirs rather than the team's).
func person_name(player: int) -> String:
	var e := entrant_of(player)
	if e >= 0:
		var mate: Variant = entrants[e].get("mate", null)
		if mate is Dictionary and int((mate as Dictionary).get("player", -1)) == player:
			return str((mate as Dictionary).get("name", "?"))
		return str(entrants[e].get("name", "?"))
	return str(_gone_of(player).get("name", "?"))


## The tourney as a client takes it from the server (M27): whole, as it stands, never drawn again -
## every field read back to its own shape, since nothing off the wire is trusted.
static func from_wire(d: Dictionary) -> Tourney:
	var t := Tourney.new()
	var c: Variant = d.get("config", {})
	t.config = TourneyConfig.from_dict(c as Dictionary if c is Dictionary else {})
	t.seed = int(d.get("seed", 0)) & (TourneyCode.SEED_RANGE - 1)
	t.code = str(d.get("code", ""))
	t.venue = str(d.get("venue", "")).left(80)
	var wire: Variant = d.get("entrants", [])
	if wire is Array:
		for item: Variant in (wire as Array).slice(0, t.config.size):
			t.entrants.append(_entrant_off(item as Dictionary if item is Dictionary else {}))
	var leaves: Variant = d.get("slots", [])
	if leaves is Array and (leaves as Array).size() == t.config.size:
		for s: Variant in leaves:
			t.slots.append(clampi(int(s), -1, t.entrants.size() - 1))
	else:
		t.slots.resize(t.config.size)
		t.slots.fill(-1)
	_read_rest(t, d)
	return t


static func _entrant_off(d: Dictionary) -> Dictionary:
	var knights: Array = []
	var ks: Variant = d.get("knights", [])
	if ks is Array:
		for k: Variant in (ks as Array).slice(0, 2):
			if k is String and Roster.has(k as String):
				knights.append(k)
	var most := TourneyConfig.GRAND_SIZE * 2 - 1
	var left: Array = []
	var gone: Variant = d.get("left", [])
	if gone is Array:
		for g: Variant in (gone as Array).slice(0, 2):
			if g is Dictionary:
				left.append(_person_off(g as Dictionary, most, true))
	if str(d.get("kind", "")) == "person":
		var out_p := {"kind": "person", "player": clampi(int(d.get("player", 0)), 0, most),
			"account": str(d.get("account", "")).left(24), "name": Room.clean_name(str(d.get("name", ""))),
			"knights": knights, "rank": TourneyOdds.PERSON_RANK, "style": -1}
		# A 2v2 team's (M28).
		if d.get("mate") is Dictionary:
			out_p["mate"] = _person_off(d.mate as Dictionary, most, false)
		if str(d.get("second", "")) == "couch":
			out_p["second"] = "couch"
			out_p["guest"] = Room.clean_name(str(d.get("guest", "")))
		if str(d.get("seat", "")) == "second":
			out_p["seat"] = "second"
		if not left.is_empty():
			out_p["left"] = left
		return out_p
	var out := {"kind": "knight", "knights": knights,
		"rank": clampi(int(d.get("rank", 0)), 0, BotDifficulty.ORDER.size() - 1),
		"style": int(d.get("style", 0))}
	var f: Variant = d.get("for", null)
	if f is Dictionary:
		out["for"] = _person_off(f as Dictionary, most, true)
	if not left.is_empty():
		out["left"] = left
	return out


## A person named off the wire: {player, account, name}, and their placing for one who left.
static func _person_off(d: Dictionary, most: int, placed: bool) -> Dictionary:
	var out := {"player": clampi(int(d.get("player", 0)), 0, most), "account": str(d.get("account", "")).left(24),
		"name": Room.clean_name(str(d.get("name", "")))}
	if placed:
		out["placing"] = clampi(int(d.get("placing", 0)), 0, 32)
	return out


## The round in which leaves [param a] and [param b] would meet: 1 for neighbours.
static func distance(a: int, b: int) -> int:
	var x := a ^ b
	var d := 0
	while x > 0:
		x >>= 1
		d += 1
	return d


## A tier for a knight in the subtree at distance [param d]: a spread around a point climbing the
## band from its foot to its head, now and then one step outside it.
static func _rank_at(d: int, rounds: int, lo: int, hi: int, rng: RandomNumberGenerator) -> int:
	var t := float(d - 1) / float(maxi(1, rounds - 1))
	var centre := lerpf(float(lo), float(hi), t)
	var rank := clampi(roundi(centre + rng.randfn(0.0, SPREAD)), lo, hi)
	if rng.randf() < OUTSIDE:
		var below := lo > 0
		var above := hi < BotDifficulty.ORDER.size() - 1
		if below and (not above or t < 0.5):
			rank = lo - 1
		elif above:
			rank = hi + 1
	return rank


## A knight of rank [param rank] nobody in the draw has yet, or of the nearest rank that has one.
static func _take(rank: int, rng: RandomNumberGenerator, used: Dictionary) -> Knight:
	for step in BotDifficulty.ORDER.size() * 2:
		@warning_ignore("integer_division")
		var r := rank + (step + 1) / 2 * (1 if step % 2 == 1 else -1)
		if r < 0 or r >= BotDifficulty.ORDER.size():
			continue
		var pool := Roster.matching(BotDifficulty.ORDER[r]).filter(
			func(k: Knight) -> bool: return not used.has(k.id))
		if pool.is_empty():
			continue
		var k: Knight = pool[rng.randi_range(0, pool.size() - 1)]
		used[k.id] = true
		return k
	return null


## The partner row: a chosen knight, a tier, or a tier rolled from the band.
func _partner(rng: RandomNumberGenerator, used: Dictionary) -> String:
	var key := config.partner
	if Roster.has(key) and not used.has(key):
		used[key] = true
		return key
	var rank := BotDifficulty.DUEL_KEYS.find(key)
	if rank < 0:
		var band := config.band()
		rank = rng.randi_range(int(band[0]), int(band[1]))
	var k := _take(rank, rng, used)
	return k.id if k != null else ""


static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = list[i]
		list[i] = list[j]
		list[j] = tmp


# --- The bracket ---

func round_count() -> int:
	return config.round_count()


static func key_of(round_index: int, match_index: int) -> String:
	return "%d:%d" % [round_index, match_index]


## The round a key is in; the third-place match is in the final's round.
static func round_of(key: String, rounds: int) -> int:
	if key == THIRD:
		return rounds - 1
	return key.get_slice(":", 0).to_int()


static func match_of(key: String) -> int:
	return key.get_slice(":", 1).to_int() if key != THIRD else 0


## "Semi-final", "Round of 16", "Third place".
func round_name(key: String) -> String:
	return Lines.line("tourney_rounds", round_key(key), round_key(key).capitalize())


## "sf", "final", "third": what the herald and the pages call a match's round.
func round_key(key: String) -> String:
	if key == THIRD:
		return THIRD
	var from_end := round_count() - 1 - round_of(key, round_count())
	return ROUND_KEYS[clampi(from_end, 0, ROUND_KEYS.size() - 1)]


## How many matches round [param r] has.
func matches_in(r: int) -> int:
	return config.size >> (r + 1)


## Every match key in bracket order, with the third-place match before the final.
func keys() -> PackedStringArray:
	var out := PackedStringArray()
	for r in round_count():
		if r == round_count() - 1 and config.third_place and round_count() >= 2:
			out.append(THIRD)
		for m in matches_in(r):
			out.append(key_of(r, m))
	return out


## The two entrants of match [param key], -1 for a side not yet known.
func sides_of(key: String) -> Array[int]:
	if key == THIRD:
		var semi := round_count() - 2
		return [loser_of(key_of(semi, 0)), loser_of(key_of(semi, 1))]
	var r := round_of(key, round_count())
	var m := match_of(key)
	if r == 0:
		return [slots[2 * m], slots[2 * m + 1]]
	return [winner_of(key_of(r - 1, 2 * m)), winner_of(key_of(r - 1, 2 * m + 1))]


func winner_of(key: String) -> int:
	var r: Variant = results.get(key, null)
	return int((r as Dictionary).winner) if r is Dictionary else -1


func loser_of(key: String) -> int:
	var r: Variant = results.get(key, null)
	if not (r is Dictionary):
		return -1
	var sides: Array = (r as Dictionary).sides
	return int(sides[1]) if int(sides[0]) == int((r as Dictionary).winner) else int(sides[0])


func is_person(entrant: int) -> bool:
	return entrant >= 0 and entrant < entrants.size() and String(entrants[entrant].kind) == "person"


## The entrant player [param player] rides as, or -1.
func entrant_of(player: int) -> int:
	for i in entrants.size():
		if not is_person(i):
			continue
		if int(entrants[i].player) == player:
			return i
		# A 2v2 team's second person (M28).
		var mate: Variant = entrants[i].get("mate", null)
		if mate is Dictionary and int((mate as Dictionary).get("player", -1)) == player:
			return i
	return -1


## Whether a match has a person in it, and so is ridden rather than rolled.
func is_ridden(key: String) -> bool:
	var sides := sides_of(key)
	return is_person(sides[0]) or is_person(sides[1])


## The next match a person rides, or "" when nobody has one left.
func next_ride() -> String:
	for key in keys():
		if results.has(key):
			continue
		var sides := sides_of(key)
		if sides[0] >= 0 and sides[1] >= 0 and (is_person(sides[0]) or is_person(sides[1])):
			return key
	return ""


## Whether every match has a result.
func is_done() -> bool:
	for key in keys():
		if not results.has(key):
			return false
	return true


func champion() -> int:
	return winner_of(key_of(round_count() - 1, 0))


## Whether player [param player] has been knocked out (or yielded, or given it up).
func is_out(player: int) -> bool:
	var e := entrant_of(player)
	if e < 0:
		return true
	for key: String in results:
		if key == THIRD:
			continue
		var r: Dictionary = results[key]
		if (r.sides as Array).has(e) and int(r.winner) != e:
			return true
	return false


## Record match [param key]: [param winner_side] 0 or 1, the score as [side 0's, side 1's].
func record(key: String, winner_side: int, score: Array, rolled := false, yielded := false) -> void:
	var sides := sides_of(key)
	var winner := sides[clampi(winner_side, 0, 1)]
	var loser := sides[1 - clampi(winner_side, 0, 1)]
	var w := entrants[winner] if winner >= 0 else {}
	var l := entrants[loser] if loser >= 0 else {}
	var upset := not w.is_empty() and not l.is_empty() and TourneyOdds.is_upset(
		int(w.rank), int(w.style), int(l.rank), int(l.style))
	results[key] = {"sides": [sides[0], sides[1]], "winner": winner,
		"score": [int(score[0]), int(score[1])], "rolled": rolled, "upset": upset, "yield": yielded}


## Roll every bot-only match that can be rolled, up to round [param upto] (-1 for all of them).
## Returns the keys rolled, in order.
func roll_open(upto := -1) -> PackedStringArray:
	var rolled := PackedStringArray()
	var progress := true
	while progress:
		progress = false
		for key in keys():
			if results.has(key) or is_ridden(key):
				continue
			if upto >= 0 and round_of(key, round_count()) > upto:
				continue
			var sides := sides_of(key)
			if sides[0] < 0 or sides[1] < 0:
				continue
			_roll(key)
			rolled.append(key)
			progress = true
	return rolled


## Whether player [param player]'s tourney is over: out with nothing left to ride (a lost semi still
## rides the third-place match), or champion.
func is_finished(player: int) -> bool:
	var e := entrant_of(player)
	if e < 0:
		return true
	if champion() == e:
		return true
	if not is_out(player):
		return false
	for k in keys():
		if not results.has(k) and sides_of(k).has(e):
			return false
	return true


## A person's match ended: record it, put it on their road, and roll the rest of its round.
## [param winner_side] is 0 or 1 as in [method sides_of]. [param line] carries the road's columns:
## one dictionary for every person in the match, or one per player keyed by the player.
func record_ride(key: String, winner_side: int, score: Array, line: Dictionary = {},
		yielded := false) -> PackedStringArray:
	record(key, winner_side, score, false, yielded)
	var sides := sides_of(key)
	for side in 2:
		var e := sides[side]
		if not is_person(e):
			continue
		var riders: Array[int] = [int(entrants[e].player)]
		# A 2v2 team's second person rides the same road (M28).
		if entrants[e].get("mate") is Dictionary:
			riders.append(int(entrants[e].mate.get("player", -1)))
		for player: int in riders:
			var mine := {"key": key, "opponent": sides[1 - side],
				"score": [int(score[side]), int(score[1 - side])], "won": side == winner_side,
				"yield": yielded}
			var theirs: Dictionary = line.get(player, line) if line.get(player, null) is Dictionary else line
			for k: String in ["world", "kills", "headshots", "noscopes"]:
				if theirs.has(k):
					mine[k] = theirs[k]
			var list: Array = road.get(player, [])
			list.append(mine)
			road[player] = list
	var r := round_of(key, round_count())
	var everyone_out := true
	for player in config.person_entrants():
		if not is_out(player):
			everyone_out = false
	# Once nobody is left to ride, the rest is rolled to the end, so the page can say who won it.
	if everyone_out and next_ride() == "":
		return roll_open(-1)
	var rolled := roll_open(r)
	rolled.append_array(roll_before(next_ride()))
	return rolled


## Roll every bot-only match that comes before [param key] in [method keys]' order: a third-place
## match between two knights is settled before the final is ridden, so the page can show it.
func roll_before(key: String) -> PackedStringArray:
	var rolled := PackedStringArray()
	if key == "":
		return rolled
	for k in keys():
		if k == key:
			break
		if results.has(k) or is_ridden(k):
			continue
		var sides := sides_of(k)
		if sides[0] < 0 or sides[1] < 0:
			continue
		_roll(k)
		rolled.append(k)
	return rolled


## Roll match [param key] now, whoever it was set up for (M27: a match a knight's stand-in leaves
## to two knights mid-ride is rolled, as theirs always are, rather than watched to its end).
func roll_match(key: String) -> void:
	if results.has(key):
		return
	var sides := sides_of(key)
	if sides[0] >= 0 and sides[1] >= 0:
		_roll(key)


func _roll(key: String) -> void:
	var sides := sides_of(key)
	var a := entrants[sides[0]]
	var b := entrants[sides[1]]
	var outcome := TourneyOdds.roll(int(a.rank), int(a.style), int(b.rank), int(b.style),
		config.wins_for(round_of(key, round_count()), key == THIRD), rng_for("roll", key))
	record(key, int(outcome.winner), outcome.score as Array, true)


## Player [param player] gives up the match they would ride next (YIELD), or the whole tourney from
## the tile (NEW DRAW, which counts as a yield). The opponent goes through on a walkover.
func yield_player(player: int, from_tile := false) -> void:
	if from_tile:
		abandoned = true
	var e := entrant_of(player)
	var key := next_ride()
	if key != "" and sides_of(key).has(e):
		_forfeit(key, e)
	if not from_tile:
		return
	# Nobody is coming back to this one: every person's matches are given up where they stand, and
	# the rest rolled to the end.
	var guard := 0
	while next_ride() != "" and guard < 64:
		guard += 1
		var k := next_ride()
		var sides := sides_of(k)
		_forfeit(k, sides[0] if is_person(sides[0]) else sides[1])
	roll_open(-1)


func _forfeit(key: String, e: int) -> void:
	var sides := sides_of(key)
	var mine := sides.find(e)
	var score := [0, 0]
	score[1 - mine] = config.wins_for(round_of(key, round_count()), key == THIRD)
	record_ride(key, 1 - mine, score, {}, true)


## Where entrant [param e] finished: 1 champion, 2 runner-up, 3 third, then 4, 8, 16, 32 for "top
## N". 0 while they are still in it.
func placing(e: int) -> int:
	var rounds := round_count()
	if e < 0:
		return 0
	if champion() == e:
		return 1
	if loser_of(key_of(rounds - 1, 0)) == e:
		return 2
	if config.third_place and results.has(THIRD):
		if winner_of(THIRD) == e:
			return 3
		if loser_of(THIRD) == e:
			return 4
	for r in rounds:
		for m in matches_in(r):
			if loser_of(key_of(r, m)) == e:
				return 1 << (rounds - r)
	return 0


## "Champion", "Runner-up", "Third", "Top 4 of 32".
func placing_text(e: int) -> String:
	var p := placing(e)
	return text_for_placing(p, p == 4 and config.third_place and loser_of(THIRD) == e)


## [method placing_text] for a placing already known: [param fourth] for a third-place match lost.
func text_for_placing(p: int, fourth := false) -> String:
	match p:
		0:
			return Lines.line("tourney", "still_in", "Still in it")
		1:
			return Lines.line("tourney", "placed_1", "Champion")
		2:
			return Lines.line("tourney", "placed_2", "Runner-up")
		3:
			return Lines.line("tourney", "placed_3", "Third")
	if fourth:
		return Lines.line("tourney", "placed_4", "Fourth")
	if p == config.size:
		# Out in the first round: "top 32 of 32" is everybody, so the round says it.
		return Lines.line("tourney", "placed_first", "Out in the %s") % round_name(key_of(0, 0))
	return Lines.line("tourney", "placed_top", "Top %d of %d") % [p, config.size]


## "Ser N0sc0pe", "Ser N0sc0pe & Dame Lagspike", or a person's [param people] name.
func name_of(e: int, people: Array = []) -> String:
	if e < 0 or e >= entrants.size():
		return "?"
	var entry := entrants[e]
	if is_person(e):
		var player := int(entry.player)
		# A Grand Tourney's people carry their names (M27): the ones their tickets vouched for. A 2v2
		# team of two people, or a couch pair, is both (M28).
		if str(entry.get("name", "")) != "":
			if entry.get("mate") is Dictionary:
				return Lines.line("grand", "team_line", "%s & %s") % [str(entry.name), str(entry.mate.get("name", "?"))]
			if str(entry.get("guest", "")) != "":
				return Lines.line("grand", "team_line", "%s & %s") % [str(entry.name), str(entry.guest)]
			return str(entry.name)
		return String(people[player]) if player < people.size() else "Rider %d" % (player + 1)
	var k := Roster.knight(String((entry.knights as Array)[0]))
	return k.short_name() if k != null else "?"


## The first knight of an entrant, or null for a person.
func knight_of(e: int) -> Knight:
	if e < 0 or e >= entrants.size() or is_person(e):
		return null
	return Roster.knight(String((entrants[e].knights as Array)[0]))


# --- Riding one ---

## The world match [param key] is ridden in.
func pick_for(key: String) -> WorldPick:
	return DayPlan.pick_for(self, key)


## The rules match [param key] rides under, and who sits where: chair_bots for the knights. The
## first person's entrant rides lane A; a couch duel puts the second person in lane B.
func rules_for(key: String) -> MatchRules:
	var r := round_of(key, round_count())
	var rules := MatchRules.of(config.ammo as MatchRules.AmmoMode, config.rounds,
		config.wins_for(r, key == THIRD), config.teams, "knight")
	var sides := sides_of(key)
	var home := 0 if is_person(sides[0]) and (not is_person(sides[1])
		or int(entrants[sides[0]].player) <= int(entrants[sides[1]].player)) else 1
	var lanes := {RailsPath.LANE_A: sides[home], RailsPath.LANE_B: sides[1 - home]}
	for lane: int in lanes:
		var e: int = lanes[lane]
		if e < 0:
			continue
		var ks: Array = entrants[e].knights
		if is_person(e):
			# A person's knight partner rides behind them - or in front, for a person who picked the
			# second's seat (M28).
			if config.is_teams() and not ks.is_empty():
				var seat := Hitboxes.SEAT_PRIMARY if str(entrants[e].get("seat", "")) == "second" else Hitboxes.SEAT_SECOND
				rules.chair_bots[Hitboxes.target_id(lane, seat)] = String(ks[0])
			continue
		rules.chair_bots[Hitboxes.target_id(lane, Hitboxes.SEAT_PRIMARY)] = String(ks[0])
		if config.is_teams() and ks.size() > 1:
			rules.chair_bots[Hitboxes.target_id(lane, Hitboxes.SEAT_SECOND)] = String(ks[1])
	rules.pin = pick_for(key).to_dict()
	rules.crowd = MatchRules.CROWD_FINAL if r == round_count() - 1 and key != THIRD \
		else MatchRules.CROWD_TOURNEY
	rules.call = round_key(key)
	return rules


## The local players who ride match [param key], in the order the sim seats them: [0], [1] or
## [0, 1]. A person in the match who is not in it is benched.
func lineup_for(key: String) -> Array[int]:
	var out: Array[int] = []
	var sides := sides_of(key)
	for side in 2:
		if is_person(sides[side]):
			out.append(int(entrants[sides[side]].player))
			# A 2v2 Grand team's second person (M28); a Grand couch pair's guest has no player of its own.
			if entrants[sides[side]].get("mate") is Dictionary:
				out.append(int(entrants[sides[side]].mate.get("player", -1)))
			elif str(entrants[sides[side]].get("second", "")) == "couch" and not config.is_grand():
				out.append(1)
	out.sort()
	return out


## The chair each of [method lineup_for]'s riders takes, in the same order: a person's entrant rides
## its lane's primary, and the second player riding as your second sits behind you.
func targets_for(key: String) -> Array[int]:
	var out: Array[int] = []
	var sides := sides_of(key)
	var home := home_side(key)
	for player in lineup_for(key):
		var e := entrant_of(player)
		var seat := Hitboxes.SEAT_PRIMARY
		if e < 0 and player == 1 and str(entrants[entrant_of(0)].get("second", "")) == "couch":
			e = entrant_of(0)
			seat = Hitboxes.SEAT_SECOND
		elif e >= 0 and config.is_grand():
			# A 2v2 Grand team (M28): the second person behind, and a person who picked second behind
			# their knight.
			var mate: Variant = entrants[e].get("mate", null)
			if mate is Dictionary and int((mate as Dictionary).get("player", -1)) == player \
					or str(entrants[e].get("seat", "")) == "second":
				seat = Hitboxes.SEAT_SECOND
		var lane := RailsPath.LANE_A if e == sides[home] else RailsPath.LANE_B
		out.append(Hitboxes.target_id(lane, seat))
	return out


## Which side of [param key] lane A rides, so a result read off the lanes lands on the right side.
func home_side(key: String) -> int:
	var sides := sides_of(key)
	return 0 if is_person(sides[0]) and (not is_person(sides[1])
		or int(entrants[sides[0]].player) <= int(entrants[sides[1]].player)) else 1


# --- The save ---

func to_dict() -> Dictionary:
	var road_out := {}
	for player: Variant in road:
		road_out[str(player)] = (road[player] as Array).duplicate(true)
	return {"version": VERSION, "code": code, "config": config.to_dict(), "seed": seed,
		"venue": venue, "entrants": entrants.duplicate(true), "slots": slots.duplicate(),
		"results": results.duplicate(true), "road": road_out, "abandoned": abandoned,
		"entered": entered, "noted": noted.duplicate(), "profiles": profiles.duplicate()}


## A tourney from its save, or null for one this build cannot carry on: an unknown version, or a
## draw that is not the one its own code makes (a save edited by hand, or a roster that moved).
static func from_dict(d: Dictionary) -> Tourney:
	if int(d.get("version", 0)) != VERSION:
		return null
	var t := from_code(str(d.get("code", "")))
	if t == null:
		return null
	var redrawn := JSON.stringify([t.entrants, t.slots])
	var saved := JSON.stringify([d.get("entrants", []), d.get("slots", [])])
	if JSON.stringify(JSON.parse_string(redrawn)) != JSON.stringify(JSON.parse_string(saved)):
		push_warning("[tourney] the saved draw is not its code's; starting it again would differ")
		return null
	t.venue = str(d.get("venue", t.venue))
	_read_rest(t, d)
	return t


## Everything after the draw, read back: the results, the roads and the bookkeeping. Shared by a save
## ([method from_dict]) and the server's word ([method from_wire]).
static func _read_rest(t: Tourney, d: Dictionary) -> void:
	var res: Variant = d.get("results", {})
	if res is Dictionary:
		for key: Variant in res:
			var r: Dictionary = (res as Dictionary)[key]
			t.results[str(key)] = {"sides": [int(r.sides[0]), int(r.sides[1])],
				"winner": int(r.winner), "score": [int(r.score[0]), int(r.score[1])],
				"rolled": bool(r.get("rolled", false)), "upset": bool(r.get("upset", false)),
				"yield": bool(r.get("yield", false))}
	var rd: Variant = d.get("road", {})
	if rd is Dictionary:
		for player: Variant in rd:
			var list: Array = []
			for line: Variant in (rd as Dictionary)[player]:
				if line is Dictionary:
					var l: Dictionary = (line as Dictionary).duplicate(true)
					l["opponent"] = int(l.get("opponent", -1))
					l["score"] = [int(l.score[0]), int(l.score[1])]
					for k: String in ["kills", "headshots", "noscopes"]:
						if l.has(k):
							l[k] = int(l[k])
					list.append(l)
			t.road[int(str(player))] = list
	t.abandoned = bool(d.get("abandoned", false))
	t.entered = bool(d.get("entered", false))
	var was: Variant = d.get("noted", [])
	if was is Array:
		for p: Variant in was:
			t.noted.append(int(p))
	var ids: Variant = d.get("profiles", [])
	if ids is Array:
		for id: Variant in ids:
			t.profiles.append(str(id))


## A short fingerprint of the whole tourney, for the log and the checks: a resumed tourney carries
## on at the same digest.
func digest() -> String:
	return JSON.stringify(to_dict()).sha256_text().left(12)


func describe() -> String:
	return "%s · %s · %s" % [code, config.describe(), venue]
