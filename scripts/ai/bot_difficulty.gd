extends Resource
class_name BotDifficulty
## What a bot is and how good it is: the three practice kinds, and the tiers the
## firing one comes in.
##
## [b]A tier is a set of human limits, never a dice roll.[/b] That is the M7
## decision and it is the one that shapes this whole file. A bot could be made
## harder by rolling against a hit rate and bending the round to match, and it
## would be far less code - but the game would then contain two kinds of bullet,
## one resolved by [LagCompensation] and one decided by arithmetic, and the
## player would be able to feel the difference without being able to name it.
##
## So every number here is something a person has: how long it takes to notice,
## how fast it can swing a rifle, how precisely it can hold one, how well it
## times the snap window, how far out it is willing to try, how much it uses the
## horse as cover, and whether it thinks it can take the head. A tier that misses
## has missed for a reason that was visible on the way.
##
## [b]Which means a bot's shot goes down the ordinary path.[/b] It writes a
## [RiderInput] and calls [method MatchSim.fire], and from there nothing knows
## it was not a person: the same accuracy curve, the same bolt, the same
## rewind, the same ammunition. docs/DESIGN.md's rule that practice is never a
## separate code path is kept here by not having anywhere else to put a shot.
##
## [b]Nothing in here is random.[/b] Aim wander is a sum of sines in the tick and
## shot timing is a hash of it, for the reason [Rifle] gives for its own spread:
## a practice run has to be repeatable, or a tier that looked harder than another
## one was a tier that got luckier. It also means the tier comparison in
## tools/bot_check.sh measures the tiers rather than the seed.

## What a bot is for.
enum Kind {
	## Rides its lane and does nothing else: no weave, no lean, no aim, no
	## trigger. Something to learn the damage zones against.
	##
	## [b]It cannot actually stand still, and that is the horse's fault, not an
	## omission.[/b] [member RiderTuning.min_speed] is 8 m/s, so a full brake is
	## still a canter and a chair is never a stationary target. The genuinely
	## static dummies are [PracticeRange]'s, which stand at the ladder's
	## separations and are not chairs at all - which is why M7 has both.
	DUMMY,
	## Rides, weaves and leans, and never fires. M2's target rider, which is what
	## the quickscope was tuned against: a moving silhouette with no answer.
	MOBILE,
	## Rides, scopes, and shoots back. The one a tier means anything for.
	DUEL,
}

## How good a [constant Kind.DUEL] bot is.
##
## [b]The values are not the order (M19).[/b] SQUIRE, KNIGHT and CHAMPION keep 0-2 because
## [code]int(tier)[/code] seeds the aim wander and the trigger hash, and renumbering them would
## move every number tools/bot_check.sh has ever printed. The three M19 added come after them, and
## [constant ORDER] is the ladder.
enum Tier {
	## Slow to notice, slow to swing, loose on the window, and unwilling past the
	## two closest passes. Lands shots, mostly late in a round.
	SQUIRE,
	## A real opponent at the middle of the ladder: times the window, takes the
	## chest, and uses the horse when it sees a scope come up.
	KNIGHT,
	## Quick, steady, and takes the head once it is close enough to believe in it.
	## Brakes to settle the sway before a long shot, which is the skill the
	## accuracy curve was built to reward.
	CHAMPION,
	## Below the squire (M19, decided at Start M19: "shoots on close passes only"): it fires only
	## on the three closest passes, slowly and loosely, and never at the head. Beatable by a
	## first-timer, and it can still hit you.
	PAGE,
	## Between squire and knight, derived from them (M19).
	HEDGE_KNIGHT,
	## Between knight and champion, derived from them (M19).
	BANNERET,
}

## The ladder, weakest first (M19). Every column moves one way down it - the unit test pins that.
const ORDER: Array[Tier] = [Tier.PAGE, Tier.SQUIRE, Tier.HEDGE_KNIGHT, Tier.KNIGHT,
	Tier.BANNERET, Tier.CHAMPION]

const KIND_NAMES := {Kind.DUMMY: "dummy", Kind.MOBILE: "mobile", Kind.DUEL: "duel"}
const TIER_NAMES := {Tier.PAGE: "page", Tier.SQUIRE: "squire", Tier.HEDGE_KNIGHT: "hedge_knight",
	Tier.KNIGHT: "knight", Tier.BANNERET: "banneret", Tier.CHAMPION: "champion"}

