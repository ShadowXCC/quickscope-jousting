extends GdUnitTestSuite
## The settings (v0.13.1): clamped on the way in, kept on disk, and never
## written back into the rifle.
##
## [b]Three of these four assertions are about not losing something.[/b] The
## settings file is the second small file this game writes from a screen, and it
## is written on every slider move - so a half-written one is a realistic thing
## to find on the next start, not a hypothetical. It gets
## [LocalProgressionStore]'s dance for the same reason that file does, and this
## suite is what holds the two to the same standard.
##
## [b]The fourth is about the thing a field-of-view setting could break.[/b] A
## hip override reaches [method RifleTuning.fov_for], which is the resource two
## peers resolve a shot against - and [code]rifle.tres[/code] is a [Resource],
## so a build that wrote the override into it would change the shot line for
## everybody on this machine until it was restarted, with nothing to say so. So
## the override is an argument, and this asserts it stays one.

const DIR := "user://tests"
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

var _path := ""


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	# A path per test, so a leaked file cannot make the next one pass.
	_path = "%s/settings_%d.json" % [DIR, Time.get_ticks_usec()]


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak", ".corrupt"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _store() -> LocalSettingsStore:
	var store := LocalSettingsStore.new(_path)
	assert_int(store.open()).is_equal(OK)
	return store


func _write(text: String) -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	assert_object(file).is_not_null()
	file.store_string(text)
	file.close()


# --- Clamping ---

## [b]On assignment, not on save[/b], which is what makes a hand-edited file and
## a dragged slider the same case.
func test_every_setting_is_clamped_on_the_way_in() -> void:
	var settings := GameSettings.new()

	settings.mouse_sensitivity = 4000.0
	assert_float(settings.mouse_sensitivity).is_equal(GameSettings.MOUSE_MAX)
	settings.mouse_sensitivity = -1.0
	assert_float(settings.mouse_sensitivity).is_equal(GameSettings.MOUSE_MIN)

	settings.stick_sensitivity = 100000.0
	assert_float(settings.stick_sensitivity).is_equal(GameSettings.STICK_MAX)
	settings.stick_sensitivity = 0.0
	assert_float(settings.stick_sensitivity).is_equal(GameSettings.STICK_MIN)

	settings.master_volume = 9.0
	assert_float(settings.master_volume).is_equal(GameSettings.VOLUME_MAX)
	settings.master_volume = -3.0
	assert_float(settings.master_volume).is_equal(GameSettings.VOLUME_MIN)

	settings.fov_hip = 179.0
	assert_float(settings.fov_hip).is_equal(GameSettings.FOV_MAX)
	settings.fov_hip = 1.0
	assert_float(settings.fov_hip).is_equal(GameSettings.FOV_MIN)


## The defaults are the numbers the game already played with, which is the whole
## claim that a player who never opens the menu plays the game M13 shipped.
func test_the_defaults_are_what_the_build_already_used() -> void:
	var settings := GameSettings.new()
	# Asked of the things that hold them rather than restated, so a number moved
	# in one place and not the other fails here instead of in a playtest.
	var player := auto_free(LocalPlayer.new()) as LocalPlayer
	assert_float(settings.fov_hip).is_equal(RIFLE.fov_hip)
	assert_float(settings.mouse_sensitivity).is_equal(player.mouse_sensitivity)
	assert_float(settings.stick_sensitivity).is_equal(player.stick_sensitivity)
	assert_float(settings.master_volume).is_equal(1.0)


func test_a_file_that_asks_for_nonsense_loads_as_the_nearest_legal_thing() -> void:
	_write('{"version": 1, "settings": {"fov_hip": 4000.0, "master_volume": -2.0}}')
	var store := _store()
	assert_float(store.settings.fov_hip).is_equal(GameSettings.FOV_MAX)
	assert_float(store.settings.master_volume).is_equal(GameSettings.VOLUME_MIN)


## A field that is not a number at all keeps its default rather than taking the
## load down - the discipline [method Loadout.from_dict] already keeps.
func test_a_field_of_the_wrong_type_keeps_its_default() -> void:
	_write('{"version": 1, "settings": {"fov_hip": {"nope": 1}, "mouse_sensitivity": "20"}}')
	var store := _store()
	assert_float(store.settings.fov_hip).is_equal(GameSettings.FOV_DEFAULT)
	assert_float(store.settings.mouse_sensitivity).is_equal(GameSettings.MOUSE_DEFAULT)


# --- The round trip ---

