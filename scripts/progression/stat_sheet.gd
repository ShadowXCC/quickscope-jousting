extends RefCounted
class_name StatSheet
## A player's record: nine counters, kept twice over and split by team size.
##
## docs/DESIGN.md asks for "kills, deaths, headshots, no-scopes, shields broken,
## horse hits, and rounds won / matches won / matches played each split 1v1 / 2v2
## / combined". This is that, as arithmetic, so the shape is a unit test rather
## than something the armory discovers.
##
## [b]Combined is derived, never stored.[/b] Three numbers where two would do is
## three numbers that can disagree, and a save file written by an older build
## would arrive with a combined column that no longer matches its parts. So the
## file holds 1v1 and 2v2 and [method value] adds them on demand.
##
## [b]Two buckets, because M7 made practice a match you can lose.[/b] A kill off
## a champion bot is a real kill through the whole shot path, and counting it
## beside a kill off a person would make the lifetime numbers mean nothing -
## while throwing it away would leave anybody with nobody to play an empty
## armory for ever. So every counter exists twice: [constant PEOPLE] for a match
## where every chair held a person, [constant PRACTICE] for anything with a bot
## in it. The armory shows both columns.

const PEOPLE := &"people"
const PRACTICE := &"practice"
const BUCKETS: Array[StringName] = [PEOPLE, PRACTICE]

const DUEL := &"1v1"
const TEAM := &"2v2"
const SPLITS: Array[StringName] = [DUEL, TEAM]
## Not a stored split. See the class comment.
const COMBINED := &"combined"

const KILLS := &"kills"
const DEATHS := &"deaths"
const HEADSHOTS := &"headshots"
const NOSCOPES := &"noscopes"
const SHIELDS_BROKEN := &"shields_broken"
const HORSE_HITS := &"horse_hits"
const ROUNDS_WON := &"rounds_won"
const MATCHES_WON := &"matches_won"
const MATCHES_PLAYED := &"matches_played"

## In the order the armory lists them.
const KEYS: Array[StringName] = [
	KILLS, DEATHS, HEADSHOTS, NOSCOPES, SHIELDS_BROKEN, HORSE_HITS,
	ROUNDS_WON, MATCHES_WON, MATCHES_PLAYED,
]

const LABELS := {
	KILLS: "Kills", DEATHS: "Deaths", HEADSHOTS: "Headshots",
	NOSCOPES: "No-scopes", SHIELDS_BROKEN: "Shields broken",
	HORSE_HITS: "Horse hits", ROUNDS_WON: "Rounds won",
	MATCHES_WON: "Matches won", MATCHES_PLAYED: "Matches played",
}

## bucket -> split -> key -> count. Dense: every combination exists from
## construction, so nothing downstream ever tests whether a counter is there.
var counts := {}

## The tourney record (M20): "16/county" -> {"entered", "won", "best"}, and "feats" -> counts of
## the things a title is earned for. Kept on the sheet rather than beside it, so a title or a camo
## earned in a tourney is earned the way every other one is - from the sheet - and the copy taken
## as a match starts ([method StatsTracker.newly_earned]) shows what the tourney added. Read and
## written by [TourneyRecord]; sparse, and left out of [method to_dict] while empty, so a sheet
## from before reads and writes exactly as it did. A tourney always counts in the practice column
## (decided at planning), so it needs no bucket of its own.
var tourney := {}

## The Long Road record (M21): grade -> {"runs", "furthest", "capital", "best"}. Read and written by
## [RoadRecord]; sparse, and left out of [method to_dict] while empty, as the tourney's is.
var road := {}

## The Grand Tourney record (M27): "entered", "won", "second", "best", and the match ids counted.
## Read and written by [GrandRecord]; sparse, and left out of [method to_dict] while empty, as the
## tourney's is. Casual and online, so it needs no bucket of its own either.
var grand := {}


func _init() -> void:
	for bucket: StringName in BUCKETS:
		var splits := {}
		for split: StringName in SPLITS:
			var keys := {}
			for key: StringName in KEYS:
				keys[key] = 0
			splits[split] = keys
		counts[bucket] = splits


