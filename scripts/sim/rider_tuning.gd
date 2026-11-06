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

@export_group("Aim")
## How far the aim may travel off the rails, in degrees. Generous on yaw so the
## TURN phase (M3) can be punished from the saddle; pitch is bounded by what a
## rider can physically bring the rifle to.
@export var aim_yaw_limit_deg := 170.0
@export var aim_pitch_min_deg := -30.0
@export var aim_pitch_max_deg := 25.0


func lean_max() -> float:
	return deg_to_rad(lean_max_deg)


func lean_rate() -> float:
	return deg_to_rad(lean_rate_deg)


## Speed a throttle setting of -1..1 is asking for.
func target_speed(throttle: float) -> float:
	var t := clampf(throttle, -1.0, 1.0)
	if t >= 0.0:
		return lerpf(base_speed, max_speed, t)
	return lerpf(base_speed, min_speed, -t)
