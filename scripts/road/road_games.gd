extends RefCounted
class_name RoadGames
## The Long Road's games of chance (M22, docs/DESIGN.md "Games of chance" and "Settled at Start M22"),
## as pure functions of a generator: what the dice show, where the wheel stops, which cup the round is
## under, what the reliquary holds, how the coin lands. The pages animate what these decide.
##
## [b]Half sincere medieval, half quickscope[/b], in the user's words. [b]The house keeps a small
## edge[/b] (decided at planning), measured over 10,000 plays by tools/purse_check.sh:
## - Crown & Scope: Crown & Anchor's dice, with three of a kind paying 10 to 1 rather than 3 (the
##   classic edge is 7.9%; this is 4.6%).
## - Rota Fortunae: twenty wedges, one of them LOSE IT ALL, which takes the whole purse (decided at
##   Start M22). The other wedges return 0.95 of the stake, and LOSE IT ALL steepens the edge the
##   heavier the purse.
## - Thimblerig: skill, with a cheat (decided at Start M22). A real shuffle that quickens with the
##   stake, paying 2x; the cutpurse palms the round more often as the stake grows. A sharp eye beats
##   him at small stakes; an eye that tracks the round six times in ten loses about 4% at the middle.
## - The Reliquary: a pardoner's sealed box; Common, Blessed or LEGENDARY. About 5%, counting what it
##   holds at what a shop would ask.
## - Heads or Headshots: a fair coin (decided at Start M22), for a life. Lives break even; the crowns
##   for a right call are the reward. The dealer will not toss for your last life.

const CROWN_SCOPE := &"crown_scope"
const ROTA := &"rota"
const THIMBLERIG := &"thimblerig"
const RELIQUARY := &"reliquary"
const HEADS := &"heads"
const ALL: Array[StringName] = [CROWN_SCOPE, ROTA, THIMBLERIG, RELIQUARY, HEADS]

# --- Crown & Scope ---
const FACES: Array[StringName] = [&"crown", &"scope", &"lance", &"horse", &"skull", &"chalice"]
## Paid per die showing the face; three of a kind pays this.
const TRIPLE := 10

# --- Rota Fortunae: twenty wedges, clockwise from the top ---
const LOSE_ALL := &"lose_all"
const NOTHING := &"nothing"
const CURSE := &"curse"
const ITEM := &"item"
## Each wedge: [kind, multiple of the stake returned]. An item wedge returns the stake and an item.
## The wedges alone return 0.95 of the stake, so even a stake of the whole purse (when LOSE IT ALL
## takes nothing more) leaves the house its edge.
const WHEEL := [
	[&"x2", 2], [NOTHING, 0], [&"x3", 3], [NOTHING, 0], [ITEM, 1], [NOTHING, 0], [&"x2", 2],
	[CURSE, 0], [NOTHING, 0], [&"x4", 4], [NOTHING, 0], [NOTHING, 0], [&"x2", 2], [NOTHING, 0],
	[&"x3", 3], [NOTHING, 0], [LOSE_ALL, 0], [NOTHING, 0], [&"x2", 2], [NOTHING, 0],
]

# --- Thimblerig ---
const CUPS := 3
const SWAPS_MIN := 4
const SWAPS_MAX := 9
const CHEAT_MIN := 0.12
const CHEAT_MAX := 0.30
## A swap's length on screen, slowest and quickest (seconds).
const SWAP_SLOW := 0.42
const SWAP_QUICK := 0.2
## The Loaded die's help at the den: he cheats less, and the dice favour you a hair.
const LOADED_CHEAT := 0.6

# --- The Reliquary ---
## A box costs this at the first stretch, rising as prices do; what it holds rises with them, so the
## house's edge (about 5%, counting an item or a trinket at what a shop would ask) holds all road.
const BOX := 75
const BLESSED_AT := 0.78
const LEGENDARY_AT := 0.97

# --- Heads or Headshots ---
const HEADS_PAY := 30
const HEADS_STEP := 15


static func name_of(game: StringName) -> String:
	return Lines.line("road_games", String(game), String(game).capitalize())


## A generator for one play: the road's, keyed by where and which play, so a fall-back that comes
## back to the same den sees the same dice (docs/DESIGN.md "a fall-back meets the same road ahead").
static func rng(road: Road, key: String, play: int) -> RandomNumberGenerator:
	return road.rng_for("game", "%s|%d" % [key, play])


# --- Crown & Scope ---

