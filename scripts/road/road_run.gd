extends RefCounted
class_name RoadRun
## A Long Road being ridden (M21, docs/DESIGN.md "The Long Road"): where you are on the [Road], the
## clock, your lives and fall-backs, the condition you carry, your renown, your rival, who you have
## met, and the road behind you.
##
## [b]Plain data[/b], like [Road] and the tourney: the director reads results and calls these, and
## the save is [method to_dict]. Nothing in the match simulation reads it; the rules it writes
## ([method rules_for]) are all the sim is told.
##
## [b]Who you meet is drawn as you ride[/b] ([method reveal]): the next stop or two name their
## opponents when the map shows them, each knight at most once a run until the capital (decided at
## planning), and past it those met least first (decided at Start M21). The draw is a function of
## the road's seed and of who has been met, so a fall-back, which puts back who had been met, meets
## the same road again.
##
## [b]Checkpoints are fall-backs, and fall-backs are limited[/b] (decided at planning): a town keeps
## [member snapshot], everything as you reached it, and running out of lives puts it back with one
## fall-back fewer. Out of lives before the first town ends the run (decided at Start M21), and past
## the capital there are no more checkpoints.

const VERSION := 1
## [start, cap] by team size (decided at planning: "Start 3, cap 9"; 2v2 start 5, cap 12).
const LIVES := {1: [3, 9], 2: [5, 12]}
const FALLBACKS := 1

## Renown (decided at Start M21: wins by tier, offers half again, the bosses more, a little for
## style, a bonus for a clean win). Never spent; it ranks runs.
const RENOWN_TIER: Array[int] = [10, 15, 22, 30, 40, 55]
const RENOWN_SKIRMISH := 0.6
const RENOWN_OFFER := 1.5
const RENOWN_BOSS := 2.0
const RENOWN_GATE := 40
const RENOWN_RIVAL := 25
const RENOWN_CAPITAL := 300
const RENOWN_STYLE := {"headshots": 3, "noscopes": 5, "quickscopes": 2, "long": 3}
const RENOWN_CLEAN := 10
## A kill from at least this far is a long kill.
const LONG_KILL_M := 350.0
## The renown at which a crowd is as big as its place allows.
const RENOWN_FULL := 1500.0

const PRIMARY := "primary"
const SECOND := "second"

var road: Road

## The step you are at: choosing on the map, or riding the stop in [member here].
var stretch := 0
var step := 0
## The stop chosen at this step, being ridden or about to be; empty on the map.
var here := ""
## "map", "stop", "town", "capital" (the King's Champion beaten: ride on or rest), "ended".
var phase := "map"
## Hours since Day 1 began.
var time := Road.START_HOUR
var lives := 3
var cap := 9
var fallbacks := FALLBACKS
## What the person's lane carries into its next joust: each rider's wounds, and the horse's hits.
var wounds := {PRIMARY: 0, SECOND: 0}
var horse := 0
var renown := 0
## {"id", "rank", "stretch", "step"} once a knight who beat you was ridden past; empty otherwise.
var rival := {}
## Who you have ridden against this run, and how often.
var met := {}
## Stop key -> the ids who ride it, once [method reveal] has named them.
var assigned := {}
## Who holds the second seat of a 2v2: "knight" (the road's partner) or "couch" (a second player).
var seat := "knight"
## Whether the two couch players have changed places, so the second player rides primary.
var swapped := false
## The profile each local player rides as, by id.
var profiles: Array[String] = []
## The road behind you, a stop at a time.
var log: Array[Dictionary] = []
var best_kill := {}
var towns_reached := 0
## The last town as you reached it: what a fall-back puts back.
var snapshot := {}
var falls := 0
## Times the stop in [member here] has been ridden again.
var rematches := 0
var ended := false
## "fallen", "rest" (at the capital), or "abandoned" (NEW ROAD).
var end_kind := ""
var felled_by := ""
var capital_won := false
var entered := false
var noted := false


# --- Setting off ---

