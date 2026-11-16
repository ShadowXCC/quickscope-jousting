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

## 2 from M22: the pack (crowns, gear, items), a joining knight and a bout. A version 1 run (M21) reads
## on with Plain's purse and nothing in the pack.
const VERSION := 2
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
## The purse (M22): crowns, gear, items, trinkets, curses, the kit and its pool.
var pack := RoadPack.new()
## A knight who sought to join a 1v1 run (M22, "A knight seeks to join"), the tier they joined at, and
## the towns reached then: they climb one a town from it, as a setup partner does.
var joined := ""
var joined_rank := 0
var joined_towns := 0
## The bout being ridden at an event (M22): a spec from [RoadEvents], or empty.
var bout := {}


# --- Setting off ---

static func start(p_road: Road, kit: StringName = RoadUnlocks.PLAIN, pool: Array = []) -> RoadRun:
	var run := RoadRun.new()
	run.road = p_road
	var pair: Array = LIVES.get(p_road.config.teams, LIVES[1])
	run.lives = int(pair[0])
	run.cap = int(pair[1])
	run.seat = "couch" if p_road.config.is_teams() \
		and p_road.config.partner == RoadConfig.PARTNER_COUCH else "knight"
	# The kit (M22, decided at Start M22): its lives, and with the Pilgrim's its cap; its purse, gear
	# and trinkets are the pack's.
	run.pack = RoadPack.start(kit, pool)
	var k := RoadUnlocks.kit(run.pack.kit)
	var more := int(k.get("lives", 0))
	run.lives = maxi(1, run.lives + more)
	if bool(k.get("cap", false)):
		run.cap += more
	run.pack.seat_people(run.people(), 0)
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


## Riders a team: 2 in a 2v2 run, or once a knight has joined a 1v1 (M22).
func teams() -> int:
	return 2 if road.config.is_teams() or joined != "" else 1


## The knight beside you: the road's partner in a 2v2 run, or the one who joined.
func partner_id() -> String:
	return road.partner_id if road.config.is_teams() else joined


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
	if not bout.is_empty() and key == String(bout.get("key", "")):
		return bout_stop()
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
##
## [b]M22:[/b] a Scout's report names everyone to the next town ("the map names opponents further
## ahead"), and the Crow feather one stop more.
func reveal() -> void:
	for option: Road.Stop in options():
		_assign(option)
	var ahead := 1 + scouting()
	var s := stretch
	var i := step
	for _n in ahead:
		i += 1
		if i >= road.stretch(s).steps.size():
			s += 1
			i = 0
		for option: Road.Stop in options_at(s, i):
			_assign(option)


## How many stops past the next the map names: to the town with a Scout's report, one more with the
## Crow feather.
func scouting() -> int:
	if pack.team.has(String(RoadGoods.SCOUT)):
		return maxi(1, current().steps.size() - step - 1)
	return 1 if pack.trinkets.has(String(RoadGoods.CROW_FEATHER)) else 0


func opponents(key: String) -> Array:
	return assigned.get(key, [])


func _assign(stop: Road.Stop) -> void:
	if stop == null or not stop.is_joust() or assigned.has(stop.key):
		return
	var rng := road.rng_for("opponent", stop.key)
	var ids: Array = []
	if stop.kind == Road.RIVAL or (stop.kind == Road.BOUT and bool(bout.get("rival", false))):
		var own := Roster.knight(String(rival.id))
		var rank := int(rival.rank)
		var own_rank := BotDifficulty.rank_of(own.tier) if own != null else rank
		ids.append(Roster.ranked(String(rival.id), BotDifficulty.DUEL_KEYS[rank]) if rank > own_rank \
			else String(rival.id))
	while ids.size() < riders_against(stop):
		var id := _draw(stop, rng, ids)
		if id == "":
			break
		ids.append(id)
	assigned[stop.key] = ids


## One rider for [param stop]: a road folk for a skirmish, else a knight of its tier and style; the
## nearest that fits when none is left; past the capital, the least met.
func _draw(stop: Road.Stop, rng: RandomNumberGenerator, taken: Array) -> String:
	var busy := _busy(taken)
	if stop.is_folk():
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
		if taken.has(k.id) or k.id == partner_id() or _named_ahead(k.id):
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
	if partner_id() != "":
		out[partner_id()] = true
	if road.partner_id != "":
		out[road.partner_id] = true
	if not rival.is_empty():
		out[String(rival.id)] = true
	return out


