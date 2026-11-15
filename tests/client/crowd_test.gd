extends GdUnitTestSuite
## The crowd (M20): what it reacts to, how loud it is where, which seats it fills, and that it never
## out-colours a lane.


func _shot(damage: int, zone := Hitboxes.ZONE_NONE, dir := Vector3.FORWARD) -> Dictionary:
	return {"damage": damage, "zone": zone, "origin": Vector3.ZERO, "dir": dir, "reject": "",
		"dummy": -1}


func test_the_crowd_cheers_a_kill_groans_a_plate_and_gasps_at_a_near_miss() -> void:
	var heads: Array[Vector3] = [Vector3(0.5, 0.0, -100.0)]
	assert_str(String(ArenaAudio.reaction_to(_shot(Damage.OUTCOME_KILL, Hitboxes.ZONE_HEAD), heads))) \
		.is_equal(String(SoundBank.CROWD_CHEER))
	assert_str(String(ArenaAudio.reaction_to(_shot(Damage.OUTCOME_SHIELD, Hitboxes.ZONE_SHIELD), heads))) \
		.is_equal(String(SoundBank.CROWD_GROAN))
	# Half a metre off a head, 100 m out: a near miss.
	assert_str(String(ArenaAudio.reaction_to(_shot(Damage.OUTCOME_NONE), heads))) \
		.is_equal(String(SoundBank.CROWD_GASP))
	# Two metres off: nothing.
	var wide: Array[Vector3] = [Vector3(2.0, 0.0, -100.0)]
	assert_str(String(ArenaAudio.reaction_to(_shot(Damage.OUTCOME_NONE), wide))).is_empty()
	# Behind the shooter is never a near miss, and a dummy or a refusal is nothing at all.
	var behind: Array[Vector3] = [Vector3(0.2, 0.0, 50.0)]
	assert_str(String(ArenaAudio.reaction_to(_shot(Damage.OUTCOME_NONE), behind))).is_empty()
	var dummy := _shot(Damage.OUTCOME_KILL, Hitboxes.ZONE_HEAD)
	dummy["dummy"] = 2
	assert_str(String(ArenaAudio.reaction_to(dummy, heads))).is_empty()
	var refused := _shot(Damage.OUTCOME_KILL, Hitboxes.ZONE_HEAD)
	refused["reject"] = "late"
	assert_str(String(ArenaAudio.reaction_to(refused, heads))).is_empty()


func _murmur(beds: Array) -> float:
	for pair: Array in beds:
		if pair[0] == SoundBank.CROWD:
			return float(pair[1])
	return -INF


func test_no_murmur_with_nobody_watching_and_louder_as_it_matters() -> void:
	var pick := WorldPick.new()
	assert_float(_murmur(ArenaAudio.beds_for(pick, 0))).is_equal(-INF)
	var gallery := _murmur(ArenaAudio.beds_for(pick, 1))
	var tourney := _murmur(ArenaAudio.beds_for(pick, 2))
	var final := _murmur(ArenaAudio.beds_for(pick, 3))
	# The gallery is what every match before M20 heard.
	assert_float(gallery).is_equal(ArenaAudio.CROWD_DB)
	assert_float(tourney).is_greater(gallery)
	assert_float(final).is_greater(tourney)
	# The weather's own beds are untouched by the crowd.
	assert_int(ArenaAudio.beds_for(pick, 0).size()).is_equal(ArenaAudio.beds_for(pick, 1).size() - 1)


func test_the_duel_and_the_yard_have_nobody_watching() -> void:
	assert_int(MatchRules.new().crowd_level()).is_equal(1)
	assert_int(MatchRules.new().in_private().crowd_level()).is_equal(0)
	var back := MatchRules.from_dict(MatchRules.new().in_private().to_dict())
	assert_str(back.crowd).is_equal(MatchRules.CROWD_NONE)
	# The gallery leaves the wire as it always was.
	assert_bool(MatchRules.new().to_dict().has("crowd")).is_false()


func test_the_stands_fill_by_level_the_same_on_every_peer() -> void:
	var stands := CrowdSpec.stands(350.0, 12.0)
	assert_int(stands.size()).is_equal(4)
	var counts: Array[int] = []
	for level in 4:
		var n := 0
		for i in stands.size():
			var seats := CrowdSpec.seats(stands[i][0], stands[i][1])
			for j in seats.size():
				if CrowdSpec.filled(i, j, level):
					n += 1
		counts.append(n)
	assert_int(counts[0]).is_equal(0)
	assert_int(counts[1]).is_less(counts[2])
	assert_int(counts[2]).is_less(counts[3])
	# Past the near wood, so no seeded tree stands in a stand.
	for stand: Array in stands:
		var centre: Vector3 = stand[0]
		assert_float(absf(centre.x)).is_greater(12.0 + WorldPlan.WOOD_TO + 3.0)


func test_the_crowd_never_out_colours_a_lane() -> void:
	for name: String in CrowdSpec.colours():
		var c: Color = CrowdSpec.colours()[name]
		if name.begins_with("hat"):
			# A hat is its lane's colour, greyed: always under the lane's own.
			assert_float(c.s).override_failure_message("%s %.2f" % [name, c.s]) \
				.is_less(DressingSpec.LANE_FLOOR)
		else:
			assert_float(c.s).override_failure_message("%s %.2f" % [name, c.s]) \
				.is_less_equal(DressingSpec.SCENERY_CEILING)
