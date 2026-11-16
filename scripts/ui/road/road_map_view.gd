extends Control
class_name RoadMapView
## The road map (M21, docs/UI_FLOW.md §4.12, "The map page"): a parchment strip in the manner of an
## illuminated manuscript. The road winds up the page from the stretch's first stop to its town, each
## stop a little painted glyph; your banner marks where you are and the stops behind you are inked
## over. The margins take the land's and the season's tint.
##
## [b]Drawn from numbers, like every picture in the game[/b]: the glyphs are ink strokes on a disc,
## not textures. A fork splits the road two or three ways and joins it again; the focused option is
## ringed in the menus' neon.

const INK := BracketView.INK
const FADED := BracketView.FADED
const PAPER := BracketView.PAPER
const PAPER_EDGE := BracketView.PAPER_EDGE
const RIDDEN := Color(0.58, 0.50, 0.38)
const ROAD := Color(0.45, 0.33, 0.20)
## How much of the land's colour the margins take, and the season's accent over it.
const MARGIN_SHARE := 0.55
const SEASON_ACCENT := {
	&"summer": Color(0.42, 0.50, 0.30), &"autumn": Color(0.62, 0.42, 0.24),
	&"winter": Color(0.70, 0.74, 0.80), &"spring": Color(0.55, 0.62, 0.42),
}

var run: RoadRun
## The option at this step the page's focus is on.
var focused := 0

var _positions := {}


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_focused(option: int) -> void:
	focused = option
	queue_redraw()


func _draw() -> void:
	if run == null:
		return
	var whole := size
	var margin := maxf(float(UiKit.px(10)), minf(whole.x, whole.y) * 0.05)
	_margins(whole, margin)
	var inner := Rect2(Vector2(margin, margin), whole - Vector2(margin, margin) * 2.0)
	draw_rect(inner, PAPER)
	draw_rect(inner, PAPER_EDGE, false, float(UiKit.px(2)))
	var st := run.current()
	var steps := st.steps.size()
	var rows := steps + (0 if st.is_ride_on() else 1)
	var top := inner.position.y + float(UiKit.px(30))
	var bottom := inner.end.y - float(UiKit.px(22))
	var step_h := (bottom - top) / float(maxi(1, rows - 1))
	var mid := inner.get_center().x
	var sway := minf(inner.size.x * 0.07, float(UiKit.px(60)))
	_positions.clear()
	# Where each step stands: bottom first, the road winding as it climbs.
	var centres: Array[Vector2] = []
	for i in rows:
		var y := bottom - step_h * float(i)
		var x := mid + sin(float(i) * 1.35 + float(run.road.seed % 7)) * sway
		centres.append(Vector2(x, y))
	var spread := minf(inner.size.x * 0.16, float(UiKit.px(90)))
	var places: Array = []
	for i in steps:
		var options := run.options_at(run.stretch, i)
		var here: Array[Vector2] = []
		for o in options.size():
			var off := (float(o) - float(options.size() - 1) * 0.5) * spread
			here.append(centres[i] + Vector2(off, 0.0))
		places.append(here)
	# The road, joining every option to every option of the next step.
	for i in rows - 1:
		var from: Array = places[i] if i < steps else [centres[i]]
		var to: Array = places[i + 1] if i + 1 < steps else [centres[i + 1]]
		for a: Vector2 in from:
			for b: Vector2 in to:
				var ridden := i < run.step
				_road_line(a, b, RIDDEN if ridden else ROAD)
	var radius := clampf(step_h * 0.34, float(UiKit.px(8)), float(UiKit.px(18)))
	var font := UiKit.gamer()
	var small := maxi(8, UiKit.px(11))
	for i in steps:
		var options := run.options_at(run.stretch, i)
		var chosen := _chosen_at(i)
		for o in options.size():
			var stop: Road.Stop = options[o]
			var at: Vector2 = (places[i] as Array)[o]
			_positions[stop.key] = at
			var behind := i < run.step
			var now := i == run.step and run.here == "" or stop.key == run.here
			_glyph(at, radius, stop, behind, chosen == o)
			if i == run.step and (run.here == "" and o == focused or stop.key == run.here):
				draw_arc(at, radius + float(UiKit.px(4)), 0.0, TAU, 32, UiKit.NEON, float(UiKit.px(3)))
			# Who rides: the focused stop's, and the next step's when it does not fork.
			var focused_here := i == run.step and (run.here == "" and o == focused or stop.key == run.here)
			var next_single := i == run.step + 1 and options.size() == 1 and run.here == ""
			if focused_here or next_single:
				_caption(at, radius, inner, stop, font, small, focused_here)
	if not st.is_ride_on():
		var town_at: Vector2 = centres[rows - 1]
		_town(town_at, radius * 1.3)
		draw_string(font, town_at + Vector2(radius * 1.6, float(small) * 0.35), st.town,
			HORIZONTAL_ALIGNMENT_LEFT, -1, small + 2, INK)
	# Your banner: where you are on the strip.
	var mark: Vector2
	if run.phase == "town" or run.step >= steps:
		mark = centres[rows - 1]
	elif run.here != "" and _positions.has(run.here):
		mark = _positions[run.here]
	else:
		mark = centres[run.step] - Vector2(0.0, -radius * 1.8)
	_banner(mark + Vector2(-radius * 1.6, -radius * 0.6), radius)
	# The stretch, along the top.
	var head := Lines.line("road", "stretch_head", "Stretch %d of %d") % [run.stretch + 1, Road.STRETCHES] \
		if not st.is_ride_on() else Lines.line("road", "ride_on_head", "The ride-on · %d") % (run.stretch - Road.STRETCHES + 1)
	draw_string(font, inner.position + Vector2(float(UiKit.px(10)), float(UiKit.px(22))), head,
		HORIZONTAL_ALIGNMENT_LEFT, -1, small + 3, INK)