## Everyone a draw steps round, for a joining knight's draw.
func busy_ids() -> Dictionary:
	return _busy([])


## How many ride against [param stop]: the team's size, or two against one in a 1v1 run's ambush and
## the ride-on's outnumbered jousts (decided at planning).
func riders_against(stop: Road.Stop) -> int:
	if stop.kind == Road.BOUT and bool(bout.get("range", false)):
		return 0
	if teams() == 1 and outnumbered(stop):
		return 2
	return teams()


## Whether [param stop] puts two against your one: an ambush in a 1v1 run, or, past the capital,
## more often the further you go (decided at planning: "outnumbered jousts get more common").
func outnumbered(stop: Road.Stop) -> bool:
	if teams() > 1:
		return false
	if stop.kind == Road.BOUT:
		return bool(bout.get("outnumbered", false))
	if stop.stretch < Road.STRETCHES or (stop.kind != Road.JOUST and stop.kind != Road.OFFER):
		return false
	var chance := minf(0.4, 0.1 * float(stop.stretch - Road.STRETCHES + 1))
	return road.rng_for("outnumbered", stop.key).randf() < chance


func _named_ahead(id: String) -> bool:
	for key: Variant in assigned:
		for other: Variant in assigned[key]:
			if Roster.base_of(String(other)) == id:
				return true
	return false


## The knight riding beside you, at the road's tier: "k042@squire". One who joined climbs from the
## tier they joined at, a tier a town (M22).
func partner_key() -> String:
	var id := partner_id()
	if id == "":
		return ""
	var rank := road.partner_rank(towns_reached) if road.config.is_teams() \
		else mini(joined_rank + towns_reached - joined_towns, BotDifficulty.ORDER.size() - 1)
	return Roster.ranked(id, BotDifficulty.DUEL_KEYS[clampi(rank, 0, BotDifficulty.ORDER.size() - 1)])


## How many people at this machine ride now: two when a couch player holds the second seat.
func people() -> int:
	return 2 if teams() > 1 and seat == "couch" else 1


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
	var against := riders_against(stop)
	var size := maxi(teams(), against)
	var rules := MatchRules.of(c.ammo as MatchRules.AmmoMode, c.rounds, stop.wins, size, "knight")
	var ids := opponents(stop.key)
	var b_primary := Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY)
	var b_second := Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND)
	var a_second := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)
	if ids.size() > 0:
		rules.chair_bots[b_primary] = String(ids[0])
	if size > 1 and ids.size() > 1:
		rules.chair_bots[b_second] = String(ids[1])
	if teams() > 1 and seat == "knight" and partner_id() != "":
		rules.chair_bots[a_second] = partner_key()
	# The range (M22): the Training Yard's dummies along the line, a dummy riding the far lane, and five
	# rounds for one pass.
	if stop.kind == Road.BOUT and bool(bout.get("range", false)):
		rules.practice_range = true
		rules.ammo_mode = MatchRules.AmmoMode.FIXED_PER_PASS
		rules.rounds_per_pass = RoadEvents.RANGE_ROUNDS
		rules.chair_bots[b_primary] = "dummy"
	_dress(rules, stop)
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


## Put the purse into [param rules] (M22): the people's gear, curses and trinkets on lane A's chairs and
## horse, the items that fire in the lists, and the opponents' perks on lane B.
func _dress(rules: MatchRules, stop: Road.Stop) -> void:
	var a_primary := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_PRIMARY)
	var a_second := Hitboxes.target_id(RailsPath.LANE_A, Hitboxes.SEAT_SECOND)
	for pair: Array in [[a_primary, PRIMARY], [a_second, SECOND]]:
		if pair[1] == SECOND and teams() < 2:
			continue
		var ids := Gear.clean(pack.chair_ids(String(pair[1])))
		if not ids.is_empty():
			rules.gear[int(pair[0])] = ids
		# A Field dressing in the pack is there for either rider (decided here: the pack is the
		# team's; the sim counts each chair's own, and what they spent comes off the pack after).
		if pack.armed(RoadGoods.FIELD_DRESSING):
			rules.dressings[int(pair[0])] = pack.count(RoadGoods.FIELD_DRESSING)
	if teams() > 1 and pack.armed(RoadGoods.REMOUNT):
		rules.remounts[a_second] = pack.count(RoadGoods.REMOUNT)
	var shod := Gear.clean(pack.horse_ids(), true)
	if not shod.is_empty():
		rules.horse_gear[RailsPath.LANE_A] = shod
	var perks := perks_of(stop)
	for target: Variant in perks:
		if int(target) == RailsPath.LANE_B + 100:
			var ids := Gear.clean(perks[target], true)
			if not ids.is_empty():
				rules.horse_gear[RailsPath.LANE_B] = ids
			continue
		var ids := Gear.clean(perks[target])
		if not ids.is_empty():
			rules.gear[int(target)] = ids