## Three dice: indices into [constant FACES].
static func roll_dice(r: RandomNumberGenerator) -> Array[int]:
	var out: Array[int] = []
	for _i in 3:
		out.append(r.randi_range(0, FACES.size() - 1))
	return out


## What a stake of [param stake] on [param face] returns, gross: nothing, or the stake back and the
## win. [param dice] are three faces.
static func crown_scope_return(face: int, dice: Array, stake: int) -> int:
	var n := 0
	for d: Variant in dice:
		if int(d) == face:
			n += 1
	if n == 0:
		return 0
	return stake * (1 + (TRIPLE if n == 3 else n))


# --- Rota Fortunae ---

static func spin(r: RandomNumberGenerator) -> int:
	return r.randi_range(0, WHEEL.size() - 1)


static func wedge_kind(wedge: int) -> StringName:
	return (WHEEL[wedge] as Array)[0]


## What wedge [param wedge] returns on [param stake], gross, before LOSE IT ALL takes the rest.
static func rota_return(wedge: int, stake: int) -> int:
	return stake * int((WHEEL[wedge] as Array)[1])


# --- Thimblerig ---

## How hard a stake of [param stake] (with a cap of [param cap]) makes him work: 0 at the least, 1 at
## the cap.
static func heat(stake: int, cap: int) -> float:
	return clampf(float(stake - RoadPurse.STAKE_MIN) / float(maxi(1, cap - RoadPurse.STAKE_MIN)), 0.0, 1.0)


## One shuffle: where the round starts, the swaps (pairs of cup positions), how long each takes, and
## whether he palmed it. {"start", "swaps", "swap_sec", "palmed", "end"}.
static func shuffle(r: RandomNumberGenerator, stake: int, cap: int, loaded := false) -> Dictionary:
	var h := heat(stake, cap)
	var start := r.randi_range(0, CUPS - 1)
	var n := roundi(lerpf(float(SWAPS_MIN), float(SWAPS_MAX), h))
	var swaps: Array = []
	var at := start
	for _i in n:
		var a := r.randi_range(0, CUPS - 1)
		var b := (a + r.randi_range(1, CUPS - 1)) % CUPS
		swaps.append([a, b])
		if at == a:
			at = b
		elif at == b:
			at = a
	var cheat := lerpf(CHEAT_MIN, CHEAT_MAX, h) * (LOADED_CHEAT if loaded else 1.0)
	return {"start": start, "swaps": swaps, "swap_sec": lerpf(SWAP_SLOW, SWAP_QUICK, h),
		"palmed": r.randf() < cheat, "end": at}


## What picking cup [param pick] returns on [param stake]: 2x if the round is under it.
static func thimblerig_return(shuffled: Dictionary, pick: int, stake: int) -> int:
	if bool(shuffled.palmed) or pick != int(shuffled.end):
		return 0
	return stake * 2


# --- The Reliquary ---

static func box_price(s: int) -> int:
	return RoadPurse.inflate(BOX, s)


static func rarity(r: RandomNumberGenerator) -> StringName:
	var x := r.randf()
	if x >= LEGENDARY_AT:
		return RoadGoods.LEGENDARY
	if x >= BLESSED_AT:
		return RoadGoods.BLESSED
	return RoadGoods.COMMON


## What a box of [param rarity] holds, given what the run already has and its pool:
## {"rarity", "crowns", "item", "trinket"}. Crowns when nothing else is left to give.
static func open_box(r: RandomNumberGenerator, rarity: StringName, price: int, held: Array,
		pool: Array) -> Dictionary:
	var out := {"rarity": String(rarity), "crowns": 0, "item": "", "trinket": ""}
	var trinkets: Array[StringName] = []
	for id: StringName in RoadGoods.trinkets(rarity):
		if not held.has(String(id)) and RoadUnlocks.in_pool(id, pool):
			trinkets.append(id)
	match rarity:
		RoadGoods.LEGENDARY:
			if not trinkets.is_empty():
				out.trinket = String(trinkets[r.randi_range(0, trinkets.size() - 1)])
			else:
				out.crowns = price * 4
		RoadGoods.BLESSED:
			var x := r.randf()
			if x < 0.5 and not trinkets.is_empty():
				out.trinket = String(trinkets[r.randi_range(0, trinkets.size() - 1)])
			elif x < 0.8:
				var good: Array[StringName] = [RoadGoods.SECOND_WIND, RoadGoods.EXTRA_LIFE,
					RoadGoods.FIELD_DRESSING]
				out.item = String(good[r.randi_range(0, good.size() - 1)])
			else:
				out.crowns = roundi(float(price) * r.randf_range(1.2, 1.6))
		_:
			var x := r.randf()
			if x < 0.25 and not trinkets.is_empty():
				out.trinket = String(trinkets[r.randi_range(0, trinkets.size() - 1)])
			elif x < 0.5:
				var cheap: Array[StringName] = [RoadGoods.MEND, RoadGoods.FARRIER, RoadGoods.LUCKY_CHARM,
					RoadGoods.BRIBE]
				out.item = String(cheap[r.randi_range(0, cheap.size() - 1)])
			else:
				out.crowns = roundi(float(price) * r.randf_range(0.2, 0.5))
	return out


