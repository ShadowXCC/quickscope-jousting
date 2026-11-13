extends RefCounted
class_name MatchTally
## Every rider's match, counted by chair: what the results page reads (M15, docs/UI_FLOW.md §4.8).
##
## [b]Every peer keeps one, and only the host's is published.[/b] Every resolved shot reaches every
## peer reliably ([method MatchSim._rpc_shot_resolved] is call_local), so each tally sees the same
## shots - and the room shows the host's, so "everybody reads the same results" is one dictionary
## sent once rather than four counts hoped to agree. A late joiner's own tally is short of what
## happened before it arrived, and that does not matter unless it becomes the host, which a late
## joiner never does mid-match: it is not in the succession order until it has been seated.
## A migrated host's tally does matter, and it is whole, because it has counted since it joined.
##
## [b]The same arithmetic as the save file.[/b] What a kill, a headshot or a no-scope is comes from
## [method StatsTracker.shooter_credits], so a results page cannot credit a no-scope the record
## then refuses. The difference is whose: [StatsTracker] counts this machine's players into a
## file, and this counts every chair into a page.

## Counters a chair has. Deaths are the victim's; the rest are the shooter's.
const KEYS: Array[StringName] = [StatSheet.KILLS, StatSheet.HEADSHOTS, StatSheet.NOSCOPES,
	StatSheet.HORSE_HITS, StatSheet.SHIELDS_BROKEN, StatSheet.DEATHS, &"shots"]

## target id -> {key: count}.
var chairs := {}
## Shots already counted, by (shooter, requested tick): a resolution can arrive twice (the
## shooter's prediction and the host's word), and counting both would double a kill.
var _counted := {}


func _init() -> void:
	reset()


func reset() -> void:
	chairs.clear()
	_counted.clear()
	for target: int in SeatTable.TARGETS:
		var row := {}
		for key: StringName in KEYS:
			row[key] = 0
		chairs[target] = row


## One shot, as the host resolved it. [param snap_start] is where the rifle's snap window opens,
## in seconds, which is what separates a no-scope from a quickscope.
func record(shot: Dictionary, snap_start: float) -> void:
	var shooter := int(shot.get("shooter", -1))
	if not chairs.has(shooter):
		return
	if shot.get("reject", "") != "":
		return
	var key := Vector2i(shooter, int(shot.get("requested", 0)))
	if _counted.has(key):
		return
	_counted[key] = true
	_add(shooter, &"shots")
	for credit: StringName in StatsTracker.shooter_credits(shot, snap_start):
		_add(shooter, credit)
	if int(shot.get("damage", Damage.OUTCOME_NONE)) == Damage.OUTCOME_KILL \
			and int(shot.get("dummy", -1)) < 0:
		var lane := int(shot.get("target", -1))
		var seat := int(shot.get("seat", -1))
		if lane >= 0 and seat >= 0:
			_add(Hitboxes.target_id(lane, seat), StatSheet.DEATHS)


func value(target: int, key: StringName) -> int:
	return int((chairs.get(target, {}) as Dictionary).get(key, 0))


func _add(target: int, key: StringName, amount := 1) -> void:
	var row: Dictionary = chairs.get(target, {})
	row[key] = int(row.get(key, 0)) + amount


## For the wire: target -> {key as String: count}.
func to_dict() -> Dictionary:
	var out := {}
	for target: Variant in chairs:
		var row := {}
		for key: Variant in chairs[target]:
			row[String(key)] = int(chairs[target][key])
		out[int(target)] = row
	return out


## The callouts a results page shows (docs/UI_FLOW.md §4.8): which chair stands out at what,
## as {callout id: target}. Pure, so every peer derives the same ones from the same counts. Only
## counts above nought earn one, and a tie goes to the lower target id, so it is stable.
static func callouts(rows: Dictionary, seated: Array) -> Dictionary:
	var out := {}
	for spec: Array in [["most_kills", "kills"], ["most_heads", "headshots"],
			["most_noscopes", "noscopes"], ["horse_enemy", "horse_hits"],
			["most_deaths", "deaths"], ["trigger_happy", "shots"]]:
		var best := -1
		var best_count := 0
		for target: int in SeatTable.TARGETS:
			if not seated.has(target):
				continue
			var count := int((rows.get(target, {}) as Dictionary).get(spec[1], 0))
			if count > best_count:
				best = target
				best_count = count
		if best >= 0:
			out[spec[0]] = best
	return out
