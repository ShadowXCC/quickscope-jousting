extends RefCounted
class_name Spyglass
## The second's glass: what it reads, and how badly.
##
## docs/DESIGN.md gives the second a "range/mark" that paints the enemy and puts
## a range and lead readout on their primary's HUD, and M5 settled how: a glass
## held up, ranging whatever it is pointed at for as long as it is held. That is
## the trade the role turns on, because a glass up is a plate not swinging (see
## [method Rider._advance_shield]).
##
## [b]It is in [code]sim/[/code] and not in the HUD on purpose.[/b] What the
## glass reports is a function of the tick, the second's aim and its condition -
## so every peer derives the same reading, the host included, and a 2v2 check can
## assert on it without a window. The HUD only draws the number.
##
## [b]Nothing here is random.[/b] A glass is a rough instrument and the reading
## wanders, but it wanders as a pure function of the tick, exactly as the rifle's
## sway and spread do (see [Rifle]): two peers reading the same glass at the same
## tick get the same number, and a resimulation gets it again. An RNG would have
## to be replicated, rewound, and carried through a host migration.

## How far off the glass has to be pointed before it reads nothing, in radians.
## Wider than the rifle's magnetism radius: finding a rider is the easy half.
const ACQUIRE_ARC := 0.12

## Hertz of the wander, as [Rifle] states its sway. Slow enough that a reading
## settles while it is held and fast enough that a glanced-at range is rough.
const WANDER_HZ := 0.73


## One reading. Allocated per call, which is once a frame at most.
class Reading extends RefCounted:
	## Whether the glass found anybody at all.
	var found := false
	## Target id of the rider being ranged, or -1.
	var target := -1
	## Metres to it, as the glass reads them: the truth plus the wander.
	var range_m := 0.0
	## The truth, for the checks. Never shown to a player.
	var exact_m := 0.0
	## Metres of lead the primary's shot wants, across the line of sight.
	##
	## Positive means lead to the rider's right. A bolt is not a bullet in this
	## game - the shot is a hitscan - so this is the lead for the target's own
	## motion over the primary's reaction, not for a time of flight.
	var lead_m := 0.0

	func describe() -> String:
		if not found:
			return "no reading"
		return "%.0f m, lead %.1f m" % [range_m, lead_m]


## What the second in [param glass] reads, pointed where it is pointed.
##
## [param mounts] is the arena, as [member MatchSim.mounts]. Returns a reading
## that found nothing when the glass is down, the rider is dead, or there is
## nobody inside the arc.
static func read(glass: Rider, mounts: Dictionary, tick: int,
		tuning: RiderTuning) -> Reading:
	var out := Reading.new()
	if glass == null or glass.mount == null or not glass.is_occupied():
		return out
	if not glass.glass_up_at(tick) or not glass.is_alive_at(tick):
		return out

	var from: Vector3 = glass.pose_at(tick) * Hitboxes.HEAD_CENTRE
	var aim := Vector2(glass.aim_yaw, glass.aim_pitch)
	var heading: float = glass.mount.heading

	var best: Rider = null
	var best_off := INF
	for lane: int in mounts:
		if lane == glass.lane:
			continue
		var mount: Mount = mounts[lane]
		for seat: int in Hitboxes.SEATS:
			var target := mount.seat_at(seat) as Rider
			if target == null or not target.is_occupied() or not target.is_alive_at(tick):
				continue
			var off := _offset_to(target, tick, from, heading, aim)
			if off < best_off:
				best_off = off
				best = target
	if best == null or best_off > ACQUIRE_ARC:
		return out

	var centre: Vector3 = best.pose_at(tick) * ((Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5)
	out.found = true
	out.target = best.target_id()
	out.exact_m = from.distance_to(centre)
	out.range_m = out.exact_m + wander(tick, out.exact_m, glass.wounds_at(tick), tuning)
	out.lead_m = lead_for(best)
	return out


## How far the reading is off the truth, in metres.
##
## [b]A wound widens it, which is half of what a wound costs a second[/b] - the
## other half being a plate that swings more slowly. docs/DESIGN.md's M5
## decision: the wound hits what the rider actually does.
static func wander(tick: int, range_m: float, wounds: int, tuning: RiderTuning) -> float:
	if tuning == null:
		return 0.0
	var amplitude := tuning.glass_wander(range_m, wounds)
	return amplitude * sin(TAU * WANDER_HZ * float(tick) / NetworkTime.tickrate)


## Metres of lead across the line of sight that [param target]'s own weave is
## worth, for the primary to put on its reticle.
##
## Read off the target's lateral velocity rather than its gallop, because the
## gallop is along the shot line and moves the silhouette hardly at all - it is
## the weave that takes a chest off the reticle. Signed: positive means lead to
## the target's right.
static func lead_for(target: Rider) -> float:
	if target == null or target.mount == null:
		return 0.0
	return target.lateral_velocity * RailsPath.side_x_sign(target.side)


## How far off the glass's aim a rider sits, in radians.
static func _offset_to(target: Rider, tick: int, from: Vector3, heading: float,
		aim: Vector2) -> float:
	var centre: Vector3 = target.pose_at(tick) * ((Hitboxes.TORSO_A + Hitboxes.TORSO_B) * 0.5)
	var local := Basis.from_euler(Vector3(0.0, -heading, 0.0)) * (centre - from)
	var flat := Vector2(local.x, local.z).length()
	var wanted := Vector2(atan2(-local.x, -local.z), atan2(local.y, flat))
	return Vector2(wrapf(wanted.x - aim.x, -PI, PI), wanted.y - aim.y).length()