## A box's worth in crowns, for the house edge: an item or a trinket at what a shop would ask for it
## on stretch [param s] (a trinket's is nominal: none are sold).
static func box_worth(box: Dictionary, s: int) -> int:
	var worth := int(box.get("crowns", 0))
	if str(box.get("item", "")) != "":
		worth += RoadGoods.price(box.item, s)
	if str(box.get("trinket", "")) != "":
		worth += RoadGoods.price(box.trinket, s)
	return worth


# --- Heads or Headshots ---

## The coin: true for heads. Fair (decided at Start M22).
static func toss(r: RandomNumberGenerator) -> bool:
	return r.randf() < 0.5


static func heads_pay(s: int) -> int:
	return HEADS_PAY + HEADS_STEP * clampi(s, 0, 12)


## Whether the dealer will toss for a life with [param lives] left (docs/DESIGN.md: "The dealer won't
## toss for your last life").
static func will_toss(lives: int) -> bool:
	return lives > 1


# --- At the table (what a page plays, on a run) ---

## Harness only: the game every den and tavern deals, or empty for the road's own.
static var forced := ""


## The game a den or a tavern at [param key] deals: rolled from the road's seed, fixed once seen.
static func game_at(run: RoadRun, key: String) -> StringName:
	var place := run.pack.place(key)
	if place.has("game"):
		return StringName(str(place.game))
	var pick := ALL[run.road.rng_for("den", key).randi_range(0, ALL.size() - 1)]
	if forced != "" and ALL.has(StringName(forced)):
		pick = StringName(forced)
	place["game"] = String(pick)
	return pick


static func plays_left(run: RoadRun, key: String) -> int:
	return maxi(0, RoadPurse.PLAYS - int(run.pack.place(key).get("plays", 0)))


