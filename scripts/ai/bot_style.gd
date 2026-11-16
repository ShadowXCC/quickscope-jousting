extends RefCounted
class_name BotStyle
## How a bot rides and when it shoots (M19, docs/DESIGN.md "The field and the tourney") - never how
## well it aims.
##
## [b]A layer over the tier, not a second table.[/b] A tier is a set of human limits (M7) and a
## style is a habit: two knights of one tier land the same shots from the same place, and differ in
## where they choose to be when they take them. So a style may touch only the riding and "when"
## columns - [member BotDifficulty.engage_range_m], [member BotDifficulty.steady_skill],
## [member BotDifficulty.cover_skill], the weave and the throttle - and its own flags. The unit
## test enumerates every other column of [BotDifficulty] and pins it to the tier's, so accuracy
## cannot leak in here by accident.
##
## [b]Strong[/b] (decided at Start M19): readable from the saddle inside one pass. A rusher
## visibly sprints, a marksman visibly brakes and fires from 400 m out, a weaver swings across
## the lane, and an ambusher holds its rounds until your back is turned.
##
## [b]PLAIN is today's bot[/b], so a tier key on the command line - which is what every harness
## rides - reads exactly as it did before M19.

enum Style { PLAIN, RUSHER, MARKSMAN, AMBUSHER, WEAVER }

const NAMES := {Style.PLAIN: "plain", Style.RUSHER: "rusher", Style.MARKSMAN: "marksman",
	Style.AMBUSHER: "ambusher", Style.WEAVER: "weaver"}

## The four a knight can be, in the order the menus list them.
const PICKS: Array[Style] = [Style.RUSHER, Style.MARKSMAN, Style.AMBUSHER, Style.WEAVER]

## The only columns [method apply] may write. Anything else on [BotDifficulty] is the tier's.
const COLUMNS := ["engage_range_m", "steady_skill", "cover_skill", "weave_near", "weave_far",
	"weave_period", "throttle_period", "cruise_throttle", "throttle_swing", "holds_for_turn",
	"weaves_scoped", "screen_bias_m", "style"]

## How far out an ambusher will shoot in the turnaround, as a multiple of its tier's range, and
## how close it lets the charge come before it spends a round there. Between the two, riding out
## to the line with the enemy's back to it, it shoots at its tier's own range.
##
## [b]Not much closer in the charge, and that was measured.[/b] The first ambusher waited until
## 45% of its range and fired six rounds without a hit: that close a knight goes for the head
## ([member BotDifficulty.head_from_m]), and a style that turns its tier's shots into worse ones
## is a weaker tier, not a habit. What it holds is its last rounds, for your back.
const TURN_REACH := 1.25
const CHARGE_REACH := 0.8
## Rounds an ambusher keeps back through the charge, for after the cross. Under the standard
## five a pass that is one shot in the charge and four at a back, as it was one and two of three.
##
## [b]Four and not three, and that was measured (v0.20.2).[/b] Holding three fired two in the
## charge, and those killed riders before any turn came: 3 of 17 shots at a back over two pattern
## offsets, against 5 of 9 holding four. Four rides as M19's ambusher did, shot for shot.
const HELD_ROUNDS := 4


static func name_of(style: int) -> String:
	return NAMES.get(style, "plain")


## The style called [param key], or -1.
static func from_name(key: String) -> int:
	for style: int in NAMES:
		if NAMES[style] == key.strip_edges().to_lower():
			return style
	return -1


## Lay [param style] over [param bot]'s tier, in place. Returns the bot, for chaining.
static func apply(bot: BotDifficulty, style: int) -> BotDifficulty:
	if bot == null:
		return bot
	bot.style = style
	match style:
		Style.RUSHER:
			# Sprints to deny your scope-in window and forces the close exchange: it barely brakes,
			# and it will not spend a round until the gap is short.
			bot.cruise_throttle = 0.85
			bot.throttle_swing = 0.15
			bot.engage_range_m *= 0.6
			bot.steady_skill *= 0.25
			bot.weave_far = 3.5
			bot.weave_period *= 0.8
			# A rusher team's second holds the plate up early.
			bot.screen_bias_m = 120.0
		Style.MARKSMAN:
			# Brakes to steady the sway and takes the 400-500 m shots, which every pass starts at
			# or inside. Its tier still decides whether they land.
			bot.engage_range_m = maxf(bot.engage_range_m, 520.0)
			bot.steady_skill = lerpf(bot.steady_skill, 1.0, 0.7)
			bot.cruise_throttle = -0.35
			bot.throttle_swing = 0.3
			bot.weave_near = 1.6
			bot.weave_far = 3.0
			bot.weave_period *= 1.4
			bot.cover_skill *= 0.7
			# A marksman team's second keeps the glass up.
			bot.screen_bias_m = -120.0
		Style.AMBUSHER:
			# Holds its rounds through the charge and punishes a back once the horses have crossed:
			# riding out to the line, and in the turnaround, where the aim stays live and the lists
			# give no cover (M3).
			bot.holds_for_turn = true
			bot.cruise_throttle = 0.0
			bot.throttle_swing = 0.4
			bot.cover_skill = lerpf(bot.cover_skill, 1.0, 0.4)
		Style.WEAVER:
			# Heavy weave and lean: hard to pin down, and slow to settle its own shot, because it
			# keeps weaving with the scope up.
			# Wide rather than quick: the horse crosses the lane at 4 m/s at best, less leaning
			# (RiderTuning.lateral_speed), so a quicker weave than this never reaches its edges -
			# measured as a weaver that swung less than a plain knight.
			bot.weave_near = 0.9
			bot.weave_far = 10.0
			bot.weave_period *= 1.2
			bot.cover_skill = lerpf(bot.cover_skill, 1.0, 0.5)
			bot.steady_skill *= 0.3
			bot.weaves_scoped = true
			bot.throttle_swing = 0.8
			bot.throttle_period *= 0.6
			bot.screen_bias_m = 40.0
	return bot
