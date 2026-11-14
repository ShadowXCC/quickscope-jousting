extends GdUnitTestSuite
## The Armory, stood up headless (M8; a page from M14; reworked at M16).
##
## [b]This suite exists because of a bug nothing else could have caught.[/b] M8's preview cameras
## were once aimed with [method Node3D.look_at] before being added to the tree - an
## [code]ERR_FAIL_COND[/code] on a node outside it - so both silently kept pointing down their
## own -Z. A preview framed on empty space is exactly the kind of fault that survives to a
## release, so what is asserted here is the wiring a picture would show: that the camera looks at
## its subject, that the meshes carry the camo chosen, and that choosing one reaches the save.
##
## M16 swapped the two previews for one showcase ([ArmoryShowcase]) that closes in on the rifle
## when the Rifle picker has the focus, turned unlocks on, and added profiles and knighthood; the
## assertions below follow each of those to the save file.

const DIR := "user://tests"

var _path := ""
var _store: LocalProgressionStore
var _stack: MenuStack
var _page: ArmoryPage
var _mixer: AudioMixer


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
	_mixer = auto_free(AudioMixer.new()) as AudioMixer
	_mixer.dry = true
	_stack.add_child(_mixer)
	_stack.sound.use(_mixer)
	_page = ArmoryPage.new()
	_page.store = _store
	_stack.push(_page)


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak", ".corrupt"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _spinner(name: String) -> Button:
	return _page.row_named(name) as Button


func _knight_tab() -> void:
	_page.show_tab(ArmoryPage.TABS.find("Knight"))


func _step(name: String, by := 1) -> void:
	(_spinner(name).get_meta(&"step") as Callable).call(by)
	# The Profile spinner rebuilds the tab a frame later.
	if name == "Profile":
		await await_idle_frame()


func _earn(stat: StringName, count: int, bucket := StatSheet.PEOPLE) -> void:
	var ledger := StatSheet.new()
	ledger.add(bucket, StatSheet.DUEL, stat, count)
	_store.commit(0, ledger)


func _off_axis(camera: Camera3D, at: Vector3) -> float:
	var forward := -camera.global_transform.basis.z.normalized()
	var toward := (at - camera.global_position).normalized()
	return rad_to_deg(acos(clampf(forward.dot(toward), -1.0, 1.0)))


# --- The showcase ---

func test_the_showcase_has_its_own_world_a_camera_a_light_and_a_rider() -> void:
	var show := _page.showcase
	assert_object(show).is_not_null()
	# Its own world, or it would be lit by the attract joust around it.
	assert_bool(show.view.own_world_3d).is_true()
	assert_object(show.camera).is_not_null()
	assert_object(show.view.find_child("Sun", true, false)).is_not_null()
	assert_array(show.horse_meshes()).is_not_empty()
	assert_array(show.rider_meshes()).is_not_empty()
	assert_array(show.rifle_meshes()).is_not_empty()


func test_the_camera_has_the_rider_on_screen_and_the_rifle_in_close_up() -> void:
	var show := _page.showcase
	show.frame_on(ArmoryShowcase.Frame.WHOLE)
	show.settle()
	var rifle_part := show.rifle_meshes()[0]
	var from_whole := show.camera.global_position.distance_to(rifle_part.global_position)
	var whole := _off_axis(show.camera, show.stand.global_position + Vector3(0.0, 1.4, 0.0))
	assert_float(whole).override_failure_message("the whole frame is aimed %.1f degrees off the rider" % whole) \
		.is_less(show.camera.fov * 0.5)
	show.frame_on(ArmoryShowcase.Frame.RIFLE)
	show.settle()
	var rifle := show.rifle_meshes()[0]
	var off := _off_axis(show.camera, rifle.global_position)
	assert_float(off).override_failure_message("the close-up is aimed %.1f degrees off the rifle" % off) \
		.is_less(show.camera.fov * 0.5)
	# And close: the rifle is the subject, not a line across a horse - well under half as far as
	# the whole frame stands from it.
	assert_float(show.camera.global_position.distance_to(rifle.global_position)).is_less(from_whole * 0.5)


func test_focusing_the_rifle_picker_closes_in_and_the_horse_picker_backs_out() -> void:
	_spinner("Rifle").grab_focus()
	assert_int(_page.showcase.frame).is_equal(ArmoryShowcase.Frame.RIFLE)
	_spinner("Horse").grab_focus()
	assert_int(_page.showcase.frame).is_equal(ArmoryShowcase.Frame.WHOLE)


func test_the_rifle_and_plate_sit_where_the_arena_puts_them() -> void:
	# Read off seat.tscn, not copied: the showcase cannot drift from the lists.
	var mount := _page.showcase.stand.find_child("RifleMount", true, false) as Node3D
	assert_vector(mount.position).is_equal_approx(Vector3(0.22, 2.12, -0.42), Vector3.ONE * 0.001)
	assert_object(_page.showcase.stand.find_child("RifleArt", true, false)).is_not_null()