## What the command line and the lobby call each choice.
##
## [b]One key for both halves, because a tier only means anything for a bot that
## shoots.[/b] [code]--bot=knight[/code] says everything there is to say;
## [code]--bot=dummy --tier=champion[/code] would be a sentence with no meaning,
## and offering it would invite somebody to debug why it changed nothing.
##
## [b]A tier key is a plain bot, with no name and no style[/b] - which is what every harness
## rides, so none of their numbers moved at M19. A knight is asked for by its id (a [Roster] key,
## "k042"), and [method from_key] takes both.
const KEYS := {
	"dummy": [Kind.DUMMY, Tier.KNIGHT],
	"mobile": [Kind.MOBILE, Tier.KNIGHT],
	"page": [Kind.DUEL, Tier.PAGE],
	"squire": [Kind.DUEL, Tier.SQUIRE],
	"hedge_knight": [Kind.DUEL, Tier.HEDGE_KNIGHT],
	"knight": [Kind.DUEL, Tier.KNIGHT],
	"banneret": [Kind.DUEL, Tier.BANNERET],
	"champion": [Kind.DUEL, Tier.CHAMPION],
}

## The six tiers that shoot back, weakest first, as keys (M19). Every list of tiers in the menus
## and the tests is this one, so a seventh would be one line.
const DUEL_KEYS: Array[String] = ["page", "squire", "hedge_knight", "knight", "banneret", "champion"]

@export var kind: Kind = Kind.MOBILE
@export var tier: Tier = Tier.KNIGHT
## How it rides (M19): a [enum BotStyle.Style], PLAIN for today's bot. See [BotStyle].
@export var style := 0
## The [Roster] knight this bot is, or empty for a plain tier bot (M19).
@export var knight_id := ""

@export_group("Noticing")
## How long after something becomes worth shooting at before this bot starts
## bringing the rifle up, in milliseconds. Also the cadence it re-reads the
## world on, so a slow bot is slow to see a plate move as well as slow to start.
@export var reaction_ms := 320.0

@export_group("Aiming")
## How fast it can swing the rifle, in degrees per second.
##
## [b]A limit and not a speed[/b]: it moves the aim toward where it wants it at
## up to this rate, so a target that crosses faster than this gets away. A bot
## without this number snaps its aim in one tick, which is both unbeatable and
## instantly readable as a machine.
@export var aim_rate_deg := 90.0
## How far the aim wanders off the point it is holding, in degrees of amplitude.
##
## [b]Angular, because screen precision is angular.[/b] This is the part of the
## error that costs more metres the further away the target is, which is what
## makes the long passes hard for a bot exactly as they are for a person.
@export var aim_error_deg := 0.035
## How far it misjudges a weaving target, in metres at the target.
##
## [b]Metres, because leading is judged in metres.[/b] Reading how a horse is
## weaving and where it will be when the round arrives is a different mistake
## from holding the reticle still, and it does not shrink with range. Keeping the
## two apart is what lets a close-range bot be deadly and a long-range one be
## honest without a second tier table.
@export var lead_error_m := 0.12

@export_group("The trigger")
## Where in the scope-in it means to fire, in milliseconds past the start of the
## snap window ([member RifleTuning.snap_start_ms]).
##
## The window is 100 ms wide, so a bias inside that lands in it and a bias past
## it fires late into the sway - which is a mistake with a visible cause: the
## cone ring is open when the round goes.
@export var window_bias_ms := 45.0
## How far that intention is out, shot to shot, in milliseconds. Hashed from the
## tick rather than rolled, so the same run makes the same mistakes.
@export var window_error_ms := 25.0
## Range below which it goes for the head, in metres. Zero means never.
##
## [b]A range and not a flag, because going for the head is a judgement about
## whether you can make it.[/b] A head is a 0.34 m target: at 500 m that is
## 0.019 degrees and nobody takes it on purpose, while at 150 m it is the shot
## that wins the round outright.
@export var head_from_m := 150.0
## Furthest it will fire at all, in metres. A bot without this empties its
## chamber at the top of the ladder, which under the drip rules means riding the
## close passes dry - a way to be bad that reads as a bug.
@export var engage_range_m := 300.0
## The longest pass, by its start separation, it will fire on at all, in metres. Zero means any
## (M19: the page's "close passes only" - 280 m is the three closest).
@export var max_pass_m := 0.0

