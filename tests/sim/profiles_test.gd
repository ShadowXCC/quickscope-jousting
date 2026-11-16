extends GdUnitTestSuite
## Profiles, knighthood and the save's version 2 (M16, docs/UI_FLOW.md §4.5).
##
## The parts that lose something if they are wrong: a version 1 save migrated without dropping a
## record or taking paint off anybody, a deleted profile's id never handed to a new one, and two
## seats never on one record. Driven against real files, as the version 1 tests are.

const DIR := "user://tests"

var _path := ""


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_path = "%s/profiles_%d.json" % [DIR, Time.get_ticks_usec()]


func after_test() -> void:
	for suffix: String in ["", ".tmp", ".bak", ".corrupt", ".v1", ".v2", ".v3"]:
		if FileAccess.file_exists(_path + suffix):
			DirAccess.remove_absolute(_path + suffix)


func _write(data: Dictionary) -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _store() -> LocalProgressionStore:
	var store := LocalProgressionStore.new(_path)
	assert_int(store.open()).is_equal(OK)
	return store


func _reopen(store: LocalProgressionStore) -> LocalProgressionStore:
	assert_int(store.flush()).is_equal(OK)
	return _store()


func _v1() -> Dictionary:
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 12)
	sheet.add(StatSheet.PRACTICE, StatSheet.TEAM, StatSheet.HEADSHOTS, 40)
	return {"version": 1, "profiles": [
		{"name": "Aldric", "loadout": {"horse": "horse_woodland", "rifle": "rifle_gunmetal"},
			"stats": sheet.to_dict()},
		{"name": "Brienne", "loadout": {"horse": "horse_hide", "rifle": "bare"}, "stats": {}},
	]}


# --- The migration ---

func test_a_version_1_save_migrates_keeping_every_record_and_name() -> void:
	_write(_v1())
	var store := _store()
	assert_int(store.loaded_version).is_equal(1)
	assert_bool(store.has_unsaved()).override_failure_message("a migration must be written").is_true()
	assert_int(store.count()).is_equal(2)
	assert_str(store.profile_name(0)).is_equal("Aldric")
	assert_str(store.profile_name(1)).is_equal("Brienne")
	assert_int(store.stats(0).value(StatSheet.PEOPLE, StatSheet.COMBINED, StatSheet.KILLS)).is_equal(12)
	assert_int(store.stats(0).value(StatSheet.PRACTICE, StatSheet.TEAM, StatSheet.HEADSHOTS)).is_equal(40)
	var again := _reopen(store)
	assert_int(again.loaded_version).is_equal(LocalProgressionStore.VERSION)
	assert_str(again.profile_name(0)).is_equal("Aldric")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))
	assert_int(int(saved.version)).is_equal(LocalProgressionStore.VERSION)
	assert_array(saved.seats as Array).has_size(ProgressionStore.SLOTS)


func test_the_version_1_file_is_kept_beside_the_new_one_once() -> void:
	_write(_v1())
	var original := FileAccess.get_file_as_string(_path)
	_reopen(_store())
	assert_bool(FileAccess.file_exists(_path + ".v1")).is_true()
	assert_str(FileAccess.get_file_as_string(_path + ".v1")).is_equal(original)
	# A second version 1 file (a restored backup) does not overwrite the first keepsake.
	var other := _v1()
	other.profiles[0].name = "Someone else"
	_write(other)
	_store()
	assert_str(FileAccess.get_file_as_string(_path + ".v1")).is_equal(original)


# --- Version 3: the record against the field (M19) ---

func _v2() -> Dictionary:
	return {"version": 2, "next_id": 3, "seats": ["p1", "p2"], "profiles": [
		{"id": "p1", "name": "Aldric", "honorific": "Sir", "title": "prestige_squire",
			"loadout": {"horse": "horse_hide", "rifle": "rifle_gunmetal"}, "stats": {}},
		{"id": "p2", "name": "Brienne", "loadout": {"horse": "horse_hide", "rifle": "bare"}},
	]}


func test_a_version_2_save_migrates_to_3_keeping_the_old_file() -> void:
	_write(_v2())
	var original := FileAccess.get_file_as_string(_path)
	var store := _store()
	assert_int(store.loaded_version).is_equal(2)
	assert_bool(store.has_unsaved()).override_failure_message("a migration must be written").is_true()
	assert_str(store.display_name(0)).is_equal("Sir Aldric")
	assert_dict(store.seated(0).knights).is_empty()
	var again := _reopen(store)
	assert_int(again.loaded_version).is_equal(LocalProgressionStore.VERSION)
	assert_bool(FileAccess.file_exists(_path + ".v2")).is_true()
	assert_str(FileAccess.get_file_as_string(_path + ".v2")).is_equal(original)