func test_the_showcase_wears_the_camo_the_profile_has_on() -> void:
	_earn(StatSheet.HEADSHOTS, 25)
	_earn(StatSheet.KILLS, 50)
	var horse := CamoLibrary.by_id(&"horse_woodland")
	var rifle := CamoLibrary.by_id(&"rifle_walnut")
	_store.set_loadout(0, Loadout.make(horse.id, rifle.id))
	_open()
	for pair: Array in [[_page.showcase.horse_meshes(), horse], [_page.showcase.rifle_meshes(), rifle]]:
		var camo: CamoDefinition = pair[1]
		var worn := 0
		for mesh: MeshInstance3D in pair[0]:
			var mat := mesh.material_override if mesh.material_override != null \
				else mesh.get_surface_override_material(FigureSpec.PAINTED_SURFACE)
			if mat is ShaderMaterial:
				worn += 1
				assert_object((mat as ShaderMaterial).get_shader_parameter(&"pattern")).is_same(camo.pattern)
		assert_int(worn).override_failure_message("nothing wears %s" % camo.id).is_greater(0)


func test_no_paint_really_is_no_shader() -> void:
	_store.set_loadout(0, Loadout.make(Loadout.BARE, Loadout.BARE))
	_open()
	for mesh: MeshInstance3D in _page.showcase.horse_meshes() + _page.showcase.rifle_meshes():
		assert_bool(mesh.material_override is ShaderMaterial).is_false()
		assert_object(mesh.material_override).is_not_null()


# --- Unlocks ---

func test_a_locked_camo_shows_its_progress_in_the_picker() -> void:
	_earn(StatSheet.HEADSHOTS, 12)
	_open()
	var items: Array = _spinner("Horse").get_meta(&"items")
	var woodland: Array = items.filter(func(i: Array) -> bool: return i[0] == &"horse_woodland")[0]
	# docs/UI_FLOW.md §4.5: "Woodland · 12/25 headshots".
	assert_str(String(woodland[1])).is_equal("Woodland · 12/25 headshots")


func test_stepping_onto_a_locked_camo_tries_it_on_and_saves_nothing() -> void:
	var worn := _store.loadout(0).horse
	var before := _mixer.cues_for(SoundBank.DENIED).size()
	_step("Horse")
	assert_str(String(UiKit.spinner_value(_spinner("Horse")))).is_equal("horse_woodland")
	assert_str(String(_store.loadout(0).horse)).is_equal(String(worn))
	assert_bool(_store.has_unsaved()).is_false()
	assert_int(_mixer.cues_for(SoundBank.DENIED).size()).is_greater(before)
	assert_str(_page.note_label.text).contains("0/25 headshots")
	# Tried on: the showcase wears it while the save does not.
	var shown := 0
	for mesh: MeshInstance3D in _page.showcase.horse_meshes():
		var mat := mesh.material_override
		if mat is ShaderMaterial and (mat as ShaderMaterial).get_shader_parameter(&"pattern") \
				== CamoLibrary.by_id(&"horse_woodland").pattern:
			shown += 1
	assert_int(shown).is_greater(0)


func test_an_earned_camo_is_marked_new_until_it_is_worn_and_reaches_the_file() -> void:
	_earn(StatSheet.HEADSHOTS, 25)
	_open()
	var items: Array = _spinner("Horse").get_meta(&"items")
	assert_str(String(items[1][1])).is_equal("Woodland · new")
	_step("Horse")
	assert_str(String(_store.loadout(0).horse)).is_equal("horse_woodland")
	assert_bool(_store.is_new(_store.seated(0), &"horse_woodland")).is_false()
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(String(reopened.loadout(0).horse)).is_equal("horse_woodland")


func test_every_picker_offers_bare_last_and_nothing_from_the_other_slot() -> void:
	for pair: Array in [["Horse", CamoDefinition.Slot.HORSE], ["Rifle", CamoDefinition.Slot.RIFLE]]:
		var items: Array = _spinner(pair[0] as String).get_meta(&"items")
		var fits := CamoLibrary.for_slot(pair[1] as CamoDefinition.Slot)
		assert_int(items.size()).is_equal(fits.size() + 1)
		for i in range(fits.size()):
			assert_str(String(items[i][0])).is_equal(String(fits[i].id))
		assert_str(String(items[-1][0])).is_equal(String(Loadout.BARE))


# --- Profiles ---

func test_the_profile_spinner_lists_every_profile_and_marks_the_seats() -> void:
	_store.create("Cador")
	_open()
	var items: Array = _spinner("Profile").get_meta(&"items")
	assert_int(items.size()).is_equal(3)
	assert_str(String(items[0][1])).ends_with("P1")
	assert_str(String(items[1][1])).ends_with("P2")
	assert_str(String(items[2][1])).is_equal("Cador")


func test_new_knight_makes_a_profile_and_opens_its_name() -> void:
	_knight_tab()
	_page.row_named("New").pressed.emit()
	assert_int(_store.count()).is_equal(3)
	assert_str(_page.profile_id()).is_equal(_store.profiles()[2].id)
	assert_str(_page.tab_name()).is_equal("Knight")
	# On disk at once.
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_int(reopened.count()).is_equal(3)