# --- Perks (M22) ---

## The perks a boss carries: the gear, plus three for bosses only (decided at Start M22).
const PERKS_BOSS: Array[StringName] = [Gear.CHAMBER, Gear.QUICK_BOLT, Gear.STEADY, Gear.HAIR_TRIGGER,
	Gear.BREASTPLATE, Gear.GREAT_HELM, Gear.BUCKLER, Gear.DESTRIER, Gear.IRON_WILL,
	Gear.TWIN_CHAMBER, Gear.WARHORSE]
## The perks an ordinary knight may carry: the gear alone.
const PERKS: Array[StringName] = [Gear.CHAMBER, Gear.QUICK_BOLT, Gear.STEADY, Gear.HAIR_TRIGGER,
	Gear.BREASTPLATE, Gear.GREAT_HELM, Gear.BUCKLER, Gear.DESTRIER]
## A lane-B horse's perks are keyed here, beside the chairs' target ids.
const HORSE_KEY := RailsPath.LANE_B + 100


## Who carries what at [param stop]: target id -> perk ids, and [constant HORSE_KEY] for the horse's
## (decided at planning: gate bosses and your rival always carry one, shown on the map; from stretch 4
## the odd ordinary knight; in the ride-on more, and more often). Rolled from the road's seed, so the
## map can show it and a fall-back meets the same. Marked (a curse) gives everyone one.
func perks_of(stop: Road.Stop) -> Dictionary:
	if stop == null or not stop.is_joust() or stop.is_folk():
		return {}
	var range_bout := stop.kind == Road.BOUT and bool(bout.get("range", false))
	if range_bout:
		return {}
	var rng := road.rng_for("perk", stop.key if stop.kind != Road.RIVAL else "rival|" + String(rival.get("id", "")))
	var n := 0
	var boss := false
	match stop.kind:
		Road.GATE, Road.RIVAL:
			n = 1
			boss = true
		Road.CAPITAL:
			n = 2
			boss = true
		Road.BOUT:
			boss = bool(bout.get("rival", false))
			n = 1 if boss or bool(bout.get("perked", false)) else 0
		_:
			if stop.stretch >= Road.STRETCHES:
				var deep := float(stop.stretch - Road.STRETCHES)
				n = (1 if rng.randf() < minf(0.9, 0.4 + 0.1 * deep) else 0) \
					+ (1 if rng.randf() < minf(0.6, 0.1 * (deep + 1.0)) else 0)
			elif stop.stretch >= 3:
				n = 1 if rng.randf() < 0.15 + 0.05 * float(stop.stretch - 3) else 0
	if pack.curses.has(String(RoadGoods.MARKED)):
		n = maxi(n, 1)
	var out := {}
	var b_primary := Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY)
	var chairs: Array[int] = [b_primary]
	# The ambush in a 2v2 run is a pair who both carry perks (decided at Start M22).
	if stop.kind == Road.BOUT and bool(bout.get("perked", false)):
		chairs.append(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_SECOND))
	var list := PERKS_BOSS if boss else PERKS
	for chair: int in chairs:
		var picks: Array[StringName] = []
		for _i in n:
			var options: Array[StringName] = []
			for id: StringName in list:
				if not picks.has(id) and not (id == Gear.BUCKLER and riders_against(stop) > 1):
					options.append(id)
			if options.is_empty():
				break
			picks.append(options[rng.randi_range(0, options.size() - 1)])
		for id: StringName in picks:
			if Gear.is_horse_id(id):
				(out.get_or_add(HORSE_KEY, []) as Array).append(String(id))
			else:
				(out.get_or_add(chair, []) as Array).append(String(id))
	return out


