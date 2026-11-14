extends RefCounted
class_name GameSettings
## What a player has dialled in: aim speed, the mix, and how wide the world
## looks at the hip - and from M14 everything else the Tinkerer offers
## (docs/UI_FLOW.md §4.6): invert and scope mode, six levels, the window, the
## render scale, vsync, a frame cap, a quality preset, the menu background, and
## the accessibility rows.
##
## [b]Every one of them is client-only.[/b] None of this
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

## Version 2 at M14: the four numbers of version 1 kept where they were, and
## every field after them added with its default - so a version 1 file loads as
## the same player with the new rows at how they ship. See [LocalSettingsStore].
const VERSION := 2

## Degrees of aim per 1000 units of mouse motion. See [LocalPlayer].
const MOUSE_MIN := 2.0
const MOUSE_MAX := 40.0
const MOUSE_DEFAULT := 12.0

## Degrees a second from a fully deflected stick.
const STICK_MIN := 45.0
const STICK_MAX := 540.0
const STICK_DEFAULT := 180.0

## A bus's level, linear. [AudioMixer] converts it to decibels.
const VOLUME_MIN := 0.0
const VOLUME_MAX := 1.0
const VOLUME_DEFAULT := 1.0
## The menu music ships under the rest: it plays for as long as somebody is reading a page.
const MUSIC_DEFAULT := 0.6

## Degrees of horizontal field of view at the hip.
const FOV_MIN := 60.0
const FOV_MAX := 110.0
const FOV_DEFAULT := 75.0

## 3D resolution per viewport. Was --render-scale only until M14.
const RENDER_SCALE_MIN := 0.5
const RENDER_SCALE_MAX := 1.0
const RENDER_SCALE_DEFAULT := 1.0

enum WindowMode { WINDOWED, BORDERLESS, FULLSCREEN }
enum Quality { LOW, MEDIUM, HIGH }
enum MenuBackground { LIVE, STILL }
## How much weather is drawn (M18): the rain and snow, the drops on the scope and the sway.
enum WeatherEffects { FULL, REDUCED, OFF }
## Frame caps offered, 0 for none.
const FPS_CAPS := [0, 30, 60, 90, 120, 144]
## Text size steps: small, medium, large (UiKit.TEXT_STEPS).
const TEXT_SIZES := 3

## The rows on each of the Tinkerer's tabs, which is what "Reset to defaults" resets.
const GROUPS := {
	"Controls": ["mouse_sensitivity", "stick_sensitivity", "invert_y", "scope_toggle"],
	"Audio": ["master_volume", "music_volume", "sfx_volume", "herald_volume", "ambience_volume",
		"menu_volume"],
	"Display": ["window_mode", "render_scale", "vsync", "fps_cap", "quality", "fov_hip",
		"menu_background", "weather_effects", "torch_shadows"],
	"Gameplay & accessibility": ["text_size", "plain_font", "colour_blind", "reduced_flashing",
		"intro_sting"],
}

# --- Controls ---

var mouse_sensitivity: float = MOUSE_DEFAULT:
	set(value):
		mouse_sensitivity = clampf(value, MOUSE_MIN, MOUSE_MAX)

var stick_sensitivity: float = STICK_DEFAULT:
	set(value):
		stick_sensitivity = clampf(value, STICK_MIN, STICK_MAX)

## Pitch the other way, mouse and stick alike.
var invert_y := false
## Scope on a press and off on the next, instead of held. The unscope-to-cycle rule still holds:
## the bolt works when the scope comes down, by a press or by the shot.
var scope_toggle := false

# --- Audio ---

var master_volume: float = VOLUME_DEFAULT:
	set(value):
		master_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

var music_volume: float = MUSIC_DEFAULT:
	set(value):
		music_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

## The world: rifles, hooves, hits. The Sfx bus.
var sfx_volume: float = VOLUME_DEFAULT:
	set(value):
		sfx_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

var herald_volume: float = VOLUME_DEFAULT:
	set(value):
		herald_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

var ambience_volume: float = VOLUME_DEFAULT:
	set(value):
		ambience_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

## The menus' clicks, ticks and airhorns.
var menu_volume: float = VOLUME_DEFAULT:
	set(value):
		menu_volume = clampf(value, VOLUME_MIN, VOLUME_MAX)

# --- Display ---

