extends Resource
class_name MatchRules
## The rules a match is played under, as opposed to how it feels to play.
##
## [ArenaLayout], [RiderTuning], [RifleTuning] and [RoundTuning] are all tuning:
## numbers that get moved until the game feels right, and which every player in
## a match necessarily shares. This is different in kind - it is a [b]choice[/b],
## made once per match, that changes what the match is. The host picks it and
## tells everyone, the way it picks the lane mapping.
##
## [Lobby] is what picks it (M4), and the command line still does too and still
## wins - see [method Boot._parse_args]. The default is what a match plays as if
## nobody says otherwise.
##
## [b]Why ammunition is a rule and not a tuning number.[/b] docs/DESIGN.md
## specifies one supply model - a distance-gated drip, five marks just inside the
## ladder's steps (450 / 350 / 250 / 180 / 120 m since v0.20.2) - and that model
## makes the shrinking pass ladder bite: the closer the pass, the fewer thresholds
## it crosses, so the 140 m pass hands out one round where the 500 m pass hands
## out five. That is a strong rule, and whether
## unspent rounds survive the turnaround changes the whole shape of a round. It
## is not a number to settle by measurement, so it is offered as a choice rather
## than guessed at.
##
## [b]Why the match length is a rule and not a tuning number.[/b] M4 added
## [member rounds_to_win]. docs/DESIGN.md says first to 3, best of 5, and that is
## the default - but how long a match runs is the same kind of thing as how a
## rider is supplied: a choice made once, before anyone rides, that changes what
## the match is rather than how it feels. It is also the number a test harness
## most wants to turn down, because a first-to-1 match reaches its end in a
## third of the ticks.

## How a rider is supplied with ammunition.
enum AmmoMode {
	## Every pass begins with the same number of rounds
	## ([member rounds_per_pass]) and no distance gating at all. The plainest
	## rule: the ammunition clock comes off the approach entirely, and a pass is
	## decided by the shooting rather than by the supply. The default, because it
	## is the rule that needs no explaining to someone riding their first pass.
	FIXED_PER_PASS,
	## docs/DESIGN.md's drip, with unspent rounds surviving the turnaround up to
	## the cap. Holding fire banks ammunition, which is the only way a short pass
	## late in a round has more than one round to spend.
	DRIP_CARRY,
	## The same drip, but the chamber is emptied at every turnaround. Strictly
	## escalating: by the 140 m pass everyone has exactly one round, and there is
	## no reason to hold fire.
	DRIP_STRICT,
}

const MODE_NAMES := {
	AmmoMode.FIXED_PER_PASS: "fixed per pass",
	AmmoMode.DRIP_CARRY: "drip, carries over",
	AmmoMode.DRIP_STRICT: "drip, lost at the turn",
}

## What the command line calls each mode. Also what a lobby dropdown will store.
const MODE_KEYS := {
	"fixed": AmmoMode.FIXED_PER_PASS,
	"carry": AmmoMode.DRIP_CARRY,
	"strict": AmmoMode.DRIP_STRICT,
}

@export var ammo_mode: AmmoMode = AmmoMode.FIXED_PER_PASS

## The standard rounds a pass (v0.20.2: three became five, game-wide). What a Duel rides, what a
## fresh page shows, and what a dictionary with no count in it means.
const STANDARD_ROUNDS := 5
## The most rounds a pass a picker offers: [member RifleTuning.ammo_cap], as a constant the menus
## can reach without the tuning resource. tests/sim/ammo_economy_test.gd holds the two together.
const ROUNDS_MAX := 7

## Rounds handed over at the start of each pass under
## [constant AmmoMode.FIXED_PER_PASS]. Capped by
## [member RifleTuning.ammo_cap] like everything else.
@export var rounds_per_pass := STANDARD_ROUNDS

## Round wins that take the match. docs/DESIGN.md: first to 3, best of 5.
##
## [b]A first-to-N match cannot be drawn, and that is inherited rather than
## arranged.[/b] A round always ends in a kill - the pass ladder repeats at 140 m
## until it does, and the rail-end backstop in [method RoundFlow.turn_due] is
## what guarantees the ladder keeps descending - so every round moves exactly one
## lane's score by exactly one. Two scores that only ever rise one at a time
## cannot both reach N on the same round, so a match ends with a winner and never
## with a tie, whatever N is.
@export var rounds_to_win := 3

