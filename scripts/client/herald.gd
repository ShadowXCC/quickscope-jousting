extends Node
class_name Herald
## The herald: what gets said, what gets blown, and which of the two things that
## just happened is the one worth saying (M11).
##
## [b]M4 put lines on the HUD; this is the thing that decides them.[/b] Until
## M11 every announcement was a [method Hud.say] call sitting next to whatever
## signal had fired, which works right up until two of them land in the same
## tick: a round chambering would wipe out "A KILL" because it happened to be
## second. Announcements now carry a weight and the loud ones hold the line.
## That is the whole of what this class adds over a string.
##
## [b]One per player, because what just happened to one of them did not
## necessarily happen to the other.[/b] A splitscreen pair in a 2v2 can be on
## two different teams; "ROUND TO YOU" is not a fact about the match, it is a
## fact about a chair. So a [Herald] is built per [PlayerView] and told which
## slot it speaks for.
##
## [b]The register is the game's: a sincere medieval world with an MLG-nostalgia
## layer over it.[/b] docs/DESIGN.md names heralds and killcams as where that
## layer lives, so the lists are called the lists, a round is won TO YOU, and a
## headshot taken as the scope seats is a QUICKSCOPE. Lines are short by house
## rule - they are read in the middle of a closing pass by someone looking down
## a scope - and the horn says the rest.

## How important an announcement is. A louder one is never stepped on by a
## quieter one while it is still up.
enum Weight {
	CHATTER = 10,   ## chambered, re-formed: useful, not urgent
	PHASE = 30,     ## a pass, a turnaround
	STRIKE = 50,    ## a wound, a graze, the horse
	KILL = 70,      ## somebody is down
	ROUND = 85,     ## a round is decided
	MATCH = 100,    ## so is the match
}

## How long a line holds the floor against a quieter one, in seconds.
const HOLD := 1.6

## A shot fired with the scope this far up or less is a no-scope, in seconds.
const NO_SCOPE := 0.03

## How close two kills by one team have to be to be called a double, in ticks.
## Six seconds is about one pass of the ladder.
const DOUBLE_TICKS := 360

## What the herald just said: the line, the horn behind it, and its weight.
signal announced(line: String, sting: StringName, weight: int)

## Which of this machine's players this herald speaks for.
var slot := 0

var _sim: MatchSim
var _rider: Rider
var _weight := 0
var _held := 0.0
## Kills by lane, as [code][tick, round][/code], for calling a double.
var _last_kill := {}
## Whether anybody has died yet this match.
var _blooded := false


func watch(sim: MatchSim, p_slot: int) -> void:
	_sim = sim
	slot = p_slot
	_rider = sim.local_riders[p_slot] if p_slot < sim.local_riders.size() else null
	sim.local_rider_assigned.connect(_on_local_rider_assigned)
	sim.round_started.connect(_on_round_started)
	sim.round_ended.connect(_on_round_ended)
	sim.match_ended.connect(_on_match_ended)
	sim.match_reset.connect(_on_match_reset)
	sim.phase_scheduled.connect(_on_phase_scheduled)
	sim.rounds_chambered.connect(_on_rounds_chambered)
	sim.shot_resolved.connect(_on_shot_resolved)
	sim.reform_ended.connect(_on_reform_ended)


func _process(delta: float) -> void:
	if _held > 0.0:
		_held = maxf(0.0, _held - delta)
		if _held <= 0.0:
			_weight = 0


## Say [param line] and blow [param sting], unless something louder is still up.
func say(line: String, sting: StringName, weight: int) -> void:
	if _held > 0.0 and weight < _weight:
		return
	_weight = weight
	_held = HOLD
	announced.emit(line, sting, weight)


func _on_local_rider_assigned(rider: Rider, p_slot: int) -> void:
	if p_slot == slot:
		_rider = rider


