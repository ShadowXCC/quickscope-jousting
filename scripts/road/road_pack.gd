extends RefCounted
class_name RoadPack
## What a Long Road run carries (M22, docs/DESIGN.md "The purse"): each person's crowns, the gear on
## each seat and under the team, the one-use pack, trinkets and curses, the kit it set off with and
## the pool of unlocks it rides with, and what each place on the road has sold or dealt.
##
## [b]Plain data, kept inside the run and inside every town's snapshot[/b], so a fall-back puts back
## "lives, crowns, gear and rival" exactly as they were (decided at planning).
##
## [b]Crowns are a person's[/b] (decided at planning: "shared lives, own purses"): one purse a local
## player, by the order [member RoadRun.profiles] holds them. Gear is a seat's (yours, your
## partner's) and the horse and the pack are the team's, bought from whoever pays.

const PRIMARY := "primary"
const SECOND := "second"

var kit: StringName = RoadUnlocks.PLAIN
## The unlock ids the run set off with: what its shops, spoils and reliquaries may hold.
var pool: Array[String] = []
var purses: Array[int] = [RoadPurse.START]
var seat_gear := {PRIMARY: [], SECOND: []}
## The team's horse: a Destrier or a Courser, one at a time.
var horse := ""
## Scout's report, Blood money.
var team: Array[String] = []
## Item id -> how many.
var items := {}
## Item id -> true while held back on the map.
var held := {}
var trinkets: Array[String] = []
var curses: Array[String] = []
## What each place has done: place key -> {"bought": [...], "rerolls": n, "plays": n, ...}.
var places := {}
## Heads or Headshots called right in a row, and games won this run.
var streak := 0
var games_won := 0
## The Phoenix feather's second wind, ready until spent; it comes back at each town.
var phoenix := true


static func start(p_kit: StringName, p_pool: Array) -> RoadPack:
	var p := RoadPack.new()
	p.kit = p_kit if RoadUnlocks.KITS.has(p_kit) else RoadUnlocks.PLAIN
	for id: Variant in p_pool:
		p.pool.append(str(id))
	var k := RoadUnlocks.kit(p.kit)
	p.purses = [int(k.get("purse", RoadPurse.START))]
	for id: Variant in k.get("gear", []):
		(p.seat_gear[PRIMARY] as Array).append(str(id))
	for id: Variant in k.get("trinkets", []):
		p.trinkets.append(str(id))
	return p


# --- Crowns ---

func purse(player: int) -> int:
	return purses[player] if player >= 0 and player < purses.size() else 0


func total() -> int:
	var n := 0
	for c: int in purses:
		n += c
	return n


## Make room for [param people] purses; a person arriving mid-run brings [param stake].
func seat_people(people: int, stake: int = 0) -> void:
	while purses.size() < people:
		purses.append(stake)


## What a crown earned is worth to this run: the kit's, the curses', Blood money's, the badge's.
func crown_scale() -> float:
	var scale := float(RoadUnlocks.kit(kit).get("crowns", 1.0))
	if curses.has(String(RoadGoods.LEAN_PURSE)):
		scale *= 0.7
	if team.has(String(RoadGoods.BLOOD_MONEY)):
		scale *= 1.5
	if trinkets.has(String(RoadGoods.PILGRIMS_BADGE)):
		scale *= 1.1
	return scale


## Pay [param player] [param crowns] earned in the lists (scaled); returns what landed.
func earn(player: int, crowns: int) -> int:
	if crowns <= 0 or purses.is_empty():
		return 0
	var paid := roundi(float(crowns) * crown_scale())
	var who := clampi(player, 0, purses.size() - 1)
	purses[who] += paid
	return paid


## Add [param crowns] to [param player]'s purse as they are (a win at the den, a find, a stake back).
func add(player: int, crowns: int) -> void:
	if purses.is_empty():
		return
	var who := clampi(player, 0, purses.size() - 1)
	purses[who] = maxi(0, purses[who] + crowns)


func can_pay(player: int, crowns: int) -> bool:
	return purse(player) >= crowns


func pay(player: int, crowns: int) -> bool:
	if not can_pay(player, crowns):
		return false
	purses[clampi(player, 0, purses.size() - 1)] -= crowns
	return true


# --- Gear ---

func gear_of(seat: String) -> Array:
	return seat_gear.get(seat, [])


func has_gear(seat: String, id: Variant) -> bool:
	return (gear_of(seat) as Array).has(str(id))


## Whether the team owns [param id]: a horse, team gear, or rider gear on [param seat].
func owns(id: Variant, seat: String = PRIMARY) -> bool:
	match RoadGoods.kind_of(id):
		RoadGoods.HORSE:
			return horse == str(id)
		RoadGoods.TEAM:
			return team.has(str(id))
		RoadGoods.GEAR:
			return has_gear(seat, id)
		RoadGoods.TRINKET:
			return trinkets.has(str(id))
	return false


## Put [param id] on: on a seat, under the team, or in the pack. A new horse replaces the old.
func give(id: Variant, seat: String = PRIMARY, n: int = 1) -> void:
	var key := str(id)
	match RoadGoods.kind_of(id):
		RoadGoods.GEAR:
			if not has_gear(seat, key):
				(seat_gear[seat] as Array).append(key)
		RoadGoods.HORSE:
			horse = key
		RoadGoods.TEAM:
			if not team.has(key):
				team.append(key)
		RoadGoods.ITEM:
			items[key] = mini(int(items.get(key, 0)) + n, MatchRules.ITEMS_MAX)
		RoadGoods.TRINKET:
			if not trinkets.has(key):
				trinkets.append(key)
		RoadGoods.CURSE:
			if not curses.has(key):
				curses.append(key)


