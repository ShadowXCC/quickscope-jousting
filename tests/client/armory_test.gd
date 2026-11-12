extends GdUnitTestSuite
## The armory screen, stood up headless (M8).
##
## [b]This suite exists because of a bug nothing else could have caught.[/b] The
## preview cameras were positioned and then aimed with [method Node3D.look_at]
## before being added to the tree - and that call is an [code]ERR_FAIL_COND[/code]
## on a node outside the tree, so it did nothing and both cameras silently kept
## pointing down their own -Z. tools/armory_check.sh is headless and never opens
## this screen; tools/screenshot.sh would have shown it, but only to somebody
## looking. A preview framed on empty space is exactly the kind of fault that
## survives to a release.
##
## So what is asserted here is the wiring a picture would show: that the cameras
## look at their subject, that the meshes carry the camo that was chosen, and
## that choosing one reaches the save.

const ARMORY := "res://scenes/ui/armory.tscn"
const DIR := "user://tests"

var _path := ""
var _store: LocalProgressionStore
var _screen: Armory


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_path = "%s/armory_%d.json" % [DIR, Time.get_ticks_usec()]
	_store = LocalProgressionStore.new(_path)
	assert_int(_store.open()).is_equal(OK)

	_screen = auto_free(load(ARMORY).instantiate()) as Armory
	add_child(_screen)
	_screen.setup(_store)


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak", ".corrupt"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _view(which: String) -> SubViewport:
	return _screen.get_node("Backdrop/Panel/Tabs/Camo/Previews/%s/View" % which) as SubViewport


func _camera_in(view: SubViewport) -> Camera3D:
	for child in view.get_children():
		if child is Camera3D:
			return child as Camera3D
	return null


## Every mesh under [param view], however deep (M13).
##
## [b]It used to walk exactly two levels, and M13 made that wrong.[/b] The
## previews stood four primitives directly under the spin pivot; they now
## instance the real art through [MountArt] and [KitArt], which hang their own
## nodes under a holder that centres them on the pivot. Two levels found nothing
## and the suite went green on empty loops - a preview with no subject passes
## every assertion about what its subject wears.
func _meshes_in(view: SubViewport) -> Array[MeshInstance3D]:
	return ArtLibrary.meshes_under(view)


# --- The previews ---

func test_both_previews_have_a_camera_a_light_and_a_subject() -> void:
	for which: String in ["Horse", "Rifle"]:
		var view := _view(which)
		assert_object(view).override_failure_message(
			"%s preview is missing its SubViewport" % which).is_not_null()
		# Its own world, or it would be lit by whatever 3D is in the screen
		# around it - Boot is a Node3D.
		assert_bool(view.own_world_3d).is_true()
		assert_object(_camera_in(view)).override_failure_message(
			"%s preview has no camera" % which).is_not_null()
		assert_array(_meshes_in(view)).override_failure_message(
			"%s preview has nothing in it" % which).is_not_empty()


func test_each_preview_camera_has_its_subject_on_screen() -> void:
	# The regression. A camera that was never aimed points down -Z from wherever
	# it was put, which for both of these is about 140 degrees away from the
	# subject.
	#
	# Framing rather than an exact aim: each camera looks a little off the pivot
	# to centre a subject that is not symmetrical about it, so what has to be
	# true is that the subject is inside the field of view, not that it is dead
	# centre.
	for which: String in ["Horse", "Rifle"]:
		var camera := _camera_in(_view(which))
		var forward := -camera.global_transform.basis.z.normalized()
		var toward := (Vector3.ZERO - camera.global_position).normalized()
		var off := rad_to_deg(acos(clampf(forward.dot(toward), -1.0, 1.0)))
		assert_float(off).override_failure_message(
			"%s preview camera at %v is aimed %.1f degrees off its subject, outside its %.0f degree view"
			% [which, camera.global_position, off, camera.fov]).is_less(camera.fov * 0.5)


