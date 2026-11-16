extends Resource
class_name RifleTuning
## The rifle, as data. Starting values from docs/DESIGN.md, "Rifle &
## quickscoping"; everything here is expected to move during tuning, which is
## why none of it is written into [Rifle].
##
## The accuracy curve is the whole game: a wide cone at the hip, a spike of
## perfect accuracy as the scope settles, then sway-governed precision if you
## hold it. Three numbers decide how that feels - [member snap_start_ms],
## [member snap_end_ms] and [member sway_amp_deg] - and they are the three to
## reach for first.

@export_group("Scope")
## How long the rifle takes to come up, in milliseconds.
@export var scope_in_ms := 260.0
## The snap window, measured from the moment scoping starts. Inside it a shot is
## perfectly accurate: no cone, no sway. This is the classic CoD quickscope and
## the reason a controller stays competitive.
##
## docs/DESIGN.md specifies 180-300. The close was brought in to 280 after the
## first playtest reported the window feeling generous - it now ends as the
## scope finishes seating ([member scope_in_ms]), which is what firing "as it
## settles" should mean. The bigger part of that fix was
## [member sway_ramp_ms] below.
@export var snap_start_ms := 180.0
@export var snap_end_ms := 280.0
## Unscoped and scoped field of view, in degrees. 75 to 14 is about 5.4x, which
## is what makes a rider readable at 500 m.
@export var fov_hip := 75.0
@export var fov_scoped := 14.0

@export_group("Accuracy")
## Hipfire cone half-angle, in degrees. Shots land uniformly within it.
@export var hipfire_cone_deg := 6.0
## How far the aim wanders once the snap window has closed, in degrees, at a
## full gallop.
##
## Not in docs/DESIGN.md, which only says "full gallop sway applies", so the
## number is chosen from what it has to mean at each pass separation. At 0.22
## degrees a torso (0.64 m) is about one sway-width wide at 140 m and a sixth of
## one at 500 m - so holding the scope is a close-range tool, the snap window is
## the long-range one, and braking (below) is what buys a long held shot.
@export var sway_amp_deg := 0.22
## Sway as a fraction of [member sway_amp_deg] at a full brake and a full
## sprint. Braking to stabilise for a long shot is the mind-game layer in
## docs/DESIGN.md, "Riding", and this is the number that pays for it.
@export var sway_at_min_speed := 0.35
@export var sway_at_max_speed := 1.0
## How long sway takes to reach full strength after the snap window closes, in
## milliseconds.
##
## [b]This is the trailing edge of the snap window, and the first playtest
## caught it being far too soft.[/b] It started at 400 ms, chosen so that "a
## shot a hair late is punished a little rather than completely" - which read as
## generous and was: at 490 m a shot 50 ms late still landed inside the chest,
## and one 68 ms late was still a hit. Early shots meanwhile ate the full cone
## and missed by metres, so the curve punished one side and not the other, and
## the natural thing to do - wait until the scope feels settled - always landed
## in the free band. Measured, the perfect band was 188 ms wide rather than the
## 120 ms the window claims.
##
## At 130 ms the band is 122 ms, nearly all of it the window itself, and a shot
## 30 ms late is already an edge case. The window now has two edges instead of
## one.
@export var sway_ramp_ms := 130.0
## Sway frequencies, in Hz, two per axis and deliberately incommensurate so the
## pattern never visibly repeats. Slow enough to be tracked and led.
@export var sway_yaw_hz := Vector2(0.37, 0.93)
@export var sway_pitch_hz := Vector2(0.53, 1.17)

@export_group("Bolt")
## Bolt cycle, in milliseconds: the floor on how fast shots can come.
@export var bolt_cycle_ms := 900.0

@export_group("Aim assist")
## Reticle magnetism, applied client-side on the local player's own view - see
## [AimAssist] for why that is the only place it can go.
##
## How near the aim has to come to a target before magnetism does anything, in
## degrees.
@export var magnetism_radius_deg := 3.5
## How hard the aim is pulled toward a target at the centre of that radius, in
## degrees per second.
@export var magnetism_pull_deg := 3.0
## Multiplier on the pull inside the snap window, which is where
## docs/DESIGN.md wants the strength to ramp.
@export var magnetism_window_boost := 3.0
## How much slower incoming aim input moves while crossing a target, 0 to 1.
## Friction is what makes a target feel like it has weight on a stick; the pull
## alone feels like the game is aiming for you.
@export var magnetism_friction := 0.45

