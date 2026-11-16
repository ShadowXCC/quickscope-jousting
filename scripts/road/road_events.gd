extends RefCounted
class_name RoadEvents
## The Long Road's events (M22, docs/DESIGN.md "Events are a short card with two or three choices"):
## which one an event stop holds, its card, and what each choice does to the run. A choice that is a
## joust or a range is a bout ([member RoadRun.bout]) ridden in the arena for real; the rest resolve
## on the card.
##
## [b]Rolled from the road's seed[/b] (every roll from its own [method Road.rng_for]), keyed by the
## stop, so a fall-back that comes back to the same stop meets the same event and the same luck.
## Which event a stop holds is fixed the first time the run reaches it ([method RoadPack.place]), so
## a rival set later cannot change a card already read.
##
## The Inn row of the plan's table is the INN stop, which is its own kind on the road.

const SHRINE := &"shrine"
const TOLL := &"toll"
const WAGER := &"wager"
const AMBUSH := &"ambush"
const RANGE := &"range"
const VILLAGE := &"village"
const FIND := &"find"
const RIVAL := &"rival"
const JOINS := &"joins"
const ALL: Array[StringName] = [SHRINE, TOLL, WAGER, AMBUSH, RANGE, VILLAGE, FIND, RIVAL, JOINS]

## What an unattended run chooses at each card when no harness says otherwise: the way that leaves
## the run as it was where there is one, so a check written before the purse measures what it did.
const PASSIVE := {"shrine": "pass", "toll": "pay_toll", "wager": "decline", "ambush": "flee",
	"range": "pass", "village": "pass", "find": "leave", "rival": "pass", "joins": "decline"}

const WEIGHTS := {SHRINE: 14, TOLL: 12, WAGER: 12, AMBUSH: 8, RANGE: 12, VILLAGE: 8, FIND: 14,
	RIVAL: 14, JOINS: 10}

## The range (decided at Start M22: one pass, five rounds, past the Yard's dummies): crowns a hit, more
## for a head, more for a long one.
const RANGE_FEE := 10
const RANGE_ROUNDS := 5
const RANGE_BODY := 6
const RANGE_HEAD := 15
const RANGE_LONG := 5
const RANGE_LONG_M := 350.0
## A village tourney's fee and prize; a toll's; a find's.
const VILLAGE_FEE := 20
const VILLAGE_PRIZE := 80
const TOLL_CROWNS := 25
const AMBUSH_PURSE := 2.5


static func name_of(event: StringName) -> String:
	return Lines.line("road_events", String(event), String(event).capitalize())


## Which event [param stop] holds for [param run]: fixed the first time it is asked.
static func event_at(run: RoadRun, stop: Road.Stop) -> StringName:
	var place := run.pack.place(stop.key)
	if place.has("event"):
		return StringName(str(place.event))
	var odds := {}
	for e: StringName in ALL:
		if eligible(run, stop, e):
			odds[e] = int(WEIGHTS[e])
	var rng := run.road.rng_for("event", stop.key)
	var total := 0
	for e: StringName in odds:
		total += int(odds[e])
	var roll := rng.randi_range(0, maxi(0, total - 1))
	var pick := SHRINE
	for e: StringName in odds:
		roll -= int(odds[e])
		if roll < 0:
			pick = e
			break
	place["event"] = String(pick)
	return pick


static func eligible(run: RoadRun, stop: Road.Stop, e: StringName) -> bool:
	match e:
		RIVAL:
			return not run.rival.is_empty()
		JOINS:
			return run.teams() == 1 and not run.is_ride_on()
		AMBUSH:
			return stop.stretch >= 1
	return true