static func start(p_road: Road) -> RoadRun:
	var run := RoadRun.new()
	run.road = p_road
	var pair: Array = LIVES.get(p_road.config.teams, LIVES[1])
	run.lives = int(pair[0])
	run.cap = int(pair[1])
	run.seat = "couch" if p_road.config.is_teams() \
		and p_road.config.partner == RoadConfig.PARTNER_COUCH else "knight"
	run.reveal()
	return run


## Harness only (tools/road_shots.sh, tools/perf_check.sh): put a fresh run at stretch [param s],
## step [param i] (-1 for its last: the gate, or the capital), as if ridden there - its towns
## reached, the morning of a day further on, and who rides there named.
func place_at(s: int, i: int) -> void:
	stretch = maxi(0, s)
	step = clampi(i if i >= 0 else current().steps.size() - 1, 0, current().steps.size() - 1)
	towns_reached = mini(stretch, Road.STRETCHES - 1)
	time = float(stretch + 1) * 24.0 + Road.DAWN
	assigned.clear()
	here = ""
	phase = "map"
	reveal()


# --- Where and when ---

func day() -> int:
	return int(floorf(time / 24.0)) + 1


func hour() -> float:
	return fposmod(time, 24.0)


func g() -> int:
	return road.g_of(stretch, step)


func is_ride_on() -> bool:
	return stretch >= Road.STRETCHES


func current() -> Road.Stretch:
	return road.stretch(stretch)


## The options at this step, with the rival standing in where they wait.
func options() -> Array:
	return options_at(stretch, step)


func options_at(s: int, i: int) -> Array:
	var st := road.stretch(s)
	if i < 0 or i >= st.steps.size():
		return []
	var out: Array = (st.steps[i] as Array).duplicate()
	if not rival.is_empty() and int(rival.stretch) == s and int(rival.step) == i:
		out[0] = _rival_stop(out[0] as Road.Stop)
	return out


func _rival_stop(main: Road.Stop) -> Road.Stop:
	var stop := Road.Stop.new()
	stop.key = main.key
	stop.stretch = main.stretch
	stop.step = main.step
	stop.option = main.option
	stop.kind = Road.RIVAL
	stop.rank = int(rival.rank)
	var k := Roster.knight(String(rival.id))
	stop.style = k.style if k != null else BotStyle.Style.RUSHER
	stop.wins = 2
	return stop


## The stop called [param key] as it stands for this run: the road's, or the rival's.
func stop_of(key: String) -> Road.Stop:
	var base := road.stop(key)
	if base == null:
		return null
	if not rival.is_empty() and base.option == 0 and int(rival.stretch) == base.stretch \
			and int(rival.step) == base.step:
		return _rival_stop(base)
	return base


func here_stop() -> Road.Stop:
	return stop_of(here) if here != "" else null


## The world the stop at this step is ridden in.
func pick_here() -> WorldPick:
	return road.pick_for(g(), hour())


## The world the stop at this step will be ridden in once you get there: the clock moved on by the
## step's hours. What the map builds behind itself before a stop is chosen; every option at a step
## arrives at the same hour, so it is the world whichever is chosen.
func arrival_pick() -> WorldPick:
	return road.pick_for(g(), fposmod(_clock_after(road.hours_for(g())), 24.0))


# --- Who rides ---

## Name the opponents of every joust at this step and the next (docs/UI_FLOW.md §4.12: "the next
## one or two stops also name their opponent").
func reveal() -> void:
	for option: Road.Stop in options():
		_assign(option)
	var s := stretch
	var i := step + 1
	if i >= road.stretch(s).steps.size():
		s += 1
		i = 0
	for option: Road.Stop in options_at(s, i):
		_assign(option)


func opponents(key: String) -> Array:
	return assigned.get(key, [])


