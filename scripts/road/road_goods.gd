extends RefCounted
class_name RoadGoods
## Everything the Long Road's purse can buy, find or be cursed with (M22, docs/DESIGN.md "The purse"
## and "Settled at Start M22"), and what it costs.
##
## [b]Plain data, like the rest of scripts/road/[/b]: a table of ids, and the arithmetic on it. What a
## piece does in the lists is [Gear]'s; this is where it is sold, what it costs, whether it starts
## locked, and what the pages call it (lines.json's "road_goods").
##
## [b]The kinds[/b]:
## - gear: rider gear, bought per seat (yours, your partner's), lasting the run, one of each;
## - horse: the team's mount, one at a time - a Courser replaces a Destrier;
## - team: the run's own (Scout's report, Blood money);
## - item: one-use, in the team's pack;
## - trinket: from the Reliquary only, several at once;
## - curse: until an inn or a shrine lifts it.

const GEAR := &"gear"
const HORSE := &"horse"
const TEAM := &"team"
const ITEM := &"item"
const TRINKET := &"trinket"
const CURSE := &"curse"

# Where a piece is sold.
const SMITH := &"smith"
const STABLE := &"stable"
const NOWHERE := &""

# Items: the one-use pack (docs/DESIGN.md's items table).
const MEND := &"mend"
const FARRIER := &"farrier"
const EXTRA_LIFE := &"extra_life"
const FIELD_DRESSING := &"field_dressing"
const SECOND_WIND := &"second_wind"
const REMOUNT := &"remount"
const BRIBE := &"bribe"
const LUCKY_CHARM := &"lucky_charm"
const PARDON := &"pardon"
# Team gear.
const SCOUT := &"scout"
const BLOOD_MONEY := &"blood_money"
# Curses the sim never sees.
const MARKED := &"marked"
const LEAN_PURSE := &"lean_purse"
# Trinkets (decided at Start M22: small passives for the run, from the Reliquary only).
const PILGRIMS_BADGE := &"pilgrims_badge"
const SPENT_CASING := &"spent_casing"
const LOADED_DIE := &"loaded_die"
const CROW_FEATHER := &"crow_feather"
const PILGRIMS_AMPULLA := &"pilgrims_ampulla"
const AIRHORN := &"airhorn_reliquary"
const RELIC_360 := &"relic_360"
const PHOENIX_FEATHER := &"phoenix_feather"

## Rarities, for the Reliquary.
const COMMON := &"common"
const BLESSED := &"blessed"
const LEGENDARY := &"legendary"

## The table. "price" is at the first stretch; "lock" names the unlock that puts it in the pool
## ([RoadUnlocks]); "solo" is sold only in a 1v1 run (the Buckler and the Range-finder are "in 1v1"),
## "pair" only in a 2v2 (a Remount needs a second); "catch" marks the trade-offs.
const TABLE := {
	# Rider gear.
	Gear.CHAMBER: {"kind": GEAR, "shop": SMITH, "price": 220},
	Gear.QUICK_BOLT: {"kind": GEAR, "shop": SMITH, "price": 180},
	Gear.STEADY: {"kind": GEAR, "shop": SMITH, "price": 200},
	Gear.HAIR_TRIGGER: {"kind": GEAR, "shop": SMITH, "price": 160},
	Gear.BREASTPLATE: {"kind": GEAR, "shop": SMITH, "price": 200},
	Gear.GREAT_HELM: {"kind": GEAR, "shop": SMITH, "price": 150, "lock": &"great_helm"},
	Gear.BUCKLER: {"kind": GEAR, "shop": SMITH, "price": 200, "solo": true},
	Gear.RANGEFINDER: {"kind": GEAR, "shop": SMITH, "price": 120, "solo": true},
	Gear.GLASS_CANNON: {"kind": GEAR, "shop": SMITH, "price": 140, "catch": true, "lock": &"glass_cannon"},
	Gear.LONG_GLASS: {"kind": GEAR, "shop": SMITH, "price": 150, "catch": true, "lock": &"long_glass"},
	Gear.HEAVY_PLATE: {"kind": GEAR, "shop": SMITH, "price": 150, "catch": true, "lock": &"heavy_plate"},
	# The horse, and the team's.
	Gear.DESTRIER: {"kind": HORSE, "shop": STABLE, "price": 240},
	Gear.COURSER: {"kind": HORSE, "shop": STABLE, "price": 160, "catch": true, "lock": &"courser"},
	SCOUT: {"kind": TEAM, "shop": STABLE, "price": 100},
	BLOOD_MONEY: {"kind": TEAM, "shop": STABLE, "price": 120, "catch": true, "lock": &"blood_money"},
	# Items.
	MEND: {"kind": ITEM, "shop": SMITH, "price": 50},
	FIELD_DRESSING: {"kind": ITEM, "shop": SMITH, "price": 70},
	SECOND_WIND: {"kind": ITEM, "shop": SMITH, "price": 150},
	REMOUNT: {"kind": ITEM, "shop": STABLE, "price": 110, "pair": true, "lock": &"remount"},
	FARRIER: {"kind": ITEM, "shop": STABLE, "price": 50},
	EXTRA_LIFE: {"kind": ITEM, "shop": STABLE, "price": 140},
	BRIBE: {"kind": ITEM, "shop": STABLE, "price": 80},
	LUCKY_CHARM: {"kind": ITEM, "shop": STABLE, "price": 60},
	PARDON: {"kind": ITEM, "shop": STABLE, "price": 300},
	# Trinkets.
	PILGRIMS_BADGE: {"kind": TRINKET, "rarity": COMMON, "price": 60},
	SPENT_CASING: {"kind": TRINKET, "rarity": COMMON, "price": 60},
	LOADED_DIE: {"kind": TRINKET, "rarity": COMMON, "price": 60},
	Gear.HORSESHOE: {"kind": TRINKET, "rarity": COMMON, "price": 60},
	Gear.SAINTS_FINGER: {"kind": TRINKET, "rarity": BLESSED, "price": 150},
	CROW_FEATHER: {"kind": TRINKET, "rarity": BLESSED, "price": 150},
	PILGRIMS_AMPULLA: {"kind": TRINKET, "rarity": BLESSED, "price": 150},
	AIRHORN: {"kind": TRINKET, "rarity": LEGENDARY, "price": 400, "lock": &"legendary"},
	RELIC_360: {"kind": TRINKET, "rarity": LEGENDARY, "price": 400, "lock": &"legendary"},
	PHOENIX_FEATHER: {"kind": TRINKET, "rarity": LEGENDARY, "price": 400, "lock": &"legendary"},
	# Curses (decided at Start M22).
	Gear.PALSY: {"kind": CURSE},
	Gear.RUSTED_BOLT: {"kind": CURSE},
	MARKED: {"kind": CURSE},
	LEAN_PURSE: {"kind": CURSE},
}