## The perks [param stop]'s riders carry, as the map and the herald name them: ["Great helm"].
func perk_names(stop: Road.Stop) -> PackedStringArray:
	var names := PackedStringArray()
	var perks := perks_of(stop)
	for key: Variant in perks:
		for id: Variant in perks[key]:
			var n := RoadGoods.name_of(id) if RoadGoods.has(id) else Lines.line("road_goods", str(id),
				str(id).capitalize())
			if not names.has(n):
				names.append(n)
	return names


# --- The purse's stops (M22) ---

## Whether [param id] can be had on this run: in its pool, for its team size, and not gear for a
## Pauper.
func sells(id: StringName) -> bool:
	var e := RoadGoods.entry(id)
	if e.is_empty() or not RoadUnlocks.in_pool(id, pack.pool):
		return false
	if bool(e.get("solo", false)) and teams() > 1:
		return false
	if bool(e.get("pair", false)) and teams() < 2:
		return false
	if bool(RoadUnlocks.kit(pack.kit).get("no_gear", false)):
		var kind := RoadGoods.kind_of(id)
		if kind == RoadGoods.GEAR or kind == RoadGoods.HORSE or kind == RoadGoods.TEAM:
			return false
	return true


## A shop's stock at [param key] (a stop, or a town's smith or stable): rolled from the road's seed and
## the pool, rolled again for each Lucky charm spent there. [param shop] is the smith, the stable, or
## empty for a merchant's cart (odder stock: anything any shop sells).
func stock(key: String, shop: StringName) -> Array[StringName]:
	var place := pack.place(key)
	var rerolls := int(place.get("rerolls", 0))
	var rng := road.rng_for("stock", "%s|%d" % [key, rerolls])
	var sold: Array[StringName] = []
	for id: StringName in RoadGoods.sold_at(shop):
		if sells(id):
			sold.append(id)
	var n := 4 if shop == RoadGoods.SMITH or shop == RoadGoods.NOWHERE else 3
	var out: Array[StringName] = []
	while out.size() < n and not sold.is_empty():
		var i := rng.randi_range(0, sold.size() - 1)
		out.append(sold[i])
		sold.remove_at(i)
	return out


## What [param id] costs at [param key]'s shop.
func price_at(key: String, id: StringName, merchant: bool) -> int:
	return RoadGoods.price(id, stretch, merchant)


## Buy [param id] at [param key] for [param seat], from [param player]'s purse. False if it cannot be
## had (owned, unaffordable, sold out here).
func buy(key: String, id: StringName, player: int, seat_key: String = PRIMARY, merchant := false) -> bool:
	var place := pack.place(key)
	var bought: Array = place.get_or_add("bought", [])
	var kind := RoadGoods.kind_of(id)
	if kind != RoadGoods.ITEM and pack.owns(id, seat_key):
		return false
	if kind == RoadGoods.ITEM and bought.has("%s" % id):
		return false
	var cost := price_at(key, id, merchant)
	if not pack.pay(player, cost):
		return false
	pack.give(id, seat_key)
	if kind != RoadGoods.GEAR:
		bought.append(String(id))
	else:
		bought.append("%s@%s" % [id, seat_key])
	# A Pardon is a fall-back at once; nothing else to wait for.
	if id == RoadGoods.PARDON:
		pack.spend(id)
		fallbacks += 1
	return true


## REROLL at a shop or a boss's spoils: a Lucky charm spent, and the stock rolled again.
func reroll(key: String) -> bool:
	if pack.count(RoadGoods.LUCKY_CHARM) <= 0:
		return false
	pack.spend(RoadGoods.LUCKY_CHARM)
	var place := pack.place(key)
	place["rerolls"] = int(place.get("rerolls", 0)) + 1
	return true


## A boss's spoils (decided at planning: "one of three, free"): three pieces the run does not own.
func spoils_offer(key: String) -> Array[StringName]:
	var place := pack.place(key)
	var rerolls := int(place.get("rerolls", 0))
	var rng := road.rng_for("spoils", "%s|%d" % [key, rerolls])
	var open: Array[StringName] = []
	for id: StringName in RoadGoods.sold_at(RoadGoods.NOWHERE):
		if sells(id) and id != RoadGoods.PARDON and not pack.owns(id):
			open.append(id)
	var out: Array[StringName] = []
	while out.size() < 3 and not open.is_empty():
		var i := rng.randi_range(0, open.size() - 1)
		out.append(open[i])
		open.remove_at(i)
	return out


