extends TabbedPage
class_name TinkererPage
## The Tinkerer (M14, docs/UI_FLOW.md §4.6): one Settings page, shared by the main menu and the
## pause menu, in four tabs. Every change applies at once (SettingsApply) and is written soon
## after - a second after the last change, and on the way out - so a dragged slider is one
## atomic write rather than seventy (v0.13.2's lesson).
##
## The command line still wins for the run and is not saved: --volume over Master, and
## --render-scale over the render scale (SettingsApply).

## A setting moved. The arena listens, to hand the per-player numbers to its views.
signal changed()

var store: LocalSettingsStore

var _flush_timer: Timer
## The cm/360 readout under the mouse rows (M29).
var _turn: Label


func _init() -> void:
	super._init()
	tabs = PackedStringArray(GameSettings.GROUPS.keys())


func _build() -> void:
	_flush_timer = Timer.new()
	_flush_timer.one_shot = true
	_flush_timer.wait_time = 1.0
	_flush_timer.process_callback = Timer.TIMER_PROCESS_IDLE
	_flush_timer.timeout.connect(flush)
	add_child(_flush_timer)
	super._build()
	closed.connect(flush)


func _exit_tree() -> void:
	flush()
	super._exit_tree()


func _settings() -> GameSettings:
	return store.settings if store != null else GameSettings.new()


func _build_tab(name: String) -> void:
	var s := _settings()
	match name:
		"Controls":
			# Counter-Strike's scale (M29), with the turn it makes beside it.
			_slider("Mouse aim", "mouse_sensitivity", GameSettings.MOUSE_MIN, GameSettings.MOUSE_MAX, 0.01,
				"%.2f", "Counter-Strike's scale: type in your CS number")
			var common := [400, 800, 1000, 1200, 1600, 2400, 3200, 6400]
			if not common.has(s.mouse_dpi):
				common.append(s.mouse_dpi)
				common.sort()
			var dpis := []
			for dpi: int in common:
				dpis.append([dpi, str(dpi)])
			_spin("Mouse DPI", "mouse_dpi", dpis, "Your mouse's DPI, for the turn shown below. Changes nothing else")
			_turn = add_text(_turn_text())
			_turn.name = "Turn"
			_slider("Scoped sensitivity", "scoped_sensitivity", GameSettings.SCOPED_MIN,
				GameSettings.SCOPED_MAX, 0.05, "%.2f×", "Aim speed through the glass, on top of the zoom's")
			_slider("Stick aim", "stick_sensitivity", GameSettings.STICK_MIN, GameSettings.STICK_MAX, 5.0, "%.0f°/s",
				"Degrees a second from a stick held all the way over")
			_check("Invert Y", "invert_y", "Pitch the other way, mouse and stick")
			_spin("Scope", "scope_toggle", [[false, "Hold"], [true, "Toggle"]],
				"Hold to scope, or press to scope and press again to come down")
			# Rebinding (M16): a page of its own, so it is there from the pause menu too.
			var labels := Lines.label("bindings")
			var bind := UiKit.button(labels[0], _open_bindings, labels[1])
			bind.name = "Bindings"
			add_row(bind)
			# The crosshair (M29): a page of its own too.
			var cross_labels := Lines.label("crosshair")
			var cross := UiKit.button(cross_labels[0], _open_crosshair, cross_labels[1])
			cross.name = "Crosshair"
			add_row(cross)
		"Audio":
			for row: Array in [["Master", "master_volume", "The whole mix"],
					["Music", "music_volume", "The menus' loop"],
					["Effects", "sfx_volume", "Rifles, hooves and hits"],
					["Herald", "herald_volume", "The herald's horn and the hit markers"],
					["Ambience", "ambience_volume", "Wind and the crowd"],
					["Menu sounds", "menu_volume", "Clicks, ticks and airhorns"]]:
				_percent(String(row[0]), String(row[1]), String(row[2]))
			if SettingsApply.volume_override >= 0.0:
				add_text("Master is held by --volume for this run.")
		"Display":
			_spin("Window", "window_mode", [[GameSettings.WindowMode.WINDOWED, "Windowed"],
				[GameSettings.WindowMode.BORDERLESS, "Borderless"],
				[GameSettings.WindowMode.FULLSCREEN, "Fullscreen"]], "How the game sits on the screen")
			_slider("Render scale", "render_scale", GameSettings.RENDER_SCALE_MIN,
				GameSettings.RENDER_SCALE_MAX, 0.05, "%.2f", "3D resolution per view. Lower is faster")
			if SettingsApply.render_override > 0.0:
				add_text("Held by --render-scale for this run.")
			_check("Vsync", "vsync", "Wait for the screen between frames")
			var caps := []
			for cap: int in GameSettings.FPS_CAPS:
				caps.append([cap, "Off" if cap == 0 else str(cap)])
			_spin("Frame cap", "fps_cap", caps, "Frames a second at most")
			_spin("Quality", "quality", [[GameSettings.Quality.LOW, "Low"],
				[GameSettings.Quality.MEDIUM, "Medium"], [GameSettings.Quality.HIGH, "High"]],
				"Low: no shadows, no multisampling. Shadows change from the next match")
			_slider("Hip field of view", "fov_hip", GameSettings.FOV_MIN, GameSettings.FOV_MAX, 1.0, "%.0f°",
				"How wide the world is at the hip. The scope's zoom is fixed")
			_spin("Menu background", "menu_background", [[GameSettings.MenuBackground.LIVE, "Live joust"],
				[GameSettings.MenuBackground.STILL, "Still"]], "Two bots jousting behind the menus, or a still")
			# The weather (M18). Low picks Reduced and no torch shadows; either can be changed after.
			_spin("Weather effects", "weather_effects", [[GameSettings.WeatherEffects.FULL, "Full"],
				[GameSettings.WeatherEffects.REDUCED, "Reduced"], [GameSettings.WeatherEffects.OFF, "Off"]],
				"Rain, snow, drops on the scope and sway. Low picks Reduced")
			_check("Torch shadows", "torch_shadows", "The nearest torches throw shadows. Off on Low")
			# First person (M29).
			_check("Viewmodel bob", "viewmodel_bob", "Your hands and rifle bob with the gait")
			_slider("Viewmodel field of view", "viewmodel_fov", GameSettings.VIEWMODEL_FOV_MIN,
				GameSettings.VIEWMODEL_FOV_MAX, 1.0, "%.0f°", "How large your hands and rifle look")
			_spin("Couch split", "couch_split", [[GameSettings.CouchSplit.TOP_AND_BOTTOM, "Top and bottom"],
				[GameSettings.CouchSplit.SIDE_BY_SIDE, "Side by side"]], "How two players share the screen")
		"Gameplay & accessibility":
			_spin("Menu text", "text_size", [[0, "Small"], [1, "Medium"], [2, "Large"]],
				"The menus' text, a whole step either way")
			_check("Plain font", "plain_font", "A plain face for everything but the titles")
			_check("Colour-blind lanes", "colour_blind", "Orange against blue. From the next match")
			_check("Reduced flashing", "reduced_flashing", "No flashes, shakes or sparkles. Lightning glows softly")
			_check("Intro sting", "intro_sting", "The emblem and the airhorn when the game starts")
	if s == null:
		return