var window_mode: int = WindowMode.WINDOWED:
	set(value):
		window_mode = clampi(value, 0, WindowMode.size() - 1)

var render_scale: float = RENDER_SCALE_DEFAULT:
	set(value):
		render_scale = clampf(value, RENDER_SCALE_MIN, RENDER_SCALE_MAX)

var vsync := true

## Frames a second at most, one of [constant FPS_CAPS]; 0 for no cap.
var fps_cap: int = 0:
	set(value):
		fps_cap = value if FPS_CAPS.has(value) else 0

var quality: int = Quality.HIGH:
	set(value):
		quality = clampi(value, 0, Quality.size() - 1)

var fov_hip: float = FOV_DEFAULT:
	set(value):
		fov_hip = clampf(value, FOV_MIN, FOV_MAX)

## The joust behind the menus, or a still of the grounds (the Deck's fallback).
var menu_background: int = MenuBackground.LIVE:
	set(value):
		menu_background = clampi(value, 0, MenuBackground.size() - 1)

## The rain and snow, the drops on the scope, and the wind in the trees and the cloth (M18).
## Reduced halves the particles; the Low preset picks it. Off draws none of them. The weather's
## light - its sky, its fog, the lightning, the torches - is the world, and is always drawn.
var weather_effects: int = WeatherEffects.FULL:
	set(value):
		weather_effects = clampi(value, 0, WeatherEffects.size() - 1)

## Whether the torches nearest the cameras throw shadows (M18). Off on the Low preset.
var torch_shadows := true

# --- Gameplay & accessibility ---

## 0 small, 1 medium, 2 large: a whole step of the pixel faces either way.
var text_size: int = 1:
	set(value):
		text_size = clampi(value, 0, TEXT_SIZES - 1)

## Godot's own font in place of the gamer face, for legibility. Titles stay blackletter.
var plain_font := false
## Orange and blue lanes instead of red and blue.
var colour_blind := false
## No flashes, shakes or sparkles in the menus, and a quieter intro.
var reduced_flashing := false
var intro_sting := true


func duplicate_settings() -> GameSettings:
	return GameSettings.from_dict(to_dict())


func equals(other: GameSettings) -> bool:
	if other == null:
		return false
	var mine := to_dict()
	var theirs := other.to_dict()
	for field: String in mine:
		var a: Variant = mine[field]
		var b: Variant = theirs.get(field)
		if a is float and b is float:
			if not is_equal_approx(a, b):
				return false
		elif a != b:
			return false
	return true


## Every field back to how it ships, or only the fields on the Tinkerer tab `group`.
func reset(group := "") -> void:
	var fresh := GameSettings.new()
	var which: Array = Array(fields()) if group == "" else GROUPS.get(group, [])
	for field: String in which:
		set(field, fresh.get(field))


func copy_from(other: GameSettings) -> void:
	if other == null:
		return
	for field in fields():
		set(field, other.get(field))


## Every field's name, in the order they are written.
static func fields() -> PackedStringArray:
	var out := PackedStringArray()
	for group: String in GROUPS:
		out.append_array(GROUPS[group])
	return out


func to_dict() -> Dictionary:
	var out := {}
	for field in fields():
		out[field] = get(field)
	return out


## A field that is missing or of the wrong type keeps its default, rather than taking the load
## down - the discipline [method Loadout.from_dict] already keeps. Numbers go through the
## setters, so a file that asks for nonsense loads as the nearest legal thing.
static func from_dict(data: Dictionary) -> GameSettings:
	var out := GameSettings.new()
	for field in fields():
		if not data.has(field):
			continue
		var value: Variant = data[field]
		var current: Variant = out.get(field)
		if current is bool:
			if value is bool:
				out.set(field, value)
		elif current is int:
			if value is float or value is int:
				out.set(field, int(value))
		elif current is float:
			if value is float or value is int:
				out.set(field, float(value))
	return out


func describe() -> String:
	return "mouse %.1f · stick %.0f°/s · volume %d%% · hip fov %.0f° · music %d%% · %s · scale %.2f · text %d%s%s" % [
		mouse_sensitivity, stick_sensitivity, master_volume * 100.0, fov_hip, music_volume * 100.0,
		["windowed", "borderless", "fullscreen"][window_mode], render_scale, text_size,
		" · colour-blind" if colour_blind else "", " · reduced flashing" if reduced_flashing else ""]
