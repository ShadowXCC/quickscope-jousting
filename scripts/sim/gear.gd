extends RefCounted
class_name Gear
## What the Long Road's gear, perks, curses and trinkets do to a rider and a horse (M22, docs/DESIGN.md
## "The purse" and "Settled at Start M22"), as numbers the sim reads.
##
## [b]Arguments to the maths, never writes to the tuning[/b] (decided at planning: "they are arguments
## to the rifle, rider and damage maths, never writes to the tuning resources, as the field of view
## is"). A chair's ids travel in [member MatchRules.gear] and a lane's in
## [member MatchRules.horse_gear]; every peer turns them into a [Gear.Mods] here, and the rifle, the
## rider, the horse and [Damage] take that as an argument. So a match without any (every mode but
## the Long Road) reads [constant NONE]'s ones and noughts and rides exactly as it always did.
##
## [b]A bot's perks take the same path[/b] (decided at planning): a gate boss's Great helm is the same
## id in the same dictionary as yours.
##
## Only the ids that change something in the lists are here. Gear the sim never sees (Scout's report,
## Blood money's crowns, Lean purse, Marked, most trinkets) is the road's, in [RoadGoods].

# --- Rider gear: one chair's, bought per seat ---
const CHAMBER := &"chamber"
const QUICK_BOLT := &"quick_bolt"
const STEADY := &"steady"
const HAIR_TRIGGER := &"hair_trigger"
const BREASTPLATE := &"breastplate"
const GREAT_HELM := &"great_helm"
const BUCKLER := &"buckler"
const RANGEFINDER := &"rangefinder"
# The catches (decided at Start M22).
const GLASS_CANNON := &"glass_cannon"
const HEAVY_PLATE := &"heavy_plate"
const LONG_GLASS := &"long_glass"
# Boss-only perks (decided at Start M22).
const IRON_WILL := &"iron_will"
const TWIN_CHAMBER := &"twin_chamber"
# Curses that bite in the lists.
const PALSY := &"palsy"
const RUSTED_BOLT := &"rusted_bolt"
# A trinket that does.
const SAINTS_FINGER := &"saints_finger"

# --- Horse gear: the lane's, covering the team ---
const DESTRIER := &"destrier"
const COURSER := &"courser"
const WARHORSE := &"warhorse"
const HORSESHOE := &"horseshoe"

const RIDER_IDS: Array[StringName] = [CHAMBER, QUICK_BOLT, STEADY, HAIR_TRIGGER, BREASTPLATE,
	GREAT_HELM, BUCKLER, RANGEFINDER, GLASS_CANNON, HEAVY_PLATE, LONG_GLASS, IRON_WILL, TWIN_CHAMBER,
	PALSY, RUSTED_BOLT, SAINTS_FINGER]
const HORSE_IDS: Array[StringName] = [DESTRIER, COURSER, WARHORSE, HORSESHOE]

# --- The numbers (tuned by riding, docs/DESIGN.md "Lives, prices and purses are tuned by riding") ---
const QUICK_BOLT_SCALE := 0.75
const RUSTED_BOLT_SCALE := 1.25
const STEADY_SWAY := 0.75
## What a wound adds to sway, as a share of the tuning's +60%, with Steady hands.
const STEADY_WOUND_SWAY := 0.5
const PALSY_SWAY := 1.4
const SAINTS_FINGER_SWAY := 0.9
## Hair trigger widens the snap window at both edges, more at the trailing one (M2 found that edge
## the one players miss); Long glass narrows it.
const HAIR_TRIGGER_START_MS := -20.0
const HAIR_TRIGGER_END_MS := 40.0
const LONG_GLASS_START_MS := 15.0
const LONG_GLASS_END_MS := -25.0
## Long glass: sway eases further out (decided at Start M22). The factor at a pass of this length or
## longer, easing to none at [constant LONG_GLASS_NEAR_M] and closer.
const LONG_GLASS_FAR_SWAY := 0.6
const LONG_GLASS_FAR_M := 380.0
const LONG_GLASS_NEAR_M := 200.0
## Heavy plate: the rider's weight costs the horse 10% (decided at Start M22).
const HEAVY_PLATE_SPEED := 0.9
const DESTRIER_SPEED := 1.05
const DESTRIER_LAME := 0.6
const COURSER_SPEED := 1.10
const COURSER_LAME := 2.0
const HORSESHOE_LAME := 0.9
## A Remount puts the second back on this long after they fell (decided at Start M22: three seconds).
const REMOUNT_SECONDS := 3.0