func _slider(label: String, field: String, low: float, high: float, step: float, format: String,
		help_text: String) -> void:
	var row := UiKit.slider(label, float(_settings().get(field)), low, high, step, format,
		func(v: float) -> void: _change(field, v), help_text)
	add_row(row)


func _percent(label: String, field: String, help_text: String) -> void:
	var row := UiKit.slider(label, float(_settings().get(field)) * 100.0, 0.0, 100.0, 5.0, "%.0f%%",
		func(v: float) -> void: _change(field, v / 100.0), help_text)
	add_row(row)


func _check(label: String, field: String, help_text: String) -> void:
	add_row(UiKit.check(label, bool(_settings().get(field)), func(on: bool) -> void: _change(field, on),
		help_text))


func _spin(label: String, field: String, items: Array, help_text: String) -> void:
	add_row(UiKit.spinner(label, items, _settings().get(field), func(v: Variant) -> void: _change(field, v),
		help_text))


func _change(field: String, value: Variant) -> void:
	var s := _settings()
	s.set(field, value)
	# The Low preset picks the weather's cheaper settings too (decided at planning), as a preset
	# picks rather than locks: either can be turned back up afterwards. The rows are rebuilt to
	# show it - deferred, because this is a spinner's own callback (see show_tab).
	if field == "quality" and int(value) == GameSettings.Quality.LOW:
		s.weather_effects = GameSettings.WeatherEffects.REDUCED
		s.torch_shadows = false
		show_tab.call_deferred(tab, "Quality")
	SettingsApply.apply(s)
	if store != null:
		store.touch()
	if _flush_timer != null and _flush_timer.is_inside_tree():
		_flush_timer.start()
	if _turn != null and is_instance_valid(_turn) and field in ["mouse_sensitivity", "mouse_dpi"]:
		_turn.text = _turn_text()
	changed.emit()


## The mouse's turn, as CS players compare it (M29).
func _turn_text() -> String:
	var s := _settings()
	return "%.0f cm a full turn at %d DPI" % [s.cm_per_360(), s.mouse_dpi]


func _open_crosshair() -> void:
	var page := CrosshairPage.new()
	page.store = store
	page.key = &"crosshair"
	page.title = Lines.title("crosshair")
	page.discord = Lines.discord("crosshair")
	page.crumbs = crumbs + PackedStringArray(["Controls", "Crosshair"])
	page.changed.connect(func() -> void:
		if _flush_timer != null and _flush_timer.is_inside_tree():
			_flush_timer.start()
		changed.emit())
	open_over(page)


func _reset(name: String) -> void:
	_settings().reset(name)
	SettingsApply.apply(_settings())
	if store != null:
		store.touch()
	flush()
	changed.emit()


func _open_bindings() -> void:
	var page := BindingsPage.new()
	page.store = store
	page.key = &"bindings"
	page.title = Lines.title("bindings")
	page.discord = Lines.discord("bindings")
	page.crumbs = crumbs + PackedStringArray(["Controls", "Bindings"])
	open_over(page)


## Write the file if anything moved.
func flush() -> void:
	if store == null or not store.has_unsaved():
		return
	var err := store.flush()
	if err != OK:
		say("Could not save settings: error %d" % err)
