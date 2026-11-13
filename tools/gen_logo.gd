extends SceneTree
## Draws the game's logo (v0.13.6): the Discord status picture, the window icon and the .exe
## icon, all one image.
##
##   tools/godot.sh --headless -s res://tools/gen_logo.gd
##   tools/godot.sh --headless -s res://tools/gen_logo.gd -- --out=/tmp/logo.png
##
## A heater shield split down the middle in the two lane colours, a scope reticle over it, and
## a lance and the M200 crossed behind it. Drawn on the CPU from signed distance fields, one
## sample a pixel with the edge antialiased from the distance, into a byte buffer - so the same
## numbers write the same bytes, and tools/forge_check.sh regenerates it and compares, the way it
## does the models.
##
## [b]Built to be read small.[/b] Discord shows it at 32-60 px beside a status and the taskbar
## smaller still, where everything but the split shield and the ring is gone. Those two carry
## it: the shield says joust and the two lanes, the ring says scope. The lance and the rifle are
## for the sizes where there is room to see them.
##
## The colours are the game's own constants, read from where they live rather than copied. Two
## of those scripts reach netfox's autoloads, which do not exist when Godot first compiles a -s
## script, so they are read through their constant maps at run time instead of by class name.

const SIZE := 1024
const OUT_DEFAULT := "res://resources/branding/logo.png"

## The boot splash's colour (project.godot), lifted a little at the centre.
const BG := Color(0.06, 0.06, 0.08)
const BG_CENTRE := Color(0.13, 0.13, 0.15)
## A light edge so the dark rifle and the shield's rim read on the dark ground.
const EDGE := Color(0.78, 0.76, 0.70)
## The reticle's glass-etch white, and the dark halo that keeps it legible on both lanes.
const ETCH := Color(0.94, 0.92, 0.86)
const HALO := Color(0.05, 0.05, 0.06)

# --- The shield: a heater, flat top, straight sides, two arcs to a point ---
const SHIELD_W := 0.50     # half-width
const SHIELD_TOP := 0.60
const SHIELD_SIDE := 0.08  # where the straight side turns into the arc
const SHIELD_POINT := -0.80
const SHIELD_RIM := 0.05

# --- The reticle, centred on the shield's broad part ---
const RETICLE_C := Vector2(0.0, 0.10)
const RING_R := 0.25
const RING_HALF := 0.022
const POST_HALF := 0.026   # the heavy outer posts of a duplex reticle
const POST_FROM := 0.12
const WIRE_HALF := 0.009   # the fine centre wire
const DOT_R := 0.022
const HALO_W := 0.018

## The length the rifle's part table is drawn to, muzzle brake included.
const RIFLE_LENGTH := 2.52

var _px := 2.0 / SIZE  # one pixel in drawing units ([-1, 1] across)
var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return true
	# Deferred to the first frame: the palette's classes reach netfox's autoloads, which do not
	# exist yet in _init.
	_done = true
	_run()
	return false


func _run() -> void:
	var out := OUT_DEFAULT
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.substr(6)
	var image := draw(_palette())
	var path := ProjectSettings.globalize_path(out) if out.begins_with("res://") else out
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := image.save_png(path)
	if err != OK:
		print("LOGO FAIL: could not write %s (error %d)" % [path, err])
		quit(1)
		return
	print("LOGO %dx%d -> %s" % [SIZE, SIZE, path])
	quit(0)


## The game's colours this draws with, from the scripts that own them.
static func _palette() -> Dictionary:
	var lanes: Dictionary = _constant("res://scripts/client/mount_view.gd", "LANE_COLOURS")
	return {
		"lane_a": lanes[RailsPath.LANE_A], "lane_b": lanes[RailsPath.LANE_B],
		"stone": _constant("res://scripts/client/dressing_spec.gd", "STONE"),
		"timber": _constant("res://scripts/client/dressing_spec.gd", "TIMBER"),
		"metal": _constant("res://scripts/client/rider_view.gd", "GUNMETAL"),
	}


static func _constant(script: String, name: String) -> Variant:
	return (load(script) as Script).get_script_constant_map()[name]