func test_the_record_against_a_knight_is_kept() -> void:
	var store := _store()
	store.note_knight(0, "k042", "met")
	store.note_knight(0, "k042", "met")
	store.note_knight(0, "k042", "beaten")
	store.note_knight(0, "k007", "with")
	store.note_knight(0, "k008", "nonsense")
	store.note_knight(0, "champion", "met")
	var again := _reopen(store)
	var p := again.seated(0)
	assert_int(p.record_of("k042", "met")).is_equal(2)
	assert_int(p.record_of("k042", "beaten")).is_equal(1)
	assert_int(p.record_of("k042", "lost")).is_equal(0)
	assert_bool(p.has_met("k042")).is_true()
	assert_bool(p.has_met("k007")).override_failure_message("riding beside a knight meets it").is_true()
	assert_bool(p.has_met("k008")).is_false()
	assert_bool(p.knights.has("champion")).is_false()
	assert_int(p.knights_met()).is_equal(2)
	# Seat 2's record is its own.
	assert_bool(again.seated(1).has_met("k042")).is_false()


func test_a_hand_edited_record_is_cleaned_not_trusted() -> void:
	var p := Profile.from_dict({"id": "p1", "name": "A", "knights": {
		"k001": {"met": 3, "beaten": "lots", "lost": -2}, "x9": {"met": 1}, "k002": "junk",
		"k003": {"met": 0}}}, "p1")
	assert_dict(p.knights).is_equal({"k001": {"met": 3}})


func test_a_camo_worn_when_unlocks_came_in_is_grandfathered() -> void:
	# Aldric wears Woodland with 0 headshots against people: not earned, but worn at the update.
	_write(_v1())
	var store := _reopen(_store())
	assert_str(String(store.loadout(0).horse)).is_equal("horse_woodland")
	assert_bool(store.is_unlocked(0, &"horse_woodland")).is_true()
	# Not new: what a player had on the day is not a wall of "new" in the Armory.
	assert_bool(store.is_new(store.seated(0), &"horse_woodland")).is_false()
	# Something else they never wore is locked.
	assert_bool(store.is_unlocked(0, &"horse_ash")).is_false()


func test_taking_a_grandfathered_camo_off_locks_it() -> void:
	_write(_v1())
	var store := _store()
	store.set_loadout(0, store.loadout(0).with(CamoDefinition.Slot.HORSE, &"horse_hide"))
	assert_bool(store.is_unlocked(0, &"horse_woodland")).is_false()
	assert_bool(_reopen(store).is_unlocked(0, &"horse_woodland")).is_false()


func test_a_migrated_profile_has_no_honorific_and_the_starter_title() -> void:
	_write(_v1())
	var store := _store()
	for slot in ProgressionStore.SLOTS:
		assert_str(store.seated(slot).honorific).is_empty()
		assert_str(String(store.title_of(slot))).is_equal(String(TitleBook.STARTER))
	assert_str(store.display_name(0)).is_equal("Aldric")


# --- Profiles ---

func test_a_profile_is_created_renamed_and_deleted() -> void:
	var store := _store()
	var made := store.create("Cador")
	assert_object(made).is_not_null()
	assert_int(store.count()).is_equal(3)
	store.rename(made.id, "  Cador the Bold  ")
	var again := _reopen(store)
	assert_str(again.profile(made.id).name).is_equal("Cador the Bold")
	assert_bool(again.remove(made.id)).is_true()
	assert_object(_reopen(again).profile(made.id)).is_null()


func test_there_are_at_most_eight_profiles() -> void:
	var store := _store()
	while store.count() < ProgressionStore.MAX_PROFILES:
		assert_object(store.create()).is_not_null()
	assert_object(store.create()).is_null()
	assert_int(store.count()).is_equal(8)


func test_the_last_profile_cannot_be_deleted() -> void:
	var store := _store()
	assert_bool(store.remove(store.seat_id(1))).is_true()
	assert_int(store.count()).is_equal(1)
	assert_bool(store.remove(store.seat_id(0))).is_false()
	assert_int(store.count()).is_equal(1)


func test_a_deleted_profiles_id_is_never_handed_out_again() -> void:
	var store := _store()
	var made := store.create()
	var gone := made.id
	store.remove(gone)
	var again := _reopen(store)
	assert_str(again.create().id).is_not_equal(gone)


func test_new_profiles_get_names_nobody_has() -> void:
	var store := _store()
	var names := {}
	for p in store.profiles():
		names[p.name] = true
	var made := store.create()
	assert_bool(names.has(made.name)).is_false()


# --- Seats ---