@export_group("Geometry")
## Where the shot starts and where the scope looks from, in rider-local space.
##
## [b]One point, not two.[/b] docs/DESIGN.md makes the scope true first person,
## so putting the camera and the muzzle in the same place means what the scope
## sees is exactly where the bullet starts, with no parallax to explain away at
## the 140 m crossing. Local +X is away from the tilt on both lanes (see
## [RailsPath]), so this sits on the rifle shoulder, reaching across the horse's
## neck the way a lance would.
@export var sight_offset := Vector3(0.22, 2.12, -0.42)

## Where the sight sits when the primary is standing in the stirrups, shooting
## over a second seated in front of it (M5).
##
## [b]Above that rider's silhouette, which is what fixes the height.[/b] A
## crouched second tops out at 2.53 m (see [constant Hitboxes.SEAT_OFFSETS]), so
## the sight clears it at 2.70 m with room for the scope body. Without this the
## primary would spend every quickscope looking at the back of its own teammate -
## and worse, would be resolving a shot line that starts inside them.
##
## [b]It is the rifle that comes up, not the rider.[/b] 2.70 m is still below the
## primary's own head at 2.86 m, so this is a rider holding over its teammate
## rather than standing clear of the saddle - which is the only way the primary
## can both see past the screen and stay behind it. Raising the body instead
## would lift its chest above the screen, and a rider cannot both look over
## somebody and hide behind them.
##
## The lateral and fore-aft offsets are unchanged: holding the rifle higher does
## not move it along the horse.
@export var sight_offset_raised := Vector3(0.22, 2.70, -0.42)
## How far a shot is traced, in metres. Longer than the 700 m lane so a shot
## down the full length of it still resolves against the far end.
@export var max_range_m := 900.0

@export_group("Lag compensation")
## How far back the host will rewind a target to resolve a shot, in
## milliseconds. docs/DESIGN.md caps this at 250 ms deliberately: it bounds how
## stale a victim's position may be, which is the same thing as bounding the
## "shot me after I got behind cover" unfairness a high-ping shooter can inflict.
@export var rewind_window_ms := 250.0
## How far the shooter's own report of its scope state may differ from the
## host's record for that tick, in milliseconds, before the host uses its own.
##
## Unlike the aim, this is worth checking: scope state is held across many
## ticks, so a client claiming a snap window it never entered is detectable,
## while absorbing the odd lost input tick. The aim itself is not checked
## against anything, because aim is player input - a client that reports an aim
## it "really had" and one running an aimbot send identical messages, and
## pretending otherwise would only cost honest players their flicks.
@export var max_scope_mismatch_ms := 50.0

@export_group("Ammo")
## The most any rider can ever hold, gear and all. Not what a rider holds: that is the full
## chamber, [method MatchSim.chamber_size] - five a pass by default (v0.20.2). The two above it are
## headroom for the Long Road's chamber gear (M22: Bigger chamber, Glass cannon).
@export var ammo_cap := 7
## The closing distances at which one more round is chambered under the drip rules - one round per
## threshold per pass. See [AmmoEconomy]. One mark just inside each step of the pass ladder
## (500 / 380 / 280 / 200 / 140 m, decided at v0.20.2), so a full pass earns five and each pass down
## the ladder earns one fewer: 5, 4, 3, 2, 1.
@export var chamber_thresholds_m: PackedFloat32Array = PackedFloat32Array([450.0, 350.0, 250.0, 180.0, 120.0])