func test_a_first_run_has_no_file_and_is_not_an_error() -> void:
	var store := _store()
	assert_bool(FileAccess.file_exists(_path)).is_false()
	assert_float(store.settings.fov_hip).is_equal(GameSettings.FOV_DEFAULT)
	assert_bool(store.has_unsaved()).is_false()


func test_what_was_dialled_in_is_on_disk_and_comes_back() -> void:
	var store := _store()
	store.settings.mouse_sensitivity = 7.5
	store.settings.stick_sensitivity = 240.0
	store.settings.master_volume = 0.4
	store.settings.fov_hip = 103.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	assert_bool(FileAccess.file_exists(_path)).is_true()
	assert_bool(store.has_unsaved()).is_false()

	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_bool(reopened.settings.equals(store.settings)).is_true()
	assert_float(reopened.settings.fov_hip).is_equal(103.0)


## The previous file becomes the backup, which is what a flush interrupted
## halfway has to fall back to.
func test_a_second_save_leaves_the_first_as_a_backup() -> void:
	var store := _store()
	store.settings.fov_hip = 90.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	store.settings.fov_hip = 64.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)

	assert_bool(FileAccess.file_exists(_path + ".bak")).is_true()
	assert_bool(FileAccess.file_exists(_path + ".tmp")).is_false()
	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_float(reopened.settings.fov_hip).is_equal(64.0)


## The main file gone, the backup there: what [method LocalSettingsStore.open]
## falls back to.
func test_a_missing_file_is_recovered_from_the_backup() -> void:
	var store := _store()
	store.settings.fov_hip = 88.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	store.settings.fov_hip = 62.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	DirAccess.remove_absolute(_path)

	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	# The backup is the older of the two, which is the point: something is
	# recovered rather than everything being lost.
	assert_float(reopened.settings.fov_hip).is_equal(88.0)


# --- Corruption ---

## [b]Moved aside, not deleted and not reused.[/b] Refusing to save over it would
## mean a player whose file got corrupted could never save again; deleting it
## throws away something a person might want to look at.
func test_a_corrupt_file_is_set_aside_rather_than_lost() -> void:
	_write("{ this is not json")
	var store := LocalSettingsStore.new(_path)
	assert_int(store.open()).is_equal(ERR_FILE_CORRUPT)

	assert_bool(FileAccess.file_exists(_path + ".corrupt")).is_true()
	assert_bool(FileAccess.file_exists(_path)).is_false()
	# And the session carries on, on the defaults.
	assert_float(store.settings.fov_hip).is_equal(GameSettings.FOV_DEFAULT)

	store.settings.fov_hip = 70.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_float(reopened.settings.fov_hip).is_equal(70.0)


# --- The override that must not become a tuning change ---

## [b]The one assertion that is about netcode rather than about a file.[/b]
## [code]rifle.tres[/code] is a shared [Resource]: every rider on this machine
## holds the same instance, and the shot line is resolved against it at both
## ends. An override written into it rather than passed as an argument would
## silently retune the game for whoever changed their field of view.
func test_a_field_of_view_override_never_reaches_the_rifle() -> void:
	var before := RIFLE.fov_hip
	var wide := RIFLE.fov_for(0.0, GameSettings.FOV_MAX)
	var narrow := RIFLE.fov_for(0.0, GameSettings.FOV_MIN)
	assert_float(wide).is_equal_approx(GameSettings.FOV_MAX, 0.001)
	assert_float(narrow).is_equal_approx(GameSettings.FOV_MIN, 0.001)
	assert_float(RIFLE.fov_hip).is_equal(before)

	# And the aim scaling, which is the other caller.
	assert_float(RIFLE.aim_scale_for(0.0, GameSettings.FOV_MAX)).is_equal_approx(1.0, 0.0001)
	assert_float(RIFLE.fov_hip).is_equal(before)


## [b]The zoom is the mechanic, so it is locked.[/b] At full blend the hip
## cancels out of the arithmetic, which means a player on a 110 degree hip and a
## player on 60 look down the same scope at the same magnification - and the
## reticle, which measures against the live camera field of view, needs no
## change for either.
func test_the_scoped_field_of_view_is_the_same_whatever_the_hip_is() -> void:
	for hip: float in [GameSettings.FOV_MIN, GameSettings.FOV_DEFAULT, GameSettings.FOV_MAX]:
		assert_float(RIFLE.fov_for(1.0, hip)).is_equal_approx(RIFLE.fov_scoped, 0.001)