func _assign(stop: Road.Stop) -> void:
	if stop == null or not stop.is_joust() or assigned.has(stop.key):
		return
	var rng := road.rng_for("opponent", stop.key)
	var ids: Array = []
	if stop.kind == Road.RIVAL:
		var own := Roster.knight(String(rival.id))
		var rank := int(rival.rank)
		var own_rank := BotDifficulty.rank_of(own.tier) if own != null else rank
		ids.append(Roster.ranked(String(rival.id), BotDifficulty.DUEL_KEYS[rank]) if rank > own_rank \
			else String(rival.id))
	while ids.size() < road.config.teams:
		var id := _draw(stop, rng, ids)
		if id == "":
			break
		ids.append(id)
	assigned[stop.key] = ids


## One rider for [param stop]: a road folk for a skirmish, else a knight of its tier and style; the
## nearest that fits when none is left; past the capital, the least met.
func _draw(stop: Road.Stop, rng: RandomNumberGenerator, taken: Array) -> String:
	var busy := _busy(taken)
	if stop.kind == Road.SKIRMISH:
		for step_off in [0, 1, -1, 2, -2]:
			var r: int = stop.rank + int(step_off)
			if r < 0 or r >= BotDifficulty.ORDER.size():
				continue
			var pool := Roster.folk_matching(BotDifficulty.ORDER[r]).filter(
				func(k: Knight) -> bool: return not busy.has(k.id))
			if not pool.is_empty():
				return (pool[rng.randi_range(0, pool.size() - 1)] as Knight).id
		if is_ride_on():
			var again := _least_met(Roster.folk(), busy, taken)
			if again != "":
				return again
	var tier := BotDifficulty.ORDER[stop.rank]
	var styled := Roster.matching(tier, stop.style).filter(
		func(k: Knight) -> bool: return not busy.has(k.id))
	if not styled.is_empty():
		return (styled[rng.randi_range(0, styled.size() - 1)] as Knight).id
	for step_off in [0, 1, -1, 2, -2, 3, -3]:
		var r: int = stop.rank + int(step_off)
		if r < 0 or r >= BotDifficulty.ORDER.size():
			continue
		var pool := Roster.matching(BotDifficulty.ORDER[r]).filter(
			func(k: Knight) -> bool: return not busy.has(k.id))
		if not pool.is_empty():
			return (pool[rng.randi_range(0, pool.size() - 1)] as Knight).id
	# Past the capital, met knights return, those met least first (decided at Start M21).
	return _least_met(Roster.matching(tier), busy, taken)


func _least_met(pool: Array, busy: Dictionary, taken: Array) -> String:
	var best := ""
	var fewest := 1 << 30
	for k: Knight in pool:
		if taken.has(k.id) or k.id == road.partner_id or _named_ahead(k.id):
			continue
		var n := int(met.get(k.id, 0))
		if n < fewest or (n == fewest and k.id < best):
			fewest = n
			best = k.id
	return best


## Everyone a draw has to step round: met, named for a stop ahead, the partner, the rival, and
## [param taken] (this stop's other rider).
func _busy(taken: Array) -> Dictionary:
	var out := {}
	for id: Variant in met:
		out[String(id)] = true
	for key: Variant in assigned:
		for id: Variant in assigned[key]:
			out[Roster.base_of(String(id))] = true
	for id: Variant in taken:
		out[Roster.base_of(String(id))] = true
	if road.partner_id != "":
		out[road.partner_id] = true
	if not rival.is_empty():
		out[String(rival.id)] = true
	return out


func _named_ahead(id: String) -> bool:
	for key: Variant in assigned:
		for other: Variant in assigned[key]:
			if Roster.base_of(String(other)) == id:
				return true
	return false


## The knight riding beside you, at the road's tier: "k042@squire".
func partner_key() -> String:
	if road.partner_id == "":
		return ""
	return Roster.ranked(road.partner_id, BotDifficulty.DUEL_KEYS[road.partner_rank(towns_reached)])


## How many people at this machine ride now: two when a couch player holds the second seat.
func people() -> int:
	return 2 if road.config.is_teams() and seat == "couch" else 1


