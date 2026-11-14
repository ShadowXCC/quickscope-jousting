extends RefCounted
class_name SettingsApply
## Puts a [GameSettings] where each setting acts (M14, docs/UI_FLOW.md §4.6): the buses, the
## window, the frame cap, the quality preset, the lane colours and the menus' text. The
## Tinkerer calls [method apply] on every change, and Boot and the arena call it when they open
## the file - so "changes apply and save at once" is one function, not one per screen.
##
## [b]The command line still wins, and is not saved[/b]: --volume and --mute hold the Master
## bus, and --render-scale holds the 3D resolution, for the run ([member volume_override],
## [member render_override]). That is what keeps every check in tools/ independent of how the
## developer last left the sliders.
##
## The per-view numbers - sensitivity, invert, scope mode, field of view - are not here: each
## [PlayerView] takes them from the same object, because they belong to a player and not to
## the machine.

## The Master level the command line asked for, or a negative number for none.
static var volume_override := -1.0
## The render scale the command line asked for, or a negative number for none.
static var render_override := -1.0
## The quality preset in force, for the things built after this was applied (the sun, a view).
static var quality := GameSettings.Quality.HIGH
## The last settings applied, so a view built later can ask for its render scale.
static var current: GameSettings = null
## The weather settings in force (M18), read by [Weather] as it draws.
static var weather_effects := GameSettings.WeatherEffects.FULL
static var torch_shadows := true
## Reduced flashing, which from M18 also turns lightning into a soft glow (decided at planning:
## one switch covers every flash in the game).
static var calm := false


## How much of the weather's particles, drops and sway to draw: 1, a half, or none.
static func weather_scale() -> float:
	match weather_effects:
		GameSettings.WeatherEffects.REDUCED:
			return 0.5
		GameSettings.WeatherEffects.OFF:
			return 0.0
	return 1.0


## The bindings in force (M16), for a prompt that names a key: "ENTER — READY".
static var bindings := Bindings.new()


## Apply everything that belongs to the machine.
static func apply(settings: GameSettings) -> void:
	if settings == null:
		return
	current = settings
	AudioMixer.apply_levels(settings, volume_override < 0.0)
	if volume_override >= 0.0:
		AudioMixer.set_level(volume_override)
	quality = settings.quality as GameSettings.Quality
	weather_effects = settings.weather_effects as GameSettings.WeatherEffects
	torch_shadows = settings.torch_shadows
	calm = settings.reduced_flashing
	MountView.colour_blind = settings.colour_blind
	UiKit.settings = settings
	if DisplayServer.get_name() == "headless":
		# A headless run is a harness, and its timing is what the net checks rest on: a frame
		# cap somebody saved for their monitor has no business slowing one down.
		return
	Engine.max_fps = settings.fps_cap
	_window(settings.window_mode)
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)
	var root := Engine.get_main_loop() as SceneTree
	if root != null and root.root != null:
		root.root.msaa_3d = msaa()
		root.root.scaling_3d_scale = render_scale()
		UiKit.refit(root.root.get_visible_rect().size)


static func _window(mode: int) -> void:
	var want := DisplayServer.WINDOW_MODE_WINDOWED
	match mode:
		GameSettings.WindowMode.BORDERLESS:
			want = DisplayServer.WINDOW_MODE_FULLSCREEN
		GameSettings.WindowMode.FULLSCREEN:
			want = DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	var now := DisplayServer.window_get_mode()
	# Windowed covers maximised and minimised too: a player who maximised the window and then
	# opened the settings should not have it un-maximised under them.
	if want == DisplayServer.WINDOW_MODE_WINDOWED and now in [DisplayServer.WINDOW_MODE_MAXIMIZED,
			DisplayServer.WINDOW_MODE_MINIMIZED, DisplayServer.WINDOW_MODE_WINDOWED]:
		return
	if now != want:
		DisplayServer.window_set_mode(want)


## Put a player's remapped controls into the action map (M16). Boot and the arena call it when
## they open the settings file, and the Bindings page on every change.
static func apply_bindings(b: Bindings) -> void:
	if b == null:
		return
	bindings = b
	b.apply()


## The key to name in a prompt for `action`: the keyboard's, or the pad's for a pad player.
static func prompt(action: StringName, pad := false) -> String:
	return bindings.prompt(action, pad, Glyphs.last_family if Glyphs.last_family != "keyboard" else "xbox")


## 3D resolution per viewport: the command line's, else the setting's.
static func render_scale() -> float:
	if render_override > 0.0:
		return render_override
	return current.render_scale if current != null else 1.0


## Multisampling for the quality in force. Medium and High keep the 2x the project ships with.
static func msaa() -> Viewport.MSAA:
	return Viewport.MSAA_DISABLED if quality == GameSettings.Quality.LOW else Viewport.MSAA_2X


## Whether the sun casts shadows: not on Low.
static func shadows() -> bool:
	return quality != GameSettings.Quality.LOW


## Two splits on High (the M11 Deck decision), one on Medium.
static func shadow_mode() -> DirectionalLight3D.ShadowMode:
	return DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality == GameSettings.Quality.HIGH \
		else DirectionalLight3D.SHADOW_ORTHOGONAL
