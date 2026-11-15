extends TourneyPage
class_name TourneySpoilsPage
## The spoils (M20, docs/UI_FLOW.md §4.11, "The end"): placings, cups, titles, camos and records,
## announced as the Reckoning does - the airhorn and a sparkle over each. Then back to the Tourney
## tile.

## The lines to announce.
var lines := PackedStringArray()


func _init() -> void:
	super._init()
	back_text = ""
	title = Lines.title("tourney_spoils")
	crumbs = PackedStringArray(["Single player", "Tourney", "The spoils"])


func _build() -> void:
	add_venue()
	for i in lines.size():
		# The placing in the strong type, the rest in the body's, so eight lines fit without a scroll.
		var won := add_text(lines[i], &"Strong" if i == 0 else &"Note")
		won.name = "Spoil%d" % i
		won.add_theme_color_override(&"font_color", UiKit.NEON.lerp(UiKit.PARCHMENT, 0.2))
		print("[tourney] spoils: %s" % lines[i])
	TourneyPage.action("onward", func() -> void: press_on(), self)
	_announce.call_deferred()


func _announce() -> void:
	var s := stack()
	if s == null or not is_inside_tree():
		return
	s.sound.big()
	if s.fx != null:
		for i in lines.size():
			var won := body.get_node_or_null("Spoil%d" % i) as Control
			if won != null:
				s.fx.flash(won)


func back() -> void:
	press_on()
