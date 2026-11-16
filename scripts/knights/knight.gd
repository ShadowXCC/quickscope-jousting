extends RefCounted
class_name Knight
## One of the 128 (M19): a name, an epithet, a device, a tier, a riding style and a camo - the
## same on every install, because [Roster] reads them from a file generated from numbers in this
## repository.
##
## [b]A character shipped with the game, not a person[/b], which is why Discord may name one and
## the herald calls one by name. Nothing here ever changes in play: a knight does not rise or fall
## a tier, and none retire.

var id := ""
var honorific := ""
var given := ""
var epithet := ""
var tier := BotDifficulty.Tier.KNIGHT
var style := BotStyle.Style.RUSHER
var device := Heraldry.NONE
var horse: StringName = &""
var rifle: StringName = &""
## One of the road folk (M21), named by a trade rather than an honorific: "Black T0m, Highwayman".
var folk := false
## The chair key this copy rides under, for a knight at a road's tier (M21, "k042@squire"); empty
## for the knight itself. See [method Roster.knight].
var road_key := ""


## "Ser N0sc0pe the Bold", or a road folk's "Black T0m, Highwayman".
func full_name() -> String:
	if folk:
		return "%s, %s" % [given, epithet] if epithet != "" else given
	return "%s %s %s" % [honorific, given, epithet] if epithet != "" else short_name()


## "Ser N0sc0pe".
func short_name() -> String:
	return "%s %s" % [honorific, given] if honorific != "" else given


func tier_key() -> String:
	return BotDifficulty.tier_name(tier)


func style_key() -> String:
	return BotStyle.name_of(style)


## "Knight · Rusher": what sits under a knight's name where a person's title goes.
func label() -> String:
	# A road folk (M21) rides plain, so their tier is all there is to say.
	if style == BotStyle.Style.PLAIN:
		return tier_word(tier)
	return "%s · %s" % [tier_word(tier), style_key().capitalize()]


## A tier as it reads: "Hedge Knight".
static func tier_word(p_tier: int) -> String:
	return BotDifficulty.tier_name(p_tier).capitalize()


## The bot that rides as this knight: its tier, with its style laid over.
func bot() -> BotDifficulty:
	var out := BotDifficulty.of(BotDifficulty.Kind.DUEL, tier)
	BotStyle.apply(out, style)
	out.knight_id = road_key if road_key != "" else id
	return out


## What it wears. Any camo, earned or not (decided at planning): a preview of what is out there.
func loadout() -> Loadout:
	return Loadout.make(horse, rifle).resolved()


func to_dict() -> Dictionary:
	return {"id": id, "honorific": honorific, "name": given, "epithet": epithet,
		"tier": tier_key(), "style": style_key(), "device": device,
		"horse": String(horse), "rifle": String(rifle)}


## Null for an entry this build cannot ride: a tier or a style it does not know.
static func from_dict(d: Dictionary) -> Knight:
	var k := Knight.new()
	k.id = str(d.get("id", ""))
	k.honorific = str(d.get("honorific", ""))
	k.given = str(d.get("name", ""))
	k.epithet = str(d.get("epithet", ""))
	var spec: Variant = BotDifficulty.KEYS.get(str(d.get("tier", "")))
	var style := BotStyle.from_name(str(d.get("style", "")))
	if spec == null or (spec as Array)[0] != BotDifficulty.Kind.DUEL or style < 0 or k.id == "":
		return null
	k.tier = (spec as Array)[1]
	k.style = style as BotStyle.Style
	k.device = int(d.get("device", Heraldry.NONE))
	k.horse = StringName(str(d.get("horse", "")))
	k.rifle = StringName(str(d.get("rifle", "")))
	return k