## Zero means "the rifle's own", which is what every caller that has no settings
## passes - the harnesses, the greybox previews and anything built before a
## store was opened.
func test_a_zero_override_is_the_rifles_own_number() -> void:
	for blend: float in [0.0, 0.25, 0.5, 1.0]:
		assert_float(RIFLE.fov_for(blend, 0.0)).is_equal_approx(RIFLE.fov_for(blend), 0.0001)
		assert_float(RIFLE.aim_scale_for(blend, 0.0)) \
			.is_equal_approx(RIFLE.aim_scale_for(blend), 0.0001)


## A wider hip means the same flick covers more of the world, so the scoped
## scale-down has to be deeper - otherwise the setting would quietly change how
## fast the rifle tracks, which is a competitive number rather than a comfort
## one.
func test_a_wider_hip_scales_the_scoped_aim_down_further() -> void:
	var wide := RIFLE.aim_scale_for(1.0, GameSettings.FOV_MAX)
	var narrow := RIFLE.aim_scale_for(1.0, GameSettings.FOV_MIN)
	assert_float(wide).is_less(narrow)
	# And both still slow the aim down rather than speeding it up.
	assert_float(wide).is_less(1.0)
	assert_float(narrow).is_less(1.0)


# --- Version 2 (M14) ---

## [b]A version 1 file is the same player with the new rows at how they ship.[/b] Nothing is
## lost on the way up, and the next save writes version 2 with the menus' memory beside it.
func test_a_version_1_file_migrates_to_the_current_version() -> void:
	_write('{"version": 1, "settings": {"mouse_sensitivity": 7.5, "stick_sensitivity": 240.0, "master_volume": 0.4, "fov_hip": 103.0}}')
	var store := _store()
	assert_int(store.loaded_version).is_equal(1)
	# Onto Counter-Strike's scale on the way up (version 4, M29): the same turn per inch.
	assert_float(store.settings.mouse_sensitivity).is_equal_approx(7.5 / 22.0, 1e-6)
	assert_float(store.settings.fov_hip).is_equal(103.0)
	assert_float(store.settings.music_volume).is_equal(GameSettings.MUSIC_DEFAULT)
	assert_bool(store.settings.intro_sting).is_true()
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))
	assert_int(int(saved["version"])).is_equal(LocalSettingsStore.VERSION)
	assert_bool(saved.has("menu")).is_true()
	assert_bool(saved.has("bindings")).is_true()


func test_a_version_2_file_loads_with_every_control_as_it_shipped() -> void:
	# Version 3 (M16) added the bindings; a file without them is every control as it shipped.
	_write('{"version": 2, "settings": {"invert_y": true}, "menu": {"host_port": 47999}}')
	var store := _store()
	assert_int(store.loaded_version).is_equal(2)
	assert_bool(store.settings.invert_y).is_true()
	assert_int(store.menu.host_port).is_equal(47999)
	assert_bool(store.bindings.is_default()).is_true()


func test_bindings_survive_a_restart() -> void:
	var store := _store()
	var up := InputEventKey.new()
	up.physical_keycode = KEY_UP
	store.bindings.bind(&"ride_sprint", up)
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var again := _store()
	assert_int((again.bindings.event_of(&"ride_sprint", Bindings.Column.KEYS) as InputEventKey).physical_keycode) \
		.is_equal(KEY_UP)


func test_every_new_field_round_trips() -> void:
	var store := _store()
	var s := store.settings
	s.invert_y = true
	s.scope_toggle = true
	s.music_volume = 0.2
	s.window_mode = GameSettings.WindowMode.BORDERLESS
	s.render_scale = 0.75
	s.vsync = false
	s.fps_cap = 90
	s.quality = GameSettings.Quality.LOW
	s.menu_background = GameSettings.MenuBackground.STILL
	s.text_size = 2
	s.plain_font = true
	s.colour_blind = true
	s.reduced_flashing = true
	s.intro_sting = false
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_bool(reopened.settings.equals(s)).is_true()
	assert_int(reopened.settings.fps_cap).is_equal(90)
	assert_float(reopened.settings.render_scale).is_equal(0.75)


func test_the_new_fields_refuse_nonsense_too() -> void:
	var s := GameSettings.new()
	s.fps_cap = 75
	assert_int(s.fps_cap).override_failure_message("a cap not on offer is no cap").is_equal(0)
	s.window_mode = 9
	assert_int(s.window_mode).is_equal(GameSettings.WindowMode.FULLSCREEN)
	s.text_size = -3
	assert_int(s.text_size).is_equal(0)
	s.render_scale = 4.0
	assert_float(s.render_scale).is_equal(GameSettings.RENDER_SCALE_MAX)
	var loaded := GameSettings.from_dict({"vsync": "yes", "quality": "high", "plain_font": 1})
	assert_bool(loaded.vsync).override_failure_message("a string keeps the default").is_true()
	assert_int(loaded.quality).is_equal(GameSettings.Quality.HIGH)
	assert_bool(loaded.plain_font).is_false()