## The items that wait to be pressed rather than firing on their own (decided at Start M22): BRIBE
## on a blocker's stop, REROLL on a shop or a boss's spoils.
const BUTTONS: Array[StringName] = [BRIBE, LUCKY_CHARM]
## Trinkets with an effect in the lists, passed to the sim as a chair's or a horse's gear.
const SIM_TRINKETS: Array[StringName] = [Gear.SAINTS_FINGER, Gear.HORSESHOE]

## Prices rise this much a stretch, as purses do (docs/DESIGN.md "a piece a town").
const INFLATION := 0.08
## A road merchant's odder stock costs more (decided at planning).
const MERCHANT := 1.3


static func has(id: Variant) -> bool:
	return TABLE.has(StringName(str(id)))


static func kind_of(id: Variant) -> StringName:
	return StringName((TABLE.get(StringName(str(id)), {}) as Dictionary).get("kind", &""))


static func entry(id: Variant) -> Dictionary:
	return TABLE.get(StringName(str(id)), {})


## The unlock that puts [param id] in the pool, or empty for one there from the first run.
static func lock_of(id: Variant) -> StringName:
	return StringName(str(entry(id).get("lock", "")))


static func is_catch(id: Variant) -> bool:
	return bool(entry(id).get("catch", false))


static func rarity_of(id: Variant) -> StringName:
	return StringName(str(entry(id).get("rarity", "")))


## What [param id] costs at stretch [param s]; a merchant's dearer. Rounded to fives.
static func price(id: Variant, s: int, merchant := false) -> int:
	var base := float(entry(id).get("price", 0))
	var scale := 1.0 + INFLATION * float(clampi(s, 0, 12))
	if merchant:
		scale *= MERCHANT
	return maxi(5, roundi(base * scale / 5.0) * 5) if base > 0.0 else 0


## Every id of [param kind], in the table's order.
static func of_kind(kind: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in TABLE:
		if StringName((TABLE[id] as Dictionary).get("kind", "")) == kind:
			out.append(id)
	return out


## What a shop sells, in the table's order: [param shop] is [constant SMITH] or [constant STABLE], or
## empty for everything any shop sells (a road merchant's cart).
static func sold_at(shop: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in TABLE:
		var e: Dictionary = TABLE[id]
		var at := StringName(str(e.get("shop", "")))
		if at == NOWHERE:
			continue
		if shop == NOWHERE or at == shop:
			out.append(id)
	return out


## The trinkets of [param rarity].
static func trinkets(rarity: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in of_kind(TRINKET):
		if rarity_of(id) == rarity:
			out.append(id)
	return out


## What the pages call it: "Steady hands".
static func name_of(id: Variant) -> String:
	return Lines.line("road_goods", str(id), str(id).capitalize())


## What it does, in a few words: "Less sway; wounds add less".
static func help_of(id: Variant) -> String:
	return Lines.line("road_goods_help", str(id), "")
