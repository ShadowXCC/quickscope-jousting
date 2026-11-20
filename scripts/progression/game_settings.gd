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

## Mouse aim on Counter-Strike's scale (M29): 0.022 degrees a count times this, so a CS player
## types in theirs. Until M29 it was degrees per 1000 counts (2 to 40, default 12); version 4 of the
## file divides that by 22 ([LocalSettingsStore]), which keeps a player's turn per inch. The default
## stays today's feel, about 94 cm a turn at 800 DPI (decided at Start M29). See [LocalPlayer].
const MOUSE_MIN := 0.05
const MOUSE_MAX := 10.0
const MOUSE_DEFAULT := 0.55
## The mouse's counts per inch, used only for the cm/360 shown beside the sensitivity (M29).
const DPI_MIN := 100
const DPI_MAX := 32000
const DPI_DEFAULT := 800
## A multiplier on the zoom-scaled aim while scoped (M29): [member LocalPlayer.scoped_aim_multiplier].
const SCOPED_MIN := 0.2
const SCOPED_MAX := 2.0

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

## The viewmodel's field of view in vertical degrees (M29; range and default settled at Start M29).
const VIEWMODEL_FOV_MIN := 50.0
const VIEWMODEL_FOV_MAX := 90.0
const VIEWMODEL_FOV_DEFAULT := 68.0
## How a couch pair shares the screen (M29): stacked by default, as decided at planning.
enum CouchSplit { TOP_AND_BOTTOM, SIDE_BY_SIDE }

## --- The crosshair (M29, the Crosshair sub-page of Controls) ---
##
## Sizes are in thousandths of the view's height, so a crosshair is the same shape in a
## splitscreen half and on a Deck. The colours are a short list, CS green first (the default,
## decided at Start M29).
const CROSSHAIR_COLOURS := [
	["Green", Color(0.25, 0.98, 0.30)], ["White", Color(0.97, 0.97, 0.95)],
	["Yellow", Color(1.0, 0.92, 0.25)], ["Cyan", Color(0.30, 0.92, 0.98)],
	["Red", Color(0.98, 0.28, 0.25)], ["Pink", Color(0.98, 0.45, 0.85)],
]
const CROSS_LENGTH_MIN := 2
const CROSS_LENGTH_MAX := 40
const CROSS_THICKNESS_MIN := 1
const CROSS_THICKNESS_MAX := 8
const CROSS_GAP_MIN := 0
const CROSS_GAP_MAX := 30
## The presets at the top of the page, by key into lines.json's names (medieval, decided at Start
## M29): [length, thickness, gap, dot, outline, dynamic]. The first is how the game ships.
const CROSSHAIR_PRESETS := {
	"herald": [12, 2, 6, false, true, true],
	"pinprick": [2, 2, 0, true, true, false],
	"lancer": [10, 2, 5, true, true, false],
	"banner": [22, 5, 8, false, true, true],
}
## The fields the Crosshair page edits and resets: kept out of [constant GROUPS], whose keys are
## the Tinkerer's tabs.
const CROSSHAIR := ["crosshair_colour", "crosshair_length", "crosshair_thickness",
	"crosshair_gap", "crosshair_dot", "crosshair_outline", "crosshair_dynamic"]

## The rows on each of the Tinkerer's tabs, which is what "Reset to defaults" resets.
const GROUPS := {
	"Controls": ["mouse_sensitivity", "stick_sensitivity", "invert_y", "scope_toggle",
		"mouse_dpi", "scoped_sensitivity"],
	"Audio": ["master_volume", "music_volume", "sfx_volume", "herald_volume", "ambience_volume",
		"menu_volume"],
	"Display": ["window_mode", "render_scale", "vsync", "fps_cap", "quality", "fov_hip",
		"menu_background", "weather_effects", "torch_shadows", "viewmodel_bob", "viewmodel_fov",
		"couch_split"],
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

var mouse_dpi: int = DPI_DEFAULT:
	set(value):
		mouse_dpi = clampi(value, DPI_MIN, DPI_MAX)

var scoped_sensitivity: float = 1.0:
	set(value):
		scoped_sensitivity = clampf(value, SCOPED_MIN, SCOPED_MAX)

# --- The crosshair (M29) ---

var crosshair_colour: int = 0:
	set(value):
		crosshair_colour = clampi(value, 0, CROSSHAIR_COLOURS.size() - 1)
var crosshair_length: int = 12:
	set(value):
		crosshair_length = clampi(value, CROSS_LENGTH_MIN, CROSS_LENGTH_MAX)
var crosshair_thickness: int = 2:
	set(value):
		crosshair_thickness = clampi(value, CROSS_THICKNESS_MIN, CROSS_THICKNESS_MAX)
var crosshair_gap: int = 6:
	set(value):
		crosshair_gap = clampi(value, CROSS_GAP_MIN, CROSS_GAP_MAX)
var crosshair_dot := false
var crosshair_outline := true
## The gap opens and closes with the cone and the sway; static never moves.
var crosshair_dynamic := true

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

## The hands bob with the gait (M29). The eye never does.
var viewmodel_bob := true
var viewmodel_fov: float = VIEWMODEL_FOV_DEFAULT:
	set(value):
		viewmodel_fov = clampf(value, VIEWMODEL_FOV_MIN, VIEWMODEL_FOV_MAX)
var couch_split: int = CouchSplit.TOP_AND_BOTTOM:
	set(value):
		couch_split = clampi(value, 0, CouchSplit.size() - 1)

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
	var which: Array = Array(fields()) if group == "" \
		else (CROSSHAIR if group == "Crosshair" else GROUPS.get(group, []))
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
	out.append_array(CROSSHAIR)
	return out


## Put [param preset]'s shape on the crosshair (M29), keeping the colour.
func apply_crosshair_preset(preset: String) -> void:
	var shape: Array = CROSSHAIR_PRESETS.get(preset, [])
	if shape.size() < 6:
		return
	crosshair_length = int(shape[0])
	crosshair_thickness = int(shape[1])
	crosshair_gap = int(shape[2])
	crosshair_dot = bool(shape[3])
	crosshair_outline = bool(shape[4])
	crosshair_dynamic = bool(shape[5])


## The preset the crosshair's shape matches, or "" for one of the player's own.
func crosshair_preset() -> String:
	for key: String in CROSSHAIR_PRESETS:
		var shape: Array = CROSSHAIR_PRESETS[key]
		if crosshair_length == int(shape[0]) and crosshair_thickness == int(shape[1]) \
				and crosshair_gap == int(shape[2]) and crosshair_dot == bool(shape[3]) \
				and crosshair_outline == bool(shape[4]) and crosshair_dynamic == bool(shape[5]):
			return key
	return ""


## The crosshair's colour.
func crosshair_rgb() -> Color:
	return (CROSSHAIR_COLOURS[crosshair_colour] as Array)[1] as Color


## Centimetres of mouse travel for a full turn at the hip (M29): the readout beside the
## sensitivity. 360 degrees over 0.022 a count times the sensitivity, over the counts an inch.
func cm_per_360() -> float:
	var counts := 360.0 / (0.022 * mouse_sensitivity)
	return counts / float(mouse_dpi) * 2.54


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
	return "mouse %.2f · stick %.0f°/s · volume %d%% · hip fov %.0f° · music %d%% · %s · scale %.2f · text %d%s%s" % [
		mouse_sensitivity, stick_sensitivity, master_volume * 100.0, fov_hip, music_volume * 100.0,
		["windowed", "borderless", "fullscreen"][window_mode], render_scale, text_size,
		" · colour-blind" if colour_blind else "", " · reduced flashing" if reduced_flashing else ""]