## Riders a team: 1 for the duel, 2 for docs/DESIGN.md's 2v2.
##
## [b]A rule and not a tuning number, for the reason the supply is.[/b] It is a
## choice made once, before anyone rides, that changes what the match is - and
## it is the host's, broadcast with the seat mapping, so there is no way for two
## peers to be playing different sizes.
##
## [b]It does not change the node tree.[/b] Both seats of both mounts exist in
## every match, because netfox addresses replicated state by node path and a
## client is told this number only after its arena is built - see
## [method Mount.seats]. All this decides is whether anybody is offered the
## second chair, which is also why a 2v2 a rider short simply rides 2v1.
@export_range(1, 2) var team_size := 1

## What fills a chair nobody is in (M7), as a [BotDifficulty] key.
##
## [b]A rule, for the reason the team size is one.[/b] It is a choice made once,
## before anyone rides, that changes what the match is - and it is the host's,
## because a bot is driven host-side and nobody else could answer for it. So it
## travels with the seat mapping, which also means a client watching a practice
## match knows what it is watching, and M9's migration can hand the bots over
## along with the score.
##
## [b]One key for the kind and the tier together.[/b] A tier only means anything
## for a bot that shoots, so [code]dummy[/code], [code]mobile[/code],
## [code]squire[/code], [code]knight[/code] and [code]champion[/code] are five
## choices rather than two crossed dimensions. See [constant BotDifficulty.KEYS].
@export var bot_key := "mobile"

## Whether a chair a bot fills with a tier is given a named knight, and of which style (M19):
## empty for a plain tier bot, [code]"random"[/code], or a [BotStyle] name.
##
## [b]Empty is the default, and it is what every harness rides[/b]: a tier key on the command line
## is a plain bot, so no check's numbers moved at M19. Every menu sets it, because a bot in a menu's
## match is always a named knight (docs/UI_FLOW.md §4.2). The host turns tier and style into a
## knight when it seats the bot ([method MatchSim.seat_bot]) and puts the knight's id in
## [member chair_bots], so a migration successor rides on with the same knights.
@export var bot_style := ""

## Whether the standing dummies are on the line (M7).
##
## Separate from [member bot_key] because they answer a different question: a bot
## in a chair is an opponent, and a dummy at 380 m is a ruler. M7 decided to have
## both rather than make one of them mean the other. See [PracticeRange].
@export var practice_range := false

## Whether the supply is lifted entirely: pull the trigger and a round is there.
##
## [b]A rule rather than a practice-mode special case.[/b] Everything else here
## is a choice made once that changes what the match is, and this is the same
## kind of thing - it is only ever wanted for drilling, but making it a property
## of practice would hide it inside a mode flag and leave the one place it
## belongs, the panel the host reads before riding, unable to say it. It is also
## the switch every harness in the suite already reaches for
## ([member MatchSim.unlimited_ammo]); this is that switch with a name and an
## owner, broadcast with the rest so a client knows what it is watching.
##
## Off by default, because the default supply already hands over five rounds a
## pass: a rider is not short of ammunition until they choose a drip.
@export var free_ammunition := false

## Which bot sits in which chair, when the host has said (M15, docs/UI_FLOW.md §4.9): target id
## -> a [BotDifficulty] key, or from M19 a knight's id ("k042"). A chair not in here that a bot
## fills gets [member bot_key].
##
## [b]A rule, so it travels the way [member bot_key] does[/b] - with the seat mapping, to every
## peer - and survives a migration for nothing: a successor already holds the rules it was last
## sent. The lobby room's host puts a squire in one chair and a champion in another; the old one
## tier for every empty chair is what this falls back to.
var chair_bots := {}

