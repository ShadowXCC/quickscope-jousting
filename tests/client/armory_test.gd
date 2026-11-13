extends GdUnitTestSuite
## The Armory, stood up headless (M8; a page from M14).
##
## [b]This suite exists because of a bug nothing else could have caught.[/b] The preview cameras
## were once aimed with [method Node3D.look_at] before being added to the tree - an
## [code]ERR_FAIL_COND[/code] on a node outside it - so both silently kept pointing down their
## own -Z. A preview framed on empty space is exactly the kind of fault that survives to a
## release, so what is asserted here is the wiring a picture would show: that the cameras look at
## their subject, that the meshes carry the camo chosen, and that choosing one reaches the save.
##
## M14 moved the screen onto a page ([ArmoryPage]) and swapped its dropdowns for spinners a pad
## can step; the assertions are the same ones, against the new controls.

const DIR := "user://tests"

var _path := ""
var _store: LocalProgressionStore
var _stack: MenuStack
var _page: ArmoryPage


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_path = "%s/armory_%d.json" % [DIR, Time.get_ticks_usec()]
	_store = LocalProgressionStore.new(_path)
	assert_int(_store.open()).is_equal(OK)
	_open()


func _open() -> void:
	if _stack != null:
		_stack.free()
	_stack = auto_free(MenuStack.new()) as MenuStack
	add_child(_stack)
	_page = ArmoryPage.new()
	_page.store = _store
	_stack.push(_page)


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak", ".corrupt"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _view(which: String) -> SubViewport:
	return _page.previews.horse_view if which == "Horse" else _page.previews.rifle_view


func _camera_in(view: SubViewport) -> Camera3D:
	for child in view.get_children():
		if child is Camera3D:
			return child as Camera3D
	return null


func _spinner(name: String) -> Button:
	return _page.row_named(name) as Button


# --- The previews ---

func test_both_previews_have_a_camera_a_light_and_a_subject() -> void:
	for which: String in ["Horse", "Rifle"]:
		var view := _view(which)
		assert_object(view).is_not_null()
		# Its own world, or it would be lit by the attract joust around it.
		assert_bool(view.own_world_3d).is_true()
		assert_object(_camera_in(view)).is_not_null()
		assert_array(ArtLibrary.meshes_under(view)).override_failure_message(
			"%s preview has nothing in it" % which).is_not_empty()


func test_each_preview_camera_has_its_subject_on_screen() -> void:
	# Aimed once in the tree, a frame after it arrives.
	await await_idle_frame()
	for which: String in ["Horse", "Rifle"]:
		var camera := _camera_in(_view(which))
		var forward := -camera.global_transform.basis.z.normalized()
		var toward := (Vector3.ZERO - camera.global_position).normalized()
		var off := rad_to_deg(acos(clampf(forward.dot(toward), -1.0, 1.0)))
		assert_float(off).override_failure_message(
			"%s preview camera is aimed %.1f degrees off its subject" % [which, off]) \
			.is_less(camera.fov * 0.5)
		assert_float(camera.global_position.length()).is_greater(0.5)


func test_the_previews_wear_the_camo_the_profile_has_on() -> void:
	var horse := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[1]
	var rifle := CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE)[1]
	_store.set_loadout(0, Loadout.make(horse.id, rifle.id))
	_open()
	for pair: Array in [["Horse", horse], ["Rifle", rifle]]:
		var camo: CamoDefinition = pair[1]
		var worn := 0
		for mesh: MeshInstance3D in ArtLibrary.meshes_under(_view(pair[0] as String)):
			if mesh.material_override is ShaderMaterial:
				worn += 1
				assert_object((mesh.material_override as ShaderMaterial).get_shader_parameter(&"pattern")) \
					.is_same(camo.pattern)
		assert_int(worn).override_failure_message("nothing in the %s preview wears the camo" % pair[0]) \
			.is_greater(0)


