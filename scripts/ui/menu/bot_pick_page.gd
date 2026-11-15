extends TilePage
class_name BotPickPage
## The bot pick (M19, docs/UI_FLOW.md §4.2): the Duel's and Sparring's page, where the M14 tier
## pick was. A style row (Random by default), the six tiers, and CHOOSE KNIGHT.
##
## [b]The rider across is always a named knight.[/b] Picking a tier draws one of that tier and
## style from the field, favouring knights this profile has not met, and shows it on a reveal card
## with RIDE and no redraw (both decided at Start M19). CHOOSE KNIGHT picks a knight already met by
## name - to settle a rivalry - and rides straight away.
##
## [b]No redraw means no redraw by the back door either[/b]: backing out of the card and asking
## for the same tier and style again shows the same knight, until one has been ridden against.

## "duel" or "spar": which memory the picks go in, and the rules they ride.
var which := "duel"
## Called with the knight to ride against.
var on_ride := Callable()

## The knight drawn and not yet ridden, by "tier/style": the card's promise. The card and the
## browser carry no page key, so a route kept across a match comes back to this page, not to them.
static var _pending := {}

var _style := "random"


func _build() -> void:
	var prefs := MenuPages.prefs()
	_style = String(prefs.get("%s_style" % which)) if prefs != null else "random"
	var styles := [["random", Lines.label("style_random")[0].capitalize()]]
	for style: int in BotStyle.PICKS:
		styles.append([BotStyle.name_of(style), Lines.label(BotStyle.name_of(style))[0].capitalize()])
	var row := UiKit.spinner("Style", styles, _style, func(v: String) -> void:
		_style = v
		if prefs != null:
			prefs.set("%s_style" % which, v)
		var s := stack()
		if s != null:
			s.sound.move()
		say(_style_line(v)), "How the knight rides: Random, or one of the four")
	row.name = "Style"
	add_row(row)
	tiles = []
	for key: String in BotDifficulty.DUEL_KEYS:
		tiles.append({"id": key, "big": true, "go": _pick.bind(key),
			"tint": MenuPages.TINTS.get(key, Color(0.45, 0.42, 0.40))})
	tiles.append({"id": "choose_knight", "go": _choose, "tint": Color(0.50, 0.44, 0.30)})
	super._build()


func _style_line(style: String) -> String:
	if style == "random":
		return Lines.label("style_random")[1] + "."
	return "%s: %s." % [style.capitalize(), Lines.label(style)[1].to_lower()]


## Draw a knight of [param tier] and the row's style, and show it.
func _pick(tier: String) -> void:
	var prefs := MenuPages.prefs()
	if prefs != null:
		prefs.set("%s_tier" % which, tier)
	var k := pending_or_draw(tier, _style)
	if k == null:
		say("No knight of that tier rides today.")
		return
	var card := RevealPage.new()
	card.knight = k
	card.on_ride = func(chosen: Knight) -> void:
		_pending.erase("%s/%s" % [tier, _style])
		_ride(chosen)
	card.title = Lines.title("reveal")
	card.discord = Lines.discord("reveal")
	open_over(card)


## The knight promised for [param tier] and [param style], or a new draw.
static func pending_or_draw(tier: String, style: String) -> Knight:
	var slot := "%s/%s" % [tier, style]
	var held := Roster.knight(String(_pending.get(slot, "")))
	if held != null:
		return held
	var k := MenuPages.draw_knight(tier, style)
	if k != null:
		_pending[slot] = k.id
	return k


func _choose() -> void:
	var page := KnightBrowserPage.new()
	page.only_met = true
	page.profile = MenuPages.store.seated(0) if MenuPages.store != null else null
	page.on_pick = func(k: Knight) -> void: _ride(k)
	page.title = Lines.title("choose")
	page.discord = Lines.discord("choose")
	open_over(page)


func _ride(k: Knight) -> void:
	if on_ride.is_valid():
		on_ride.call(k)


## For the checks: draws are forgotten between runs of one process.
static func forget() -> void:
	_pending.clear()