## The world the match is ridden in (M17): a [WorldPick] key each, or [code]"random"[/code].
##
## [b]The picks, not the roll[/b] (docs/DESIGN.md, "The architecture"). The host resolves these
## into a [WorldPick] when a match begins and publishes it beside the rules, so a Random row
## stays Random here and every rematch rolls again. All four default to Random, which is what
## lets a page that never mentions the world launch exactly the rules it always did - and they
## leave [method to_dict] entirely while they are, so a dictionary from before M17 reads the same.
##
## [b]Cosmetic.[/b] No bullet, horse or hit reads any of them; see [WorldPick].
@export var landscape := "random"
@export var terrain := "random"
@export var weather := "random"
## Named [code]time_of_day[/code] rather than [code]time[/code]: beside the rounds and the wins a
## bare "time" reads as a duration. On the wire it is [code]"time"[/code].
@export var time_of_day := "random"

## A world the host has already decided (M20): a [WorldPick]'s dictionary, used instead of a roll.
## A tourney pins one venue's ground for every match and each match's sky
## ([method Tourney.rules_for]), which is what lets [WorldSwap] ease the weather in on the same
## ground rather than build a second world. Empty everywhere else, and then it leaves
## [method to_dict] entirely.
var pin := {}

## How big a crowd watches (M20, docs/DESIGN.md "The crowd"): none, a gallery, a tourney's, or a
## tourney final's. [b]A rule, so every peer agrees and a migration keeps it[/b], as it keeps the
## rest. The gallery is the default, so the command line and every check ride under the crowd they
## always heard; the Duel and the Training Yard say none (decided at planning: "practice and a
## personal 1v1/2v2 fight").
const CROWD_NONE := "none"
const CROWD_GALLERY := "gallery"
const CROWD_TOURNEY := "tourney"
const CROWD_FINAL := "final"
const CROWDS := [CROWD_NONE, CROWD_GALLERY, CROWD_TOURNEY, CROWD_FINAL]
@export var crowd := CROWD_GALLERY

## What the herald calls the match on the line (M20): a tourney round's key ("sf", "final"), or
## empty for a match that is not one. The opponent's name comes from the chair. From M21 also a
## Long Road stop's ([constant ROAD_CALLS]).
@export var call := ""
## The Long Road's calls (M21, docs/UI_FLOW.md §4.12): a blocker, an offer, a gate, the capital, the
## rival.
const ROAD_CALLS := ["road_block", "road_offer", "road_gate", "road_capital", "road_rival"]
## The place a call names (M21): a gate's town, "THE GATE OF ASHVALE". Empty everywhere else.
@export var place := ""
const PLACE_MAX := 40

## How full the crowd's level is, 0.1 to 1 (M21, docs/DESIGN.md "the crowd goes by place, growing
## with renown"). A rule, as [member crowd] is, so every peer seats the same people. 1 everywhere
## but the Long Road, and then it leaves [method to_dict].
@export var crowd_scale := 1.0

## Condition carries from round to round (M21, docs/DESIGN.md "Carried condition is a rule"): a
## rider who lives keeps their wounds and the horse its hits into the next round of the match, and
## only a death freshens the fallen rider and their horse. Off everywhere but the Long Road, where
## every round of every match before M21 started clean, and then it leaves [method to_dict].
@export var carry := false
## What the riders bring into round 1, as counts so only numbers cross the wire (as with
## [member chair_bots]): target id -> wounds, and lane -> the horse's hits. The Long Road's carried
## condition; empty everywhere else.
var carried := {}
var carried_horse := {}
## No more than this is ever carried: a second wound kills, and the horse stops slowing at its floor.
const CARRY_MAX := 3

## The Long Road's gear and perks (M22, docs/DESIGN.md "Gear and perks are ids per chair in the
## rules"): target id -> the [Gear] ids that chair rides with, a bot's perks and a person's gear,
## curses and trinkets alike. Read where the tuning is read, as arguments ([Gear.Mods]).
var gear := {}
## Lane -> the horse's [Gear] ids: Destrier, Courser, a boss's Warhorse.
var horse_gear := {}
## One-use items that fire in the lists (M22): target id -> how many the chair holds. A Remount puts
## a fallen second back on in the same round; a Field dressing mends a wound between rounds.
var remounts := {}
var dressings := {}


