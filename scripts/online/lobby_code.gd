extends RefCounted
class_name LobbyCode
## The code an Open Field room hosted over Steam is joined by (M23, decided at Start M23): eight
## characters, "K7QM-2XA9", which [b]are[/b] the room's Steam lobby id rather than a name for it.
##
## [b]Why the id itself and not a short random word.[/b] A random word has to be looked up, which
## means listing the room publicly in Steam's lobby search for app 480 - shared with every
## Spacewar test there is - and a round trip before the dial. The id needs no search and works for
## a lobby of any type. A Steam lobby id is 64 bits, but the top half is the same for every
## matchmaking lobby (universe 1, the chat account type, the lobby instance flags), so only the
## bottom 32 bits vary: seven Crockford base-32 characters hold them, and an eighth is a check.
##
## [b]The check character catches a typo before anything is dialled.[/b] Luhn mod 32: every single
## wrong character is caught, and almost every pair of neighbours swapped
## (tests/online/lobby_code_test.gd counts both). A lobby whose top half is not the usual one gets no
## short code, and the long form - the id in digits - is accepted instead.
##
## Pure: no Steam here. [SteamLink] creates and joins the lobbies.

## Crockford's base 32: no I, L, O or U, so nothing reads as something else.
const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
## The top 32 bits of every Steam matchmaking lobby id: universe 1, account type 8 (chat), and the
## lobby instance flags. Confirmed against a real lobby by tools/steam_live_check.sh.
const LOBBY_HIGH := 0x01860000
## Characters of id, and the check after them.
const DATA_CHARS := 7
const LENGTH := DATA_CHARS + 1
## The lowest SteamID of an individual account: universe 1, type 1, desktop instance. An account's
## SteamID is this plus its account number.
const INDIVIDUAL_BASE := 76561197960265728


## The code for [param lobby_id], "K7QM-2XA9", or empty when its top half is not a lobby's.
static func encode(lobby_id: int) -> String:
	if lobby_id <= 0 or (lobby_id >> 32) != LOBBY_HIGH:
		return ""
	var low := lobby_id & 0xFFFFFFFF
	var data := ""
	for i in DATA_CHARS:
		data = ALPHABET[low & 31] + data
		low >>= 5
	var raw := data + check_char(data)
	return "%s-%s" % [raw.left(4), raw.right(4)]


## The lobby id [param text] names, or 0 for anything that is not a code: a short code with its
## check, or a lobby id in digits (the long form, for a lobby with no short code).
static func decode(text: String) -> int:
	var raw := normalize(text)
	if raw.length() >= 15 and raw.is_valid_int():
		var whole := int(raw)
		# Universe 1 and the chat account type: a lobby, and not (say) a person's SteamID.
		return whole if whole > 0 and (whole >> 52) == (LOBBY_HIGH >> 20) else 0
	if raw.length() != LENGTH:
		return 0
	var value := 0
	for i in DATA_CHARS:
		var v := ALPHABET.find(raw[i])
		if v < 0:
			return 0
		value = (value << 5) | v
	if ALPHABET.find(raw[DATA_CHARS]) < 0 or not is_valid(raw):
		return 0
	if value > 0xFFFFFFFF:
		return 0
	return (LOBBY_HIGH << 32) | value


## Upper case, no dashes or spaces, and the letters Crockford reads as digits read as digits.
static func normalize(text: String) -> String:
	var out := ""
	for c in text.to_upper():
		match c:
			"-", " ", "\t":
				continue
			"I", "L":
				out += "1"
			"O":
				out += "0"
			_:
				out += c
	return out


## The check character for [param data] (Luhn mod 32).
static func check_char(data: String) -> String:
	var factor := 2
	var total := 0
	for i in range(data.length() - 1, -1, -1):
		var addend := factor * ALPHABET.find(data[i])
		factor = 1 if factor == 2 else 2
		total += addend / 32 + addend % 32
	return ALPHABET[(32 - total % 32) % 32]


## Whether [param raw] (normalized, check last) passes its check.
static func is_valid(raw: String) -> bool:
	var factor := 1
	var total := 0
	for i in range(raw.length() - 1, -1, -1):
		var v := ALPHABET.find(raw[i])
		if v < 0:
			return false
		var addend := factor * v
		factor = 2 if factor == 1 else 1
		total += addend / 32 + addend % 32
	return total % 32 == 0


## Whether [param text] looks like the start of a code, for a field filling in: only the
## characters a code can hold, and no longer than one.
static func could_be(text: String) -> bool:
	var raw := normalize(text)
	if raw.is_valid_int():
		return raw.length() <= 20
	if raw.length() > LENGTH:
		return false
	for c in raw:
		if ALPHABET.find(c) < 0:
			return false
	return true


# --- SteamIDs ---

## The SteamID of account number [param account].
static func steam_id_of(account: int) -> int:
	return INDIVIDUAL_BASE + account


## The account number in [param steam_id], or -1 when it is not an individual's.
static func account_of(steam_id: int) -> int:
	var account := steam_id - INDIVIDUAL_BASE
	return account if account >= 0 and account <= 0xFFFFFFFF else -1


## The lobby a stand-in host with [param steam_id] opens (the checks, [code]--fake-steam[/code]):
## its account number in the lobby's low half, so a code finds its owner with nothing to look up.
static func stand_in_lobby(steam_id: int) -> int:
	return (LOBBY_HIGH << 32) | (account_of(steam_id) & 0xFFFFFFFF)


## The owner of a stand-in lobby. See [method stand_in_lobby].
static func stand_in_owner(lobby_id: int) -> int:
	return steam_id_of(lobby_id & 0xFFFFFFFF)