func take_spoil(key: String, id: StringName, seat_key: String = PRIMARY) -> void:
	var place := pack.place(key)
	if place.has("taken"):
		return
	place["taken"] = String(id)
	pack.give(id, seat_key)


## The inn's prices at this stretch.
func life_price() -> int:
	return RoadPurse.inflate(RoadPurse.INN_LIFE, stretch)


func lift_price() -> int:
	return RoadPurse.inflate(RoadPurse.INN_LIFT, stretch)


func buy_life(player: int) -> bool:
	if lives >= cap or not pack.pay(player, life_price()):
		return false
	lives += 1
	return true


func buy_lift(player: int) -> String:
	if not pack.is_cursed() or not pack.pay(player, lift_price()):
		return ""
	return pack.lift_curse()


## Whether a Bribe can wave [param stop] through: a blocker, with one in the pack.
func can_bribe(stop: Road.Stop) -> bool:
	return stop != null and Road.BLOCKERS.has(stop.kind) and pack.count(RoadGoods.BRIBE) > 0


## BRIBE (M22): the blocker waves you through - no purse, no renown, and nobody met.
func bribe() -> void:
	var stop := here_stop()
	if not can_bribe(stop):
		return
	pack.spend(RoadGoods.BRIBE)
	log.append({"key": stop.key, "kind": String(stop.kind), "opponents": opponents(stop.key).duplicate(),
		"won": false, "bribed": true, "score": [0, 0], "day": day(), "renown": 0})
	if stop.kind == Road.RIVAL:
		# A rival bribed off the road waits again, further on.
		_set_rival(String(rival.id), stop)
	advance()


## The items that fire on their own at the map (decided at planning: "one-use items fire on their own
## when they apply"; the map's toggle holds one back): Mend, Farrier, an Extra life. Returns what
## happened, a line each.
func fire_map_items() -> PackedStringArray:
	var out := PackedStringArray()
	for key: String in [PRIMARY, SECOND]:
		if int(wounds[key]) > 0 and pack.armed(RoadGoods.MEND):
			pack.spend(RoadGoods.MEND)
			wounds[key] = int(wounds[key]) - 1
			out.append(Lines.line("road", "item_mend", "Mend: a wound closes."))
	if horse > 0 and pack.armed(RoadGoods.FARRIER):
		pack.spend(RoadGoods.FARRIER)
		horse = 0
		out.append(Lines.line("road", "item_farrier", "Farrier: the horse is sound."))
	while lives < cap and pack.armed(RoadGoods.EXTRA_LIFE):
		pack.spend(RoadGoods.EXTRA_LIFE)
		lives += 1
		out.append(Lines.line("road", "item_life", "Extra life: LIVES %d.") % lives)
	return out


## A death in the lists (M22): a Second wind or the Phoenix feather saves the life ("a would-be death
## knocks you from the saddle instead"); Blood money makes it cost two. Returns "second_wind",
## "phoenix", or "" when a life (or two) went.
func take_death() -> String:
	if pack.armed(RoadGoods.SECOND_WIND):
		pack.spend(RoadGoods.SECOND_WIND)
		return "second_wind"
	if pack.trinkets.has(String(RoadGoods.PHOENIX_FEATHER)) and pack.phoenix:
		pack.phoenix = false
		return "phoenix"
	lose_life()
	if pack.team.has(String(RoadGoods.BLOOD_MONEY)):
		lose_life()
	return ""


## A knight joins a 1v1 run (M22, "A knight seeks to join"): two lives into the pool, its cap raised to
## 2v2's, and the road ahead redrawn for a pair.
func join(id: String, rank: int) -> void:
	if id == "" or teams() > 1:
		return
	joined = id
	joined_rank = clampi(rank, 0, BotDifficulty.ORDER.size() - 1)
	joined_towns = towns_reached
	var pair: Array = LIVES[2]
	cap = int(pair[1])
	lives = mini(lives + 2, cap)
	seat = "knight"
	# Who rides the stops ahead was drawn for one; draw them again for two.
	for key: Variant in assigned.keys():
		if String(key) != here:
			assigned.erase(key)
	reveal()