func test_two_seats_are_never_on_one_profile() -> void:
	var store := _store()
	var first := store.seat_id(0)
	var second := store.seat_id(1)
	assert_str(first).is_not_equal(second)
	# Seat 1 asks for seat 2's profile: they swap.
	store.set_seat(0, second)
	assert_str(store.seat_id(0)).is_equal(second)
	assert_str(store.seat_id(1)).is_equal(first)


func test_the_seats_are_remembered() -> void:
	var store := _store()
	var made := store.create("Cador")
	store.set_seat(1, made.id)
	assert_str(_reopen(store).seat_id(1)).is_equal(made.id)


func test_a_seat_whose_profile_is_deleted_moves_to_another() -> void:
	var store := _store()
	var made := store.create("Cador")
	store.set_seat(0, made.id)
	store.remove(made.id)
	assert_object(store.profile(store.seat_id(0))).is_not_null()
	assert_str(store.seat_id(0)).is_not_equal(store.seat_id(1))


func test_a_second_seat_on_a_machine_with_one_profile_gets_one_made() -> void:
	var store := _store()
	store.remove(store.seat_id(1))
	assert_int(store.count()).is_equal(1)
	var second := store.seated(1)
	assert_object(second).is_not_null()
	assert_str(second.id).is_not_equal(store.seat_id(0))
	assert_int(store.count()).is_equal(2)


func test_the_session_api_reads_the_seated_profile() -> void:
	var store := _store()
	var made := store.create("Cador")
	store.set_seat(0, made.id)
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 3)
	store.commit(0, ledger)
	assert_int(made.stats.value(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS)).is_equal(3)
	assert_str(store.profile_name(0)).is_equal("Cador")


# --- Knighthood ---

func test_an_honorific_reads_in_front_of_the_name() -> void:
	var store := _store()
	var p := store.seated(0)
	store.set_honorific(p.id, "Dame")
	assert_str(store.display_name(0)).is_equal("Dame %s" % p.name)
	# Anything off the list is refused.
	store.set_honorific(p.id, "Lord")
	assert_str(p.honorific).is_equal("Dame")
	assert_str(_reopen(store).display_name(0)).is_equal("Dame %s" % p.name)


func test_only_an_earned_title_can_be_worn() -> void:
	var store := _store()
	var p := store.seated(0)
	assert_bool(store.set_title(p.id, &"noscope_paladin")).is_false()
	assert_str(String(p.title)).is_equal(String(TitleBook.STARTER))
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PEOPLE, StatSheet.TEAM, StatSheet.NOSCOPES, 25)
	store.commit(0, ledger)
	assert_bool(store.set_title(p.id, &"noscope_paladin")).is_true()
	assert_str(String(_reopen(store).title_of(0))).is_equal("noscope_paladin")


func test_a_hand_edited_save_wearing_unearned_things_is_put_right() -> void:
	_write({"version": 2, "next_id": 2, "seats": ["p1"], "profiles": [
		{"id": "p1", "name": "Cheat", "honorific": "Emperor", "title": "mlg_monarch",
			"loadout": {"horse": "horse_oxide", "rifle": "rifle_brass"}, "stats": {}}]})
	var store := _store()
	assert_str(String(store.loadout(0).horse)).is_equal(String(CamoLibrary.STARTERS[CamoDefinition.Slot.HORSE]))
	assert_str(String(store.loadout(0).rifle)).is_equal(String(CamoLibrary.STARTERS[CamoDefinition.Slot.RIFLE]))
	assert_str(String(store.title_of(0))).is_equal(String(TitleBook.STARTER))
	assert_str(store.seated(0).honorific).is_empty()


func test_duplicate_or_missing_ids_in_a_hand_edited_save_are_mended() -> void:
	_write({"version": 2, "seats": ["p1", "p1"], "profiles": [
		{"id": "p1", "name": "One"}, {"id": "p1", "name": "Two"}, {"name": "Three"}]})
	var store := _store()
	var ids := {}
	for p in store.profiles():
		assert_bool(ids.has(p.id)).is_false()
		ids[p.id] = true
	assert_str(store.seat_id(0)).is_not_equal(store.seat_id(1))


# --- What is new, and what a match earned ---

func test_something_earned_is_new_until_it_is_seen() -> void:
	var store := _store()
	var p := store.seated(0)
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.HEADSHOTS, 25)
	store.commit(0, ledger)
	assert_bool(store.is_new(p, &"horse_woodland")).is_true()
	assert_bool(store.is_new(p, &"helm_splitter")).is_true()
	store.mark_seen(p.id, &"horse_woodland")
	assert_bool(_reopen(store).is_new(store.seated(0), &"horse_woodland")).is_false()
	# Starters never are.
	assert_bool(store.is_new(p, &"horse_hide")).is_false()
	assert_bool(store.is_new(p, TitleBook.STARTER)).is_false()