## What one chair or one horse carries, as the numbers the maths multiply by. Immutable once built.
class Mods extends RefCounted:
	var ids: Array[StringName] = []
	## Rounds above a full chamber.
	var chamber := 0
	var bolt := 1.0
	var sway := 1.0
	var wound_sway := 1.0
	var snap_start_ms := 0.0
	var snap_end_ms := 0.0
	var far_sway := 1.0
	## The driver's weight on the horse.
	var drive_speed := 1.0
	# Horse: a top speed scale, and how much a horse hit slows it.
	var speed := 1.0
	var lame := 1.0

	func has(id: StringName) -> bool:
		return ids.has(id)

	func is_plain() -> bool:
		return ids.is_empty()

	## The snap window's edges in seconds, with this chair's gear.
	func snap_start(tuning: RifleTuning) -> float:
		return maxf(0.0, (tuning.snap_start_ms + snap_start_ms) * 0.001)

	func snap_end(tuning: RifleTuning) -> float:
		return maxf(snap_start(tuning), (tuning.snap_end_ms + snap_end_ms) * 0.001)

	## What the gear does to the sway at a pass of [param separation] metres.
	func sway_at(separation: float) -> float:
		if is_equal_approx(far_sway, 1.0) or separation <= 0.0:
			return sway
		var t := clampf((separation - Gear.LONG_GLASS_NEAR_M)
			/ (Gear.LONG_GLASS_FAR_M - Gear.LONG_GLASS_NEAR_M), 0.0, 1.0)
		return sway * lerpf(1.0, far_sway, t)

	func describe() -> String:
		return ",".join(PackedStringArray(ids)) if not ids.is_empty() else "plain"


## Nobody's gear: what every chair of every match before M22 rides with.
static var NONE := Mods.new()


## The mods for a chair carrying [param ids]. Ids this build does not know are dropped (a rule from a
## newer host), and a duplicate counts once (decided at planning: "one of each").
static func rider_mods(ids: Array) -> Mods:
	var m := Mods.new()
	for raw: Variant in ids:
		var id := StringName(str(raw))
		if not RIDER_IDS.has(id) or m.ids.has(id):
			continue
		m.ids.append(id)
		match id:
			CHAMBER, GLASS_CANNON:
				m.chamber += 1
			TWIN_CHAMBER:
				m.chamber += 2
			QUICK_BOLT:
				m.bolt *= QUICK_BOLT_SCALE
			RUSTED_BOLT:
				m.bolt *= RUSTED_BOLT_SCALE
			STEADY:
				m.sway *= STEADY_SWAY
				m.wound_sway *= STEADY_WOUND_SWAY
			PALSY:
				m.sway *= PALSY_SWAY
			SAINTS_FINGER:
				m.sway *= SAINTS_FINGER_SWAY
			HAIR_TRIGGER:
				m.snap_start_ms += HAIR_TRIGGER_START_MS
				m.snap_end_ms += HAIR_TRIGGER_END_MS
			LONG_GLASS:
				m.snap_start_ms += LONG_GLASS_START_MS
				m.snap_end_ms += LONG_GLASS_END_MS
				m.far_sway *= LONG_GLASS_FAR_SWAY
			HEAVY_PLATE:
				m.drive_speed *= HEAVY_PLATE_SPEED
	m.ids.sort()
	return m


## The mods for a horse carrying [param ids].
static func horse_mods(ids: Array) -> Mods:
	var m := Mods.new()
	for raw: Variant in ids:
		var id := StringName(str(raw))
		if not HORSE_IDS.has(id) or m.ids.has(id):
			continue
		m.ids.append(id)
		match id:
			DESTRIER:
				m.speed *= DESTRIER_SPEED
				m.lame *= DESTRIER_LAME
			COURSER:
				m.speed *= COURSER_SPEED
				m.lame *= COURSER_LAME
			WARHORSE:
				m.lame = 0.0
			HORSESHOE:
				m.lame *= HORSESHOE_LAME
	m.ids.sort()
	return m


static func is_rider_id(id: Variant) -> bool:
	return RIDER_IDS.has(StringName(str(id)))


static func is_horse_id(id: Variant) -> bool:
	return HORSE_IDS.has(StringName(str(id)))


## [param ids] as a rule carries them: known, once each, sorted, as Strings (JSON-safe).
static func clean(ids: Variant, horse := false) -> Array:
	var out: Array = []
	if not (ids is Array or ids is PackedStringArray):
		return out
	for raw: Variant in ids:
		var id := str(raw)
		if (is_horse_id(id) if horse else is_rider_id(id)) and not out.has(id):
			out.append(id)
	out.sort()
	return out