func _on_round_started(number: int) -> void:
	# The first round calls the knights riding against you, by name (M19, decided at Start M19:
	# the herald names them at the start, and nothing on the HUD after that).
	var call := ""
	if number == 1:
		# A Long Road stop is called for what it is (M21, docs/UI_FLOW.md §4.12): "SER N0SC0PE BLOCKS
		# THE ROAD", "THE GATE OF ASHVALE — SER N0SC0PE". The round-1 knight call follows.
		var road := road_call()
		if road != "":
			say(road, SoundBank.HORN_SHORT, Weight.PHASE)
			call = knight_call()
		else:
			# A tourney match is called by its round (M20): "SEMI-FINAL — SER N0SC0PE", with no card.
			call = tourney_call()
			if call == "":
				call = knight_call()
	say(call if call != "" else "ROUND %d — TO THE LISTS" % number, SoundBank.HORN_SHORT,
		Weight.PHASE)


## A Long Road stop's call (M21), or empty for a match that is not one.
func road_call() -> String:
	if _sim == null or _sim.rules == null or not MatchRules.ROAD_CALLS.has(_sim.rules.call):
		return ""
	var perk := ""
	if _sim.rules.call == "road_rival":
		# The rival's call names their perk (M22): "SER N0SC0PE AGAIN — GREAT HELM".
		var ids: Variant = _sim.rules.gear.get(Hitboxes.target_id(RailsPath.LANE_B, Hitboxes.SEAT_PRIMARY), [])
		if ids is Array and not (ids as Array).is_empty():
			perk = RoadGoods.name_of((ids as Array)[0])
	return road_line(_sim.rules.call, _across().front() if not _across().is_empty() else "",
		_sim.rules.place, perk)


## What the herald says for road call [param call] with [param who] across, at [param place], and a
## [param perk] named (M22). Static, for the test.
static func road_line(call: String, who: String, place: String, perk := "") -> String:
	var line := Lines.line("road_calls", call, "%s")
	var rider := who if who != "" else "A RIDER"
	if call == "road_gate":
		return (line % [place if place != "" else "THE TOWN", rider]).to_upper()
	var said := (line % rider).to_upper()
	return said + " — " + perk.to_upper() if perk != "" else said


## Who rides across from this view's rider, by short name, primaries first.
func _across() -> Array[String]:
	var across: Array[String] = []
	for target: int in SeatTable.TARGETS:
		if _rider != null and Hitboxes.lane_of_target(target) == _mine():
			continue
		if _rider == null and Hitboxes.lane_of_target(target) == RailsPath.LANE_A:
			continue
		if _sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
			continue
		var k := _sim.rules.knight_for(target)
		if k != null and Hitboxes.seat_of_target(target) == Hitboxes.SEAT_PRIMARY:
			across.append(k.short_name().to_upper())
	return across


## "SEMI-FINAL — SER N0SC0PE": the tourney round, then who rides across from this view's rider, by
## short name. Empty outside a tourney.
func tourney_call() -> String:
	if _sim == null or _sim.rules == null or _sim.rules.call == "" \
			or MatchRules.ROAD_CALLS.has(_sim.rules.call):
		return ""
	var round_name := Lines.line("tourney_rounds", _sim.rules.call, _sim.rules.call).to_upper()
	var across: Array[String] = []
	for target: int in SeatTable.TARGETS:
		if _rider != null and Hitboxes.lane_of_target(target) == _mine():
			continue
		if _sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
			continue
		var k := _sim.rules.knight_for(target)
		if k != null and Hitboxes.seat_of_target(target) == Hitboxes.SEAT_PRIMARY:
			across.append(k.short_name().to_upper())
	return "%s — %s" % [round_name, across[0] if not across.is_empty() else "TO THE LISTS"]


## "SER N0SC0PE THE BOLD — KNIGHT, RUSHER": the knights in the chairs across from this view's
## rider, or empty when there are none (a person, a plain bot, or nobody seated here). Two knights
## on one horse are called by name alone, so the line still fits.
func knight_call() -> String:
	if _sim == null or _sim.rules == null or _rider == null:
		return ""
	var across: Array[Knight] = []
	for target: int in SeatTable.TARGETS:
		if Hitboxes.lane_of_target(target) == _mine() \
				or _sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
			continue
		var k := _sim.rules.knight_for(target)
		if k != null:
			across.append(k)
	if across.is_empty():
		return ""
	if across.size() == 1:
		var k := across[0]
		if k.style == BotStyle.Style.PLAIN:
			# A road folk (M21) rides plain, so their tier is all there is to say.
			return "%s — %s" % [k.full_name().to_upper(), Knight.tier_word(k.tier).to_upper()]
		return "%s — %s, %s" % [k.full_name().to_upper(), Knight.tier_word(k.tier).to_upper(),
			k.style_key().to_upper()]
	return " & ".join(across.map(func(k: Knight) -> String: return k.full_name().to_upper()))