func test_what_a_match_earned_is_told_from_the_record_before_it() -> void:
	var store := _store()
	var before := StatSheet.from_dict(store.stats(0).to_dict())
	var ledger := StatSheet.new()
	ledger.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.KILLS, 50)
	store.commit(0, ledger)
	var won := store.earned_since(0, before)
	assert_array(won).contains([&"rifle_walnut", &"killfeed_knight"])
	assert_array(won).not_contains([&"horse_woodland", TitleBook.STARTER, &"horse_hide"])
	# And nothing twice: the next match starts from here.
	assert_array(store.earned_since(0, StatSheet.from_dict(store.stats(0).to_dict()))).is_empty()


func test_a_new_profile_loads_no_camo_to_be_made() -> void:
	# The arena opens a store on its way to a match; minting and opening must not drag every camo
	# definition in (CamoLibrary: that once cost M2's shot check its coverage).
	CamoLibrary.forget()
	var store := _store()
	store.create()
	store.is_unlocked(0, store.loadout(0).horse)
	assert_int(CamoLibrary.loaded_count()).is_equal(0)


func test_a_version_3_save_migrates_to_4_and_a_tryhard_keeps_the_title() -> void:
	# M20: Tourney Tryhard moved from 10 wins against people to 10 tourneys entered, and whoever held
	# it keeps it (decided at planning).
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.MATCHES_WON, 12)
	var v3 := {"version": 3, "next_id": 3, "seats": ["p1", "p2"], "profiles": [
		{"id": "p1", "name": "Aldric", "title": "tourney_tryhard", "stats": sheet.to_dict(),
			"loadout": {"horse": "horse_hide", "rifle": "rifle_gunmetal"}},
		{"id": "p2", "name": "Brienne", "loadout": {"horse": "horse_hide", "rifle": "rifle_gunmetal"}},
	]}
	_write(v3)
	var original := FileAccess.get_file_as_string(_path)
	var store := _store()
	assert_int(store.loaded_version).is_equal(3)
	assert_str(String(store.seated(0).title)).is_equal("tourney_tryhard")
	assert_bool(TitleBook.owns(&"tourney_tryhard", store.seated(0).stats)).is_true()
	assert_bool(TitleBook.owns(&"tourney_tryhard", store.seated(1).stats)).is_false()
	var again := _reopen(store)
	assert_int(again.loaded_version).is_equal(LocalProgressionStore.VERSION)
	assert_str(String(again.seated(0).title)).is_equal("tourney_tryhard")
	assert_str(FileAccess.get_file_as_string(_path + ".v3")).is_equal(original)
	# A new player who reaches ten wins against people after M20 does not get it that way.
	var late := StatSheet.new()
	late.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.MATCHES_WON, 10)
	assert_bool(TitleBook.owns(&"tourney_tryhard", late)).is_false()


func test_a_version_4_save_moves_to_5_and_is_kept_beside_it() -> void:
	# Version 5 (M21) adds the Long Road's record and the road folk met; a version 4 profile reads
	# them as empty, and the old file is kept as .v4.
	var sheet := StatSheet.new()
	sheet.add(StatSheet.PEOPLE, StatSheet.DUEL, StatSheet.MATCHES_WON, 3)
	var v4 := {"version": 4, "next_id": 2, "seats": ["p1"], "profiles": [
		{"id": "p1", "name": "Aldric", "stats": sheet.to_dict(),
			"loadout": {"horse": "horse_hide", "rifle": "rifle_gunmetal"},
			"knights": {"k007": {"met": 2}}},
	]}
	_write(v4)
	var original := FileAccess.get_file_as_string(_path)
	var store := _store()
	assert_int(store.loaded_version).is_equal(4)
	var p := store.seated(0)
	assert_int(RoadRecord.runs(p.stats)).is_equal(0)
	RoadRecord.note_set_off(store.sheet_for(p.id), &"drover")
	RoadRecord.note_finish(store.sheet_for(p.id), &"drover", 3, false, 420)
	p.note_knight("rf03", "met")
	store.flush()
	var again := _reopen(store)
	assert_int(again.loaded_version).is_equal(5)
	assert_str(FileAccess.get_file_as_string(_path + ".v4")).is_equal(original)
	var back := again.seated(0)
	assert_int(RoadRecord.runs(back.stats, &"drover")).is_equal(1)
	assert_int(RoadRecord.furthest(back.stats, &"drover")).is_equal(4)
	assert_int(RoadRecord.best_renown(back.stats, &"drover")).is_equal(420)
	assert_int(back.knights_met()).is_equal(1)
	assert_int(back.folk_met()).is_equal(1)
