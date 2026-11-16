extends RefCounted
class_name RoadCode
## A Long Road as twelve characters (M21, docs/DESIGN.md "Setup: a road code, shareable as the
## tourney code is"): "R7K2-9XFA-3MEW".
##
## [b]The seed and every setup row[/b], so a friend's code rides the very same road: the stretches,
## the stops, the forks, the ramp, the lands, the seasons and the fronts all come from the seed
## through [Road]'s own generators.
##
## [b]The tourney's alphabet and shape[/b] ([TourneyCode]): thirty-one characters, none that look
## alike, eleven of payload in base 31 and a check. The check is salted, so a tourney code typed
## where a road code goes almost never reads (and a road code never reads as a tourney).
##
## [b]The code does not carry the kit[/b] (decided at Start M22: a code rides the road, and the kit is
## the rider's own pick at setup). M21 held a kit row for it; the row stays, always Plain, so every
## code reads the same road it always did. The partner row holds rolled, the couch, and each of the
## 128 by id.

const ALPHABET := TourneyCode.ALPHABET
const BASE := TourneyCode.BASE
const PAYLOAD_DIGITS := 11
const SEED_BITS := 32
const SEED_RANGE := 1 << SEED_BITS
## Added to the weighted sum before the check digit, so a tourney code fails this check.
const CHECK_SALT := 17
const PARTNER_FIXED := 2


static func encode(config: RoadConfig, seed_value: int) -> String:
	var value := _mixed(_rows(config)) * SEED_RANGE + (seed_value & (SEED_RANGE - 1))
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


## [config, seed], or an empty array for a code that does not read. Dashes, spaces and case are
## forgiven, as the tourney's are.
static func decode(code: String) -> Array:
	var clean := TourneyCode.normalise(code)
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
	var rest := value / SEED_RANGE
	var rows := _rows(RoadConfig.new())
	if rest >= _space(rows):
		return []
	var picks := _picks(rest, rows)
	var c := RoadConfig.new()
	c.teams = picks[0] + 1
	c.partner = _partner_key(picks[1])
	c.grade = RoadConfig.GRADES[picks[2]]
	c.ammo = RoadConfig.AMMOS[picks[3]]
	c.rounds = picks[4] + RoadConfig.ROUNDS_MIN
	# The kit row is always Plain (decided at Start M22); anything else is not a code this game wrote.
	if picks[5] != 0:
		return []
	return [c, seed_value]


static func is_valid(code: String) -> bool:
	return not decode(code).is_empty()


static func _check(digits: Array[int]) -> int:
	var sum := CHECK_SALT
	for i in digits.size():
		sum += digits[i] * (i + 1)
	return sum % BASE


## [value, radix] per row, most significant first. Fixed for ever, as the tourney's are.
static func _rows(c: RoadConfig) -> Array:
	return [
		[c.teams - 1, 2],
		[_partner_index(c.partner), PARTNER_FIXED + Roster.SIZE],
		[maxi(0, RoadConfig.GRADES.find(c.grade)), RoadConfig.GRADES.size()],
		[maxi(0, RoadConfig.AMMOS.find(c.ammo)), RoadConfig.AMMOS.size()],
		[clampi(c.rounds, RoadConfig.ROUNDS_MIN, RoadConfig.ROUNDS_MAX) - RoadConfig.ROUNDS_MIN,
			RoadConfig.ROUNDS_MAX - RoadConfig.ROUNDS_MIN + 1],
		[0, RoadConfig.KIT_ROOM],
	]


static func _mixed(rows: Array) -> int:
	var value := 0
	for row: Array in rows:
		value = value * int(row[1]) + maxi(0, int(row[0]))
	return value


static func _space(rows: Array) -> int:
	var n := 1
	for row: Array in rows:
		n *= int(row[1])
	return n


static func _picks(value: int, rows: Array) -> Array[int]:
	var picks: Array[int] = []
	picks.resize(rows.size())
	for i in range(rows.size() - 1, -1, -1):
		var radix := int(rows[i][1])
		picks[i] = value % radix
		@warning_ignore("integer_division")
		value = value / radix
	return picks


static func _partner_index(key: String) -> int:
	if key == RoadConfig.PARTNER_COUCH:
		return 1
	if Roster.is_id(key):
		return PARTNER_FIXED + clampi(key.substr(1).to_int(), 0, Roster.SIZE - 1)
	return 0


static func _partner_key(index: int) -> String:
	match index:
		0:
			return RoadConfig.PARTNER_ROLLED
		1:
			return RoadConfig.PARTNER_COUCH
	return Roster.id_for(index - PARTNER_FIXED)