## The local players who ride, in the order the sim seats them.
func lineup() -> Array[int]:
	var out: Array[int] = [0]
	if people() > 1:
		out.append(1)
	return out


## The chair each of [method lineup]'s riders takes: lane A, the first player primary unless the
## pair have swapped.
func targets() -> Array[int]:
	var primary := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)
	var second := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)
	# Built typed: a conditional's array literal is untyped, and the sim's seat_locals refused it
	# (found riding road_check's couch section).
	var out: Array[int] = [primary]
	if people() > 1:
		if swapped:
			out.push_front(second)
		else:
			out.append(second)
	return out


# --- Riding it ---

## Choose option [param option] at this step: you arrive there, and the clock moves on.
func choose(option: int) -> Road.Stop:
	var opts := options()
	if opts.is_empty():
		return null
	var stop: Road.Stop = opts[clampi(option, 0, opts.size() - 1)]
	here = stop.key
	phase = "stop"
	rematches = 0
	_move_clock(road.hours_for(g()))
	reveal()
	return stop


## The clock moves [param hours] on; nobody rides in the small hours, so a stop that would fall
## past [constant Road.CAMP_FROM] is reached at dawn instead.
func _move_clock(hours: float) -> void:
	time = _clock_after(hours)


## The clock [param hours] on from now. It never stands in the small hours between stops, so
## landing there means the riders passed one in the night: they camped, and ride on at dawn.
func _clock_after(hours: float) -> float:
	var t := time + hours
	var h := fposmod(t, 24.0)
	if h >= Road.CAMP_FROM and h < Road.DAWN:
		t = floorf(t / 24.0) * 24.0 + Road.DAWN
	return t


## The rules [param stop] rides under, and who sits where, in [param pick] (the world here when
## null).
func rules_for(stop: Road.Stop, at: WorldPick = null) -> MatchRules:
	var c := road.config
	var rules := MatchRules.of(c.ammo as MatchRules.AmmoMode, c.rounds, stop.wins, c.teams, "knight")
	var ids := opponents(stop.key)
	if ids.size() > 0:
		rules.chair_bots[Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY)] = String(ids[0])
	if c.is_teams() and ids.size() > 1:
		rules.chair_bots[Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND)] = String(ids[1])
	if c.is_teams() and seat == "knight" and road.partner_id != "":
		rules.chair_bots[Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)] = partner_key()
	var pick := at if at != null else pick_here()
	rules.pin = pick.to_dict()
	rules.crowd = crowd_for(pick)
	rules.crowd_scale = crowd_scale(pick)
	rules.call = call_for(stop)
	if stop.kind == Road.GATE:
		rules.place = current().town
	# Condition carries round to round, and the person's lane brings what it rode in with.
	rules.carry = true
	if int(wounds[PRIMARY]) > 0:
		rules.carried[Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)] = int(wounds[PRIMARY])
	if c.is_teams() and int(wounds[SECOND]) > 0:
		rules.carried[Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)] = int(wounds[SECOND])
	if horse > 0:
		rules.carried_horse[RailsPath.LANE_A] = horse
	return rules


## Who watches (decided at planning, "by place, growing with renown"): nobody in the wilds, a few
## at a roadside village, a full stand at a gate and at the capital.
static func crowd_for(pick: WorldPick) -> String:
	match pick.place:
		&"village":
			return MatchRules.CROWD_GALLERY
		&"town":
			return MatchRules.CROWD_TOURNEY
		&"capital":
			return MatchRules.CROWD_FINAL
	return MatchRules.CROWD_NONE


## How full that crowd is: more as your renown grows.
func crowd_scale(pick: WorldPick) -> float:
	var r := clampf(float(renown) / RENOWN_FULL, 0.0, 1.0)
	match pick.place:
		&"village":
			return snappedf(0.35 + 0.65 * r, 0.01)
		&"town":
			return snappedf(0.6 + 0.4 * r, 0.01)
	return 1.0