## The card for [param stop]: {"event", "title", "lines", "choices": [{"id", "label", "help",
## "enabled"}]}.
static func card(run: RoadRun, stop: Road.Stop) -> Dictionary:
	var e := event_at(run, stop)
	var s := stop.stretch
	var lines := PackedStringArray([Lines.line("road_event_lines", String(e), "")])
	var choices: Array = []
	var p := run.pack
	var me := 0
	match e:
		SHRINE:
			var offering := RoadPurse.inflate(RoadPurse.OFFERING, s)
			if p.is_cursed():
				lines.append(Lines.line("road", "cursed_line", "You carry a curse: %s.") %
					RoadGoods.name_of(p.curses[0]))
			choices.append(_choice("offer", offering, p.can_pay(me, offering)))
			choices.append(_choice("pray"))
			choices.append(_choice("pass"))
		TOLL:
			var toll := toll_of(s)
			choices.append(_choice("pay_toll", toll, p.can_pay(me, toll)))
			choices.append(_choice("joust_keeper"))
			choices.append(_choice("ford"))
		WAGER:
			var cap := RoadPurse.stake_cap(s)
			var low := maxi(RoadPurse.STAKE_MIN, cap / 2)
			choices.append(_choice("wager_low", low, p.can_pay(me, low)))
			choices.append(_choice("wager_high", cap, p.can_pay(me, cap)))
			choices.append(_choice("decline"))
		AMBUSH:
			lines.append(Lines.line("road", "ambush_pair" if run.teams() > 1 else "ambush_alone",
				"Two to a horse."))
			choices.append(_choice("fight"))
			choices.append(_choice("flee", flee_cost(run)))
		RANGE:
			choices.append(_choice("take_turn", RANGE_FEE, p.can_pay(me, RANGE_FEE)))
			choices.append(_choice("pass"))
		VILLAGE:
			var fee := RoadPurse.inflate(VILLAGE_FEE, s)
			choices.append(_choice("enter", fee, p.can_pay(me, fee)))
			choices.append(_choice("pass"))
		FIND:
			choices.append(_choice("open"))
			choices.append(_choice("leave"))
		RIVAL:
			lines.append(Lines.line("road", "rival_waits", "%s waits on the road.") %
				_who(String(run.rival.get("id", ""))))
			choices.append(_choice("face"))
			choices.append(_choice("pass"))
		JOINS:
			var id := joiner(run, stop)
			lines.append(Lines.line("road", "joins_line", "%s seeks to join your road.") %
				_who(id))
			choices.append(_choice("take_on"))
			choices.append(_choice("take_seat"))
			choices.append(_choice("decline"))
	return {"event": String(e), "title": name_of(e), "lines": lines, "choices": choices}


static func _who(id: String) -> String:
	var k := Roster.knight(id)
	return k.short_name() if k != null else id


static func _choice(id: String, cost := 0, enabled := true) -> Dictionary:
	var labels := Lines.label("road_choice_" + id)
	var help := labels[1]
	if cost > 0:
		help = Lines.line("road", "costs", "%d crowns") % cost if help == "" \
			else "%s · %s" % [help, Lines.line("road", "costs", "%d crowns") % cost]
	return {"id": id, "label": labels[0], "help": help, "enabled": enabled, "cost": cost}


static func toll_of(s: int) -> int:
	return RoadPurse.inflate(TOLL_CROWNS, s)


## Fleeing an ambush drops a quarter of the purse.
static func flee_cost(run: RoadRun) -> int:
	return run.pack.purse(0) / 4


## The knight who seeks to join at [param stop]: one not met, drawn from the road's seed.
static func joiner(run: RoadRun, stop: Road.Stop) -> String:
	var place := run.pack.place(stop.key)
	if place.has("joiner"):
		return str(place.joiner)
	var band := run.road.band_of(stop.stretch)
	var rank := clampi(floori(float(band[2])), 0, BotDifficulty.ORDER.size() - 1)
	var rng := run.road.rng_for("joiner", stop.key)
	var busy := run.busy_ids()
	var pool := Roster.matching(BotDifficulty.ORDER[rank]).filter(
		func(k: Knight) -> bool: return not busy.has(k.id))
	if pool.is_empty():
		pool = Roster.all().filter(func(k: Knight) -> bool: return not busy.has(k.id))
	var id := (pool[rng.randi_range(0, pool.size() - 1)] as Knight).id if not pool.is_empty() else ""
	place["joiner"] = id
	place["joiner_rank"] = rank
	return id