func _on_round_ended(winner_lane: int, wins: Dictionary) -> void:
	if _sim.match_over():
		# The match call is a tick or two away and says more.
		return
	var mine := _is_mine(winner_lane)
	say("%s — %s" % ["ROUND TO YOU" if mine else "ROUND TO THEM", _score(wins)],
		SoundBank.HORN_DOUBLE if mine else SoundBank.HORN_LOW, Weight.ROUND)


func _on_match_ended(winner_lane: int, wins: Dictionary) -> void:
	var mine := _is_mine(winner_lane)
	say("%s — %s" % ["THE MATCH IS YOURS" if mine else "THE MATCH IS THEIRS",
		_score(wins)], SoundBank.FANFARE if mine else SoundBank.HORN_LOW, Weight.MATCH)


func _on_match_reset() -> void:
	_blooded = false
	_last_kill.clear()
	say("A FRESH MATCH", SoundBank.HORN_SHORT, Weight.PHASE)


func _on_phase_scheduled(entry: RoundFlow.Entry) -> void:
	match entry.phase:
		RoundFlow.PHASE_CHARGE:
			# Named for the rung of the ladder rather than for the charge, since
			# every pass after the first is also a charge and the thing that
			# changed is the distance.
			if entry.pass_index == 0:
				say("CHARGE", SoundBank.HORN_SHORT, Weight.PHASE)
			else:
				say("PASS %d — %.0f m" % [entry.pass_index + 1,
					_sim.layout.separation_for_pass(entry.pass_index)],
					SoundBank.HORN_SHORT, Weight.PHASE)
		RoundFlow.PHASE_TURN:
			# The one phase worth a warning: the aim stays live through it, so a
			# held shot can punish an exposed back - which cuts both ways.
			say("WHEEL ABOUT — AIM LIVE", SoundBank.HORN_SHORT, Weight.PHASE)
		RoundFlow.PHASE_REFORM:
			# A migration landed (M9): the pass is being ridden again rather
			# than resumed, and a player is about to find themselves back on a
			# line they had left.
			say("RE-FORM — PASS %d AGAIN" % (entry.pass_index + 1), &"", Weight.CHATTER)


func _on_reform_ended(_at_tick: int) -> void:
	say("RIDE ON", SoundBank.HORN_SHORT, Weight.CHATTER)


func _on_rounds_chambered(_tick: int, rounds: int) -> void:
	say("CHAMBERED" if rounds == 1 else "CHAMBERED ×%d" % rounds, &"", Weight.CHATTER)


## What a resolved shot did, from this player's side of it.
##
## Only shots this player fired or took: in a duel that is all of them, but the
## signal carries every shot the host resolves and a 2v2 puts four riders in the
## arena.
func _on_shot_resolved(shot: Dictionary) -> void:
	if _rider == null or String(shot.get("reject", "")) != "":
		return
	var outcome := int(shot.get("damage", Damage.OUTCOME_NONE))
	if outcome == Damage.OUTCOME_NONE:
		return
	var lane := int(shot.get("lane", -1))
	var mine := _is_mine(lane)
	var at_me := _is_mine(int(shot.get("target", -1)))
	if not mine and not at_me:
		return
	match outcome:
		Damage.OUTCOME_WOUND:
			say("YOU ARE WOUNDED" if at_me else "A WOUND ON THEM", &"", Weight.STRIKE)
		Damage.OUTCOME_GRAZE:
			say("GRAZED" if at_me else "A GRAZE", &"", Weight.STRIKE)
		Damage.OUTCOME_HORSE:
			say("YOUR HORSE TOOK IT" if at_me else "THEIR HORSE TOOK IT",
				&"", Weight.STRIKE)
		# The Long Road's gear turning a hit (M22).
		Damage.OUTCOME_HELM:
			say("THE HELM HOLDS" if at_me else "THEIR HELM HOLDS", &"", Weight.STRIKE)
		Damage.OUTCOME_BREASTPLATE, Damage.OUTCOME_HEAVY:
			say("THE PLATE HOLDS" if at_me else "THEIR PLATE HOLDS", &"", Weight.STRIKE)
		Damage.OUTCOME_IRON_WILL:
			say("IRON WILL" if not at_me else "YOU STAND", &"", Weight.STRIKE)
		Damage.OUTCOME_SHIELD:
			if int(shot.get("seat", -1)) == Hitboxes.SEAT_PRIMARY:
				say("THE BUCKLER HOLDS" if at_me else "THEIR BUCKLER HOLDS", &"", Weight.STRIKE)
		Damage.OUTCOME_KILL:
			_call_the_kill(shot, mine, at_me, lane)