func test_new_knight_at_eight_is_refused() -> void:
	while _store.count() < ProgressionStore.MAX_PROFILES:
		_store.create()
	_open()
	var before := _mixer.cues_for(SoundBank.DENIED).size()
	_knight_tab()
	_page.row_named("New").pressed.emit()
	assert_int(_store.count()).is_equal(8)
	assert_int(_mixer.cues_for(SoundBank.DENIED).size()).is_greater(before)


func test_strike_out_asks_first_with_the_safe_answer_focused() -> void:
	var made := _store.create("Cador")
	_open()
	await _step("Profile", -1)
	assert_str(_page.profile_id()).is_equal(made.id)
	_knight_tab()
	_page.row_named("Delete").pressed.emit()
	var confirm := _stack.top() as ConfirmPage
	assert_object(confirm).is_not_null()
	await await_idle_frame()
	assert_str(String(get_viewport().gui_get_focus_owner().name)).is_equal("No")
	confirm.row_named("Yes").pressed.emit()
	assert_object(_store.profile(made.id)).is_null()
	assert_int(LocalProgressionStore.new(_path).count()).is_equal(2)


func test_the_last_profile_cannot_be_struck_out() -> void:
	_store.remove(_store.seat_id(1))
	_open()
	_knight_tab()
	_page.row_named("Delete").pressed.emit()
	assert_bool(_stack.top() is ConfirmPage).is_false()
	assert_int(_store.count()).is_equal(1)


func test_ride_as_this_makes_the_shown_profile_seat_ones() -> void:
	var made := _store.create("Cador")
	_open()
	await _step("Profile", -1)
	_knight_tab()
	_page.row_named("RideAs").pressed.emit()
	assert_str(_store.seat_id(0)).is_equal(made.id)
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(reopened.seat_id(0)).is_equal(made.id)


# --- Knighthood ---

func test_the_knight_tab_sets_an_honorific_and_reads_as_the_room_will() -> void:
	_page.show_tab(ArmoryPage.TABS.find("Knight"))
	_step("Honorific")
	assert_str(_store.seated(0).honorific).is_equal("Sir")
	var reads := _page.body.get_node("Reads") as Label
	assert_str(reads.text).is_equal("Sir Player 1, Prestige Squire")


func test_a_title_must_be_earned_to_be_worn() -> void:
	_page.show_tab(ArmoryPage.TABS.find("Knight"))
	var before := _mixer.cues_for(SoundBank.DENIED).size()
	_step("Title")
	assert_str(String(_store.title_of(0))).is_equal(String(TitleBook.STARTER))
	assert_int(_mixer.cues_for(SoundBank.DENIED).size()).is_greater(before)
	_earn(StatSheet.NOSCOPES, 1)
	_open()
	_page.show_tab(ArmoryPage.TABS.find("Knight"))
	_step("Title")
	assert_str(String(_store.title_of(0))).is_equal("lucky_peasant")


func test_renaming_reaches_the_file() -> void:
	_page.show_tab(ArmoryPage.TABS.find("Knight"))
	var field := UiKit.field_of(_page.body.get_node("Name") as Control)
	field.text = "Aldric"
	field.text_changed.emit("Aldric")
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(reopened.profile_name(0)).is_equal("Aldric")


# --- The record ---

func test_the_record_table_has_a_cell_for_every_counter_in_every_bucket() -> void:
	_page.show_tab(ArmoryPage.TABS.find("Record"))
	var grid := _page.body.get_node("Grid") as GridContainer
	assert_int(grid.columns).is_equal(1 + StatSheet.BUCKETS.size())
	assert_int(grid.get_child_count()).is_equal(grid.columns * (1 + StatSheet.KEYS.size()))


func test_the_record_shows_what_the_save_holds() -> void:
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.KILLS, 7)
	ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.KILLS, 2)
	_store.commit(0, ledger)
	_open()
	_page.show_tab(ArmoryPage.TABS.find("Record"))
	var grid := _page.body.get_node("Grid") as GridContainer
	var first := grid.columns * (1 + StatSheet.KEYS.find(StatSheet.KILLS))
	assert_str((grid.get_child(first) as Label).text).is_equal(StatSheet.label_of(StatSheet.KILLS))
	assert_str((grid.get_child(first + 1) as Label).text).is_equal("2")
	assert_str((grid.get_child(first + 2) as Label).text).is_equal("7")


# --- Sound ---

func test_stepping_is_audible() -> void:
	var before := _mixer.cues_for(SoundBank.UI_MOVE).size()
	await _step("Profile")
	assert_int(_mixer.cues_for(SoundBank.UI_MOVE).size()).override_failure_message(
		"stepping the profile made no sound").is_greater(before)
	before = _mixer.cues_for(SoundBank.UI_TICK).size()
	_page.back_button.pressed.emit()
	assert_int(_mixer.cues_for(SoundBank.UI_TICK).size()).override_failure_message(
		"the back button made no sound").is_greater(before)


func test_the_armory_works_with_no_mixer() -> void:
	_stack.sound.use(null)
	_step("Rifle", -1)
	assert_str(String(_store.loadout(0).rifle)).is_equal(String(Loadout.BARE))