## Make choice [param choice] at [param stop], paid by [param player]. Returns {"lines", "bout" (a
## bout spec, or empty), "done"}. The run is changed in place.
static func choose(run: RoadRun, stop: Road.Stop, choice: String, player: int = 0) -> Dictionary:
	var e := event_at(run, stop)
	var s := stop.stretch
	var p := run.pack
	var place := p.place(stop.key)
	var rng := run.road.rng_for("event_roll", "%s|%s" % [stop.key, choice])
	var out := {"lines": PackedStringArray(), "bout": {}, "done": true}
	place["chosen"] = choice
	var lines: PackedStringArray = out.lines
	match choice:
		"offer":
			p.pay(player, RoadPurse.inflate(RoadPurse.OFFERING, s))
			if p.is_cursed():
				lines.append(Lines.line("road", "curse_lifted", "The curse lifts: %s.") %
					RoadGoods.name_of(p.lift_curse()))
			elif rng.randf() < 0.6:
				lines.append(_bless(run, rng))
			else:
				lines.append(Lines.line("road", "shrine_nothing", "The saint is silent."))
		"pray":
			var x := rng.randf()
			if x < 0.3:
				lines.append(_bless(run, rng))
			elif x < 0.8:
				lines.append(Lines.line("road", "shrine_nothing", "The saint is silent."))
			else:
				lines.append(_curse(run, rng))
		"pay_toll":
			p.pay(player, toll_of(s))
			lines.append(Lines.line("road", "toll_paid", "The keeper waves you over."))
		"joust_keeper":
			out.bout = bout(run, stop, "keeper", {"folk": true, "wins": 1,
				"purse": toll_of(s) * 2})
			out.done = false
		"ford":
			run.horse = mini(run.horse + 1, MatchRules.CARRY_MAX)
			lines.append(Lines.line("road", "forded", "The river takes its toll on the horse."))
		"wager_low", "wager_high":
			var cap := RoadPurse.stake_cap(s)
			var stake := cap if choice == "wager_high" else maxi(RoadPurse.STAKE_MIN, cap / 2)
			p.pay(player, stake)
			place["stake"] = stake
			out.bout = bout(run, stop, "wager", {"wins": 2, "purse": stake * 2})
			out.done = false
		"fight":
			var spec := {"wins": 1, "outnumbered": run.teams() == 1, "perked": run.teams() > 1,
				"purse": roundi(float(RoadPurse.TIER[run.road.rank_at(s, rng)]) * AMBUSH_PURSE),
				"ambush": true}
			out.bout = bout(run, stop, "ambush", spec)
			out.done = false
		"flee":
			var cost := flee_cost(run)
			p.pay(player, cost)
			lines.append(Lines.line("road", "fled", "You fled, %d crowns lighter.") % cost)
		"take_turn":
			p.pay(player, RANGE_FEE)
			out.bout = bout(run, stop, "range", {"range": true, "wins": 1})
			out.done = false
		"enter":
			p.pay(player, RoadPurse.inflate(VILLAGE_FEE, s))
			out.bout = bout(run, stop, "semi", {"wins": 1})
			out.done = false
		"open":
			var x := rng.randf()
			if x < 0.45:
				var crowns := roundi(rng.randf_range(20.0, 60.0) * (1.0 + 0.15 * float(s)))
				p.add(player, crowns)
				lines.append(Lines.line("road", "found_crowns", "A purse: %d crowns.") % crowns)
			elif x < 0.70:
				var item := _random_item(run, rng)
				p.give(item)
				lines.append(Lines.line("road", "found_item", "A %s.") % RoadGoods.name_of(item))
			elif x < 0.85:
				p.add(player, 10)
				lines.append(_curse(run, rng))
			else:
				lines.append(Lines.line("road", "trap", "A trap! Highwaymen."))
				out.bout = bout(run, stop, "trap", {"folk": true, "wins": 1,
					"purse": RoadPurse.TIER[clampi(run.road.rank_at(s, rng), 0, 5)]})
				out.done = false
		"leave":
			lines.append(Lines.line("road", "left_it", "Best left alone."))
		"face":
			out.bout = bout(run, stop, "rival", {"wins": 2, "rival": true})
			out.done = false
		"take_on", "take_seat":
			run.join(joiner(run, stop), int(place.get("joiner_rank", 0)))
			lines.append(Lines.line("road", "joined", "%s rides with you.") %
				_who(run.partner_id()))
			if choice == "take_seat":
				place["take_seat"] = true
		"decline", "pass":
			lines.append(Lines.line("road", "rode_on", "You ride on."))
	place["lines"] = Array(lines)
	return out


## A bout for [param stop]: one of the event's jousts, as the run rides it.
static func bout(run: RoadRun, stop: Road.Stop, tag: String, spec: Dictionary) -> Dictionary:
	var rng := run.road.rng_for("bout", "%s|%s" % [stop.key, tag])
	var b := spec.duplicate()
	b["key"] = "%s#%s" % [stop.key, tag]
	b["tag"] = tag
	b["event"] = String(event_at(run, stop))
	if not b.has("rank"):
		var rank := run.road.rank_at(stop.stretch, rng)
		if tag == "final":
			rank = mini(rank + 1, BotDifficulty.ORDER.size() - 1)
		b["rank"] = rank
	if bool(b.get("rival", false)):
		b["rank"] = int(run.rival.get("rank", b.rank))
	var styles: Array = run.road.styles_of(stop.stretch)
	b["style"] = BotStyle.Style.PLAIN if bool(b.get("folk", false)) or bool(b.get("range", false)) \
		else int(styles[rng.randi_range(0, styles.size() - 1)])
	if not b.has("purse"):
		b["purse"] = RoadPurse.TIER[clampi(int(b.rank), 0, 5)]
	return b