@export_group("Riding")
## How much it uses the horse and the tilt as cover when an enemy rifle comes
## up, 0 to 1. Scales the lean it commits and how far it weaves toward the
## barrier, both of which cost it its own shot - which is the trade the mechanic
## is for.
@export var cover_skill := 0.6
## How much it brakes to settle the sway before a long shot, 0 to 1. Braking is
## worth about two thirds of the sway amplitude
## ([member RifleTuning.sway_at_min_speed]), and costs closing speed.
@export var steady_skill := 0.5
## Metres from the tilt it weaves between, and the seconds one full weave takes.
@export var weave_near := 1.4
@export var weave_far := 6.0
@export var weave_period := 5.5
## Seconds for one throttle cycle, so range closes at a changing rate and the
## bot cannot be ranged once and forgotten.
@export var throttle_period := 7.0
## The throttle the pace swings about, and how far (M19). A plain bot cruises at 0 and swings 0.6,
## which is M2's pace; a rusher sits near the top of it.
@export var cruise_throttle := 0.0
@export var throttle_swing := 0.6

@export_group("Style flags")
## Holds its rounds through the charge and spends them in the turnaround (M19, the ambusher).
@export var holds_for_turn := false
## Keeps weaving with the scope up rather than settling its line (M19, the weaver).
@export var weaves_scoped := false
## Metres added to the gap a second starts screening at (M19): more holds the plate up early, less
## keeps the glass up longer. See [method screen_from_m].
@export var screen_bias_m := 0.0


## The tier table. Three tiers of the firing bot, and the two kinds that never
## pull a trigger.
##
## [b]Read as a progression down each column, which is what the unit test
## pins.[/b] A tier that was better in one place and worse in another would not
## be a difficulty setting, it would be a playstyle - and whichever one a player
## found hardest would be the one they called "the good bot" regardless of its
## name.
static func of(p_kind: Kind, p_tier: Tier = Tier.KNIGHT) -> BotDifficulty:
	var bot := BotDifficulty.new()
	bot.kind = p_kind
	bot.tier = p_tier

	if p_kind == Kind.DUMMY:
		# Nothing to tune: it rides the lane and holds its mark. The riding
		# numbers below are left at their defaults and never read.
		bot.engage_range_m = 0.0
		bot.head_from_m = 0.0
		bot.cover_skill = 0.0
		bot.steady_skill = 0.0
		return bot

	if p_kind == Kind.MOBILE:
		# M2's target rider, numbers included: slow enough to be led, fast
		# enough that a held scope cannot park on it.
		bot.engage_range_m = 0.0
		bot.head_from_m = 0.0
		bot.cover_skill = 0.25
		bot.steady_skill = 0.0
		bot.weave_period = 5.5
		bot.throttle_period = 7.0
		return bot

	for column: String in COLUMNS:
		bot.set(column, columns_of(p_tier)[column])
	return bot


## The columns a tier sets, and the hand-written tiers' values (M7, M19).
##
## [b]Squire, Knight and Champion are M7's numbers to the digit[/b] (decided at planning: "keep
## their exact numbers"), so a plain bot of any of the three rides exactly as it did. The page is
## written by hand below them; the hedge knight and the banneret are [b]derived[/b] from their
## neighbours ([method columns_of]), so retuning the knight moves both.
const COLUMNS := ["reaction_ms", "aim_rate_deg", "aim_error_deg", "lead_error_m",
	"window_bias_ms", "window_error_ms", "head_from_m", "engage_range_m", "max_pass_m",
	"cover_skill", "steady_skill", "weave_period"]

## Columns where a tier is a multiple of its neighbour rather than a step from it - a time, a rate
## or an error. A derived tier takes their geometric mean; every other column, a skill or a
## range, takes the average.
const RATIO_COLUMNS := ["reaction_ms", "aim_rate_deg", "aim_error_deg", "lead_error_m",
	"window_error_ms"]

const _WRITTEN := {
	Tier.PAGE: {
		"reaction_ms": 640.0, "aim_rate_deg": 45.0, "aim_error_deg": 0.11, "lead_error_m": 0.40,
		"window_bias_ms": 58.0, "window_error_ms": 135.0, "head_from_m": 0.0,
		"engage_range_m": 130.0, "max_pass_m": 280.0, "cover_skill": 0.1, "steady_skill": 0.05,
		"weave_period": 7.0,
	},
	Tier.SQUIRE: {
		"reaction_ms": 520.0, "aim_rate_deg": 55.0, "aim_error_deg": 0.075, "lead_error_m": 0.30,
		"window_bias_ms": 55.0, "window_error_ms": 105.0, "head_from_m": 0.0,
		"engage_range_m": 185.0, "max_pass_m": 0.0, "cover_skill": 0.2, "steady_skill": 0.1,
		"weave_period": 6.5,
	},
	Tier.KNIGHT: {
		"reaction_ms": 320.0, "aim_rate_deg": 90.0, "aim_error_deg": 0.035, "lead_error_m": 0.12,
		"window_bias_ms": 52.0, "window_error_ms": 26.0, "head_from_m": 150.0,
		"engage_range_m": 310.0, "max_pass_m": 0.0, "cover_skill": 0.6, "steady_skill": 0.5,
		"weave_period": 5.0,
	},
	Tier.CHAMPION: {
		"reaction_ms": 165.0, "aim_rate_deg": 160.0, "aim_error_deg": 0.013, "lead_error_m": 0.04,
		"window_bias_ms": 48.0, "window_error_ms": 9.0, "head_from_m": 320.0,
		"engage_range_m": 520.0, "max_pass_m": 0.0, "cover_skill": 0.95, "steady_skill": 0.9,
		"weave_period": 4.0,
	},
}