## What the herald calls a stop on the line (docs/UI_FLOW.md §4.12).
static func call_for(stop: Road.Stop) -> String:
	match stop.kind:
		Road.OFFER:
			return "road_offer"
		Road.GATE:
			return "road_gate"
		Road.CAPITAL:
			return "road_capital"
		Road.RIVAL:
			return "road_rival"
	return "road_block"


## A joust at [member here] is over. [param condition] is what the person's lane carries out of it:
## {"primary", "second", "horse"}, a fallen rider's already fresh. [param style] counts the kills by
## kind ([constant RENOWN_STYLE]'s keys). Returns the renown it earned.
func record_joust(won: bool, score: Array, condition: Dictionary, style: Dictionary = {},
		yielded := false) -> int:
	var stop := here_stop()
	if stop == null:
		return 0
	wounds[PRIMARY] = int(condition.get(PRIMARY, 0))
	wounds[SECOND] = int(condition.get(SECOND, 0))
	horse = int(condition.get("horse", 0))
	var ids := opponents(stop.key)
	for id: Variant in ids:
		var base := Roster.base_of(String(id))
		met[base] = int(met.get(base, 0)) + 1
	var earned := 0
	if won:
		earned = renown_for(stop, score, style)
		renown += earned
		if stop.kind == Road.RIVAL:
			rival = {}
		if stop.kind == Road.CAPITAL:
			capital_won = true
	log.append({"key": stop.key, "kind": String(stop.kind), "opponents": ids.duplicate(),
		"won": won, "score": [int(score[0]), int(score[1])], "day": day(),
		"hour": Road.joust_hour(hour()), "land": String(pick_here().near_land()),
		"season": String(road.season_of(stretch)), "weather": String(pick_here().weather),
		"renown": earned, "rematch": rematches, "yield": yielded,
		"kills": int(style.get("kills", 0))})
	return earned


## What winning [param stop] is worth.
static func renown_for(stop: Road.Stop, score: Array, style: Dictionary) -> int:
	var base := float(RENOWN_TIER[clampi(stop.rank, 0, RENOWN_TIER.size() - 1)])
	match stop.kind:
		Road.SKIRMISH:
			base *= RENOWN_SKIRMISH
		Road.OFFER:
			base *= RENOWN_OFFER
		Road.GATE:
			base = base * RENOWN_BOSS + RENOWN_GATE
		Road.RIVAL:
			base = base * RENOWN_BOSS + RENOWN_RIVAL
		Road.CAPITAL:
			base = base * RENOWN_BOSS + RENOWN_CAPITAL
	var total := roundi(base)
	for k: String in RENOWN_STYLE:
		total += int(style.get(k, 0)) * int(RENOWN_STYLE[k])
	if score.size() >= 2 and int(score[1]) == 0:
		total += RENOWN_CLEAN
	return total


## A kill worth remembering: the longest so far, with what the herald called it.
func note_kill(range_m: float, line: String, opponent: String) -> void:
	if best_kill.is_empty() or range_m > float(best_kill.get("range", 0.0)):
		best_kill = {"range": snappedf(range_m, 0.1), "line": line, "opponent": opponent,
			"day": day()}


## After a loss: REMATCH (the same joust again, decided at Start M21) is allowed anywhere; RIDE
## PAST is not at a gate or the capital (decided at Start M21).
func may_ride_past() -> bool:
	var stop := here_stop()
	return stop != null and stop.kind != Road.GATE and stop.kind != Road.CAPITAL


func rematch() -> void:
	rematches += 1


## Give the stop up and ride on. The first knight to beat you that you ride past becomes your rival,
## and waits one or two stretches on; a rival ridden past again waits again.
func ride_past() -> void:
	var stop := here_stop()
	if stop != null and stop.is_joust() and not stop.is_folk():
		var ids := opponents(stop.key)
		var lost := not log.is_empty() and not bool(log[log.size() - 1].won)
		if lost and not ids.is_empty() and (rival.is_empty() or stop.kind == Road.RIVAL):
			_set_rival(Roster.base_of(String(ids[0])), stop)
	advance()


