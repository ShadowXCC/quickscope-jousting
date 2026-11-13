extends GdUnitTestSuite
## The lobby room's words off the wire, the rules' new chairs, the LAN announcement and what the
## menus remember of rooms (M15, docs/UI_FLOW.md §4.9).
##
## [b]Everything here arrives from somebody else[/b] - a name a peer chose, a line it typed, a
## packet a stranger broadcast, a dictionary a host sent - so the cases are mostly the ones that
## must not get through.


# --- Names and chat ---

func test_a_name_is_trimmed_clamped_and_never_empty() -> void:
	assert_str(Room.clean_name("  Sir   Lancelot  ")).is_equal("Sir Lancelot")
	assert_int(Room.clean_name("x".repeat(200)).length()).is_equal(Room.NAME_MAX)
	assert_str(Room.clean_name("")).is_equal("Rider")
	assert_str(Room.clean_name(String.chr(7) + String.chr(1))).is_equal("Rider")


func test_chat_loses_control_characters_and_overlong_lines() -> void:
	assert_str(Room.clean_chat("gg\nno\tre")).is_equal("gg no re")
	assert_str(Room.clean_chat("a" + String.chr(1) + "b" + String.chr(27) + "c")).is_equal("abc")
	# A right-to-left override would turn the rest of a chat line round on everybody's screen.
	assert_str(Room.clean_chat("right" + String.chr(0x202E) + "left")).is_equal("rightleft")
	assert_int(Room.clean_chat("y".repeat(500)).length()).is_equal(Room.CHAT_MAX)
	assert_str(Room.clean_chat("   ")).is_empty()
	# Characters the pixel faces lack are kept: the theme's fallback font draws them.
	var foreign := "Ça va? " + String.chr(0x6F22) + String.chr(0x5B57)
	assert_str(Room.clean_chat(foreign)).is_equal(foreign)


func test_every_quick_line_is_short_and_there() -> void:
	var lines := Room.quick_lines()
	assert_int(lines.size()).is_greater_equal(10)
	for line in lines:
		assert_int(line.length()).is_less_equal(Room.CHAT_MAX)
	assert_str(Room.quick_line(-1)).is_empty()
	assert_str(Room.quick_line(lines.size())).is_empty()


func test_a_results_digest_is_a_function_of_the_results() -> void:
	var a := {"winner": 0, "score": [3, 1], "riders": [{"name": "Alice"}]}
	var b := a.duplicate(true)
	assert_str(Room.results_digest(a)).is_equal(Room.results_digest(b))
	b["score"] = [3, 2]
	assert_str(Room.results_digest(a)).is_not_equal(Room.results_digest(b))


# --- The chairs, as a rule ---

func test_chair_bots_travel_with_the_rules() -> void:
	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, 3, 3, 2, "knight")
	rules.chair_bots[2] = "champion"
	var back := MatchRules.from_dict(rules.to_dict())
	assert_str(back.bot_key_for(2)).is_equal("champion")
	assert_str(back.bot_key_for(3)).is_equal("knight")
	assert_str(back.bot_for(2).key()).is_equal("champion")


## A dictionary from before M15, and every check that compares one, reads as it did.
func test_no_chairs_no_key() -> void:
	assert_bool(MatchRules.new().to_dict().has("chairs")).is_false()


func test_a_chair_or_a_bot_this_build_does_not_know_is_dropped() -> void:
	var back := MatchRules.from_dict({"team": 2, "chairs": {"2": "champion", "9": "knight",
		"1": "wizard", "3": 7}})
	assert_str(back.bot_key_for(2)).is_equal("champion")
	assert_bool(back.chair_bots.has(9)).is_false()
	assert_bool(back.chair_bots.has(1)).is_false()
	assert_bool(back.chair_bots.has(3)).is_false()


func test_a_copy_shares_nothing() -> void:
	var rules := MatchRules.new()
	rules.chair_bots[0] = "squire"
	var other := rules.copy()
	other.chair_bots[0] = "champion"
	other.rounds_to_win = 7
	assert_str(rules.bot_key_for(0)).is_equal("squire")
	assert_int(rules.rounds_to_win).is_equal(3)


# --- The LAN ---

func _info() -> Dictionary:
	return {"id": "p1-abcd", "name": "Alice", "port": 47910, "people": 3, "seated": 2, "chairs": 4,
		"rules": "2v2 · first to 3", "phase": "room"}


func test_an_announcement_reads_back() -> void:
	var back := LanBeacon.decode(LanBeacon.encode(_info()))
	assert_str(String(back.name)).is_equal("Alice")
	assert_int(int(back.port)).is_equal(47910)
	assert_int(int(back.seated)).is_equal(2)
	assert_str(String(back.v)).is_equal(str(ProjectSettings.get_setting("application/config/version")))


func test_a_stray_packet_is_no_room() -> void:
	assert_dict(LanBeacon.decode("hello".to_utf8_buffer())).is_empty()
	assert_dict(LanBeacon.decode(JSON.stringify({"magic": "nope", "id": "x", "port": 1}).to_utf8_buffer())).is_empty()
	var bad := _info()
	bad["port"] = 99999
	assert_dict(LanBeacon.decode(LanBeacon.encode(bad))).is_empty()
	var wrong := JSON.parse_string(LanBeacon.encode(_info()).get_string_from_utf8()) as Dictionary
	wrong["name"] = 42
	assert_dict(LanBeacon.decode(JSON.stringify(wrong).to_utf8_buffer())).is_empty()
	assert_dict(LanBeacon.decode(PackedByteArray())).is_empty()


## The host's own machine hears its room twice, once over the LAN and once on loopback: one room,
## and the address the rest of the network can dial.
func test_a_scout_keeps_one_room_and_prefers_the_lan_address() -> void:
	var scout: LanScout = auto_free(LanScout.new())
	var info := LanBeacon.decode(LanBeacon.encode(_info()))
	assert_bool(scout.hear(info, "192.168.1.18", 1000)).is_true()
	assert_bool(scout.hear(info, "127.0.0.1", 1100)).override_failure_message("loopback changes nothing").is_false()
	assert_int(scout.listed().size()).is_equal(1)
	assert_str(String(scout.listed()[0].address)).is_equal("192.168.1.18")
	var busier := info.duplicate()
	busier["seated"] = 3
	assert_bool(scout.hear(busier, "192.168.1.18", 1200)).is_true()


# --- What the menus remember ---

func test_the_room_opens_on_the_last_rules_it_rode() -> void:
	var prefs := MenuPrefs.new()
	assert_int(prefs.room().team_size).is_equal(1)
	var rode := MatchRules.of(MatchRules.AmmoMode.DRIP_CARRY, 3, 5, 2, "champion")
	rode.chair_bots[3] = "squire"
	prefs.room_rules = rode.to_dict()
	prefs.host_lan = false
	var back := MenuPrefs.from_dict(prefs.to_dict())
	assert_int(back.room().team_size).is_equal(2)
	assert_int(back.room().rounds_to_win).is_equal(5)
	assert_bool(back.room().chair_bots.is_empty()).override_failure_message("bots are the room's, not the prefs'").is_true()
	assert_bool(back.host_lan).is_false()
	assert_int(back.couch().team_size).is_equal(1)