## The option ridden at step [param i] of this stretch, or -1.
func _chosen_at(i: int) -> int:
	for entry: Dictionary in run.log:
		var key := String(entry.get("key", ""))
		var parts := key.split(".")
		if parts.size() == 3 and parts[0].to_int() == run.stretch and parts[1].to_int() == i:
			return parts[2].to_int()
	if i < run.step:
		return 0
	return -1


## The illuminated border: the land's colour, leaning to the season's, with a band of ink.
func _margins(whole: Vector2, margin: float) -> void:
	var pick := run.pick_here()
	var params := LandscapeParams.for_pick(pick)
	var accent: Color = SEASON_ACCENT.get(run.road.season_of(run.stretch), SEASON_ACCENT[&"summer"])
	var tint := PAPER_EDGE.lerp(params.turf.lerp(accent, 0.5), MARGIN_SHARE)
	draw_rect(Rect2(Vector2.ZERO, whole), tint)
	var band := float(UiKit.px(3))
	draw_rect(Rect2(Vector2(band, band), whole - Vector2(band, band) * 2.0), INK, false, 1.5)
	# A flourish in each corner.
	for corner: Vector2 in [Vector2(margin * 0.5, margin * 0.5), Vector2(whole.x - margin * 0.5, margin * 0.5),
			Vector2(margin * 0.5, whole.y - margin * 0.5), Vector2(whole.x - margin * 0.5, whole.y - margin * 0.5)]:
		var r := margin * 0.28
		draw_rect(Rect2(corner - Vector2(r, r), Vector2(r, r) * 2.0), accent.darkened(0.25))
		draw_rect(Rect2(corner - Vector2(r, r), Vector2(r, r) * 2.0), INK, false, 1.0)


func _road_line(a: Vector2, b: Vector2, colour: Color) -> void:
	var points := PackedVector2Array()
	for k in 9:
		var t := float(k) / 8.0
		var p := a.lerp(b, t)
		p.x += sin(t * PI) * (b.x - a.x) * 0.15
		points.append(p)
	draw_polyline(points, colour, float(UiKit.px(5)), true)
	draw_polyline(points, colour.lightened(0.25), float(UiKit.px(2)), true)


