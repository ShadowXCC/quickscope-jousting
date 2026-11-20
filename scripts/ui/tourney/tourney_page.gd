extends MenuPage
class_name TourneyPage
## What the tourney's pages over the arena share (M20, docs/UI_FLOW.md §4.11): the tourney, the
## people's names, one way on, and a body as wide as the screen for a bracket.

var tourney: Tourney
## Each local player's name.
var people: Array = []
## Whose view this is, by player: the first local player's in single player, this machine's person
## in a Grand Tourney (M27). The draw opens on their slot and the bracket scouts them first.
var me := 0
## The page's way on: RIDE, NEXT MATCH, ONWARD.
var on_next := Callable()
## Whether the body takes the whole width (a bracket), rather than the menus' reading column.
var wide := false
## A body row that takes whatever height the rest leave (the bracket), so the page never scrolls.
var fill: Control


func _init() -> void:
	dim = 0.78


func _ready() -> void:
	super._ready()
	# The scrollbar's width is kept whether it shows or not. A short page whose wrapped lines sit at
	# the edge of needing it otherwise flips it on and off a layout pass at a time, for ever - the
	# spoils page did in a headless window until the message queue ran out (found at M20).
	if _scroll != null:
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE


## The main action, for an unattended run and for any page that wants one press to go on.
func press_on() -> void:
	if on_next.is_valid():
		on_next.call()


## Margins from the page's own width, never the scroll's (M20). [method MenuPage._fit] sizes the
## reading column from the scroll area, and the column's margins are part of that area's minimum
## width: in a small window (a headless one is 64 px) the two chase each other a layout pass at a
## time, for ever, until the message queue runs out - the spoils page did. The page's own width is
## set by its anchors and nothing inside it can move it. A wide page (a bracket) keeps a thin margin.
func _fit() -> void:
	if _frame == null or not is_inside_tree():
		return
	var m := UiKit.px(MARGIN)
	var side := UiKit.frame_scale() * 3
	if not wide:
		side = maxi(side, floori((size.x - 2.0 * m - UiKit.px(BODY_MAX_WIDTH)) / 2.0))
	for edge: String in ["left", "right", "top", "bottom"]:
		_set_margin(_margin, "margin_" + edge, m)
	_pane.visible = false
	for frame: MarginContainer in [_frame, _footer]:
		_set_margin(frame, "margin_left", side)
		_set_margin(frame, "margin_right", side)
		_set_margin(frame, "margin_top", UiKit.frame_scale() * 2)
		_set_margin(frame, "margin_bottom", UiKit.frame_scale() * 2)
	_fill_height.call_deferred()


## [member fill] takes the scroll's height less everything else in the body: from the scroll's size,
## which nothing inside the body can move, so this settles in one pass.
func _fill_height() -> void:
	if fill == null or not is_instance_valid(fill) or _scroll == null:
		return
	var others := 0.0
	var count := 0
	for child in body.get_children():
		if child is Control and child != fill and (child as Control).visible:
			others += (child as Control).get_combined_minimum_size().y
			count += 1
	var gap := float(body.get_theme_constant(&"separation")) * count
	var want := maxf(float(UiKit.px(200)), _scroll.size.y - others - gap - UiKit.frame_scale() * 4 - 2.0)
	if absf(fill.custom_minimum_size.y - want) > 1.0:
		fill.custom_minimum_size.y = want

static func _set_margin(c: MarginContainer, which: String, value: int) -> void:
	if c.get_theme_constant(StringName(which)) != value or not c.has_theme_constant_override(StringName(which)):
		c.add_theme_constant_override(StringName(which), value)


## "The County Tourney at Resp4wn-on-Wye", with "1v1 · 16 · code 7K2Q-9XFA-3MEW" under it.
func add_venue() -> void:
	var venue := add_text(tourney.venue, &"Heading")
	venue.name = "Venue"
	# A Grand Tourney's people cannot be ridden from a code (M27), so it shows none.
	var code := add_text(tourney.config.describe() if tourney.config.is_grand() else
		Lines.line("tourney", "code_line", "%s  ·  code %s") % [tourney.config.describe(), tourney.code], &"Crumb")
	code.name = "Code"


static func action(id: String, go: Callable, page: MenuPage) -> Button:
	var labels := Lines.label(id)
	var b := UiKit.button(labels[0], go, labels[1])
	b.name = id.to_pascal_case()
	b.set_meta(&"big", true)
	page.add_action(b)
	return b