func _set_rival(id: String, stop: Road.Stop) -> void:
	var rng := road.rng_for("rival", "%s|%s" % [id, stop.key])
	var s := stop.stretch + rng.randi_range(1, 2)
	var st := road.stretch(s)
	var joust_steps: Array[int] = []
	var last := st.steps.size() - (1 if not st.is_ride_on() else 0)
	for i in last:
		var main: Road.Stop = (st.steps[i] as Array)[0]
		if main.kind == Road.JOUST or main.kind == Road.SKIRMISH:
			joust_steps.append(i)
	var at := joust_steps[rng.randi_range(0, joust_steps.size() - 1)] if not joust_steps.is_empty() else 0
	var k := Roster.knight(id)
	var rank := mini((BotDifficulty.rank_of(k.tier) if k != null else stop.rank) + 1,
		BotDifficulty.ORDER.size() - 1)
	rival = {"id": id, "rank": rank, "stretch": s, "step": at}
	# Whoever was named for that stop steps aside for the rival.
	assigned.erase((st.steps[at] as Array)[0].key)


## The stop is behind you: on to the next step, the town, or the capital's choice.
func advance() -> void:
	var opts := options()
	for option: Road.Stop in opts:
		if option.key != here:
			assigned.erase(option.key)
	var stop := here_stop()
	here = ""
	rematches = 0
	if stop != null and stop.kind == Road.CAPITAL:
		phase = "capital"
		return
	step += 1
	if step < current().steps.size():
		phase = "map"
		reveal()
		return
	if is_ride_on():
		stretch += 1
		step = 0
		phase = "map"
		reveal()
		return
	arrive_town()


## Past the gate: the town, its checkpoint kept.
func arrive_town() -> void:
	towns_reached += 1
	phase = "town"
	snapshot = _state()


## ONWARD from a town: the next stretch's map.
func leave_town() -> void:
	stretch += 1
	step = 0
	phase = "map"
	reveal()
	# What the town holds is kept as it was reached; leaving changes nothing a fall-back puts back.


## RIDE ON from the capital: no more checkpoints from here.
func ride_on() -> void:
	snapshot = {}
	towns_reached += 1
	stretch = Road.STRETCHES
	step = 0
	phase = "map"
	reveal()


## The inn (decided at Start M21, free until M22): every wound and the horse mended, and a sleep
## until the next dawn.
func rest() -> void:
	wounds = {PRIMARY: 0, SECOND: 0}
	horse = 0
	var h := hour()
	var next := floorf(time / 24.0) * 24.0 + Road.DAWN
	if h >= Road.DAWN:
		next += 24.0
	time = next


## A life spent: a death in the lists, or a YIELD.
func lose_life() -> void:
	lives = maxi(0, lives - 1)


func is_out_of_lives() -> bool:
	return lives <= 0


## Whether running out of lives here falls back to a town.
func can_fall_back() -> bool:
	return fallbacks > 0 and not snapshot.is_empty()


## Back to the last town exactly as you reached it, with one fall-back fewer. The road behind you
## is kept.
func fall_back() -> void:
	var keep_log := log.duplicate(true)
	var left := fallbacks - 1
	var kept_falls := falls + 1
	var kept_best := best_kill.duplicate()
	var kept_profiles := profiles.duplicate()
	var kept_entered := entered
	var town := snapshot.duplicate(true)
	_restore(town)
	snapshot = town
	fallbacks = left
	falls = kept_falls
	log.assign(keep_log)
	log.append({"key": "fall", "kind": "fall", "day": day(), "town": current().town})
	best_kill = kept_best
	profiles.assign(kept_profiles)
	entered = kept_entered
	phase = "town"


func end(kind: String, by: String = "") -> void:
	ended = true
	end_kind = kind
	felled_by = by
	phase = "ended"