## The whole image. Painter's order: ground, the saltire behind, the shield, the reticle.
func draw(palette: Dictionary) -> Image:
	var lane_a: Color = palette["lane_a"]
	var lane_b: Color = palette["lane_b"]
	var stone: Color = palette["stone"]
	var timber: Color = palette["timber"]
	var metal: Color = palette["metal"]
	var bytes := PackedByteArray()
	bytes.resize(SIZE * SIZE * 3)
	var i := 0
	for py in SIZE:
		var y := 1.0 - (py + 0.5) * _px
		for px in SIZE:
			var x := (px + 0.5) * _px - 1.0
			var p := Vector2(x, y)
			var c := BG.lerp(BG_CENTRE, clampf(1.0 - p.length() / 1.3, 0.0, 1.0))

			# The lance, bottom-left to top-right, and the rifle the other way.
			var lance := _lance(p)
			if lance < 0.03:
				c = _over(c, EDGE, _cover(lance - 0.012))
				c = _over(c, timber, _cover(lance))
			var rifle := _rifle(p)
			if rifle < 0.03:
				c = _over(c, EDGE, _cover(rifle - 0.012))
				c = _over(c, metal, _cover(rifle))

			var shield := _shield(p)
			if shield < 0.02:
				c = _over(c, HALO, _cover(shield - 0.012))
				c = _over(c, stone, _cover(shield))
				var field := lane_a.lerp(lane_b, clampf(0.5 + x / _px, 0.0, 1.0))
				c = _over(c, field, _cover(shield + SHIELD_RIM))

				var reticle := _reticle(p - RETICLE_C)
				c = _over(c, HALO, _cover(reticle - HALO_W) * _cover(shield + SHIELD_RIM))
				c = _over(c, ETCH, _cover(reticle) * _cover(shield + SHIELD_RIM))

			bytes[i] = _byte(c.r)
			bytes[i + 1] = _byte(c.g)
			bytes[i + 2] = _byte(c.b)
			i += 3
	return Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGB8, bytes)


## Coverage of a shape at signed distance [param d] (negative inside), over one pixel.
func _cover(d: float) -> float:
	return clampf(0.5 - d / _px, 0.0, 1.0)


static func _over(under: Color, over: Color, amount: float) -> Color:
	return under.lerp(over, amount) if amount > 0.0 else under


static func _byte(v: float) -> int:
	return clampi(roundi(v * 255.0), 0, 255)


# --- Shapes, as signed distances in drawing units ---

## The heater shield. The arcs are circles through the side's foot and the point, centred
## level with the foot so they meet the straight sides with no corner.
static func _shield(p: Vector2) -> float:
	var ax := absf(p.x)
	var h := SHIELD_SIDE - SHIELD_POINT
	var r := (SHIELD_W * SHIELD_W + h * h) / (2.0 * SHIELD_W)
	var side: float
	if p.y >= SHIELD_SIDE:
		side = ax - SHIELD_W
	else:
		side = Vector2(ax, p.y).distance_to(Vector2(SHIELD_W - r, SHIELD_SIDE)) - r
	return maxf(p.y - SHIELD_TOP, side)


## The lance: a tapering shaft with a vamplate, the tip at the top right.
static func _lance(p: Vector2) -> float:
	var butt := Vector2(-0.80, -0.80)
	var tip := Vector2(0.84, 0.84)
	var axis := (tip - butt).normalized()
	# The grip, then the shaft from the guard onward: thick where it leaves the guard and
	# tapering to the tip, which is the lance's own shape and keeps the guard from reading as an
	# arrowhead once the shield has hidden what follows it.
	var guard_at := butt + axis * 0.30
	var grip := _tapered(p, butt, guard_at, 0.030, 0.030)
	var shaft := _tapered(p, guard_at, tip, 0.060, 0.010)
	var rel := p - butt
	var s := rel.dot(axis)
	var t := absf(rel.dot(Vector2(-axis.y, axis.x)))
	# The vamplate: a short bell round the hand, narrow toward the butt and cut flat at its wide
	# face, which faces the tip.
	# Flared like a bell rather than straight like a cone: a straight one reads as barbs.
	var s0 := 0.20
	var s1 := 0.36
	var u := clampf((s - s0) / (s1 - s0), 0.0, 1.0)
	var r := lerpf(0.040, 0.135, u * u)
	var guard := maxf(maxf(s0 - s, s - s1), (t - r) * 0.7) - 0.006
	return minf(minf(grip, shaft), guard)