static func of(mode: AmmoMode, rounds: int = STANDARD_ROUNDS, wins: int = 3, team: int = 1,
		bot: String = "mobile", with_range: bool = false,
		free_ammo: bool = false) -> MatchRules:
	var rules := MatchRules.new()
	rules.ammo_mode = mode
	rules.rounds_per_pass = rounds
	rules.bot_key = bot
	rules.practice_range = with_range
	rules.free_ammunition = free_ammo
	# A match to nought rounds is over before it starts, and would leave the
	# host forming no round at all.
	rules.rounds_to_win = maxi(1, wins)
	rules.team_size = clampi(team, 1, Hitboxes.SEATS_PER_MOUNT)
	return rules


## Whether this is a 2v2, which is the one question most callers actually have.
func is_teams() -> bool:
	return team_size > 1


## The bot these rules put in an empty chair (M7).
##
## Built on demand rather than stored, so the rule stays a string on the wire and
## there is one place the table is read - the same reason the ammunition rule is
## an enum here and a supply decision in [method pass_start_supply].
func bot() -> BotDifficulty:
	return _difficulty(bot_key)


## The bot in [param target]'s chair: the host's pick for that chair, else [member bot_key].
func bot_for(target: int) -> BotDifficulty:
	return _difficulty(bot_key_for(target))


func bot_key_for(target: int) -> String:
	return String(chair_bots.get(target, bot_key))


## Whether [param key] is something a chair can hold: a [BotDifficulty] key, a knight's id, or from
## M21 a road folk's or a knight at a road's tier. A shape check for the id, which reads nothing
## (see [method Roster.is_key]).
static func is_bot_key(key: String) -> bool:
	return BotDifficulty.KEYS.has(key) or Roster.is_key(key)


## Whether [param key] is a tier that shoots back, which a knight can be drawn for.
static func is_duel_tier(key: String) -> bool:
	return BotDifficulty.DUEL_KEYS.has(key)


## The knight in [param target]'s chair, or null for a plain bot or a person.
func knight_for(target: int) -> Knight:
	return Roster.knight(bot_key_for(target))


func _difficulty(key: String) -> BotDifficulty:
	var difficulty := BotDifficulty.from_key(key)
	if difficulty != null:
		return difficulty
	push_warning("[rules] unknown bot '%s', filling chairs with mobile targets" % key)
	return BotDifficulty.of(BotDifficulty.Kind.MOBILE)


## Parse a mode written as [code]--ammo=fixed[/code]. Returns -1 for anything
## unrecognised, so the caller can complain rather than silently play a rule
## nobody asked for.
static func mode_from_key(key: String) -> int:
	return int(MODE_KEYS.get(key.strip_edges().to_lower(), -1))


static func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "?")


func describe() -> String:
	var supply := "ammo: %s (%d)" % [mode_name(ammo_mode), rounds_per_pass] if ammo_mode == AmmoMode.FIXED_PER_PASS else "ammo: %s" % mode_name(ammo_mode)
	if free_ammunition:
		supply = "ammo: free"
	var line := "%dv%d  ·  first to %d  ·  %s  ·  %s" % [
		team_size, team_size, rounds_to_win, supply, bot().describe()]
	if practice_range:
		line += "  ·  range"
	if ROAD_CALLS.has(call):
		line += "  ·  the Long Road"
	elif call != "":
		line += "  ·  tourney %s" % call
	# Only what was pinned: a Random row is the default and says nothing worth a line.
	var pinned := world_pins()
	return line + "  ·  " + " · ".join(pinned) if not pinned.is_empty() else line


## The world rows the host pinned, named short and plain: ["Valley", "Hills"].
func world_pins() -> PackedStringArray:
	var out := PackedStringArray()
	for key: String in [landscape, terrain, weather, time_of_day]:
		if StringName(key) != WorldPick.RANDOM:
			out.append(WorldPick.name_of(StringName(key)))
	return out


## These rules, riding in Clear at Noon (the Training Yard's presets, decided at v0.16.3). The
## landscape and terrain stay as they were.
func in_fair_weather() -> MatchRules:
	weather = "clear"
	time_of_day = "noon"
	return self


## These rules with nobody watching (M20): the Duel's and the Training Yard's.
func in_private() -> MatchRules:
	crowd = CROWD_NONE
	return self


