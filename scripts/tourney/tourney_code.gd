extends RefCounted
class_name TourneyCode
## A tourney as twelve characters (M20, decided at Start M20): "7K2Q-9XFA-3MEW".
##
## [b]The seed and every setup row, so a friend's code rides the very same tourney[/b]: the draw,
## the names, the venue and the weather plan all come from the seed through [Tourney]'s own
## generators, and the rows decide what those generators are asked for.
##
## [b]Thirty-one characters, none that look alike[/b] (decided at Start M20: no 0/O, no 1/I/L), so a
## code read off a friend's screen and typed on a pad's on-screen keyboard means one thing. Eleven
## carry the payload in base 31 and the twelfth is a check: a weighted sum mod 31, which catches any
## one character mistyped and any two neighbours swapped.
##
## [b]The payload is mixed radix[/b]: each row is an index into its own list in [TourneyConfig],
## multiplied out, then the 24-bit seed beside it. 31^11 holds it with room to spare.

const ALPHABET := "23456789ABCDEFGHJKMNPQRSTUVWXYZ"
const BASE := 31
const PAYLOAD_DIGITS := 11
const SEED_BITS := 24
const SEED_RANGE := 1 << SEED_BITS
## The partner row's values, in order: rolled, the six tiers, couch, then the 128 knights.
const PARTNER_FIXED := 8


## The code for [param config] ridden from [param seed_value] (masked to 24 bits).
static func encode(config: TourneyConfig, seed_value: int) -> String:
	var value := _config_index(config) * SEED_RANGE + (seed_value & (SEED_RANGE - 1))
	var digits: Array[int] = []
	for i in PAYLOAD_DIGITS:
		digits.push_front(value % BASE)
		@warning_ignore("integer_division")
		value = value / BASE
	digits.append(_check(digits))
	var chars := ""
	for i in digits.size():
		if i > 0 and i % 4 == 0:
			chars += "-"
		chars += ALPHABET[digits[i]]
	return chars


## [config, seed] for a code, or an empty array for one that does not read: a wrong length, a
## character not in the alphabet, a failed check, or a row out of range. Dashes, spaces and case are
## forgiven.
static func decode(code: String) -> Array:
	var clean := normalise(code)
	if clean.length() != PAYLOAD_DIGITS + 1:
		return []
	var digits: Array[int] = []
	for c in clean:
		var d := ALPHABET.find(c)
		if d < 0:
			return []
		digits.append(d)
	var check: int = digits.pop_back()
	if _check(digits) != check:
		return []
	var value := 0
	for d in digits:
		value = value * BASE + d
	var seed_value := value % SEED_RANGE
	@warning_ignore("integer_division")
	var config := _config_from(value / SEED_RANGE)
	if config == null:
		return []
	return [config, seed_value]


## Upper case with the dashes and spaces out.
static func normalise(code: String) -> String:
	return code.to_upper().replace("-", "").replace(" ", "").strip_edges()


## "7K2Q9XFA3MEW" as "7K2Q-9XFA-3MEW".
static func pretty(code: String) -> String:
	var clean := normalise(code)
	var out := ""
	for i in clean.length():
		if i > 0 and i % 4 == 0:
			out += "-"
		out += clean[i]
	return out


static func is_valid(code: String) -> bool:
	return not decode(code).is_empty()


static func _check(digits: Array[int]) -> int:
	var sum := 0
	for i in digits.size():
		sum += digits[i] * (i + 1)
	return sum % BASE


# --- The rows, as one number ---

## [value, radix] for each row, most significant first. The order is fixed for ever: a code
## written by one build has to read the same in the next.
static func _rows(c: TourneyConfig) -> Array:
	return [
		[c.teams - 1, 2],
		[TourneyConfig.SIZES.find(c.size), TourneyConfig.SIZES.size()],
		[TourneyConfig.GRADES.find(c.grade), TourneyConfig.GRADES.size()],
		[_partner_index(c.partner), PARTNER_FIXED + Roster.SIZE],
		[int(c.couch), 2],
		[int(c.final_bo5), 2],
		[int(c.third_place), 2],
		[TourneyConfig.SEASONS.find(c.season), TourneyConfig.SEASONS.size()],
		[TourneyConfig.WEATHERS.find(c.weather), TourneyConfig.WEATHERS.size()],
		[TourneyConfig.TIMES.find(c.time), TourneyConfig.TIMES.size()],
		[TourneyConfig.LANDSCAPES.find(c.landscape), TourneyConfig.LANDSCAPES.size()],
		[TourneyConfig.TERRAINS.find(c.terrain), TourneyConfig.TERRAINS.size()],
		[TourneyConfig.AMMOS.find(c.ammo), TourneyConfig.AMMOS.size()],
		[c.rounds - TourneyConfig.ROUNDS_MIN, TourneyConfig.ROUNDS_MAX - TourneyConfig.ROUNDS_MIN + 1],
	]


static func _config_index(c: TourneyConfig) -> int:
	var value := 0
	for row: Array in _rows(c):
		value = value * int(row[1]) + maxi(0, int(row[0]))
	return value


static func _config_from(value: int) -> TourneyConfig:
	var radices: Array[int] = []
	for row: Array in _rows(TourneyConfig.new()):
		radices.append(int(row[1]))
	var picks: Array[int] = []
	picks.resize(radices.size())
	for i in range(radices.size() - 1, -1, -1):
		picks[i] = value % radices[i]
		@warning_ignore("integer_division")
		value = value / radices[i]
	if value != 0:
		return null
	var c := TourneyConfig.new()
	c.teams = picks[0] + 1
	c.size = TourneyConfig.SIZES[picks[1]]
	c.grade = TourneyConfig.GRADES[picks[2]]
	c.partner = _partner_key(picks[3])
	c.couch = picks[4] == 1
	c.final_bo5 = picks[5] == 1
	c.third_place = picks[6] == 1
	c.season = TourneyConfig.SEASONS[picks[7]]
	c.weather = TourneyConfig.WEATHERS[picks[8]]
	c.time = TourneyConfig.TIMES[picks[9]]
	c.landscape = TourneyConfig.LANDSCAPES[picks[10]]
	c.terrain = TourneyConfig.TERRAINS[picks[11]]
	c.ammo = TourneyConfig.AMMOS[picks[12]]
	c.rounds = picks[13] + TourneyConfig.ROUNDS_MIN
	return c


static func _partner_index(key: String) -> int:
	if key == TourneyConfig.PARTNER_ROLLED:
		return 0
	var tier := BotDifficulty.DUEL_KEYS.find(key)
	if tier >= 0:
		return 1 + tier
	if key == TourneyConfig.PARTNER_COUCH:
		return 7
	if Roster.is_id(key):
		return PARTNER_FIXED + clampi(key.substr(1).to_int(), 0, Roster.SIZE - 1)
	return 1 + BotDifficulty.DUEL_KEYS.find("knight")


static func _partner_key(index: int) -> String:
	if index == 0:
		return TourneyConfig.PARTNER_ROLLED
	if index <= BotDifficulty.DUEL_KEYS.size():
		return BotDifficulty.DUEL_KEYS[index - 1]
	if index == 7:
		return TourneyConfig.PARTNER_COUCH
	return Roster.id_for(index - PARTNER_FIXED)
