extends RefCounted
class_name GameSettings
## What a player has dialled in: aim speed, the mix, and how wide the world
## looks at the hip.
##
## [b]Four numbers, and every one of them is client-only.[/b] None of this
## crosses the wire and none of it reaches [code]sim/[/code]: sensitivity is a
## multiplier on the aim a device produces before it becomes
## [RiderInput], the volume is the Master bus, and the field of view is a hip
## override handed to [method RifleTuning.fov_for]. A peer with a 110 degree hip
## and a peer with 60 resolve exactly the same shot, because the scoped field of
## view is locked and the shot line is the rider's aim rather than the camera's.
##
## [b]Clamped on assignment rather than on save.[/b] The sliders, the file and
## anything a person types into the file by hand all go through the same
## setters, so there is one place a range is stated and no way into this object
## that avoids it. A file that asks for a sensitivity of 4000 loads as 40, which
## is a dialled-back setting rather than a refused save.
##
## The defaults are the values these numbers already had before there was a
## screen to change them: [member LocalPlayer.mouse_sensitivity],
## [member LocalPlayer.stick_sensitivity], [code]--volume[/code]'s default, and
## [member RifleTuning.fov_hip] in [code]resources/tuning/rifle.tres[/code]. So
## a player who never opens the menu plays the game M13 shipped.

const VERSION := 1

## Degrees of aim per 1000 units of mouse motion. See [LocalPlayer].
const MOUSE_MIN := 2.0
const MOUSE_MAX := 40.0
const MOUSE_DEFAULT := 12.0

## Degrees a second from a fully deflected stick.
const STICK_MIN := 45.0
const STICK_MAX := 540.0
const STICK_DEFAULT := 180.0

## The whole mix, as a linear level. [AudioMixer] converts it to decibels.
const VOLUME_MIN := 0.0
const VOLUME_MAX := 1.0
const VOLUME_DEFAULT := 1.0

## Vertical field of view at the hip, in degrees.
##
## [b]The ceiling is where the silhouette stops reading, not where the engine
## stops coping.[/b] docs/DESIGN.md's whole art direction is a rider at 500 m on
## a 1280x800 screen, and a vertical field of view is what maps degrees to
## pixels ([SplitscreenManager]). At 110 degrees that rider is about half the
## height it is at 75, which is the point past which this game is a different
## one. The floor is the other end of the same argument: below 60 the third
## person view is tighter than the barrier it has to judge.
const FOV_MIN := 60.0
const FOV_MAX := 110.0
const FOV_DEFAULT := 75.0

var mouse_sensitivity: float = MOUSE_DEFAULT:
	set(value):
		mouse_sensitivity = clampf(value, MOUSE_MIN, MOUSE_MAX)

var stick_sensitivity: float = STICK_DEFAULT:
	set(value):
		stick_sensitivity = clampf(value, STICK_MIN, STICK_MAX)

var master_volume: float = VOLUME_DEFAULT:
	set(value):
		master_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

var fov_hip: float = FOV_DEFAULT:
	set(value):
		fov_hip = clampf(value, FOV_MIN, FOV_MAX)


## A copy, so a screen can show a change without the live settings following it
## around.
func duplicate_settings() -> GameSettings:
	return GameSettings.from_dict(to_dict())


func equals(other: GameSettings) -> bool:
	return other != null \
		and is_equal_approx(mouse_sensitivity, other.mouse_sensitivity) \
		and is_equal_approx(stick_sensitivity, other.stick_sensitivity) \
		and is_equal_approx(master_volume, other.master_volume) \
		and is_equal_approx(fov_hip, other.fov_hip)


## Back to the defaults, in place: the live object the views are holding is the
## one that has to change.
func reset() -> void:
	mouse_sensitivity = MOUSE_DEFAULT
	stick_sensitivity = STICK_DEFAULT
	master_volume = VOLUME_DEFAULT
	fov_hip = FOV_DEFAULT


func copy_from(other: GameSettings) -> void:
	if other == null:
		return
	mouse_sensitivity = other.mouse_sensitivity
	stick_sensitivity = other.stick_sensitivity
	master_volume = other.master_volume
	fov_hip = other.fov_hip


func to_dict() -> Dictionary:
	return {
		"mouse_sensitivity": mouse_sensitivity,
		"stick_sensitivity": stick_sensitivity,
		"master_volume": master_volume,
		"fov_hip": fov_hip,
	}


## [b]Type-checked rather than converted, for the reason
## [method Loadout.from_dict] gives:[/b] this file is JSON a person may have
## edited, and [code]float()[/code] raises on a container. A field that is not a
## number keeps its default instead of taking the save down.
static func from_dict(data: Dictionary) -> GameSettings:
	var out := GameSettings.new()
	out.mouse_sensitivity = _number(data, "mouse_sensitivity", MOUSE_DEFAULT)
	out.stick_sensitivity = _number(data, "stick_sensitivity", STICK_DEFAULT)
	out.master_volume = _number(data, "master_volume", VOLUME_DEFAULT)
	out.fov_hip = _number(data, "fov_hip", FOV_DEFAULT)
	return out


static func _number(data: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = data.get(key, fallback)
	if value is float or value is int:
		return float(value)
	return fallback


## One line for a log, in the order the menu lists them.
func describe() -> String:
	return "mouse %.1f · stick %.0f°/s · volume %d%% · hip fov %.0f°" % [
		mouse_sensitivity, stick_sensitivity, master_volume * 100.0, fov_hip]