## How loud the crowd is, 0 (none) to 3 (a final).
func crowd_level() -> int:
	return maxi(0, CROWDS.find(crowd))


## Whether the host has decided the world already.
func has_pin() -> bool:
	return not pin.is_empty()


# --- The match, as arithmetic ---
#
# Pure functions of the score and the rule, so that "first to 3 takes the match"
# is a unit test rather than an argument about two processes - the same reason
# [RoundFlow] keeps its own decisions as statics.

## Which lane has taken the match, or -1 while it is still being ridden.
##
## Reads the whole score rather than the lane that just won, so it gives the same
## answer to a peer applying a result, to a host deciding whether to form another
## round, and to M9's migration judging a score restored from a snapshot.
func winner_of(wins: Dictionary) -> int:
	for lane: Variant in wins:
		if int(wins[lane]) >= rounds_to_win:
			return int(lane)
	return -1


func is_decided(wins: Dictionary) -> bool:
	return winner_of(wins) >= 0


## Rounds a match can run to at most: both lanes one short, then a decider.
##
## Nothing ends on this - the score does that - but it is what a harness bounds a
## run by, and stating it next to the rule keeps the two from drifting.
func max_rounds() -> int:
	return rounds_to_win * 2 - 1


## Whether rounds are earned by closing, as opposed to handed out at the start of
## a pass. Only the host can answer a threshold, because only the host knows both
## riders' authoritative positions - so this decides whether there is anything
## for it to broadcast during a pass.
func drips() -> bool:
	return ammo_mode != AmmoMode.FIXED_PER_PASS


## What a rider is given as a pass begins, and whether it replaces what the rider
## was already holding.
##
## [b]A pure function of the rules and the pass, which is why it needs no
## message.[/b] The tick a pass begins on is already agreed - it is a CHARGE
## entry on the round timeline - so every peer applies this for itself at that
## tick and arrives at the same count. Only the drip's thresholds depend on where
## the riders actually are, and those are the only awards the host broadcasts.
##
## Returns [code][rounds, replace][/code].
##
## What a rider may hold at most is [method full_chamber]'s, not this.
##
## [param bonus] is a chair's chamber gear (M22: Bigger chamber, Glass cannon, a boss's Twin
## chamber): "+1 round a pass" under every rule, so under the drips it is handed over at the pass
## start, on top of what the marks award.
func pass_start_supply(_pass_index: int, bonus: int = 0) -> Array:
	var extra := maxi(0, bonus)
	match ammo_mode:
		AmmoMode.FIXED_PER_PASS:
			# Replaces, because "every pass starts with three" is the rule. Were
			# it to add, holding fire would bank rounds and this would be the
			# carrying drip with extra steps.
			return [rounds_per_pass + extra, true]
		AmmoMode.DRIP_STRICT:
			return [extra, true]
		_:
			# Carries: the pass start takes nothing away and gives nothing, and
			# the thresholds do all the work.
			return [extra, false]


## The most a rider holds under these rules, before any gear (v0.20.2): what a full pass hands out.
## Under the fixed rule that is the rounds a pass; under the drips, one round a mark
## ([param thresholds] of them). Never past [param cap], [member RifleTuning.ammo_cap].
##
## [b]Why not the cap.[/b] The cap is seven so the Long Road's chamber gear (M22) has room above the
## base, and a rider without that gear should not reach it: under the carrying drip, holding fire
## banks rounds up to a full chamber and no further, as it did when the cap and a full pass were
## both three. It is also how many pips the HUD draws, so no pip is always empty.
##
## [param bonus] is a chair's chamber gear (M22), "an argument to [code]full_chamber[/code] per
## chair, never a write to the tuning" (decided at v0.20.2).
func full_chamber(thresholds: int, cap: int, bonus: int = 0) -> int:
	var full := rounds_per_pass if ammo_mode == AmmoMode.FIXED_PER_PASS else thresholds
	return clampi(full + maxi(0, bonus), 0, cap)