## A bout is over. Returns {"lines", "bout" (the next, or empty), "done"}.
static func after_bout(run: RoadRun, stop: Road.Stop, b: Dictionary, won: bool, hits := {},
		player: int = 0) -> Dictionary:
	var p := run.pack
	var place := p.place(stop.key)
	var out := {"lines": PackedStringArray(), "bout": {}, "done": true}
	var lines: PackedStringArray = out.lines
	match String(b.get("tag", "")):
		"range":
			var crowns := range_pay(hits)
			p.add(player, crowns)
			lines.append(Lines.line("road", "range_paid", "%d hits: %d crowns.") % [
				int(hits.get("hits", 0)), crowns])
		"keeper":
			if won:
				p.add(player, int(b.purse))
				lines.append(Lines.line("road", "keeper_won", "The keeper yields, and pays %d.") %
					int(b.purse))
			else:
				lines.append(Lines.line("road", "keeper_lost", "Thrown back. You ford it instead."))
				run.horse = mini(run.horse + 1, MatchRules.CARRY_MAX)
		"wager":
			if won:
				p.add(player, int(b.purse))
				lines.append(Lines.line("road", "wager_won", "Wager won: %d crowns.") % int(b.purse))
			else:
				lines.append(Lines.line("road", "wager_lost", "Wager lost."))
		"ambush", "trap":
			if won:
				p.earn(player, int(b.purse))
				lines.append(Lines.line("road", "ambush_won", "They scatter. %d crowns.") % int(b.purse))
			else:
				lines.append(Lines.line("road", "ambush_lost", "They take what they can carry."))
				p.pay(player, p.purse(player) / 4)
		"semi":
			if won:
				lines.append(Lines.line("road", "village_semi", "Through to the final."))
				out.bout = bout(run, stop, "final", {"wins": 1})
				out.done = false
			else:
				lines.append(Lines.line("road", "village_out", "Out in the first round."))
		"final":
			if won:
				var prize := RoadPurse.inflate(VILLAGE_PRIZE, stop.stretch)
				var item := _random_item(run, run.road.rng_for("prize", stop.key))
				p.add(player, prize)
				p.give(item)
				lines.append(Lines.line("road", "village_won", "Champion of the green: %d crowns and a %s.") %
					[prize, RoadGoods.name_of(item)])
			else:
				lines.append(Lines.line("road", "village_second", "Second on the green."))
		"rival":
			lines.append(Lines.line("road", "rival_beaten" if won else "rival_again",
				"The rival is beaten." if won else "Your rival rides off, laughing."))
	place["after"] = Array(lines)
	return out


## The range's purse: [param hits] is {"hits", "heads", "long"}.
static func range_pay(hits: Dictionary) -> int:
	var body := int(hits.get("hits", 0)) - int(hits.get("heads", 0))
	return maxi(0, body) * RANGE_BODY + int(hits.get("heads", 0)) * RANGE_HEAD \
		+ int(hits.get("long", 0)) * RANGE_LONG


static func _bless(run: RoadRun, rng: RandomNumberGenerator) -> String:
	var p := run.pack
	var x := rng.randf()
	if x < 0.3 and (int(run.wounds[RoadRun.PRIMARY]) + int(run.wounds[RoadRun.SECOND]) + run.horse) > 0:
		run.wounds = {RoadRun.PRIMARY: 0, RoadRun.SECOND: 0}
		run.horse = 0
		return Lines.line("road", "blessed_mend", "A blessing: your wounds close.")
	if x < 0.55 and run.lives < run.cap:
		run.lives += 1
		return Lines.line("road", "blessed_life", "A blessing: a life.")
	if x < 0.8:
		var item := _random_item(run, rng)
		p.give(item)
		return Lines.line("road", "blessed_item", "A blessing: a %s.") % RoadGoods.name_of(item)
	run.renown += 20
	return Lines.line("road", "blessed_renown", "A blessing: renown.")


static func _curse(run: RoadRun, rng: RandomNumberGenerator) -> String:
	var open: Array[StringName] = []
	for id: StringName in RoadGoods.of_kind(RoadGoods.CURSE):
		if not run.pack.curses.has(String(id)):
			open.append(id)
	if open.is_empty():
		return Lines.line("road", "shrine_nothing", "The saint is silent.")
	var curse := open[rng.randi_range(0, open.size() - 1)]
	run.pack.give(curse)
	return Lines.line("road", "cursed", "Cursed: %s.") % RoadGoods.name_of(curse)


## A one-use item the pool allows, for a find, a blessing or a prize.
static func _random_item(run: RoadRun, rng: RandomNumberGenerator) -> StringName:
	var items: Array[StringName] = []
	for id: StringName in RoadGoods.of_kind(RoadGoods.ITEM):
		if RoadUnlocks.in_pool(id, run.pack.pool) and run.sells(id) and id != RoadGoods.PARDON:
			items.append(id)
	return items[rng.randi_range(0, items.size() - 1)] if not items.is_empty() else RoadGoods.MEND