## The one announcement the meta layer is actually for.
##
## [b]Named for how it was taken, not for what it hit.[/b] docs/DESIGN.md's
## quickscope is a snap window 180-280 ms into the scope-in, and a player who
## lands one has done the thing the whole game is built around - so the herald
## says so. A shot from the hip is a no-scope, a shot in the window is a
## quickscope, and anything else is named for its zone and its range, which is
## the sincere half of the same sentence.
func _call_the_kill(shot: Dictionary, mine: bool, at_me: bool, lane: int) -> void:
	if at_me and not mine:
		say("DOWN", SoundBank.STING_DOWN, Weight.KILL)
		return
	# The flourishes. First blood is once a match; a double is two riders of the
	# same team put down inside a pass, which in a 2v2 is the thing that ends a
	# round on its own.
	var tick := NetworkTime.tick
	var round_number := _sim.flow.at(tick).round_number if _sim != null else 0
	var blooded := _blooded
	_blooded = true
	# [b]Within one round, not just within six seconds.[/b] A round ends on a
	# kill and the next forms a few seconds later, so a plain tick window called
	# the opening kill of round 2 a double on the closing kill of round 1 - which
	# it plainly is not. A double is two riders of one team put down in the same
	# round, which in a 2v2 is the thing that ends it outright.
	var before: Array = _last_kill.get(lane, [])
	var double := blooded and not before.is_empty() \
		and int(before[1]) == round_number \
		and tick - int(before[0]) < DOUBLE_TICKS
	_last_kill[lane] = [tick, round_number]
	say(kill_line(shot, _sim.rifle_tuning, not blooded, double),
		SoundBank.STING_KILL, Weight.KILL)


## What a kill is called.
##
## [b]Static, and taking its numbers rather than reading them.[/b] This is the
## one line in the game that is pure meta layer, so it is the one most worth
## pinning in a test - and a function that needs a live [MatchSim] to answer
## "what do you call a headshot at 480 m" is a function nothing can ask.
static func kill_line(shot: Dictionary, tuning: RifleTuning, first_blood: bool,
		double: bool) -> String:
	var parts := PackedStringArray()
	var scope := float(shot.get("scope", 0.0))
	if scope <= NO_SCOPE:
		parts.append("NO-SCOPE")
	elif tuning != null and scope >= tuning.snap_start_seconds() \
			and scope <= tuning.snap_end_seconds():
		parts.append("QUICKSCOPE")
	elif int(shot.get("zone", 0)) == Hitboxes.ZONE_HEAD:
		parts.append("HEADSHOT")
	else:
		parts.append("A KILL")
	parts.append("%.0f m" % float(shot.get("range", 0.0)))
	if first_blood:
		parts.append("FIRST BLOOD")
	elif double:
		parts.append("DOUBLE")
	return " · ".join(parts)


func _score(wins: Dictionary) -> String:
	var mine := int(wins.get(_mine(), 0))
	var theirs := int(wins.get(RailsPath.opposing_lane(_mine()), 0))
	return "%d:%d" % [mine, theirs]


## The lane this player is riding, falling back to A so there is a side to speak
## from before an assignment arrives.
func _mine() -> int:
	return _rider.lane if _rider != null else RailsPath.LANE_A


func _is_mine(lane: int) -> bool:
	return lane == _mine()