## Which two written tiers a derived one sits between.
const _BETWEEN := {
	Tier.HEDGE_KNIGHT: [Tier.SQUIRE, Tier.KNIGHT],
	Tier.BANNERET: [Tier.KNIGHT, Tier.CHAMPION],
}


## A tier's columns, written or derived.
static func columns_of(p_tier: Tier) -> Dictionary:
	if _WRITTEN.has(p_tier):
		return _WRITTEN[p_tier]
	var pair: Array = _BETWEEN.get(p_tier, [Tier.KNIGHT, Tier.KNIGHT])
	var lo: Dictionary = _WRITTEN[pair[0]]
	var hi: Dictionary = _WRITTEN[pair[1]]
	var out := {}
	for column: String in COLUMNS:
		var a := float(lo[column])
		var b := float(hi[column])
		if RATIO_COLUMNS.has(column) and a > 0.0 and b > 0.0:
			out[column] = sqrt(a * b)
		elif column == "max_pass_m" and (a == 0.0 or b == 0.0):
			# Zero is "any pass", not a short one: averaging it with a limit would invent one.
			out[column] = 0.0
		else:
			out[column] = (a + b) * 0.5
	return out


## Where [param p_tier] stands on the ladder, 0 for the page.
static func rank_of(p_tier: int) -> int:
	return ORDER.find(p_tier as Tier)


## Parse [code]--bot=knight[/code]. Returns null for anything unrecognised, so
## the caller can complain rather than quietly filling the lane with a different
## opponent from the one asked for.
static func from_key(key: String) -> BotDifficulty:
	var clean := key.strip_edges().to_lower()
	if Roster.is_key(clean):
		return Roster.bot_for(clean)
	var spec: Variant = KEYS.get(clean)
	if spec == null:
		return null
	var pair := spec as Array
	return BotDifficulty.of(pair[0] as Kind, pair[1] as Tier)


## The key that names this bot, which is what a lobby stores and a report prints.
func key() -> String:
	if knight_id != "":
		return knight_id
	if kind != Kind.DUEL:
		return KIND_NAMES.get(kind, "?")
	return TIER_NAMES.get(tier, "?")


static func kind_name(p_kind: int) -> String:
	return KIND_NAMES.get(p_kind, "?")


static func tier_name(p_tier: int) -> String:
	return TIER_NAMES.get(p_tier, "?")


func describe() -> String:
	match kind:
		Kind.DUMMY:
			return "dummies"
		Kind.MOBILE:
			return "mobile targets"
		_:
			# A knight by its short name (M19): the rules line it ends is one line wide.
			var k := Roster.knight(knight_id) if knight_id != "" else null
			if k != null:
				return k.short_name()
			return "%s bots" % tier_name(tier).replace("_", " ")


# --- What the bot can do, as numbers it can act on ---

## Whether this kind pulls a trigger at all.
func fires() -> bool:
	return kind == Kind.DUEL


## Whether this kind weaves, leans and changes pace, as opposed to riding
## straight down its lane.
func manoeuvres() -> bool:
	return kind != Kind.DUMMY


func reaction_ticks() -> int:
	return maxi(1, roundi(reaction_ms * 0.001 * NetworkTime.tickrate))


## The swing limit in radians a tick.
func aim_step(delta: float) -> float:
	return deg_to_rad(aim_rate_deg) * maxf(0.0, delta)


## Whether it is willing to try at [param range_m] at all.
func will_fire_at(range_m: float) -> bool:
	return fires() and range_m <= engage_range_m


## Whether it is going for the head at [param range_m], or the chest.
##
## The chest is the default and the head is the exception, which is the right way
## round: a torso hit wounds and two of them kill, so a bot that always went for
## the head would be a bot that mostly missed.
func takes_the_head_at(range_m: float) -> bool:
	return head_from_m > 0.0 and range_m <= head_from_m


