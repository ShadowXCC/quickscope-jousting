extends GdUnitTestSuite
## The camo definitions and the library (M8).
##
## [b]The claim worth defending is that an id is enough.[/b] The whole cosmetic
## layer crosses the wire as two ids ([Loadout]) because every peer has every
## definition baked into its build. That only holds if the library is the same
## set everywhere and if an id nobody recognises resolves to something rather
## than to null - so those are what is tested, along with every shipped camo
## being well formed, because a camo with no pattern is a magenta horse and
## nothing tells you why.

func test_every_shipped_camo_is_well_formed() -> void:
	var faults := PackedStringArray()
	for camo in CamoLibrary.all():
		faults.append_array(camo.validate())
	assert_array(faults).is_empty()


func test_the_library_is_not_empty_and_covers_both_slots() -> void:
	assert_array(CamoLibrary.all()).is_not_empty()
	# M8's done-when is camos on the horse and the rifle, so both slots have to
	# have something in them.
	assert_array(CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)).is_not_empty()
	assert_array(CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE)).is_not_empty()


func test_every_id_is_unique() -> void:
	# Two camos sharing an id would make a loadout ambiguous, which is the one
	# thing an id-on-the-wire design cannot survive.
	var seen := {}
	for camo in CamoLibrary.all():
		assert_bool(seen.has(camo.id)).override_failure_message(
			"two camos share the id %s" % camo.id).is_false()
		seen[camo.id] = true


func test_a_camo_is_only_offered_for_its_own_slot() -> void:
	for camo in CamoLibrary.for_slot(CamoDefinition.Slot.HORSE):
		assert_int(camo.slot).is_equal(CamoDefinition.Slot.HORSE)
	for camo in CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE):
		assert_int(camo.slot).is_equal(CamoDefinition.Slot.RIFLE)


func test_the_default_for_a_slot_is_a_real_camo() -> void:
	for slot: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		var id := CamoLibrary.default_for(slot)
		assert_bool(CamoLibrary.has(id)).is_true()
		assert_int(CamoLibrary.by_id(id).slot).is_equal(slot)
		# The starter must be something nobody has to earn, or a first run shows
		# a locked camo.
		assert_bool(CamoLibrary.by_id(id).is_starter()).is_true()


# --- What arrives from outside this process ---

func test_an_unknown_id_resolves_to_the_default() -> void:
	for slot: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		assert_str(String(CamoLibrary.resolve(&"nothing_like_this", slot))) \
			.is_equal(String(CamoLibrary.default_for(slot)))
		assert_str(String(CamoLibrary.resolve(&"", slot))) \
			.is_equal(String(CamoLibrary.default_for(slot)))


func test_a_camo_from_the_wrong_slot_resolves_to_the_default() -> void:
	var horse := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[0]
	assert_str(String(CamoLibrary.resolve(horse.id, CamoDefinition.Slot.RIFLE))) \
		.is_equal(String(CamoLibrary.default_for(CamoDefinition.Slot.RIFLE)))


func test_bare_is_the_one_id_that_survives_resolution() -> void:
	# "No paint" has to be reachable, because it is what the game looked like
	# before M8 and somebody will prefer it.
	for slot: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		assert_str(String(CamoLibrary.resolve(Loadout.BARE, slot))) \
			.is_equal(String(Loadout.BARE))


func test_a_loadout_survives_the_wire_format() -> void:
	var worn := Loadout.make(
		CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[1].id,
		CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE)[1].id)
	var back := Loadout.from_dict(worn.to_dict())
	assert_bool(back.equals(worn)).is_true()
	# Through a real JSON round trip too: the save file goes that way and the
	# StringNames become Strings on the return leg.
	var text := JSON.stringify(worn.to_dict())
	assert_bool(Loadout.from_dict(JSON.parse_string(text) as Dictionary).equals(worn)).is_true()


func test_a_loadout_built_from_junk_still_paints_something() -> void:
	# What a peer sending nonsense would arrive as.
	var back := Loadout.from_dict({"horse": 7, "rifle": []}).resolved()
	assert_bool(CamoLibrary.has(back.horse)).is_true()
	assert_bool(CamoLibrary.has(back.rifle)).is_true()