func test_no_paint_really_is_no_shader() -> void:
	_store.set_loadout(0, Loadout.make(Loadout.BARE, Loadout.BARE))
	_open()
	for which: String in ["Horse", "Rifle"]:
		for mesh: MeshInstance3D in ArtLibrary.meshes_under(_view(which)):
			assert_bool(mesh.material_override is ShaderMaterial).is_false()
			assert_object(mesh.material_override).is_not_null()


func test_the_rifle_preview_is_the_rifle_the_game_draws() -> void:
	var art := _view("Rifle").find_child("RifleArt", true, false) as Node3D
	assert_object(art).is_not_null()
	assert_array(KitArt.painted_parts(art)).is_not_empty()


# --- The record ---

func test_the_record_table_has_a_cell_for_every_counter_in_every_bucket() -> void:
	_page.show_tab(1)
	var grid := _page.body.get_node("Grid") as GridContainer
	assert_int(grid.columns).is_equal(1 + StatSheet.BUCKETS.size())
	assert_int(grid.get_child_count()).is_equal(grid.columns * (1 + StatSheet.KEYS.size()))


func test_the_record_shows_what_the_save_holds() -> void:
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.KILLS, 7)
	ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.KILLS, 2)
	_store.commit(0, ledger)
	_open()
	_page.show_tab(1)
	var grid := _page.body.get_node("Grid") as GridContainer
	var first := grid.columns * (1 + StatSheet.KEYS.find(StatSheet.KILLS))
	assert_str((grid.get_child(first) as Label).text).is_equal(StatSheet.label_of(StatSheet.KILLS))
	assert_str((grid.get_child(first + 1) as Label).text).is_equal("2")
	assert_str((grid.get_child(first + 2) as Label).text).is_equal("7")


# --- Choosing ---

func test_stepping_a_camo_reaches_the_save_file() -> void:
	var horse := _spinner("Horse")
	assert_object(horse).is_not_null()
	var step: Callable = horse.get_meta(&"step")
	step.call(1)
	var chosen: StringName = UiKit.spinner_value(horse)
	assert_str(String(_store.loadout(0).horse)).is_equal(String(chosen))
	# On disk too: the page flushes on every change, not on the way out.
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(String(reopened.loadout(0).horse)).is_equal(String(chosen))


func test_every_picker_offers_bare_last_and_nothing_from_the_other_slot() -> void:
	for pair: Array in [["Horse", CamoDefinition.Slot.HORSE], ["Rifle", CamoDefinition.Slot.RIFLE]]:
		var items: Array = _spinner(pair[0] as String).get_meta(&"items")
		var fits := CamoLibrary.for_slot(pair[1] as CamoDefinition.Slot)
		assert_int(items.size()).is_equal(fits.size() + 1)
		for i in range(fits.size()):
			assert_str(String(items[i][0])).is_equal(String(fits[i].id))
		assert_str(String(items[-1][0])).is_equal(String(Loadout.BARE))


func test_the_profile_spinner_has_one_entry_per_local_slot() -> void:
	var items: Array = _spinner("Profile").get_meta(&"items")
	assert_int(items.size()).is_equal(ProgressionStore.SLOTS)


func test_stepping_a_camo_is_audible() -> void:
	var mixer := auto_free(AudioMixer.new()) as AudioMixer
	mixer.dry = true
	add_child(mixer)
	_stack.sound.use(mixer)
	var before := mixer.cues_for(SoundBank.UI_MOVE).size()
	(_spinner("Rifle").get_meta(&"step") as Callable).call(1)
	assert_int(mixer.cues_for(SoundBank.UI_MOVE).size()).override_failure_message(
		"stepping a camo made no sound").is_greater(before)
	before = mixer.cues_for(SoundBank.UI_TICK).size()
	_page.back_button.pressed.emit()
	assert_int(mixer.cues_for(SoundBank.UI_TICK).size()).override_failure_message(
		"the back button made no sound").is_greater(before)


func test_the_armory_works_with_no_mixer() -> void:
	_stack.sound.use(null)
	(_spinner("Rifle").get_meta(&"step") as Callable).call(1)
	assert_str(String(_store.loadout(0).rifle)).is_not_empty()