## The M200 in profile, muzzle at the top left: brake, heavy barrel, chassis, scope, box
## magazine, pistol grip and the skeleton stock with its gap. The same parts KitArt builds,
## flattened to a silhouette.
static func _rifle(p: Vector2) -> float:
	var butt := Vector2(0.80, -0.80)
	var muzzle := Vector2(-0.86, 0.82)
	var axis := (muzzle - butt).normalized()
	var normal := Vector2(-axis.y, axis.x)
	if normal.y < 0.0:
		normal = -normal  # "up" on the rifle is up on the image
	# The part table below is laid out for a rifle 2.52 units long; scale into it and back out,
	# so moving the butt or the muzzle moves the whole rifle rather than clipping it.
	var scale := RIFLE_LENGTH / butt.distance_to(muzzle)
	var rel := (p - butt) * scale
	var s := rel.dot(axis)   # along the rifle, from the butt
	var t := rel.dot(normal) # above the bore line
	var d := 1e9
	d = minf(d, _box(s, t, 1.05, 2.40, -0.028, 0.028))   # barrel
	d = minf(d, _box(s, t, 1.05, 1.55, -0.040, 0.040))   # the heavy first step
	d = minf(d, _box(s, t, 2.34, 2.52, -0.050, 0.050))   # muzzle brake
	d = minf(d, _box(s, t, 0.50, 1.10, -0.060, 0.060))   # chassis
	d = minf(d, _box(s, t, 0.58, 1.02, 0.090, 0.150))    # scope tube
	d = minf(d, _box(s, t, 0.92, 1.06, 0.075, 0.170))    # objective bell
	d = minf(d, _box(s, t, 0.66, 0.72, 0.050, 0.095))    # front ring
	d = minf(d, _box(s, t, 0.86, 0.92, 0.050, 0.095))    # rear ring
	d = minf(d, _box(s, t, 0.78, 0.92, -0.220, -0.050))  # box magazine
	d = minf(d, _box(s, t, 0.48, 0.58, -0.210, -0.050))  # pistol grip
	# The skeleton stock: an outline with the gap cut through it.
	var stock := _box(s, t, 0.00, 0.52, -0.130, 0.050)
	var gap := _box(s, t, 0.10, 0.40, -0.085, 0.010)
	d = minf(d, maxf(stock, -gap))
	return d / scale


## A box in the rifle's own axes, [param s] along and [param t] across.
static func _box(s: float, t: float, s0: float, s1: float, t0: float, t1: float) -> float:
	var ds := maxf(s0 - s, s - s1)
	var dt := maxf(t0 - t, t - t1)
	if ds > 0.0 and dt > 0.0:
		return Vector2(ds, dt).length()
	return maxf(ds, dt)


## A segment whose radius runs from [param r0] at [param a] to [param r1] at [param b].
## Close enough to a true cone's distance for a few pixels of antialiasing.
static func _tapered(p: Vector2, a: Vector2, b: Vector2, r0: float, r1: float) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t) - lerpf(r0, r1, t)


## A duplex reticle around the origin: the ring, four heavy posts from the ring inward, a fine
## wire across the middle, and a centre dot.
static func _reticle(q: Vector2) -> float:
	var ax := absf(q.x)
	var ay := absf(q.y)
	var ring := absf(q.length() - RING_R) - RING_HALF
	# Heavy posts from POST_FROM out to just past the ring, on both axes.
	var post_h := maxf(maxf(POST_FROM - ax, ax - (RING_R + 0.06)), ay - POST_HALF)
	var post_v := maxf(maxf(POST_FROM - ay, ay - (RING_R + 0.06)), ax - POST_HALF)
	# The fine wire, across the gap the posts leave.
	var wire_h := maxf(ax - POST_FROM, ay - WIRE_HALF)
	var wire_v := maxf(ay - POST_FROM, ax - WIRE_HALF)
	var dot := q.length() - DOT_R
	return minf(minf(minf(ring, post_h), minf(post_v, wire_h)), minf(wire_v, dot))