## Reset to defaults resets one tab, not the whole file: a player putting the audio back has not
## asked to lose their aim.
func test_reset_resets_only_its_tab() -> void:
	var s := GameSettings.new()
	s.mouse_sensitivity = 3.0
	s.music_volume = 0.1
	s.colour_blind = true
	s.reset("Audio")
	assert_float(s.music_volume).is_equal(GameSettings.MUSIC_DEFAULT)
	assert_float(s.mouse_sensitivity).is_equal(3.0)
	assert_bool(s.colour_blind).is_true()
	s.reset()
	assert_float(s.mouse_sensitivity).is_equal(GameSettings.MOUSE_DEFAULT)
	assert_bool(s.colour_blind).is_false()


## Every field is on exactly one tab, so every field has a reset and a row.
func test_every_field_is_on_one_tab() -> void:
	var seen := {}
	for group: String in GameSettings.GROUPS:
		for field: String in GameSettings.GROUPS[group]:
			assert_bool(seen.has(field)).override_failure_message("%s is on two tabs" % field).is_false()
			seen[field] = true
			assert_bool(field in GameSettings.new()).override_failure_message("%s is not a field" % field).is_true()


# --- The menus' memory (M14) ---

func test_recent_hosts_are_newest_first_without_repeats_and_capped() -> void:
	var prefs := MenuPrefs.new()
	for i in 12:
		prefs.remember("10.0.0.%d" % i, 47910)
	prefs.remember("10.0.0.5", 47910)
	assert_int(prefs.recent.size()).is_equal(MenuPrefs.RECENT_MAX)
	assert_str(String(prefs.recent[0].address)).is_equal("10.0.0.5")
	var addresses := prefs.recent.map(func(r: Dictionary) -> String: return r.address)
	assert_int(addresses.count("10.0.0.5")).is_equal(1)


func test_a_favourite_is_starred_named_renamed_and_unstarred() -> void:
	var prefs := MenuPrefs.new()
	prefs.star("Castle", "192.168.1.20", 47910)
	prefs.star("", "192.168.1.21", 47911)
	assert_int(prefs.favourites.size()).is_equal(2)
	assert_str(String(prefs.favourites[1].name)).is_equal("192.168.1.21")
	prefs.star("Keep", "192.168.1.20", 47910)
	assert_int(prefs.favourites.size()).is_equal(2)
	assert_str(String(prefs.favourites[0].name)).is_equal("Keep")
	prefs.unstar("192.168.1.20", 47910)
	assert_int(prefs.favourite_index("192.168.1.20", 47910)).is_equal(-1)


func test_the_menus_memory_survives_the_file_and_drops_what_is_malformed() -> void:
	_write('{"version": 2, "settings": {}, "menu": {"recent": [{"address": "1.2.3.4", "port": 99999}, {"port": 5}, "junk"], "favourites": [{"name": "Home", "address": "5.6.7.8", "port": 47910}], "duel_tier": "emperor", "custom_rules": {"wins": 5}}}')
	var store := _store()
	assert_int(store.menu.recent.size()).is_equal(1)
	assert_int(int(store.menu.recent[0].port)).is_equal(65535)
	assert_str(String(store.menu.favourites[0].name)).is_equal("Home")
	assert_str(store.menu.duel_tier).is_equal("knight")
	assert_int(store.menu.custom().rounds_to_win).is_equal(5)
	store.menu.remember("9.9.9.9", 47910)
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(String(reopened.menu.recent[0].address)).is_equal("9.9.9.9")


