extends GdUnitTestSuite
## The save file (M8): what goes in comes back out, and a bad file costs nothing.
##
## [b]This is M8's done-when, as a unit test.[/b] "Stats persisting" is one of
## the two things the milestone is measured by, and the net check proves it
## end to end through a real match - but a round trip through a real file is the
## part that can be tested in milliseconds, so it is tested exhaustively here
## and once there.
##
## [b]The failures worth defending against are the ones that lose data.[/b] A
## save written over itself and then interrupted, a file somebody edited into
## invalid JSON, and an id naming a camo a later build removed. None of those may
## end with an empty record or a crash.

const DIR := "user://tests"

var _path := ""


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	# A path per test, so a leaked file cannot make the next one pass.
	_path = "%s/progression_%d.json" % [DIR, Time.get_ticks_usec()]


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak", ".corrupt"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _store() -> LocalProgressionStore:
	var store := LocalProgressionStore.new(_path)
	assert_int(store.open()).is_equal(OK)
	return store


# --- The round trip ---

func test_a_first_run_has_no_file_and_is_not_an_error() -> void:
	var store := _store()
	assert_bool(FileAccess.file_exists(_path)).is_false()
	assert_bool(store.stats(0).is_empty()).is_true()
	# And the starter paint, not the empty id: docs/DESIGN.md's done-when is that
	# camos are applied, so the default state is painted.
	assert_str(String(store.loadout(0).horse)).is_not_empty()
	assert_bool(CamoLibrary.has(store.loadout(0).horse)).is_true()


func test_what_a_match_earned_is_on_disk_and_comes_back() -> void:
	var store := _store()
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.KILLS, 3)
	ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.HEADSHOTS, 1)
	ledger.add(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.NOSCOPES, 2)
	store.commit(0, ledger)
	assert_int(store.flush()).is_equal(OK)
	assert_bool(FileAccess.file_exists(_path)).is_true()

	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_int(reopened.stats(0).value(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.KILLS)) \
		.is_equal(3)
	assert_int(reopened.stats(0).value(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.HEADSHOTS)) \
		.is_equal(1)
	assert_int(reopened.stats(0).value(StatSheet.PRACTICE, StatSheet.DUEL, StatSheet.NOSCOPES)) \
		.is_equal(2)


func test_the_paint_persists_per_slot() -> void:
	var store := _store()
	var horse := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[1]
	var rifle := CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE)[1]
	# Earned, since unlocks are on (M16): a camo nobody has earned does not survive a reopen.
	var earned := StatSheet.new()
	earned.add(StatSheet.PEOPLE, StatSheet.DUEL, horse.unlock_stat, horse.unlock_at)
	earned.add(StatSheet.PEOPLE, StatSheet.DUEL, rifle.unlock_stat, rifle.unlock_at)
	store.commit(0, earned)
	store.set_loadout(0, Loadout.make(horse.id, rifle.id))
	store.set_loadout(1, Loadout.make(Loadout.BARE, Loadout.BARE))
	assert_int(store.flush()).is_equal(OK)

	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	# M6 made two players on one machine genuinely separate; their paint is the
	# one thing that is purely theirs, so it must not be shared.
	assert_str(String(reopened.loadout(0).horse)).is_equal(String(horse.id))
	assert_str(String(reopened.loadout(0).rifle)).is_equal(String(rifle.id))
	assert_str(String(reopened.loadout(1).horse)).is_equal(String(Loadout.BARE))


func test_the_profile_name_persists() -> void:
	var store := _store()
	store.set_profile_name(1, "  Aldric  ")
	assert_int(store.flush()).is_equal(OK)
	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(reopened.loadout(1).describe()).is_not_empty()
	assert_str(reopened.profile_name(1)).is_equal("Aldric")
	assert_str(reopened.profile_name(0)).is_equal("Player 1")


# --- Not losing things ---

func test_an_unchanged_store_writes_nothing() -> void:
	var store := _store()
	assert_int(store.flush()).is_equal(OK)
	# No change, so no file: a round boundary that rewrote an identical file
	# would be a write per round for the length of a match.
	assert_bool(FileAccess.file_exists(_path)).is_false()
	assert_bool(store.has_unsaved()).is_false()


func test_the_previous_save_is_kept_as_a_backup() -> void:
	var store := _store()
	store.set_profile_name(0, "First")
	assert_int(store.flush()).is_equal(OK)
	store.set_profile_name(0, "Second")
	assert_int(store.flush()).is_equal(OK)
	# The whole point of writing through a temporary: the version before this one
	# is still on disk, so an interrupted replace is recoverable rather than a
	# zero-byte record.
	assert_bool(FileAccess.file_exists(_path + ".bak")).is_true()
	assert_bool(FileAccess.file_exists(_path + ".tmp")).is_false()
	var backup: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path + ".bak"))
	assert_str(String((backup as Dictionary)["profiles"][0]["name"])).is_equal("First")