# --- Bouts (M22) ---

## The bout being ridden as a stop: its key, tier, style and length, at the event's place on the road.
func bout_stop() -> Road.Stop:
	if bout.is_empty():
		return null
	var at := here_stop()
	var stop := Road.Stop.new()
	stop.key = String(bout.key)
	stop.stretch = at.stretch if at != null else stretch
	stop.step = at.step if at != null else step
	stop.kind = Road.BOUT
	stop.rank = clampi(int(bout.get("rank", 0)), 0, BotDifficulty.ORDER.size() - 1)
	stop.style = int(bout.get("style", BotStyle.Style.PLAIN))
	stop.wins = clampi(int(bout.get("wins", 1)), 1, 3)
	stop.folk = bool(bout.get("folk", false))
	return stop


## The stop the lists ride now: the bout, or the stop itself.
func riding_stop() -> Road.Stop:
	return bout_stop() if not bout.is_empty() else here_stop()


func begin_bout(spec: Dictionary) -> Road.Stop:
	bout = spec.duplicate(true)
	var stop := bout_stop()
	_assign(stop)
	return stop


## A bout is over: what it did to the run's condition, who was met, its renown. Returns the renown.
func record_bout(won: bool, score: Array, condition: Dictionary, style: Dictionary = {}) -> int:
	var stop := bout_stop()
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
	if won and not bool(bout.get("range", false)):
		earned = roundi(float(RENOWN_TIER[stop.rank]) * 0.8)
		for k: String in RENOWN_STYLE:
			earned += int(style.get(k, 0)) * int(RENOWN_STYLE[k])
		earned = _trinket_renown(earned, style)
		renown += earned
		if bool(bout.get("rival", false)):
			rival = {}
	log.append({"key": stop.key, "kind": "bout", "event": String(bout.get("event", "")),
		"opponents": ids.duplicate(), "won": won, "score": [int(score[0]), int(score[1])],
		"day": day(), "renown": earned, "kills": int(style.get("kills", 0))})
	return earned


func end_bout() -> void:
	if not bout.is_empty():
		assigned.erase(String(bout.key))
	bout = {}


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
		earned = _trinket_renown(renown_for(stop, score, style), style)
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


## Renown with the trinkets' (M22): a Spent casing's +2 a kill, the Airhorn reliquary's +25%.
func _trinket_renown(base: int, style: Dictionary) -> int:
	var n := base
	if pack.trinkets.has(String(RoadGoods.SPENT_CASING)):
		n += 2 * int(style.get("kills", 0))
	if pack.trinkets.has(String(RoadGoods.AIRHORN)):
		n = roundi(float(n) * 1.25)
	return n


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
	# The Phoenix feather's second wind comes back at each town (M22).
	pack.phoenix = true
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
		"towns": towns_reached, "capital_won": capital_won, "pack": pack.to_dict(),
		"joined": joined, "joined_rank": joined_rank, "joined_towns": joined_towns,
		"bout": bout.duplicate(true)}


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
	var pk: Variant = d.get("pack", {})
	pack = RoadPack.from_dict(pk as Dictionary) if pk is Dictionary and not (pk as Dictionary).is_empty() \
		else RoadPack.start(RoadUnlocks.PLAIN, [])
	var j := str(d.get("joined", ""))
	joined = j if Roster.is_id(j) else ""
	joined_rank = clampi(int(d.get("joined_rank", 0)), 0, BotDifficulty.ORDER.size() - 1)
	joined_towns = maxi(0, int(d.get("joined_towns", 0)))
	var bt: Variant = d.get("bout", {})
	bout = (bt as Dictionary).duplicate(true) if bt is Dictionary else {}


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
	# Version 1 is M21's: it reads on with an empty pack (M22).
	var v := int(d.get("version", 0))
	if v != VERSION and v != 1:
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
	run.pack.seat_people(run.profiles.size(), 0)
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
	return "%s · stretch %d step %d · %s · lives %d · fall-backs %d · renown %d · crowns %s · kit %s" % [
		road.describe(), stretch + 1, step + 1, phase, lives, fallbacks, renown,
		"/".join(PackedStringArray(Array(pack.purses).map(func(c: int) -> String: return str(c)))),
		pack.kit]