func test_saved_threes_a_pass_become_five_once() -> void:
	# Decided at Start v0.20.2: three was the standard, so a page saved under it rides the new one.
	# A pass count that was not the old standard is kept, and so is everything else on the page.
	_write('{"version": 2, "settings": {}, "menu": {"custom_rules": {"rounds": 3, "wins": 5}, "room_rules": {"rounds": 3.0, "ammo": 1}, "couch_rules": {"rounds": 2}, "tourney": {"rounds": 3, "size": 8}}}')
	var store := _store()
	assert_int(store.menu.custom().rounds_per_pass).is_equal(MatchRules.STANDARD_ROUNDS)
	assert_int(store.menu.custom().rounds_to_win).is_equal(5)
	assert_int(store.menu.room().rounds_per_pass).is_equal(MatchRules.STANDARD_ROUNDS)
	assert_int(store.menu.room().ammo_mode).is_equal(MatchRules.AmmoMode.DRIP_CARRY)
	assert_int(store.menu.couch().rounds_per_pass).is_equal(2)
	assert_int(store.menu.tourney_config().rounds).is_equal(MatchRules.STANDARD_ROUNDS)
	assert_int(store.menu.tourney_config().size).is_equal(8)
	# Once: a 3 picked from now on is written beside the marker, and stays a 3.
	var three := store.menu.custom()
	three.rounds_per_pass = 3
	store.menu.custom_rules = three.to_dict()
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var reopened := LocalSettingsStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_int(reopened.menu.custom().rounds_per_pass).is_equal(3)
	assert_int(reopened.menu.room().rounds_per_pass).is_equal(MatchRules.STANDARD_ROUNDS)


func test_fresh_menus_ride_five_a_pass() -> void:
	var prefs := MenuPrefs.new()
	for rules: MatchRules in [prefs.custom(), prefs.room(), prefs.couch()]:
		assert_int(rules.rounds_per_pass).is_equal(MatchRules.STANDARD_ROUNDS)
	assert_int(prefs.tourney_config().rounds).is_equal(MatchRules.STANDARD_ROUNDS)
	assert_int(int(prefs.to_dict().get("standard_rounds", 0))).is_equal(MatchRules.STANDARD_ROUNDS)


# --- Version 4 (M29) ---

## [b]A version 3 file keeps its player's turn per inch[/b]: mouse aim goes onto Counter-Strike's
## scale by dividing by 22, before the new range can clamp it - 12, the old default, becomes the
## new default - and the new rows take theirs.
func test_a_version_3_file_moves_mouse_aim_onto_cs_scale() -> void:
	_write('{"version": 3, "settings": {"mouse_sensitivity": 12.0, "fov_hip": 90.0}, "bindings": {}}')
	var store := _store()
	assert_int(store.loaded_version).is_equal(3)
	assert_float(store.settings.mouse_sensitivity).is_equal_approx(12.0 / 22.0, 1e-6)
	assert_float(store.settings.mouse_sensitivity).is_equal_approx(GameSettings.MOUSE_DEFAULT, 0.01)
	assert_int(store.settings.mouse_dpi).is_equal(GameSettings.DPI_DEFAULT)
	assert_int(store.settings.couch_split).is_equal(GameSettings.CouchSplit.TOP_AND_BOTTOM)
	assert_str(store.settings.crosshair_preset()).is_equal("herald")
	# The largest old value lands inside the new range rather than at its stop.
	_write('{"version": 3, "settings": {"mouse_sensitivity": 40.0}}')
	assert_float(_store().settings.mouse_sensitivity).is_equal_approx(40.0 / 22.0, 1e-6)
	# And a version 4 file is read as it stands.
	_write('{"version": 4, "settings": {"mouse_sensitivity": 1.25}}')
	assert_float(_store().settings.mouse_sensitivity).is_equal(1.25)


func test_the_crosshair_survives_a_save_and_resets_on_its_own() -> void:
	var store := _store()
	store.settings.crosshair_colour = 2
	store.settings.apply_crosshair_preset("pinprick")
	store.settings.mouse_sensitivity = 2.0
	store.touch()
	assert_int(store.flush()).is_equal(OK)
	var again := _store()
	assert_int(again.settings.crosshair_colour).is_equal(2)
	assert_str(again.settings.crosshair_preset()).is_equal("pinprick")
	assert_bool(again.settings.crosshair_dot).is_true()
	again.settings.reset("Crosshair")
	assert_str(again.settings.crosshair_preset()).is_equal("herald")
	assert_int(again.settings.crosshair_colour).is_equal(0)
	assert_float(again.settings.mouse_sensitivity).is_equal(2.0)


func test_cm_per_360_is_cs_arithmetic() -> void:
	var s := GameSettings.new()
	s.mouse_sensitivity = 1.25
	s.mouse_dpi = 800
	# 360 / (0.022 x 1.25) = 13090.9 counts, / 800 = 16.36 in, = 41.6 cm.
	assert_float(s.cm_per_360()).is_equal_approx(41.56, 0.05)
	s.mouse_sensitivity = 0.55
	assert_float(s.cm_per_360()).is_equal_approx(94.45, 0.05)