func to_dict() -> Dictionary:
	var d := {
		"ammo": int(ammo_mode), "rounds": rounds_per_pass,
		"wins": rounds_to_win, "team": team_size,
		"bot": bot_key, "range": practice_range,
		"free_ammo": free_ammunition,
	}
	# Only when set (M19), so a dictionary from before reads exactly as it did.
	if bot_style != "":
		d["style"] = bot_style
	# Only when there is something in it, so a dictionary from before M15 - and every check that
	# compares one - reads exactly as it did.
	if not chair_bots.is_empty():
		d["chairs"] = chair_bots.duplicate()
	# The world rows, also only when pinned (M17), for the same reason.
	for pair: Array in [["landscape", landscape], ["terrain", terrain], ["weather", weather],
			["time", time_of_day]]:
		if StringName(pair[1] as String) != WorldPick.RANDOM:
			d[pair[0]] = pair[1]
	# And the tourney's (M20), only when set.
	if not pin.is_empty():
		d["pin"] = pin.duplicate()
	if crowd != CROWD_GALLERY:
		d["crowd"] = crowd
	if call != "":
		d["call"] = call
	# The road's (M21), only when set.
	if place != "":
		d["place"] = place
	if not is_equal_approx(crowd_scale, 1.0):
		d["crowd_scale"] = crowd_scale
	if carry:
		d["carry"] = true
	if not carried.is_empty():
		d["carried"] = carried.duplicate()
	if not carried_horse.is_empty():
		d["carried_horse"] = carried_horse.duplicate()
	# The purse's (M22), only when set.
	if not gear.is_empty():
		d["gear"] = gear.duplicate(true)
	if not horse_gear.is_empty():
		d["horse_gear"] = horse_gear.duplicate(true)
	if not remounts.is_empty():
		d["remounts"] = remounts.duplicate()
	if not dressings.is_empty():
		d["dressings"] = dressings.duplicate()
	return d


## A copy that shares nothing, for a page that edits rules the sim is still riding under.
func copy() -> MatchRules:
	return MatchRules.from_dict(to_dict())


