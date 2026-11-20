extends Resource
class_name RiderTuning
## Riding feel, as data. Starting values come from docs/DESIGN.md, "Riding";
## every one of them is expected to move during tuning, which is why none of
## them is written into [Rider].

@export_group("Throttle")
## Speed at a neutral throttle, in m/s.
@export var base_speed := 14.0
## Full brake and full sprint, in m/s.
@export var min_speed := 8.0
@export var max_speed := 18.0
## Gaining and losing speed, in m/s^2. Braking is the harder of the two, so
## stabilising for a long shot costs less time than recovering from it.
@export var accel := 6.0
@export var brake := 10.0

@export_group("Lateral")
## Top weave speed across the lane, in m/s.
@export var lateral_speed := 4.0
## How sharply the weave starts and stops, in m/s^2.
@export var lateral_accel := 8.0

@export_group("Lean")
## Leaning down behind the horse's neck for cover, in degrees either way.
@export var lean_max_deg := 25.0
## How fast the lean goes on and comes off, in degrees per second. Not in
## docs/DESIGN.md - 90 deg/s reaches full lean in about 0.28 s, slow enough to
## be a commitment and fast enough to answer a scope-in.
@export var lean_rate_deg := 90.0
## Fraction of weave speed given up at full lean.
@export var lean_lateral_penalty := 0.3

@export_group("Condition")
## What one wound costs in speed, as a fraction. docs/DESIGN.md: -25% max speed
## per wound, and the second wound kills, so this never stacks past once.
@export var wound_speed_penalty := 0.25
## What one hit on the horse costs in speed, as a fraction, and the worst the
## horse can get. docs/DESIGN.md: -20% each, stacking to a -60% floor, and the
## horse never dies.
@export var horse_speed_penalty := 0.20
@export var horse_penalty_floor := 0.60

@export_group("The second (M5)")
## How fast the plate swings across its arc, in degrees per second. Not in
## docs/DESIGN.md: 150 deg/s crosses the whole +/-60 degree arc in about 0.8 s,
## slow enough that where the plate already is matters and fast enough to answer
## a scope-in the second has seen coming.
@export var shield_swing_rate_deg := 150.0
## What one wound costs the plate's swing, as a fraction. docs/DESIGN.md's M5
## decision: a wound costs the second what it actually does, which is this and
## the glass.
@export var wound_shield_penalty := 0.40
## How far the ranged distance wanders, in metres at 500 m, before any wound.
## The glass is a rough instrument; it is the difference between "about 400" and
## a firing solution.
@export var glass_wander_m := 4.0
## What one wound adds to that wander, as a fraction.
@export var wound_glass_bonus := 1.5

@export_group("Aim")
## How far the aim may travel off the rails, in degrees. Generous on yaw so the
## TURN phase (M3) can be punished from the saddle. Pitch was -30 to +25 until
## M29, what a rifle at the chest could be brought to; in first person the aim
## is where the rider looks, so it goes to 85 each way, short of the poles where
## a yaw stops meaning anything.
@export var aim_yaw_limit_deg := 170.0
@export var aim_pitch_min_deg := -85.0
@export var aim_pitch_max_deg := 85.0


func lean_max() -> float:
	return deg_to_rad(lean_max_deg)


func lean_rate() -> float:
	return deg_to_rad(lean_rate_deg)


## Speed a throttle setting of -1..1 is asking for, with a degraded horse or a
## wounded rider scaling the whole band.
##
## [b]The band scales, not just its top.[/b] docs/DESIGN.md states the penalties
## as "-25% max speed", and taking that literally - scaling [member max_speed]
## alone - leaves a badly degraded rider with a floor above its ceiling, and a
## full brake faster than a full sprint. Scaling the band keeps braking a choice
## at every level of damage, which is the mechanic the number is there to tax.
func target_speed(throttle: float, scale: float = 1.0) -> float:
	var t := clampf(throttle, -1.0, 1.0)
	var wanted := lerpf(base_speed, max_speed, t) if t >= 0.0 else lerpf(base_speed, min_speed, -t)
	return wanted * clampf(scale, 0.0, 1.0)


## What a rider's speed is multiplied by, given what it and its horse have taken.
##
## The two penalties multiply rather than add: they are different things being
## damaged, and adding them lets a wound and three horse hits reach zero, which
## would be a horse that has died of a limp.
##
## [param lame] scales what each horse hit costs (M22: a Destrier 0.6, a Courser 2, a Warhorse 0).
func speed_scale(wounds: int, horse_hits: int, lame: float = 1.0) -> float:
	var rider_scale := maxf(0.0, 1.0 - wound_speed_penalty * float(maxi(0, wounds)))
	return rider_scale * horse_scale(horse_hits, lame)


## What hits on the horse cost, as a multiplier, floored so the horse is always
## rideable.
func horse_scale(horse_hits: int, lame: float = 1.0) -> float:
	var lost := minf(horse_speed_penalty * maxf(0.0, lame) * float(maxi(0, horse_hits)),
		horse_penalty_floor)
	return maxf(0.0, 1.0 - lost)


## What hits on the horse cost in handling: weave speed and weave acceleration.
##
## docs/DESIGN.md has the horse degrade "speed/handling" and gives one number
## for it, so this is that number applied twice rather than a second dial.
## Inventing an unspecified number is exactly how M2's sway ramp came to be
## wrong, and the right time to split them is after a playtest asks for it.
func handling_scale(horse_hits: int, lame: float = 1.0) -> float:
	return horse_scale(horse_hits, lame)


## How fast the second's plate swings, in radians per second, with a wound
## slowing it. See [method Rider._advance_shield].
func shield_swing_rate(wounds: int = 0) -> float:
	var scale := maxf(0.1, 1.0 - wound_shield_penalty * float(maxi(0, wounds)))
	return deg_to_rad(shield_swing_rate_deg) * scale


## How far a ranged distance may be out, in metres, at [param range_m].
##
## Scaled with the range because that is what a glass does: the same angular
## error is more metres the further away it is read. A wound widens it, which is
## the second half of what a wound costs a second.
func glass_wander(range_m: float, wounds: int = 0) -> float:
	var scale := 1.0 + wound_glass_bonus * float(maxi(0, wounds))
	return glass_wander_m * scale * maxf(0.0, range_m) / 500.0