func take_gear(seat: String, id: Variant) -> void:
	(seat_gear[seat] as Array).erase(str(id))


func is_cursed() -> bool:
	return not curses.is_empty()


## Lift the oldest curse, and say which.
func lift_curse() -> String:
	return curses.pop_front() if not curses.is_empty() else ""


# --- The pack ---

func count(id: Variant) -> int:
	return int(items.get(str(id), 0))


## Whether [param id] would fire now: held, and not held back.
func armed(id: Variant) -> bool:
	return count(id) > 0 and not bool(held.get(str(id), false))


func spend(id: Variant, n: int = 1) -> int:
	var have := count(id)
	var used := mini(have, maxi(0, n))
	if have - used <= 0:
		items.erase(str(id))
	else:
		items[str(id)] = have - used
	return used


func toggle_hold(id: Variant) -> void:
	held[str(id)] = not bool(held.get(str(id), false))


# --- What a place has done ---

func place(key: String) -> Dictionary:
	if not places.has(key):
		places[key] = {}
	return places[key]


# --- What rides into the lists ---

## The sim's ids for a person's chair on [param seat]: its gear, the team's sim trinkets and the
## curses that bite in the lists.
func chair_ids(seat: String) -> Array:
	var out: Array = (gear_of(seat) as Array).duplicate()
	for id: String in trinkets + curses:
		if Gear.is_rider_id(id) and not out.has(id):
			out.append(id)
	return out


## The sim's ids for the team's horse.
func horse_ids() -> Array:
	var out: Array = []
	if horse != "":
		out.append(horse)
	for id: String in trinkets:
		if Gear.is_horse_id(id):
			out.append(id)
	return out


# --- The save ---

func to_dict() -> Dictionary:
	return {"kit": String(kit), "pool": pool.duplicate(), "purses": purses.duplicate(),
		"gear": seat_gear.duplicate(true), "horse": horse, "team": team.duplicate(),
		"items": items.duplicate(), "held": held.duplicate(), "trinkets": trinkets.duplicate(),
		"curses": curses.duplicate(), "places": places.duplicate(true), "streak": streak,
		"games_won": games_won, "phoenix": phoenix}


## A pack from its save; ids this build does not know are dropped, counts kept in range.
static func from_dict(d: Dictionary) -> RoadPack:
	var p := RoadPack.new()
	var k := StringName(str(d.get("kit", "plain")))
	p.kit = k if RoadUnlocks.KITS.has(k) else RoadUnlocks.PLAIN
	for id: Variant in _list(d.get("pool", [])):
		p.pool.append(str(id))
	p.purses.clear()
	for c: Variant in _list(d.get("purses", [RoadPurse.START])):
		p.purses.append(maxi(0, int(c)))
	if p.purses.is_empty():
		p.purses.append(0)
	var g: Variant = d.get("gear", {})
	for seat: String in [PRIMARY, SECOND]:
		var kept: Array = []
		if g is Dictionary:
			for id: Variant in _list((g as Dictionary).get(seat, [])):
				if RoadGoods.kind_of(id) == RoadGoods.GEAR and not kept.has(str(id)):
					kept.append(str(id))
		p.seat_gear[seat] = kept
	var h := str(d.get("horse", ""))
	p.horse = h if RoadGoods.kind_of(h) == RoadGoods.HORSE else ""
	for id: Variant in _list(d.get("team", [])):
		if RoadGoods.kind_of(id) == RoadGoods.TEAM and not p.team.has(str(id)):
			p.team.append(str(id))
	var it: Variant = d.get("items", {})
	if it is Dictionary:
		for id: Variant in it:
			var n := clampi(int((it as Dictionary)[id]), 0, MatchRules.ITEMS_MAX)
			if RoadGoods.kind_of(id) == RoadGoods.ITEM and n > 0:
				p.items[str(id)] = n
	var hd: Variant = d.get("held", {})
	if hd is Dictionary:
		for id: Variant in hd:
			if RoadGoods.kind_of(id) == RoadGoods.ITEM and bool((hd as Dictionary)[id]):
				p.held[str(id)] = true
	for id: Variant in _list(d.get("trinkets", [])):
		if RoadGoods.kind_of(id) == RoadGoods.TRINKET and not p.trinkets.has(str(id)):
			p.trinkets.append(str(id))
	for id: Variant in _list(d.get("curses", [])):
		if RoadGoods.kind_of(id) == RoadGoods.CURSE and not p.curses.has(str(id)):
			p.curses.append(str(id))
	var pl: Variant = d.get("places", {})
	if pl is Dictionary:
		for key: Variant in pl:
			if (pl as Dictionary)[key] is Dictionary:
				p.places[str(key)] = ((pl as Dictionary)[key] as Dictionary).duplicate(true)
	p.streak = maxi(0, int(d.get("streak", 0)))
	p.games_won = maxi(0, int(d.get("games_won", 0)))
	p.phoenix = bool(d.get("phoenix", true))
	return p


static func _list(v: Variant) -> Array:
	return v as Array if v is Array else []


func copy() -> RoadPack:
	return from_dict(to_dict())


## "CROWNS 120" or "CROWNS 120 · 45" for a couch pair.
func crowns_line() -> String:
	var parts := PackedStringArray()
	for c: int in purses:
		parts.append(str(c))
	return Lines.line("road", "crowns", "CROWNS %s") % " · ".join(parts)