## The split a match with [param team_size] riders a team is recorded under.
static func split_for(team_size: int) -> StringName:
	return TEAM if team_size >= 2 else DUEL


static func label_of(key: StringName) -> String:
	return LABELS.get(key, String(key))


static func bucket_label(bucket: StringName) -> String:
	return "People" if bucket == PEOPLE else "Practice"


func add(bucket: StringName, split: StringName, key: StringName, amount: int = 1) -> void:
	if amount == 0 or not counts.has(bucket):
		return
	var splits: Dictionary = counts[bucket]
	if not splits.has(split) or not (splits[split] as Dictionary).has(key):
		# Named rather than created: a key nobody declared is a typo at the call
		# site, and inventing a counter for it would hide the typo in a column
		# the armory never shows.
		push_error("[stats] no counter %s / %s / %s" % [bucket, split, key])
		return
	splits[split][key] += amount


## One counter. [param split] may be [constant COMBINED], which adds the stored
## splits rather than reading a stored total.
func value(bucket: StringName, split: StringName, key: StringName) -> int:
	if not counts.has(bucket):
		return 0
	if split == COMBINED:
		var total := 0
		for one: StringName in SPLITS:
			total += value(bucket, one, key)
		return total
	var splits: Dictionary = counts[bucket]
	if not splits.has(split):
		return 0
	return int((splits[split] as Dictionary).get(key, 0))


## One counter summed over both buckets: what a player means by "how many have
## I ever got".
func lifetime(key: StringName) -> int:
	var total := 0
	for bucket: StringName in BUCKETS:
		total += value(bucket, COMBINED, key)
	return total


## Add every counter in [param other] to this sheet. How a match's ledger is
## committed, and how two save files would be merged.
func merge(other: StatSheet) -> void:
	if other == null:
		return
	for bucket: StringName in BUCKETS:
		for split: StringName in SPLITS:
			for key: StringName in KEYS:
				add(bucket, split, key, other.value(bucket, split, key))


func is_empty() -> bool:
	for key: StringName in KEYS:
		if lifetime(key) != 0:
			return false
	return true


## Plain strings and ints, for JSON. Zeroes are written too: the file is small
## either way, and a dense file is one a person can read and edit.
func to_dict() -> Dictionary:
	var out := {}
	for bucket: StringName in BUCKETS:
		var splits := {}
		for split: StringName in SPLITS:
			var keys := {}
			for key: StringName in KEYS:
				keys[String(key)] = value(bucket, split, key)
			splits[String(split)] = keys
		out[String(bucket)] = splits
	if not tourney.is_empty():
		out["tourney"] = tourney.duplicate(true)
	if not road.is_empty():
		out["road"] = road.duplicate(true)
	if not grand.is_empty():
		out["grand"] = grand.duplicate(true)
	return out


## [b]Unknown buckets, splits and keys are dropped, not kept.[/b] This parses a
## file on disk that a person may have edited and that an older or newer build
## may have written. Anything the current shape does not declare has nowhere to
## go, and keeping it would mean [method value] returning numbers from a column
## that no longer exists.
static func from_dict(data: Dictionary) -> StatSheet:
	var sheet := StatSheet.new()
	for bucket: StringName in BUCKETS:
		var splits: Variant = data.get(String(bucket), null)
		if not (splits is Dictionary):
			continue
		for split: StringName in SPLITS:
			var keys: Variant = (splits as Dictionary).get(String(split), null)
			if not (keys is Dictionary):
				continue
			for key: StringName in KEYS:
				# Negatives clamped away: a counter cannot run backwards, and a
				# hand-edited -5 would otherwise subtract from the combined
				# column for ever.
				sheet.add(bucket, split, key,
					maxi(0, int((keys as Dictionary).get(String(key), 0))))
	var record: Variant = data.get("tourney", null)
	if record is Dictionary:
		sheet.tourney = TourneyRecord.cleaned(record as Dictionary)
	var road_record: Variant = data.get("road", null)
	if road_record is Dictionary:
		sheet.road = RoadRecord.cleaned(road_record as Dictionary)
	var grand_record: Variant = data.get("grand", null)
	if grand_record is Dictionary:
		sheet.grand = GrandRecord.cleaned(grand_record as Dictionary)
	return sheet
