extends GdUnitTestSuite
## The lobby code (M23): eight characters that are a Steam lobby's id, with a check character that
## catches a typo before anything is dialled. See [LobbyCode].

const LOBBY := (0x01860000 << 32) | 0x5A3C91E7


func _ids(count: int) -> Array[int]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2311
	var out: Array[int] = [(LobbyCode.LOBBY_HIGH << 32), (LobbyCode.LOBBY_HIGH << 32) | 0xFFFFFFFF, LOBBY]
	for i in count:
		out.append((LobbyCode.LOBBY_HIGH << 32) | (rng.randi() & 0xFFFFFFFF))
	return out


func test_a_code_is_eight_characters_in_two_fours() -> void:
	var code := LobbyCode.encode(LOBBY)
	assert_int(code.length()).is_equal(9)
	assert_str(code[4]).is_equal("-")
	for c in code.replace("-", ""):
		assert_bool(LobbyCode.ALPHABET.contains(c)).is_true()


func test_every_code_names_its_own_lobby() -> void:
	for id in _ids(2000):
		var code := LobbyCode.encode(id)
		assert_int(LobbyCode.decode(code)).override_failure_message("%d -> %s" % [id, code]).is_equal(id)


## Typed in lower case, with a space for the dash, or with the letters Crockford reads as digits.
func test_a_code_reads_however_it_was_typed() -> void:
	var code := LobbyCode.encode(LOBBY)
	assert_int(LobbyCode.decode(code.to_lower())).is_equal(LOBBY)
	assert_int(LobbyCode.decode(code.replace("-", " "))).is_equal(LOBBY)
	assert_int(LobbyCode.decode(code.replace("-", ""))).is_equal(LOBBY)
	assert_int(LobbyCode.decode("  %s  " % code)).is_equal(LOBBY)
	var zeros := LobbyCode.encode(LobbyCode.LOBBY_HIGH << 32 | 1)
	assert_int(LobbyCode.decode(zeros.replace("0", "O"))).is_equal(LobbyCode.LOBBY_HIGH << 32 | 1)
	var ones := LobbyCode.encode((LobbyCode.LOBBY_HIGH << 32) | 0x1084_2108)
	if ones.contains("1"):
		assert_int(LobbyCode.decode(ones.replace("1", "l"))).is_equal((LobbyCode.LOBBY_HIGH << 32) | 0x1084_2108)


## Every single wrong character is caught: Luhn mod 32 doubles by a permutation.
func test_every_single_typo_is_caught() -> void:
	var missed := 0
	for id in _ids(150):
		var raw := LobbyCode.encode(id).replace("-", "")
		for at in raw.length():
			for c in LobbyCode.ALPHABET:
				if c == raw[at]:
					continue
				var typo := raw.left(at) + c + raw.substr(at + 1)
				if LobbyCode.decode(typo) != 0:
					missed += 1
	assert_int(missed).is_equal(0)


## And almost every swap of two neighbours: Luhn misses a handful of pairs by design.
func test_nearly_every_swap_is_caught() -> void:
	var swaps := 0
	var caught := 0
	for id in _ids(500):
		var raw := LobbyCode.encode(id).replace("-", "")
		for at in raw.length() - 1:
			if raw[at] == raw[at + 1]:
				continue
			swaps += 1
			var swapped := raw.left(at) + raw[at + 1] + raw[at] + raw.substr(at + 2)
			if LobbyCode.decode(swapped) != id:
				caught += 1
	assert_float(float(caught) / swaps).override_failure_message(
		"%d of %d swaps caught" % [caught, swaps]).is_greater_equal(0.95)


func test_what_is_not_a_code_names_no_lobby() -> void:
	for text: String in ["", "K7QM", "K7QM-2XA", "K7QM-2XA9Z", "UUUU-UUUU", "!!!!-!!!!", "1234-5678x",
			"hello world"]:
		assert_int(LobbyCode.decode(text)).override_failure_message(text).is_equal(0)
	# Seven characters past 32 bits, with a passing check, are still no lobby.
	var data := "ZZZZZZZ"
	assert_int(LobbyCode.decode(data + LobbyCode.check_char(data))).is_equal(0)


## A lobby without the usual top half has no short code, and is joined by its id in digits.
func test_the_long_form_is_the_id_in_digits() -> void:
	var odd := (0x01860001 << 32) | 77
	assert_str(LobbyCode.encode(odd)).is_empty()
	assert_int(LobbyCode.decode(str(odd))).is_equal(odd)
	assert_int(LobbyCode.decode(str(LOBBY))).is_equal(LOBBY)
	# A SteamID of a person is not a lobby.
	assert_int(LobbyCode.decode(str(LobbyCode.steam_id_of(5)))).is_equal(0)


func test_a_field_filling_in_accepts_only_what_a_code_can_hold() -> void:
	assert_bool(LobbyCode.could_be("k7q")).is_true()
	assert_bool(LobbyCode.could_be("K7QM-2XA9")).is_true()
	assert_bool(LobbyCode.could_be("K7QM-2XA9Q")).is_false()
	assert_bool(LobbyCode.could_be("U")).is_false()


func test_steam_ids_and_accounts() -> void:
	assert_int(LobbyCode.steam_id_of(0)).is_equal(76561197960265728)
	assert_int(LobbyCode.account_of(76561197960265728 + 42)).is_equal(42)
	assert_int(LobbyCode.account_of(5)).is_equal(-1)


## The stand-in's lobby names its owner, so a code finds the host with nothing to look up.
func test_a_stand_in_lobby_names_its_owner() -> void:
	for account: int in [0, 1, 11, 299, 123456]:
		var owner := LobbyCode.steam_id_of(account)
		var lobby := LobbyCode.stand_in_lobby(owner)
		assert_int(LobbyCode.decode(LobbyCode.encode(lobby))).is_equal(lobby)
		assert_int(LobbyCode.stand_in_owner(lobby)).is_equal(owner)