## Where in the scope-in this bot means to pull the trigger, in seconds, for the
## shot it is lining up on [param tick].
##
## [b]Hashed from the tick, not rolled.[/b] One number per attempt, stable under
## a resimulation and identical on a second run of the same harness - the same
## discipline [method Rifle.cone_deviation] keeps, and for the same reason.
## [b]The bias may come out negative, and must be allowed to.[/b] A loose tier
## that could only ever be late would only ever make one kind of mistake - and
## the interesting half of the accuracy curve is the other one: a shot fired
## before the scope has settled goes into an open cone, which is a different miss
## from a shot fired after the window into the sway. Floored at zero seconds
## because a rifle cannot be fired before it starts coming up, which makes the
## earliest possible mistake a hipfire.
func fire_at_scope(tuning: RifleTuning, tick: int) -> float:
	var bias := window_bias_ms + window_error_ms * (_unit(tick, 11) * 2.0 - 1.0)
	return maxf(0.0, tuning.snap_start_seconds() + bias * 0.001)


## How far off the point it is holding the aim is at [param tick], in radians of
## yaw and pitch, for a target [param range_m] away.
##
## [b]Two errors in one answer.[/b] [member aim_error_deg] is angular and so
## costs more metres the further out the target is; [member lead_error_m] is
## metres at the target and so costs more degrees the closer it gets. Together
## they make a bot that is deadly up close and fallible at the top of the ladder
## without either half being a special case.
##
## [b]Smooth in time, deliberately.[/b] A per-tick hash would make the aim
## jitter, which is unhittable to track and reads as a machine rather than as a
## person holding a rifle. Sines wander the way an unsteady hold does, and the
## amplitude passing through zero is what gives a tier a hit rate instead of a
## hard cutoff at its error.
func aim_error(tick: int, range_m: float) -> Vector2:
	var seconds := float(tick) / NetworkTime.tickrate
	var phase := float(int(tier)) * 1.3 + float(int(kind)) * 0.7
	var angular := deg_to_rad(aim_error_deg)
	var from_lead := atan2(lead_error_m, maxf(1.0, range_m))
	var amp := angular + from_lead
	var yaw := 0.6 * sin(TAU * 0.41 * seconds + phase) \
		+ 0.4 * sin(TAU * 1.07 * seconds + phase * 2.1)
	var pitch := 0.6 * sin(TAU * 0.59 * seconds + phase * 1.7) \
		+ 0.4 * sin(TAU * 1.31 * seconds + phase * 2.9)
	return Vector2(yaw, pitch) * amp


## The gap at which a second stops reading ranges and starts holding the plate
## in the line, in metres.
##
## [b]A second cannot do both, which is the whole of the role.[/b] The glass
## freezes the plate ([method Rider._advance_shield]), so every tick spent on a
## range is a tick the screen is wherever it was left. The honest division is by
## distance: far out nothing can reach you and a range is worth more than a
## plate, and from here in it is the other way round.
##
## [b]Scaled by the tier, because knowing when to stop ranging is the skill.[/b]
## A champion puts the glass down while the gap is still wide; a squire is still
## reading numbers when the rifles are already in range of it. Which is also why
## this is not keyed off the enemy's scope coming up: a quickscope is 300 ms from
## the hip, and a bot that waited to see one has already been shot. See
## [method BotRider._drive_second].
func screen_from_m() -> float:
	return lerpf(180.0, 420.0, clampf(cover_skill, 0.0, 1.0)) + screen_bias_m


## The throttle a bot wants while it is lining up a shot: braking settles the
## sway, and how much of that it is willing to pay for is the tier's.
func steady_throttle() -> float:
	return -clampf(steady_skill, 0.0, 1.0)


## Keeps the mixing below inside 62 bits and non-negative, so it is plain
## modular arithmetic on every platform. Lifted from [Rifle], which needs the
## same property for the same reason.
const _MASK := 0x3FFFFFFFFFFFFFFF


func _unit(tick: int, salt: int) -> float:
	var x := (tick * 0x9E3779B1 + (int(tier) + 1) * 0x85EBCA77 + salt * 0xC2B2AE35) & _MASK
	x = ((x ^ (x >> 31)) * 0x27220A95) & _MASK
	x = ((x ^ (x >> 29)) * 0x165667B1) & _MASK
	x = (x ^ (x >> 32)) & _MASK
	return float(x & 0xFFFFFF) / 16777216.0