## Play [param game] at [param key] for [param player]: [param params] holds the stake and the pick
## (a face for Crown & Scope, heads for the coin). Returns what to animate and say: {"ok", "won",
## "net", "lines", ...} with "dice", "wedge", "shuffle", "box" or "heads". Thimblerig returns its
## shuffle and waits for [method pick].
static func play(run: RoadRun, key: String, game: StringName, player: int, params: Dictionary) -> Dictionary:
	var p := run.pack
	var place := p.place(key)
	var out := {"ok": false, "game": String(game), "won": false, "net": 0, "lines": PackedStringArray()}
	if plays_left(run, key) <= 0:
		(out.lines as PackedStringArray).append(Lines.line("road", "table_closed", "The table is closed."))
		return out
	var n := int(place.get("plays", 0))
	var r := rng(run.road, key, n)
	var s := run.stretch
	var cap := RoadPurse.stake_cap(s)
	var stake := clampi(int(params.get("stake", RoadPurse.STAKE_MIN)), RoadPurse.STAKE_MIN, cap)
	var lines: PackedStringArray = out.lines
	match game:
		CROWN_SCOPE:
			if not p.pay(player, stake):
				return out
			var face := clampi(int(params.get("face", 0)), 0, FACES.size() - 1)
			var dice := roll_dice(r)
			var back := crown_scope_return(face, dice, stake)
			p.add(player, back)
			out.dice = dice
			out.face = face
			out.net = back - stake
			out.won = back > 0
		ROTA:
			if not p.pay(player, stake):
				return out
			var wedge := spin(r)
			var kind := wedge_kind(wedge)
			var back := rota_return(wedge, stake)
			p.add(player, back)
			out.wedge = wedge
			out.net = back - stake
			out.won = back > stake
			match kind:
				LOSE_ALL:
					out.net = -stake - p.purse(player)
					p.pay(player, p.purse(player))
					lines.append(Lines.line("road", "lose_it_all", "LOSE IT ALL."))
				CURSE:
					lines.append(RoadEvents._curse(run, r))
				ITEM:
					var item := RoadEvents._random_item(run, r)
					p.give(item)
					out.item = String(item)
					out.won = true
					lines.append(Lines.line("road", "found_item", "A %s.") % RoadGoods.name_of(item))
		THIMBLERIG:
			if not p.pay(player, stake):
				return out
			var shuffled := shuffle(r, stake, cap, p.trinkets.has(String(RoadGoods.LOADED_DIE)))
			place["pending"] = {"stake": stake, "shuffle": shuffled, "player": player}
			out.shuffle = shuffled
			out.pending = true
			out.ok = true
			place["plays"] = n + 1
			return out
		RELIQUARY:
			var price := box_price(s)
			if not p.pay(player, price):
				return out
			var box := open_box(r, rarity(r), price, p.trinkets, p.pool)
			if int(box.crowns) > 0:
				p.add(player, int(box.crowns))
			if str(box.item) != "":
				p.give(StringName(str(box.item)))
			if str(box.trinket) != "":
				p.give(StringName(str(box.trinket)))
				# The Pilgrim's ampulla: one more life the cap holds.
				if StringName(str(box.trinket)) == RoadGoods.PILGRIMS_AMPULLA:
					run.cap += 1
			out.box = box
			out.net = int(box.crowns) - price
			out.won = box_worth(box, s) >= price
			lines.append(_box_line(box))
		HEADS:
			if not will_toss(run.lives):
				lines.append(Lines.line("road", "heads_refuse", "No. You need that one."))
				out.refused = true
				return out
			var heads := toss(r)
			var called := bool(params.get("heads", true))
			out.heads = heads
			out.call = called
			out.won = heads == called
			if out.won:
				var pay := heads_pay(s)
				if run.lives < run.cap:
					run.lives += 1
					lines.append(Lines.line("road", "heads_won", "Right. A life, and %d crowns.") % pay)
				else:
					pay *= 2
					lines.append(Lines.line("road", "heads_won_cap", "Right. %d crowns.") % pay)
				p.add(player, pay)
				out.net = pay
				p.streak += 1
			else:
				run.lose_life()
				p.streak = 0
				lines.append(Lines.line("road", "headshot", "HEADSHOT. A life gone."))
	out.ok = true
	place["plays"] = n + 1
	if bool(out.won) and game != HEADS:
		p.games_won += 1
	if game != HEADS and game != RELIQUARY:
		lines.insert(0, (Lines.line("road", "game_won", "You win %d.") % int(out.net)) if int(out.net) > 0
			else Lines.line("road", "game_lost", "The house wins."))
	return out


## Thimblerig's pick: cup [param cup] (0-2, as the cups stand after the shuffle).
static func pick(run: RoadRun, key: String, cup: int) -> Dictionary:
	var p := run.pack
	var place := p.place(key)
	var pending: Dictionary = place.get("pending", {})
	var out := {"ok": false, "game": String(THIMBLERIG), "won": false, "net": 0, "lines": PackedStringArray()}
	if pending.is_empty():
		return out
	place.erase("pending")
	var stake := int(pending.stake)
	var back := thimblerig_return(pending.shuffle as Dictionary, cup, stake)
	p.add(int(pending.get("player", 0)), back)
	out.ok = true
	out.won = back > 0
	out.net = back - stake
	out.shuffle = pending.shuffle
	out.cup = cup
	var lines: PackedStringArray = out.lines
	if bool((pending.shuffle as Dictionary).palmed):
		lines.append(Lines.line("road", "palmed", "Empty. All three. He palmed it."))
	elif out.won:
		lines.append(Lines.line("road", "game_won", "You win %d.") % int(out.net))
	else:
		lines.append(Lines.line("road", "wrong_cup", "Wrong cup."))
	if out.won:
		p.games_won += 1
	return out


static func _box_line(box: Dictionary) -> String:
	var what := ""
	if str(box.get("trinket", "")) != "":
		what = RoadGoods.name_of(box.trinket)
	elif str(box.get("item", "")) != "":
		what = RoadGoods.name_of(box.item)
	else:
		what = Lines.line("road", "box_crowns", "%d crowns") % int(box.get("crowns", 0))
	return "%s · %s" % [Lines.line("road_rarities", str(box.rarity), str(box.rarity).to_upper()), what]