func test_the_starter_loadout_is_painted_on_both_slots() -> void:
	var starter := Loadout.starter()
	assert_bool(CamoLibrary.has(starter.horse)).is_true()
	assert_bool(CamoLibrary.has(starter.rifle)).is_true()


func test_with_changes_one_slot_and_leaves_the_other() -> void:
	var worn := Loadout.starter()
	var other := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[1]
	var changed := worn.with(CamoDefinition.Slot.HORSE, other.id)
	assert_str(String(changed.horse)).is_equal(String(other.id))
	assert_str(String(changed.rifle)).is_equal(String(worn.rifle))


# --- What the shader is handed ---

func test_the_palette_is_always_four_entries() -> void:
	# The shader takes a vec4[4] whatever the camo declares, so a two-colour and
	# a four-colour camo are the same upload and the same pipeline.
	for camo in CamoLibrary.all():
		assert_int(camo.padded_palette().size()).is_equal(4)
		assert_int(camo.band_count()).is_between(2, 4)
		assert_int(camo.band_count()).is_equal(camo.palette.size())


func test_the_padding_repeats_the_last_colour() -> void:
	var camo := CamoDefinition.new()
	camo.palette = PackedColorArray([Color.RED, Color.GREEN])
	var padded := camo.padded_palette()
	assert_bool(padded[2] == Color.GREEN).is_true()
	assert_bool(padded[3] == Color.GREEN).is_true()


func test_a_high_contrast_palette_is_refused() -> void:
	# The art direction is that a rider reads at 500 m. A camo is a
	# silhouette-breaking device by definition, so the palettes are held to a
	# narrow value range - and this is the check that keeps a later one honest.
	var camo := CamoDefinition.new()
	camo.id = &"too_loud"
	camo.display_name = "Too loud"
	camo.pattern = PlaceholderTexture2D.new()
	camo.palette = PackedColorArray([Color.BLACK, Color.WHITE])
	assert_array(camo.validate()).is_not_empty()


func test_a_material_is_built_once_per_camo_and_shared() -> void:
	CamoPaint.clear_cache()
	var camo := CamoLibrary.for_slot(CamoDefinition.Slot.HORSE)[0]
	var first := CamoPaint.material_for(camo, MountView.HIDE_COLOUR)
	var second := CamoPaint.material_for(camo, MountView.HIDE_COLOUR)
	assert_object(first).is_not_null()
	# A 2v2 is four riders on two horses: a material per mesh would be eight
	# nearly identical shader instances for one pipeline.
	assert_bool(first == second).is_true()
	assert_int(CamoPaint.cached()).is_equal(1)
	assert_object(first.shader).is_not_null()
	assert_int((first.get_shader_parameter(&"palette") as Array).size()).is_equal(4)
	assert_int(int(first.get_shader_parameter(&"bands"))).is_equal(camo.band_count())


func test_bare_asks_for_no_material_at_all() -> void:
	# Which is how the view knows to fall back to the flat material it used
	# before M8, rather than painting a shader with the paint turned off.
	assert_object(CamoPaint.for_id(Loadout.BARE, CamoDefinition.Slot.HORSE,
		MountView.HIDE_COLOUR)).is_null()


func test_an_unknown_id_still_yields_a_material() -> void:
	assert_object(CamoPaint.for_id(&"not_a_camo", CamoDefinition.Slot.RIFLE,
		RiderView.GUNMETAL)).is_not_null()


func test_no_shipped_camo_claims_the_bare_id() -> void:
	# [constant Loadout.BARE] is the one id that means "no material at all", and
	# it is resolved before the library is ever consulted. A camo that took that
	# id would be unreachable, and asking for no paint would silently paint.
	for camo in CamoLibrary.all():
		assert_str(String(camo.id)).is_not_equal(String(Loadout.BARE))