func test_a_save_lost_mid_replace_is_recovered_from_the_backup() -> void:
	var store := _store()
	store.set_profile_name(0, "Aldric")
	assert_int(store.flush()).is_equal(OK)
	store.set_profile_name(0, "Aldric II")
	assert_int(store.flush()).is_equal(OK)
	# The failure this is all for: the main file gone, the backup still there.
	DirAccess.remove_absolute(_path)

	var reopened := LocalProgressionStore.new(_path)
	assert_int(reopened.open()).is_equal(OK)
	assert_str(reopened.profile_name(0)).is_equal("Aldric")


func test_a_file_that_will_not_parse_is_moved_aside_rather_than_lost() -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string("{ this is not json")
	file.close()

	var store := LocalProgressionStore.new(_path)
	assert_int(store.open()).is_equal(ERR_FILE_CORRUPT)
	# Kept, so somebody can repair it by hand, and out of the way, so the next
	# save is not refused for ever.
	assert_bool(FileAccess.file_exists(_path + ".corrupt")).is_true()
	assert_bool(FileAccess.file_exists(_path)).is_false()
	assert_bool(store.stats(0).is_empty()).is_true()
	# And the session still works.
	store.set_profile_name(0, "Fresh")
	assert_int(store.flush()).is_equal(OK)


func test_an_id_this_build_does_not_have_becomes_the_default() -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"version": 1,
		"profiles": [{"name": "A", "loadout":
			{"horse": "horse_from_a_later_build", "rifle": ""}, "stats": {}}],
	}))
	file.close()

	var store := LocalProgressionStore.new(_path)
	assert_int(store.open()).is_equal(OK)
	# A camo nobody has must be a cosmetic non-event, not a null material.
	assert_bool(CamoLibrary.has(store.loadout(0).horse)).is_true()
	assert_bool(CamoLibrary.has(store.loadout(0).rifle)).is_true()


func test_a_horse_camo_in_the_rifle_slot_is_refused() -> void:
	var horse := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[0]
	var store := _store()
	store.set_loadout(0, Loadout.make(horse.id, horse.id))
	# Pattern scales are an order of magnitude apart, so a horse camo on a rifle
	# is one flat colour. The slot on the definition is what stops it.
	var worn := store.loadout(0)
	assert_str(String(worn.horse)).is_equal(String(horse.id))
	assert_str(String(worn.rifle)).is_not_equal(String(horse.id))
	assert_int(CamoLibrary.by_id(worn.rifle).slot).is_equal(CamoDefinition.Slot.RIFLE)


func test_a_slot_out_of_range_is_clamped_rather_than_crashing() -> void:
	# The sim clamps how many players a peer may claim, so this should be
	# unreachable - but a store that indexed an array with it would be a crash
	# rather than a cosmetic fault, which is the wrong way round for progression.
	var store := _store()
	store.set_profile_name(99, "Edge")
	assert_str(store.profile_name(99)).is_equal("Edge")
	assert_bool(store.stats(-3).is_empty()).is_true()


func test_unlocks_are_on_and_only_the_starters_are_owned_on_a_first_run() -> void:
	# On from M16 (settled at Start M16).
	var store := _store()
	for camo in CamoLibrary.all():
		assert_bool(store.is_unlocked(0, camo.id)).override_failure_message(
			"%s on a first run" % camo.id).is_equal(camo.is_starter())
	assert_bool(store.is_unlocked(0, Loadout.BARE)).is_true()


func test_a_hand_edited_name_of_the_wrong_type_is_ignored() -> void:
	# String() raises on a container, so a file holding a list where a name
	# should be would take the game down on open rather than on save. Found by
	# the camo suite's equivalent test against a loadout off the wire.
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"version": 1,
		"profiles": [{"name": ["a", "b"], "loadout": {}, "stats": {}}],
	}))
	file.close()
	var store := LocalProgressionStore.new(_path)
	assert_int(store.open()).is_equal(OK)
	assert_str(store.profile_name(0)).is_equal("Player 1")


func test_the_shipped_default_path_is_one_the_writer_can_resolve() -> void:
	# [b]The one path the net check never exercises.[/b] tools/armory_check.sh
	# always passes --stats-path so that it never plays into the real record, so
	# every run of it writes to an absolute OS path - and the save goes through
	# DirAccess.open(path.get_base_dir()), which for the shipped default is the
	# "user://" root rather than a subdirectory. That is a different string to
	# resolve, and if it did not resolve, saving would fail only for real players
	# and never in a check.
	#
	# Asserted without writing: opening the real save file here would clobber
	# whatever the person running the tests is actually wearing.
	assert_str(LocalProgressionStore.FILE).starts_with("user://")
	var base := LocalProgressionStore.FILE.get_base_dir()
	assert_str(base).is_equal("user://")
	assert_object(DirAccess.open(base)).override_failure_message(
		"the save's own directory (%s) will not open, so flush() could never replace the file"
		% base).is_not_null()
	# And the names the replace dance uses have to be plain file names, because
	# that is what DirAccess.rename takes once the directory is open.
	var store := LocalProgressionStore.new()
	assert_str(store.path).is_equal(LocalProgressionStore.FILE)
	assert_str(store.absolute_path()).is_not_empty()
	# Globalized, so a harness or a person can go and look at the file.
	assert_bool(store.absolute_path().contains("user:/")).is_false()