func test_the_subject_is_in_front_of_the_camera_and_not_behind_it() -> void:
	# Aim alone is not framing: a camera could face the origin from the wrong
	# side of it. Both subjects sit on the pivot at the origin.
	for which: String in ["Horse", "Rifle"]:
		var camera := _camera_in(_view(which))
		assert_float(camera.global_position.length()).override_failure_message(
			"%s preview camera is sitting on its subject" % which).is_greater(0.5)


func test_the_previews_wear_the_camo_the_profile_has_on() -> void:
	var horse := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[1]
	var rifle := CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE)[1]
	_store.set_loadout(0, Loadout.make(horse.id, rifle.id))
	_screen.setup(_store)

	# [b]Some of the meshes, not all of them, and that is M13 rather than a
	# weakening.[/b] The preview used to be four primitives that were all painted.
	# It is now the real rifle, which has furniture the camo deliberately never
	# touches ([method KitArt.painted_parts]: the grip, the magazine, the bolt and
	# the bipod stay dark, because that is what keeps a pattern legible on an
	# object 5 cm across), and the real horse, whose mane, hooves and eyes are a
	# second surface no camo reaches. So what has to be true is that the camo is
	# on the preview at all, and that nothing wearing a camo is wearing the wrong
	# one.
	for pair: Array in [["Horse", horse], ["Rifle", rifle]]:
		var camo: CamoDefinition = pair[1]
		var worn := 0
		for mesh: MeshInstance3D in _meshes_in(_view(pair[0] as String)):
			var material := mesh.material_override
			if not (material is ShaderMaterial):
				continue
			worn += 1
			assert_object((material as ShaderMaterial).get_shader_parameter(&"pattern")) \
				.is_same(camo.pattern)
		assert_int(worn).override_failure_message(
			"nothing in the %s preview wears the camo the profile has on" % pair[0]) \
			.is_greater(0)


func test_no_paint_really_is_no_shader() -> void:
	_store.set_loadout(0, Loadout.make(Loadout.BARE, Loadout.BARE))
	_screen.setup(_store)
	for which: String in ["Horse", "Rifle"]:
		for mesh: MeshInstance3D in _meshes_in(_view(which)):
			assert_bool(mesh.material_override is ShaderMaterial).override_failure_message(
				"%s preview painted a camo when none was asked for" % which).is_false()
			# But still a material: an unpainted mesh is the greybox, not a
			# default white.
			assert_object(mesh.material_override).is_not_null()


func test_the_rifle_preview_is_the_rifle_the_game_draws() -> void:
	# M13: the previews instance the real art instead of rebuilding primitives
	# from mount.tscn's and seat.tscn's numbers. The rifle is assertable here
	# because [KitArt] builds it from constants and loads nothing, so it stands
	# up in a headless test exactly as it does in the arena; the horse is not,
	# because [ArtLibrary] refuses to load a model on a machine with no window
	# and the preview falls back to the greybox - which is the same switch
	# --greybox throws, and is the reason the fallback still exists.
	var art := _view("Rifle").find_child("RifleArt", true, false) as Node3D
	assert_object(art).override_failure_message(
		"the rifle preview is not KitArt's rifle").is_not_null()
	assert_array(KitArt.painted_parts(art)).override_failure_message(
		"the preview rifle has no paintable metalwork").is_not_empty()


# --- The record table ---

func test_the_record_table_has_a_cell_for_every_counter_in_every_bucket() -> void:
	var grid := _screen.get_node("Backdrop/Panel/Tabs/Record/Grid") as GridContainer
	assert_int(grid.columns).is_equal(1 + StatSheet.BUCKETS.size())
	# A header row plus a row per counter, every row as wide as the grid.
	assert_int(grid.get_child_count()).is_equal(
		grid.columns * (1 + StatSheet.KEYS.size()))


func test_the_record_shows_what_the_save_holds() -> void:
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.KILLS, 7)
	ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.KILLS, 2)
	_store.commit(0, ledger)
	_screen.setup(_store)

	var grid := _screen.get_node("Backdrop/Panel/Tabs/Record/Grid") as GridContainer
	var row := StatSheet.KEYS.find(StatSheet.KILLS)
	var first := grid.columns * (1 + row)
	assert_str((grid.get_child(first) as Label).text).is_equal(
		StatSheet.label_of(StatSheet.KILLS))
	# Combined is the default view, so both splits are in these two numbers -
	# and the buckets stay in their own columns.
	var people := (grid.get_child(first + 1) as Label).text
	var practice := (grid.get_child(first + 2) as Label).text
	assert_str(people).is_equal("2")
	assert_str(practice).is_equal("7")