func test_the_library_is_the_same_set_however_it_is_asked() -> void:
	# The promise that makes a loadout an id: every peer has this set. An
	# explicit list is what keeps an export filter from quietly shortening it,
	# so the list and the lookups have to agree about every entry.
	assert_int(CamoLibrary.all().size()).is_equal(CamoLibrary.PATHS.size())
	assert_int(CamoLibrary.for_slot(CamoDefinition.Slot.HORSE).size()
		+ CamoLibrary.for_slot(CamoDefinition.Slot.RIFLE).size()) \
		.is_equal(CamoLibrary.all().size())
	for camo in CamoLibrary.all():
		assert_bool(CamoLibrary.has(camo.id)).is_true()
		assert_object(CamoLibrary.by_id(camo.id)).is_same(camo)


# --- Staying off the match-startup path ---

func test_asking_for_a_starter_loads_nothing_at_all() -> void:
	# [b]The regression this suite exists for most.[/b] The views ask what the
	# starter paint is while the mounts are being spawned, which is before the
	# session connects. When that answer required reading every definition, eight
	# resource loads landed on the match-startup path, the handshake shifted by
	# enough to move both riders, and M2's shot check went from landing 13-15
	# hits in 17 to landing 11. Nothing about it looked like a cosmetic change,
	# and no test caught it.
	CamoLibrary.forget()
	assert_int(CamoLibrary.loaded_count()).is_equal(0)
	for slot: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		assert_str(String(CamoLibrary.default_for(slot))).is_not_empty()
	assert_int(CamoLibrary.loaded_count()).override_failure_message(
		"naming the starters read %d definition(s) off disk; it must read none"
		% CamoLibrary.loaded_count()).is_equal(0)
	# And a starter id resolves without a read either, which is the case almost
	# every chair in a match takes.
	for slot: CamoDefinition.Slot in [CamoDefinition.Slot.HORSE, CamoDefinition.Slot.RIFLE]:
		CamoLibrary.resolve(CamoLibrary.default_for(slot), slot)
	assert_int(CamoLibrary.loaded_count()).is_equal(0)


func test_painting_one_camo_does_not_drag_in_the_others() -> void:
	CamoLibrary.forget()
	var one := CamoLibrary.by_id(&"horse_woodland")
	assert_object(one).is_not_null()
	assert_int(CamoLibrary.loaded_count()).override_failure_message(
		"asking for one camo read %d" % CamoLibrary.loaded_count()).is_equal(1)
	# A second ask for the same one is free.
	CamoLibrary.by_id(&"horse_woodland")
	assert_int(CamoLibrary.loaded_count()).is_equal(1)


func test_the_armory_may_load_them_all_because_it_is_a_menu() -> void:
	CamoLibrary.forget()
	assert_int(CamoLibrary.all().size()).is_equal(CamoLibrary.PATHS.size())
	assert_int(CamoLibrary.loaded_count()).is_equal(CamoLibrary.PATHS.size())


func test_every_file_is_named_after_the_id_it_holds() -> void:
	# The convention by_id() finds one camo by, without reading the rest. A file
	# whose name and id disagree would be unreachable lazily and present eagerly,
	# which is the worst of both.
	for path: String in CamoLibrary.PATHS:
		var camo := load(path) as CamoDefinition
		assert_object(camo).is_not_null()
		assert_str(String(camo.id)).override_failure_message(
			"%s holds the id %s" % [path, camo.id]).is_equal(path.get_file().get_basename())


func test_the_named_starters_agree_with_the_definitions() -> void:
	# STARTERS is a second source of truth, held honest here: each entry has to
	# name a camo that exists, fits the slot it is listed under, and is one
	# nobody has to earn.
	for slot: Variant in CamoLibrary.STARTERS:
		var camo := CamoLibrary.by_id(CamoLibrary.STARTERS[slot])
		assert_object(camo).override_failure_message(
			"starter %s does not exist" % CamoLibrary.STARTERS[slot]).is_not_null()
		assert_int(camo.slot).is_equal(slot)
		assert_bool(camo.is_starter()).is_true()