## One stop's glyph on its disc.
func _glyph(at: Vector2, r: float, stop: Road.Stop, behind: bool, chosen: bool) -> void:
	var fill := RIDDEN if behind else Color(0.96, 0.91, 0.78)
	draw_circle(at, r, fill)
	draw_arc(at, r, 0.0, TAU, 28, INK if chosen or not behind else FADED, 2.0)
	var ink := FADED if behind and not chosen else INK
	var w := maxf(1.5, r * 0.14)
	match stop.kind:
		Road.JOUST, Road.OFFER:
			# Two lances crossed.
			draw_line(at + Vector2(-r, -r) * 0.6, at + Vector2(r, r) * 0.6, ink, w)
			draw_line(at + Vector2(r, -r) * 0.6, at + Vector2(-r, r) * 0.6, ink, w)
			if stop.kind == Road.OFFER:
				draw_circle(at + Vector2(0.0, -r * 0.62), r * 0.2, UiKit.SPLASH.darkened(0.35))
		Road.SKIRMISH:
			# A cudgel: one stroke and a knot.
			draw_line(at + Vector2(-r * 0.5, r * 0.55), at + Vector2(r * 0.4, -r * 0.45), ink, w * 1.3)
			draw_circle(at + Vector2(r * 0.4, -r * 0.45), r * 0.22, ink)
		Road.RIVAL:
			# A skull.
			draw_circle(at + Vector2(0.0, -r * 0.1), r * 0.5, ink)
			draw_circle(at + Vector2(-r * 0.18, -r * 0.15), r * 0.12, fill)
			draw_circle(at + Vector2(r * 0.18, -r * 0.15), r * 0.12, fill)
			draw_rect(Rect2(at + Vector2(-r * 0.25, r * 0.25), Vector2(r * 0.5, r * 0.3)), ink)
		Road.GATE:
			# Two towers and an arch.
			for side: float in [-1.0, 1.0]:
				draw_rect(Rect2(at + Vector2(side * r * 0.55 - r * 0.15, -r * 0.6), Vector2(r * 0.3, r * 1.1)), ink)
			draw_rect(Rect2(at + Vector2(-r * 0.4, -r * 0.3), Vector2(r * 0.8, r * 0.2)), ink)
			draw_arc(at + Vector2(0.0, r * 0.45), r * 0.3, PI, TAU, 10, ink, w)
		Road.CAPITAL:
			# A crown.
			var crown := PackedVector2Array([at + Vector2(-r * 0.6, r * 0.4), at + Vector2(-r * 0.6, -r * 0.3),
				at + Vector2(-r * 0.3, r * 0.05), at + Vector2(0.0, -r * 0.5), at + Vector2(r * 0.3, r * 0.05),
				at + Vector2(r * 0.6, -r * 0.3), at + Vector2(r * 0.6, r * 0.4)])
			draw_colored_polygon(crown, UiKit.SPLASH.darkened(0.3))
			draw_polyline(crown + PackedVector2Array([crown[0]]), ink, 1.5)
		Road.INN:
			# A tankard.
			draw_rect(Rect2(at + Vector2(-r * 0.35, -r * 0.45), Vector2(r * 0.6, r * 0.9)), ink)
			draw_arc(at + Vector2(r * 0.3, 0.0), r * 0.25, -PI * 0.5, PI * 0.5, 8, ink, w)
		Road.SHOP:
			# A coin.
			draw_circle(at, r * 0.5, ink)
			draw_circle(at, r * 0.3, fill)
		Road.EVENT:
			# A question.
			draw_arc(at + Vector2(0.0, -r * 0.2), r * 0.3, PI, TAU + PI * 0.5, 10, ink, w)
			draw_line(at + Vector2(0.0, r * 0.1), at + Vector2(0.0, r * 0.3), ink, w)
			draw_circle(at + Vector2(0.0, r * 0.5), w * 0.7, ink)
		Road.DEN:
			# A die.
			draw_rect(Rect2(at - Vector2(r, r) * 0.45, Vector2(r, r) * 0.9), ink, false, w)
			for d: Vector2 in [Vector2(-0.2, -0.2), Vector2(0.2, 0.2), Vector2(0.0, 0.0)]:
				draw_circle(at + d * r, w * 0.7, ink)
	if Road.SHUT.has(stop.kind) and not behind:
		# Shut until M22: struck through.
		draw_line(at + Vector2(-r, r) * 0.8, at + Vector2(r, -r) * 0.8, BracketView.STRIKE, 2.0)


func _town(at: Vector2, r: float) -> void:
	draw_circle(at, r, Color(0.96, 0.91, 0.78))
	draw_arc(at, r, 0.0, TAU, 28, INK, 2.0)
	for k in 3:
		var x := (float(k) - 1.0) * r * 0.5
		var h := r * (0.5 if k != 1 else 0.75)
		draw_colored_polygon(PackedVector2Array([at + Vector2(x - r * 0.22, r * 0.45),
			at + Vector2(x - r * 0.22, r * 0.45 - h), at + Vector2(x, r * 0.25 - h - r * 0.25),
			at + Vector2(x + r * 0.22, r * 0.45 - h), at + Vector2(x + r * 0.22, r * 0.45)]), INK)


## Your banner: a pennant on a pole in your lane's colour.
func _banner(at: Vector2, r: float) -> void:
	draw_line(at, at + Vector2(0.0, r * 1.6), INK, 2.0)
	draw_colored_polygon(PackedVector2Array([at, at + Vector2(r * 1.1, r * 0.3), at + Vector2(0.0, r * 0.6)]),
		MountView.colour_of(RailsPath.LANE_A))


## A stop's caption beside its glyph: to its right, or to its left where the right would run off the
## parchment (the first shots ran names off its edge).
func _caption(at: Vector2, r: float, inner: Rect2, stop: Road.Stop, font: Font, px: int,
		now: bool) -> void:
	var text := RoadPage.kind_word(stop.kind)
	var ids := run.opponents(stop.key)
	if stop.is_joust() and not ids.is_empty():
		text = "%s · %s" % [RoadPage.who_all(ids), RoadPage.tier_line(stop)]
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var gap := r + float(UiKit.px(6))
	var x := at.x + gap
	if x + w > inner.end.x - float(UiKit.px(6)):
		x = at.x - gap - w
	x = maxf(x, inner.position.x + float(UiKit.px(4)))
	var where := Vector2(x, at.y + float(px) * 0.35)
	draw_string_outline(font, where, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, UiKit.px(3), PAPER)
	draw_string(font, where, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, INK if now else FADED)