## "FELLED BY SER N0SC0PE · DAY 9 · THE MOOR", or "RESTS IN THE CAPITAL".
func epitaph() -> String:
	if end_kind == "rest":
		return Lines.line("road", "epitaph_rest", "RESTS IN %s") % road.capital.to_upper()
	var k := Roster.knight(felled_by) if felled_by != "" else null
	var land_name := Lines.line("road_lands", String(pick_here().near_land()),
		WorldPick.name_of(pick_here().near_land()))
	if k != null:
		return (Lines.line("road", "epitaph_felled", "FELLED BY %s · DAY %d · %s") % [
			k.short_name(), day(), land_name]).to_upper()
	return (Lines.line("road", "epitaph_fell", "FELL ON DAY %d · %s") % [day(), land_name]).to_upper()


## "Day 4 · dusk · Autumn · the Moor · Rain": what the map says along the top.
func conditions_line() -> String:
	var pick := pick_here()
	var parts := PackedStringArray([Lines.line("road", "day", "Day %d") % day(),
		_hour_word(Road.joust_hour(hour())), String(road.season_of(stretch)).capitalize(),
		Lines.line("road_lands", String(pick.near_land()), WorldPick.name_of(pick.near_land())),
		WorldPick.name_of(pick.weather)])
	return " · ".join(parts)


static func _hour_word(h: float) -> String:
	var pick := WorldPick.new()
	pick.hour = h
	return pick.time_word()


# --- The save ---

## Everything a fall-back puts back.
func _state() -> Dictionary:
	return {"stretch": stretch, "step": step, "here": here, "phase": phase, "time": time,
		"lives": lives, "cap": cap, "fallbacks": fallbacks, "wounds": wounds.duplicate(),
		"horse": horse, "renown": renown, "rival": rival.duplicate(), "met": met.duplicate(),
		"assigned": assigned.duplicate(true), "seat": seat, "swapped": swapped,
		"towns": towns_reached, "capital_won": capital_won}


func _restore(d: Dictionary) -> void:
	stretch = maxi(0, int(d.get("stretch", 0)))
	step = maxi(0, int(d.get("step", 0)))
	here = str(d.get("here", ""))
	phase = str(d.get("phase", "map"))
	var t := float(d.get("time", Road.START_HOUR))
	time = t if is_finite(t) and t >= 0.0 else Road.START_HOUR
	cap = clampi(int(d.get("cap", cap)), 1, 99)
	lives = clampi(int(d.get("lives", lives)), 0, cap)
	fallbacks = maxi(0, int(d.get("fallbacks", FALLBACKS)))
	var w: Variant = d.get("wounds", {})
	wounds = {PRIMARY: 0, SECOND: 0}
	if w is Dictionary:
		wounds[PRIMARY] = clampi(int((w as Dictionary).get(PRIMARY, 0)), 0, 3)
		wounds[SECOND] = clampi(int((w as Dictionary).get(SECOND, 0)), 0, 3)
	horse = clampi(int(d.get("horse", 0)), 0, 3)
	renown = maxi(0, int(d.get("renown", 0)))
	var r: Variant = d.get("rival", {})
	rival = {}
	if r is Dictionary and Roster.is_id(str((r as Dictionary).get("id", ""))):
		rival = {"id": str(r.id), "rank": clampi(int(r.get("rank", 0)), 0, 5),
			"stretch": int(r.get("stretch", 0)), "step": int(r.get("step", 0))}
	met = {}
	var m: Variant = d.get("met", {})
	if m is Dictionary:
		for id: Variant in m:
			if Roster.is_id(str(id)) or Roster.is_folk_id(str(id)):
				met[str(id)] = int((m as Dictionary)[id])
	assigned = {}
	var a: Variant = d.get("assigned", {})
	if a is Dictionary:
		for key: Variant in a:
			var ids: Array = []
			if (a as Dictionary)[key] is Array:
				for id: Variant in (a as Dictionary)[key]:
					if Roster.is_key(str(id)):
						ids.append(str(id))
			assigned[str(key)] = ids
	seat = "couch" if str(d.get("seat", "knight")) == "couch" else "knight"
	swapped = bool(d.get("swapped", false))
	towns_reached = maxi(0, int(d.get("towns", 0)))
	capital_won = bool(d.get("capital_won", false))