# --- Choosing ---

func test_choosing_a_camo_reaches_the_save_file() -> void:
	var picker := _screen.get_node("Backdrop/Panel/Tabs/Camo/Horse/Choice") as OptionButton
	var wanted := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[2]
	var index := -1
	for item in range(picker.item_count):
		if picker.get_item_text(item) == wanted.display_name:
			index = item
	assert_int(index).override_failure_message(
		"%s is not in the horse picker" % wanted.display_name).is_greater_equal(0)

	picker.selected = index
	picker.item_selected.emit(index)

	# In memory...
	assert_str(String(_store.loadout(0).horse)).is_equal(String(wanted.id))
	# ...and on disk, because the screen flushes on every change rather than on
	# the way out.
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(String(reopened.loadout(0).horse)).is_equal(String(wanted.id))


func test_every_picker_offers_bare_last_and_nothing_from_the_other_slot() -> void:
	for pair: Array in [["Horse", CamoDefinition.Slot.HORSE],
			["Rifle", CamoDefinition.Slot.RIFLE]]:
		var picker := _screen.get_node(
			"Backdrop/Panel/Tabs/Camo/%s/Choice" % pair[0]) as OptionButton
		var fits := CamoLibrary.for_slot(pair[1] as CamoDefinition.Slot)
		assert_int(picker.item_count).is_equal(fits.size() + 1)
		for item in range(fits.size()):
			assert_str(picker.get_item_text(item)).is_equal(fits[item].display_name)
		assert_str(picker.get_item_text(picker.item_count - 1)).contains("Bare")


func test_the_profile_selector_has_one_entry_per_local_slot() -> void:
	var picker := _screen.get_node("Backdrop/Panel/Profile/Choice") as OptionButton
	assert_int(picker.item_count).is_equal(ProgressionStore.SLOTS)


## [b]The armory makes a sound (v0.13.3).[/b] `UI_CONFIRM` was generated at M11
## and nothing played it, and this screen is the one where "every menu" is
## easiest to leave out: it has no focus ring, so the only thing worth marking
## is a choice actually being made - which on this screen is also the moment
## the save is written.
##
## A dry mixer, which is how every harness here reads back what would have been
## heard: AudioMixer.cues records a cue before deciding whether anybody is
## listening.
func test_choosing_a_camo_is_audible() -> void:
	var mixer := auto_free(AudioMixer.new()) as AudioMixer
	mixer.dry = true
	add_child(mixer)
	_screen.sound(mixer)

	var picker := _screen.get_node("Backdrop/Panel/Tabs/Camo/Rifle/Choice") as OptionButton
	var before := mixer.cues_for(SoundBank.UI_CONFIRM).size()
	picker.selected = 1
	picker.item_selected.emit(1)
	assert_int(mixer.cues_for(SoundBank.UI_CONFIRM).size()).override_failure_message(
		"picking a camo made no sound").is_greater(before)

	# Going back is a choice too, and the same sound.
	before = mixer.cues_for(SoundBank.UI_CONFIRM).size()
	(_screen.get_node("Backdrop/Panel/Back") as Button).pressed.emit()
	assert_int(mixer.cues_for(SoundBank.UI_CONFIRM).size()).override_failure_message(
		"the back button made no sound").is_greater(before)


## And with no mixer it still saves, which is every headless run in this project.
func test_the_armory_works_with_no_mixer() -> void:
	_screen.sound(null)
	var picker := _screen.get_node("Backdrop/Panel/Tabs/Camo/Rifle/Choice") as OptionButton
	picker.selected = 1
	picker.item_selected.emit(1)
	assert_str(String(_store.loadout(0).rifle)).is_not_empty()