static func from_dict(d: Dictionary) -> MatchRules:
	var mode := int(d.get("ammo", AmmoMode.FIXED_PER_PASS))
	if not MODE_NAMES.has(mode):
		push_warning("[rules] unknown ammo mode %d, playing the default" % mode)
		mode = AmmoMode.FIXED_PER_PASS
	# The bot key is checked here rather than trusted, because it decides what
	# every peer draws on the line: a key this build does not know would leave a
	# client watching chairs it has no account of.
	var key := str(d.get("bot", "mobile"))
	if not is_bot_key(key):
		push_warning("[rules] unknown bot '%s' from the host, using mobile" % key)
		key = "mobile"
	var rules := MatchRules.of(mode as AmmoMode, int(d.get("rounds", STANDARD_ROUNDS)), int(d.get("wins", 3)),
		int(d.get("team", 1)), key, bool(d.get("range", false)),
		bool(d.get("free_ammo", false)))
	# Every entry checked, like the key above: a chair this build has no seat for, or a bot it
	# does not know, is dropped rather than drawn.
	var chairs: Variant = d.get("chairs", {})
	if chairs is Dictionary:
		for target: Variant in chairs:
			var chair := int(target)
			var bot := str((chairs as Dictionary)[target])
			if SeatTable.TARGETS.has(chair) and is_bot_key(bot):
				rules.chair_bots[chair] = bot
	var style := str(d.get("style", ""))
	if style == "random" or BotStyle.PICKS.has(BotStyle.from_name(style)):
		rules.bot_style = style
	# Each world row checked against its own list; anything else rides Random rather than a key
	# this build cannot draw.
	rules.landscape = _world_key(d.get("landscape", "random"), WorldPick.LANDSCAPES)
	rules.terrain = _world_key(d.get("terrain", "random"), WorldPick.TERRAINS)
	rules.weather = _world_key(d.get("weather", "random"), WorldPick.WEATHERS)
	rules.time_of_day = _world_key(d.get("time", "random"), WorldPick.TIMES)
	var pinned: Variant = d.get("pin", {})
	if pinned is Dictionary and not (pinned as Dictionary).is_empty():
		# Read through WorldPick, which checks every value, and kept as what it read.
		rules.pin = WorldPick.from_dict(pinned as Dictionary).to_dict()
	var crowd_key := str(d.get("crowd", CROWD_GALLERY))
	rules.crowd = crowd_key if CROWDS.has(crowd_key) else CROWD_GALLERY
	var called := str(d.get("call", ""))
	rules.call = called if Tourney.ROUND_KEYS.has(called) or called == Tourney.THIRD \
		or ROAD_CALLS.has(called) else ""
	# The road's (M21), each checked: a name of printable characters, a fraction, counts in range on
	# chairs and lanes that exist.
	var where := str(d.get("place", "")).strip_edges().left(PLACE_MAX)
	var printable := true
	for i in where.length():
		if where.unicode_at(i) < 32:
			printable = false
	rules.place = where if printable else ""
	var scale := float(d.get("crowd_scale", 1.0))
	rules.crowd_scale = clampf(scale, 0.1, 1.0) if is_finite(scale) else 1.0
	rules.carry = bool(d.get("carry", false))
	var brought: Variant = d.get("carried", {})
	if brought is Dictionary:
		for target: Variant in brought:
			var n := clampi(int((brought as Dictionary)[target]), 0, CARRY_MAX)
			if SeatTable.TARGETS.has(int(target)) and n > 0:
				rules.carried[int(target)] = n
	var lame: Variant = d.get("carried_horse", {})
	if lame is Dictionary:
		for lane: Variant in lame:
			var n := clampi(int((lame as Dictionary)[lane]), 0, CARRY_MAX)
			if (int(lane) == RailsPath.LANE_A or int(lane) == RailsPath.LANE_B) and n > 0:
				rules.carried_horse[int(lane)] = n
	# The purse's (M22), each id checked against what this build knows.
	var worn: Variant = d.get("gear", {})
	if worn is Dictionary:
		for target: Variant in worn:
			var ids := Gear.clean((worn as Dictionary)[target])
			if SeatTable.TARGETS.has(int(target)) and not ids.is_empty():
				rules.gear[int(target)] = ids
	var shod: Variant = d.get("horse_gear", {})
	if shod is Dictionary:
		for lane: Variant in shod:
			var ids := Gear.clean((shod as Dictionary)[lane], true)
			if (int(lane) == RailsPath.LANE_A or int(lane) == RailsPath.LANE_B) and not ids.is_empty():
				rules.horse_gear[int(lane)] = ids
	for pair: Array in [["remounts", rules.remounts], ["dressings", rules.dressings]]:
		var held: Variant = d.get(pair[0], {})
		if held is Dictionary:
			for target: Variant in held:
				var n := clampi(int((held as Dictionary)[target]), 0, ITEMS_MAX)
				if SeatTable.TARGETS.has(int(target)) and n > 0:
					(pair[1] as Dictionary)[int(target)] = n
	return rules


## No chair holds more of one item than this.
const ITEMS_MAX := 9


## What [param target]'s chair rides with (M22): [constant Gear.NONE] for a chair with nothing.
func gear_for(target: int) -> Gear.Mods:
	var ids: Variant = gear.get(target, [])
	return Gear.rider_mods(ids as Array) if ids is Array and not (ids as Array).is_empty() else Gear.NONE


func horse_gear_for(lane: int) -> Gear.Mods:
	var ids: Variant = horse_gear.get(lane, [])
	return Gear.horse_mods(ids as Array) if ids is Array and not (ids as Array).is_empty() else Gear.NONE


func remounts_for(target: int) -> int:
	return int(remounts.get(target, 0))


func dressings_for(target: int) -> int:
	return int(dressings.get(target, 0))


## The wounds [param target] brings into round 1 (M21).
func carried_wounds(target: int) -> int:
	return int(carried.get(target, 0))


## The hits lane [param lane]'s horse brings into round 1 (M21).
func carried_hits(lane: int) -> int:
	return int(carried_horse.get(lane, 0))


static func _world_key(value: Variant, keys: Array[StringName]) -> String:
	var key := StringName(str(value).strip_edges().to_lower())
	return String(key) if keys.has(key) else String(WorldPick.RANDOM)