func to_dict() -> Dictionary:
	var d := _state()
	d["version"] = VERSION
	d["road_version"] = Road.VERSION
	d["code"] = road.code
	d["road"] = road.digest()
	d["profiles"] = profiles.duplicate()
	d["log"] = log.duplicate(true)
	d["best_kill"] = best_kill.duplicate()
	d["snapshot"] = snapshot.duplicate(true)
	d["falls"] = falls
	d["rematches"] = rematches
	d["ended"] = ended
	d["end_kind"] = end_kind
	d["felled_by"] = felled_by
	d["entered"] = entered
	d["noted"] = noted
	return d


## A run from its save, or null for one this build cannot carry on. A road whose digest moved (a
## build that rolls it differently) still loads and rides on from where it was, with a warning:
## a run lives for weeks, across builds (docs/DESIGN.md "Known risks").
static func from_dict(d: Dictionary) -> RoadRun:
	if int(d.get("version", 0)) != VERSION:
		return null
	var r := Road.from_code(str(d.get("code", "")))
	if r == null:
		return null
	if str(d.get("road", "")) != r.digest():
		push_warning("[road] the saved road %s rolls differently in this build; riding on" % r.code)
	var run := RoadRun.new()
	run.road = r
	run._restore(d)
	var ids: Variant = d.get("profiles", [])
	if ids is Array:
		for id: Variant in ids:
			run.profiles.append(str(id))
	var l: Variant = d.get("log", [])
	if l is Array:
		for entry: Variant in l:
			if entry is Dictionary:
				run.log.append((entry as Dictionary).duplicate(true))
	var b: Variant = d.get("best_kill", {})
	run.best_kill = (b as Dictionary).duplicate() if b is Dictionary else {}
	var snap: Variant = d.get("snapshot", {})
	run.snapshot = (snap as Dictionary).duplicate(true) if snap is Dictionary else {}
	run.falls = maxi(0, int(d.get("falls", 0)))
	run.rematches = maxi(0, int(d.get("rematches", 0)))
	run.ended = bool(d.get("ended", false))
	run.end_kind = str(d.get("end_kind", ""))
	run.felled_by = str(d.get("felled_by", ""))
	run.entered = bool(d.get("entered", false))
	run.noted = bool(d.get("noted", false))
	# A cursor a different build cannot reach is put back on the road it has. At a town it stands
	# one past the stretch's last stop.
	run.step = clampi(run.step, 0, run.current().steps.size() - (0 if run.phase == "town" else 1))
	if run.here != "" and run.stop_of(run.here) == null:
		run.here = ""
		run.phase = "map"
	return run


## A fingerprint of the whole run, for the log and the checks: a resumed run carries on at the same
## digest, and a fall-back lands on its town's.
func digest() -> String:
	return _normal(to_dict()).sha256_text().left(12)


## [param d] as a save writes it and reads it back: JSON brings every number back as a float, so a
## digest of what was saved and of what was read must be taken through the same door.
static func _normal(d: Dictionary) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(d)), "", true)


## A fingerprint of what a fall-back puts back: the run as it stands, minus what a fall-back keeps
## (the road behind you, the fall-backs left). A run fallen back to a town has its town's.
func state_digest() -> String:
	var d := _state()
	d.erase("fallbacks")
	return _normal(d).sha256_text().left(12)


## The same fingerprint of the town [member snapshot] keeps, or empty for none.
func snapshot_digest() -> String:
	if snapshot.is_empty():
		return ""
	var d := snapshot.duplicate(true)
	d.erase("fallbacks")
	return _normal(d).sha256_text().left(12)


func describe() -> String:
	return "%s · stretch %d step %d · %s · lives %d · fall-backs %d · renown %d" % [
		road.describe(), stretch + 1, step + 1, phase, lives, fallbacks, renown]