@export_group("Condition")
## What a wound adds to scope sway, as a fraction. docs/DESIGN.md: +60%.
@export var wound_sway_bonus := 0.6
## What a wound adds to the bolt cycle, as a fraction. docs/DESIGN.md: +20%.
@export var wound_bolt_bonus := 0.2
## A graze: docs/DESIGN.md calls it a "minor scope sway spike", so it is a
## multiplier that lands at full strength and fades.
##
## 0.8 nearly doubles the sway at the moment of the hit and is gone inside a
## bolt cycle, which makes it a spoiled shot rather than a lasting penalty - a
## limb hit should cost the opponent their next round, not their pass.
@export var graze_sway_bonus := 0.8
@export var graze_decay_ms := 700.0


func scope_in_seconds() -> float:
	return scope_in_ms * 0.001


func snap_start_seconds() -> float:
	return snap_start_ms * 0.001


func snap_end_seconds() -> float:
	return snap_end_ms * 0.001


func bolt_cycle_seconds() -> float:
	return bolt_cycle_ms * 0.001


func rewind_window_seconds() -> float:
	return rewind_window_ms * 0.001


## How much a rider's condition multiplies its scope sway by, at [param tick].
##
## A pure function of the tick and the ticks the damage landed on, which is what
## lets the shooter and the host derive the same shot line for a shot fired
## around the moment a hit landed. See [Damage].
##
## [param wound_share] is how much of the wound bonus applies (M22: Steady hands halves it).
func condition_sway_scale(tick: int, wounds: int, graze_tick: int, wound_share: float = 1.0) -> float:
	var scale := 1.0 + wound_sway_bonus * wound_share * float(maxi(0, wounds))
	if graze_tick >= 0 and tick >= graze_tick:
		var decay := maxf(1.0, graze_decay_ms * 0.001 * NetworkTime.tickrate)
		var fade := clampf(1.0 - float(tick - graze_tick) / decay, 0.0, 1.0)
		scale += graze_sway_bonus * fade
	return scale


## Field of view at a given scope progress, 0 unscoped to 1 fully scoped.
##
## Interpolated in magnification rather than in degrees. Lerping the angle
## itself spends most of the animation in the wide end and then lurches through
## the last few degrees, because what the eye reads is the zoom factor, and that
## goes as one over the tangent of half the angle.
##
## In the tuning resource rather than in [CameraRig] because two places need the
## same number: the camera, to zoom, and [LocalPlayer], to scale aim sensitivity
## by the zoom so that a mouse moves the same number of pixels whether scoped or
## not.
##
## [b][param hip_override] is a player's field-of-view setting, and 0 means "the
## rifle's own" (v0.13.1).[/b] Both callers of this are client-side - the camera
## and the local player's aim scaling - so an override cannot reach the shot
## line, cannot differ between two accounts of one shot, and is never written
## back into the resource. See [GameSettings].
##
## [b][member fov_scoped] stays locked whatever the override is[/b], which falls
## out of the arithmetic rather than being asserted: at full blend the zoom is
## exactly [code]tan(hip) / tan(scoped)[/code], so the hip cancels and the
## answer is [member fov_scoped] for any hip at all. The zoom is the mechanic
## this game is named after; what a player gets to choose is how wide the world
## is while the rifle is down.
func fov_for(blend: float, hip_override: float = 0.0) -> float:
	var hip_deg := hip_override if hip_override > 0.0 else fov_hip
	var hip := deg_to_rad(hip_deg) * 0.5
	var scoped := deg_to_rad(fov_scoped) * 0.5
	if tan(scoped) <= 0.0:
		return hip_deg
	var zoom := lerpf(1.0, tan(hip) / tan(scoped), clampf(blend, 0.0, 1.0))
	return rad_to_deg(2.0 * atan(tan(hip) / zoom))


## How much slower the aim should move at a given scope progress, if the view is
## to travel the same distance across the screen for the same input.
## [param hip_override] has the same meaning as in [method fov_for], and has to
## be passed through: a player on a 110 degree hip covers more of the world with
## the same flick, so the scoped reading is measured against the field of view
## they actually ride with rather than the resource's.
func aim_scale_for(blend: float, hip_override: float = 0.0) -> float:
	var hip := tan(deg_to_rad(hip_override if hip_override > 0.0 else fov_hip) * 0.5)
	if hip <= 0.0:
		return 1.0
	return tan(deg_to_rad(fov_for(blend, hip_override)) * 0.5) / hip
