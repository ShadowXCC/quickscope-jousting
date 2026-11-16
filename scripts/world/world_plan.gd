extends RefCounted
class_name WorldPlan
## Where everything in a world goes (M17): the shape of the land, the landmarks, the mountains,
## the woods and hedges - and, for the endless mode only, the road. Numbers, and no nodes.
##
## [b]Data, so a world can be agreed on without being drawn.[/b] Every peer builds its world from
## the same [WorldPick], and docs/DESIGN.md's M17 done-when asks that the same seed build the same
## placement on two peers and twice in one process. A headless peer draws nothing, so the claim
## has to be checkable on something that is not a node: [method digest] is a hash over every
## placement here. [Vista] is what turns a plan into meshes; it adds nothing a peer could
## disagree about.
##
## [b]The field is not the plan's to move.[/b] The flat ground the lists stand on is
## [member ArenaLayout.ground_margin] past the rails and past each end of the lane, in every world,
## and [StaticWorld] stops shots on exactly that box. Inside it, [method height_at] is zero; the
## land eases up from its edge. So a stray round lands in the same place whatever was rolled.
##
## [b]No edge is ever on screen, and the rim is what makes that true rather than likely.[/b] A ray
## just under the horizon from a camera three metres up meets flat ground seventeen kilometres
## away, which is further than any land worth building. So from [constant RIM_FROM] out the land
## rises - inside the haze, where nobody can see it rise - until it stands higher than any camera
## in the game, and every ray below the horizon meets it. The mountains stand on that rim.

## Landmark kinds (docs/DESIGN.md, "Landmarks suit the landscape").
const CASTLE := &"castle"
const VILLAGE := &"village"
const FARM := &"farm"
const WINDMILL := &"windmill"
const WATCHTOWER := &"watchtower"
const FOREST := &"forest"
const LANDMARK_KINDS: Array[StringName] = [CASTLE, VILLAGE, FARM, WINDMILL, WATCHTOWER, FOREST]
## The Long Road's (M21): a walled town at a gate, and the capital, a walled city on a hill (decided
## at Start M21). Never rolled; a [member WorldPick.place] puts one in view of the lists.
const TOWN := &"town"
const CITY := &"city"
## Their walls' radius in metres, how far out they stand, and how much grander than life.
const TOWN_RADIUS := 62.0
const CITY_RADIUS := 115.0
const TOWN_OUT := 0.0
const CITY_OUT := [1.0, 250.0]
## Grander than life, as every hero is: the first shots of a town at 450 m were a speck.
const TOWN_GRAND := 1.5
const CITY_GRAND := 1.6

## What a placement is part of, so [Vista] can batch it and the Low preset can thin it.
const HERO := &"hero"
const FAR := &"far"
const MOUNTAIN := &"mountain"
const WOOD := &"wood"
const TREELINE := &"treeline"
const SCATTER := &"scatter"
const BELT := &"belt"
const HEDGE := &"hedge"

## How far the land reaches, as the half-width of a square, in metres.
const LAND_REACH := 12000.0
## The rim (see the class comment): it starts to rise here, and stands [constant RIM_HEIGHT]
## higher by [constant RIM_TO]. Both well inside the haze: the gameplay fog is 99% at 4 km.
const RIM_FROM := 4500.0
const RIM_TO := 9000.0
const RIM_HEIGHT := 260.0
## How far the land takes to ease up from the field's edge, so a hill does not start on a cliff.
const EASE_M := 60.0
## The hill height a world rolls before its landscape's own multiple (decided at Start M17).
const HILL_MIN := 15.0
const HILL_MAX := 80.0
## The Bowl's rim: how far out it reaches its full height.
const BOWL_REACH := 380.0
## The Plain is flat to the fog, give or take a fold in the ground.
const PLAIN_FOLD := 1.5
## The noise the hills are drawn from: one wavelength, in metres.
const HILL_WAVE := 420.0

## Mountains stand this far from the lists (docs/DESIGN.md: "several km out").
const MOUNTAIN_NEAR := 6500.0
const MOUNTAIN_FAR := 9500.0
## How far a mountain's foot sinks into the rim, so no base edge shows.
const MOUNTAIN_SINK := 60.0

## The hero landmark stands this far outside the field, and the far ones this far.
const HERO_NEAR := 250.0
const HERO_FAR := 500.0
const FAR_NEAR := 1000.0
const FAR_FAR := 2300.0
## How much grander than life the hero is built: the castle, and anything else.
const HERO_GRAND_CASTLE := 1.6
const HERO_GRAND := 1.9
## In a land with a treeline, the hero's knoll stands this much higher, to clear it.
const HERO_OVER_TREES := 28.0
## Far landmarks keep this many degrees apart from each other and from the hero.
const LANDMARK_APART_DEG := 35.0

## The near wood beside the rails (M13's band: lane_width + 3 to lane_width + 18).
const WOOD_FROM := 3.0
const WOOD_TO := 18.0
## The near wood is laid in these runs down the lane, as the dressing is.
const CHUNK_M := 100.0
## Trees are scattered over the land out to this far past the field.
const SCATTER_REACH := 1400.0
## The treeline starts this far outside the field, and is this dense (trees a hectare).
const TREELINE_GAP := 6.0
const TREELINE_DENSITY := 110.0
## A forest belt landmark's density.
const BELT_DENSITY := 28.0
## The countryside's patchwork: a field of farmland is this big, and hedged out to this far.
const FARM_CELL := 160.0
const HEDGE_REACH := 800.0
const HEDGE_SEGMENT := 10.0

## The road (the endless seam; never drawn in a match - decided at Start M17). It runs along the
## lane's axis to the horizon at both ends, and beside the lists between them, this far outside
## the lane. From M21 it is drawn on the Long Road, out past M20's +x stands (decided at Start M21:
## the road at x 45-51 m, the stands at 35-39 m where every other mode has them).
const ROAD_HALF_WIDTH := 3.0
const ROAD_BESIDE := 36.0
const ROAD_EASE_M := 180.0
## How far either side of the road the land is graded to it.
const ROAD_GRADE_M := 30.0


## One thing in the world: which generated prop, where, and what it is part of.
class Placement extends RefCounted:
	var part: StringName
	var transform: Transform3D
	var group: StringName
	## The run of the lane a near-wood placement belongs to, for chunking; -1 otherwise.
	var chunk := -1


## A change to the land under a landmark: a knoll it stands on, or a plateau a village is built on.
class Pad extends RefCounted:
	var centre: Vector2
	var radius: float
	## Metres of knoll, or 0 for a plateau.
	var lift := 0.0
	## A plateau's level (the land's height at its centre), when [member lift] is 0.
	var level := 0.0


var pick: WorldPick
var params: LandscapeParams
var layout: ArenaLayout
var with_road := false

## The hill height this world rolled, after its landscape's multiple.
var amplitude := 0.0
## Half the flat field, across and along the lane.
var field_half := Vector2.ZERO
var hero_kind: StringName = &""
var hero_at := Vector3.ZERO
var far_kinds: Array[StringName] = []
var placements: Array[Placement] = []
var pads: Array[Pad] = []
## The road's centre line (endless mode only), from one horizon to the other.
var road := PackedVector3Array()

## Where each far landmark stands, in the order [member far_kinds] lists them.
var _far_centres: Array[Vector2] = []
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _half_lane := 0.0
var _farm_offset := Vector2.ZERO
## The road's graded height, sampled along z every [constant _ROAD_STEP] metres.
var _road_grade := PackedFloat32Array()
const _ROAD_STEP := 20.0


## The plan for [param p_pick] around the lists [param p_layout] describes.
##
## [param p_params] is the landscape to build; null takes the pick's own preset. The endless mode
## passes a [method LandscapeParams.blend] instead.
static func of(p_pick: WorldPick, p_layout: ArenaLayout, p_with_road := false,
		p_params: LandscapeParams = null) -> WorldPlan:
	var plan := WorldPlan.new()
	plan.pick = p_pick
	plan.layout = p_layout
	plan.with_road = p_with_road
	plan.params = p_params if p_params != null else LandscapeParams.for_pick(p_pick)
	plan._plan()
	return plan


## The flat field's half extents for [param p_layout]: the lane's width and half its length,
## each plus [member ArenaLayout.ground_margin]. The same box [StaticWorld] stops shots on.
static func field_of(p_layout: ArenaLayout) -> Vector2:
	return Vector2(p_layout.lane_width + p_layout.ground_margin,
		p_layout.lane_length * 0.5 + p_layout.ground_margin)


func _plan() -> void:
	field_half = field_of(layout)
	_half_lane = layout.lane_length * 0.5
	_rng.seed = pick.seed
	_noise.seed = pick.seed & 0x7FFFFFFF
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0 / HILL_WAVE
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 3
	_noise.fractal_lacunarity = 2.1
	_noise.fractal_gain = 0.45

	# The order is the contract: every peer draws from one generator in this order, so moving a
	# step reshuffles every world (which is fine) on every peer at once (which is the point).
	amplitude = lerpf(HILL_MIN, HILL_MAX, _rng.randf()) * params.hill_scale
	_farm_offset = Vector2(_rng.randf() * FARM_CELL, _rng.randf() * FARM_CELL)
	_place_landmarks()
	if with_road:
		_grade_road()
	_place_landmark_props()
	_place_mountains()
	_place_wood()
	_place_land_trees()
	if params.hedgerows:
		_place_hedges()
	if with_road:
		_lay_road()


# --- The land ------------------------------------------------------------------

## How far [param x], [param z] is outside the flat field, in metres; 0 inside it.
func outside_field(x: float, z: float) -> float:
	var dx := maxf(absf(x) - field_half.x, 0.0)
	var dz := maxf(absf(z) - field_half.y, 0.0)
	return sqrt(dx * dx + dz * dz)


## The land's height at [param x], [param z]. Zero on the field, always.
func height_at(x: float, z: float) -> float:
	if outside_field(x, z) <= 0.0:
		return 0.0
	var h := _base_height(x, z)
	for pad: Pad in pads:
		var d := pad.centre.distance_to(Vector2(x, z))
		if d >= pad.radius:
			continue
		if pad.lift > 0.0:
			h += pad.lift * (1.0 - smoothstep(pad.radius * 0.30, pad.radius, d))
		else:
			h = lerpf(pad.level, h, smoothstep(pad.radius * 0.55, pad.radius, d))
	if with_road and not _road_grade.is_empty():
		var off := absf(x - road_x(z))
		if off < ROAD_HALF_WIDTH + ROAD_GRADE_M:
			h = lerpf(_road_height(z), h, smoothstep(ROAD_HALF_WIDTH + 1.0,
				ROAD_HALF_WIDTH + ROAD_GRADE_M, off))
	return h


## The land before any landmark or road has shaped it: the terrain's own shape, and the rim.
func _base_height(x: float, z: float) -> float:
	var out := outside_field(x, z)
	var h := 0.0
	if out > 0.0:
		# The bigger the hills, the longer they take to rise: a 100 m hill on a 60 m ramp is a wall.
		var ease := smoothstep(0.0, EASE_M + amplitude * 2.5, out)
		var n := _noise.get_noise_2d(x, z)
		match pick.terrain:
			&"bowl":
				h = amplitude * smoothstep(0.0, BOWL_REACH, out) * (0.88 + 0.24 * n)
			&"plain":
				h = PLAIN_FOLD * ease * (0.5 + 0.5 * n)
			_:
				# Rolling hills over a land that climbs gently toward the horizon.
				h = amplitude * ease * (smoothstep(-0.55, 0.65, n)
					+ 0.45 * smoothstep(150.0, 2600.0, out))
	return h + RIM_HEIGHT * smoothstep(RIM_FROM, RIM_TO, Vector2(x, z).length())


## Which field of the patchwork [param x], [param z] is in, as an index into
## [member LandscapeParams.field_tints], or -1 for none (no farmland here, or inside the field).
func farm_field_at(x: float, z: float) -> int:
	if params.field_tints.is_empty():
		return -1
	if outside_field(x, z) < 20.0 or outside_field(x, z) > HEDGE_REACH + FARM_CELL:
		return -1
	var cell := Vector2i(floori((x + _farm_offset.x) / FARM_CELL), floori((z + _farm_offset.y) / FARM_CELL))
	var h := _hash2(cell.x, cell.y, pick.seed)
	# Some fields are just grazing, which is the turf itself.
	if h % 5 == 0:
		return -1
	return h % params.field_tints.size()


# --- Landmarks -----------------------------------------------------------------

func _place_landmarks() -> void:
	var weights := params.landmark_weights.duplicate()
	hero_kind = _weighted(params.hero_weights, CASTLE)
	# A Long Road place stands in for the rolled hero (M21). The roll above is still made, so the
	# generator is where it always was for everything after.
	match pick.place:
		&"village":
			hero_kind = VILLAGE
		&"town":
			hero_kind = TOWN
		&"capital":
			hero_kind = CITY
	var bearing := deg_to_rad(_rng.randf_range(20.0, 70.0))
	var quadrant := _rng.randi_range(0, 3)
	bearing = [bearing, PI - bearing, PI + bearing, TAU - bearing][quadrant]
	var bearings: Array[float] = [bearing]
	var out := _rng.randf_range(HERO_NEAR, HERO_FAR)
	if hero_kind == TOWN:
		out += TOWN_OUT
	elif hero_kind == CITY:
		out = out * float(CITY_OUT[0]) + float(CITY_OUT[1])
	var at := _at_outside(bearing, out)
	hero_at = Vector3(at.x, 0.0, at.y)
	_pad_for(hero_kind, at, true)

	var count := _rng.randi_range(2, 4)
	for i in count:
		var kind := _weighted(weights, VILLAGE)
		var b := 0.0
		for _try in 16:
			b = _rng.randf() * TAU
			var clear := true
			for other: float in bearings:
				if absf(angle_difference(b, other)) < deg_to_rad(LANDMARK_APART_DEG):
					clear = false
			if clear:
				break
		bearings.append(b)
		var where := _at_outside(b, _rng.randf_range(FAR_NEAR, FAR_FAR))
		far_kinds.append(kind)
		_far_centres.append(where)
		_pad_for(kind, where, false)



func _pad_for(kind: StringName, at: Vector2, hero: bool) -> void:
	var pad := Pad.new()
	pad.centre = at
	match kind:
		CASTLE:
			pad.radius = 240.0
			pad.lift = _rng.randf_range(28.0, 44.0) if hero else _rng.randf_range(40.0, 70.0)
		WINDMILL:
			pad.radius = 160.0 if hero else 120.0
			pad.lift = _rng.randf_range(18.0, 26.0) if hero else 10.0
		WATCHTOWER:
			pad.radius = 170.0 if hero else 130.0
			pad.lift = _rng.randf_range(20.0, 30.0) if hero else 14.0
		VILLAGE:
			pad.radius = 130.0
		TOWN:
			pad.radius = 150.0
		CITY:
			# On a hill (decided at Start M21): a broad knoll whose flat top holds the walls.
			pad.radius = CITY_RADIUS / 0.28
			pad.lift = _rng.randf_range(30.0, 42.0)
		FARM:
			pad.radius = 85.0
		_:
			return
	if hero and params.treeline:
		pad.lift += HERO_OVER_TREES
		pad.radius += 60.0
	if pad.lift <= 0.0:
		pad.level = _base_height(at.x, at.y)
	pads.append(pad)


## The point on [param bearing] (radians from +Z toward +X) that is [param out] metres outside
## the field.
func _at_outside(bearing: float, out: float) -> Vector2:
	var dir := Vector2(sin(bearing), cos(bearing))
	var lo := 0.0
	var hi := out + field_half.length() + 10.0
	for _i in 40:
		var mid := (lo + hi) * 0.5
		var p := dir * mid
		if outside_field(p.x, p.y) < out:
			lo = mid
		else:
			hi = mid
	return dir * hi


func _place_landmark_props() -> void:
	_landmark(hero_kind, Vector2(hero_at.x, hero_at.z), HERO)
	hero_at.y = height_at(hero_at.x, hero_at.z)
	for i in far_kinds.size():
		_landmark(far_kinds[i], _far_centres[i], FAR)


func _landmark(kind: StringName, at: Vector2, group: StringName) -> void:
	var face := _rng.randf() * TAU
	# The hero is built grander than life, because it is the one thing out here that has to read
	# from the saddle: a 14 m watchtower 500 m off in the haze is a few pixels, which the first
	# picture of these worlds showed. The far ones stay true to size and sink into the haze.
	var grand := 1.0
	if group == HERO:
		grand = HERO_GRAND_CASTLE if kind == CASTLE else HERO_GRAND
	match kind:
		CASTLE:
			_put(DressingSpec.CASTLE, at, face, grand, group, 0.6)
		WINDMILL:
			_put(DressingSpec.WINDMILL, at, face, grand, group, 0.3)
		WATCHTOWER:
			_put(DressingSpec.WATCHTOWER, at, face, grand, group, 0.3)
		VILLAGE:
			_put(DressingSpec.CHAPEL, at, face, grand, group, 0.4)
			var homes: Array[Vector2] = [at]
			for _i in _rng.randi_range(6, 10):
				for _try in 10:
					var angle := _rng.randf() * TAU
					var spot := at + Vector2(sin(angle), cos(angle)) * _rng.randf_range(24.0, 85.0)
					var free := true
					for home in homes:
						if home.distance_to(spot) < 14.0:
							free = false
					if free and _off_road(spot, 12.0):
						homes.append(spot)
						# Turned to face the chapel, roughly: a village faces its middle.
						var toward := at - spot
						_put(DressingSpec.COTTAGE, spot, atan2(-toward.x, -toward.y) \
							+ _rng.randf_range(-0.4, 0.4), sqrt(grand), group, 0.4)
						break
		FARM:
			_put(DressingSpec.BARN, at, face, grand, group, 0.4)
			for _i in _rng.randi_range(1, 2):
				var angle := _rng.randf() * TAU
				var spot := at + Vector2(sin(angle), cos(angle)) * _rng.randf_range(22.0, 40.0) * grand
				_put(DressingSpec.COTTAGE, spot, face + _rng.randf_range(-0.3, 0.3), sqrt(grand), group, 0.4)
		TOWN:
			_walled(at, TOWN_RADIUS, TOWN_GRAND, group, _rng.randi_range(18, 26), false)
		CITY:
			_walled(at, CITY_RADIUS, CITY_GRAND, group, _rng.randi_range(55, 70), true)
		FOREST:
			var across := _rng.randf_range(160.0, 320.0)
			var deep := _rng.randf_range(90.0, 180.0)
			var turn := _rng.randf() * TAU
			var area := PI * across * deep / 10000.0
			for _i in int(area * BELT_DENSITY):
				var r := sqrt(_rng.randf())
				var a := _rng.randf() * TAU
				var local := Vector2(cos(a) * across * r, sin(a) * deep * r).rotated(turn)
				var spot := at + local
				if outside_field(spot.x, spot.y) < 40.0 or not _off_road(spot, 8.0):
					continue
				_put(_tree_kind(), spot, _rng.randf() * TAU, _rng.randf_range(1.1, 1.7), BELT, 0.1)


## A walled place (M21): a ring of wall segments with towers, a gate facing the lists between two of
## them, and roofs packed inside round a keep - the castle for the capital, a chapel for a town.
func _walled(at: Vector2, radius: float, grand: float, group: StringName, homes_count: int,
		city: bool) -> void:
	var to_lists := atan2(-at.x, -at.y)
	var segment := DressingSpec.CITY_WALL_LENGTH * grand
	var count := maxi(8, int(round(TAU * radius / segment)))
	var gap := 1.6 * segment / radius
	var tower_every := 5 if city else 4
	for i in count:
		var theta := TAU * float(i) / float(count)
		var off := absf(angle_difference(theta, to_lists))
		if off < gap * 0.5:
			continue
		var spot := at + Vector2(sin(theta), cos(theta)) * radius
		if not _off_road(spot, 6.0):
			continue
		_put(DressingSpec.CITY_WALL, spot, theta, grand, group, 0.5)
		if i % tower_every == 0:
			var edge := theta + PI / float(count)
			_put(DressingSpec.CITY_TOWER, at + Vector2(sin(edge), cos(edge)) * radius, 0.0, grand,
				group, 0.5)
	for side: float in [-1.0, 1.0]:
		var gate := to_lists + side * gap * 0.5
		_put(DressingSpec.CITY_TOWER, at + Vector2(sin(gate), cos(gate)) * radius, 0.0, grand * 1.1,
			group, 0.5)
	var keep_clear := 0.0
	if city:
		_put(DressingSpec.CASTLE, at, to_lists, 1.4, group, 0.6)
		keep_clear = 52.0
	else:
		_put(DressingSpec.CHAPEL, at, to_lists, grand * 1.4, group, 0.4)
		keep_clear = 14.0
	var homes: Array[Vector2] = [at]
	for _i in homes_count:
		for _try in 12:
			var angle := _rng.randf() * TAU
			var r := sqrt(_rng.randf_range(pow(keep_clear / radius, 2.0), 1.0)) * (radius - 12.0)
			var spot := at + Vector2(sin(angle), cos(angle)) * maxf(r, keep_clear)
			var free := true
			for home in homes:
				if home.distance_to(spot) < 11.0:
					free = false
			if free and _off_road(spot, 6.0):
				homes.append(spot)
				var toward := at - spot
				var part := DressingSpec.CHAPEL if city and _rng.randf() < 0.05 else DressingSpec.COTTAGE
				_put(part, spot, atan2(-toward.x, -toward.y) + _rng.randf_range(-0.3, 0.3),
					sqrt(grand) * _rng.randf_range(1.0, 1.25), group, 0.4)
				break


# --- Mountains -----------------------------------------------------------------

## Peaks on the covered part of the horizon: all round in the Valley, a range or two elsewhere.
func _place_mountains() -> void:
	var ranges := _rng.randi_range(params.mountain_ranges.x, maxi(params.mountain_ranges.x,
		params.mountain_ranges.y))
	var cover := clampf(params.mountain_cover, 0.0, 1.0)
	if cover <= 0.0 or params.mountain_count <= 0:
		return
	var total := maxi(3, roundi(params.mountain_count * cover))
	if cover >= 0.999:
		ranges = 1
	var span := TAU * cover / float(ranges)
	var start := _rng.randf() * TAU
	for r in ranges:
		var centre := start + TAU * float(r) / float(ranges)
		var peaks := maxi(3, roundi(float(total) / float(ranges)))
		for i in peaks:
			var t := (float(i) + _rng.randf_range(0.15, 0.85)) / float(peaks)
			var bearing := centre - span * 0.5 + span * t
			var dist := _rng.randf_range(MOUNTAIN_NEAR, MOUNTAIN_FAR)
			var at := Vector2(sin(bearing), cos(bearing)) * dist
			var kind: StringName = DressingSpec.MOUNTAINS[_rng.randi_range(0,
				DressingSpec.MOUNTAINS.size() - 1)]
			var size := _rng.randf_range(0.8, 1.2) * params.mountain_scale
			var p := Placement.new()
			p.part = kind
			p.group = MOUNTAIN
			p.transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size),
				Vector3(at.x, height_at(at.x, at.y) - MOUNTAIN_SINK, at.y))
			placements.append(p)


# --- Trees, rocks and hedges -----------------------------------------------------

## The near wood beside the rails: M13's band, now this landscape's trees.
##
## Kept out of the pavilions by rejection, which is still a function of the seed, so every peer
## rejects the same ones.
func _place_wood() -> void:
	var near := layout.lane_width + WOOD_FROM
	var far := layout.lane_width + WOOD_TO
	var trees := params.wood_density
	var pine := clampf(params.pine_share, 0.0, 1.0)
	var kinds := [
		[DressingSpec.TREE_LARGE, 1.0 * trees * (1.0 - pine)],
		[DressingSpec.TREE_SMALL, 1.2 * trees * (1.0 - pine)],
		[DressingSpec.TREE_PINE, 1.8 * trees * pine],
		[DressingSpec.ROCK_LARGE, 0.7 * params.rock_density],
		[DressingSpec.ROCK_SMALL, 1.0 * params.rock_density],
	]
	for kind: Array in kinds:
		var density := kind[1] as float
		var chunk := 0
		var at := -_half_lane
		while at < _half_lane:
			for _i in range(int(CHUNK_M * density / 8.0)):
				var side := 1.0 if _rng.randf() < 0.5 else -1.0
				var where := Vector3(side * _rng.randf_range(near, far), 0.0, at + _rng.randf() * CHUNK_M)
				var turn := _rng.randf() * TAU
				var size := _rng.randf_range(0.8, 1.3)
				if not DressingSpec.clear_of_pavilions(where, _half_lane, layout.lane_width):
					continue
				var p := _put(kind[0] as StringName, Vector2(where.x, where.z), turn, size, WOOD, 0.0)
				p.chunk = chunk
			at += CHUNK_M
			chunk += 1


## The land beyond the field: a treeline walling it (the Forest), and trees scattered over it.
func _place_land_trees() -> void:
	if params.treeline:
		var depth := params.treeline_depth
		var w := field_half.x + TREELINE_GAP
		var l := field_half.y + TREELINE_GAP
		# Drawn over the whole rectangle and kept only in the band, so the attempts are counted
		# over the rectangle too: the band then gets the density it was asked for.
		var area := (w + depth) * (l + depth) * 4.0 / 10000.0
		for _i in int(area * TREELINE_DENSITY):
			var spot := Vector2(_rng.randf_range(-(w + depth), w + depth),
				_rng.randf_range(-(l + depth), l + depth))
			var out := outside_field(spot.x, spot.y)
			if out < TREELINE_GAP or out > TREELINE_GAP + depth or not _off_road(spot, 8.0):
				continue
			_put(_tree_kind(), spot, _rng.randf() * TAU, _rng.randf_range(1.2, 1.8), TREELINE, 0.1)
	var reach_x := field_half.x + SCATTER_REACH
	var reach_z := field_half.y + SCATTER_REACH
	var land := (reach_x * reach_z * 4.0 - field_half.x * field_half.y * 4.0) / 10000.0
	for _i in int(land * params.scatter_density):
		var spot := Vector2(_rng.randf_range(-reach_x, reach_x), _rng.randf_range(-reach_z, reach_z))
		var size := _rng.randf_range(0.9, 1.5)
		var kind := _tree_kind()
		# The moor's scatter is as much stone as tree: tors, standing out of the heather.
		if params.rock_density > 1.5 and _rng.randf() < 0.6:
			kind = DressingSpec.ROCK_LARGE
			size = _rng.randf_range(1.5, 4.0)
		if outside_field(spot.x, spot.y) < 30.0 or not _off_road(spot, 8.0) or _on_pad(spot):
			continue
		_put(kind, spot, _rng.randf() * TAU, size, SCATTER, 0.1)


## Hedgerows round the countryside's patchwork, with a tree in them now and then.
func _place_hedges() -> void:
	var reach := HEDGE_REACH
	var lo_x := -(field_half.x + reach)
	var lo_z := -(field_half.y + reach)
	var first := Vector2i(floori((lo_x + _farm_offset.x) / FARM_CELL), floori((lo_z + _farm_offset.y) / FARM_CELL))
	var last := Vector2i(ceili((-lo_x + _farm_offset.x) / FARM_CELL), ceili((-lo_z + _farm_offset.y) / FARM_CELL))
	for gx in range(first.x, last.x + 1):
		for gz in range(first.y, last.y + 1):
			var corner := Vector2(gx * FARM_CELL - _farm_offset.x, gz * FARM_CELL - _farm_offset.y)
			# Two edges a cell, the west and the south, each hedged or not by its own hash.
			for edge in 2:
				if _hash2(gx * 2 + edge, gz, pick.seed ^ 0x4ED6E) % 100 >= 58:
					continue
				var along := Vector2(0.0, 1.0) if edge == 0 else Vector2(1.0, 0.0)
				var steps := int(FARM_CELL / HEDGE_SEGMENT)
				for s in steps:
					var spot := corner + along * (HEDGE_SEGMENT * (float(s) + 0.5))
					var out := outside_field(spot.x, spot.y)
					if out < 20.0 or out > reach or not _off_road(spot, 6.0) or _on_pad(spot):
						continue
					var yaw := 0.0 if edge == 0 else PI * 0.5
					_put(DressingSpec.HEDGE, spot, yaw, 1.0, HEDGE, 0.15)
					if _hash2(gx * 31 + s, gz * 17 + edge, pick.seed) % 100 < 9:
						_put(DressingSpec.TREE_LARGE, spot + Vector2(along.y, along.x) * 1.5,
							_rng.randf() * TAU, _rng.randf_range(0.9, 1.3), HEDGE, 0.1)


func _tree_kind() -> StringName:
	if _rng.randf() < clampf(params.pine_share, 0.0, 1.0):
		return DressingSpec.TREE_PINE
	return DressingSpec.TREE_LARGE if _rng.randf() < 0.6 else DressingSpec.TREE_SMALL


func _on_pad(spot: Vector2) -> bool:
	for pad: Pad in pads:
		if pad.centre.distance_to(spot) < pad.radius * 0.7:
			return true
	return false


# --- The road (the endless seam) ------------------------------------------------

## Where the road runs across the lane at [param z]: beside the lists, and back onto the lane's
## axis past either end of them, out to the horizon.
func road_x(z: float) -> float:
	var beside := layout.lane_width + ROAD_BESIDE
	var from := _half_lane + 20.0
	return beside * (1.0 - smoothstep(from, from + ROAD_EASE_M, absf(z)))


## Grade the road: the land's own height along it, smoothed over a couple of hundred metres, so it
## climbs a hill rather than cutting through one.
func _grade_road() -> void:
	var count := int(LAND_REACH * 2.0 / _ROAD_STEP) + 1
	var raw := PackedFloat32Array()
	raw.resize(count)
	for i in count:
		var z := -LAND_REACH + float(i) * _ROAD_STEP
		raw[i] = 0.0 if absf(z) <= field_half.y else _base_height(road_x(z), z)
	_road_grade.resize(count)
	var window := 6
	for i in count:
		var sum := 0.0
		var n := 0
		for j in range(maxi(0, i - window), mini(count, i + window + 1)):
			sum += raw[j]
			n += 1
		_road_grade[i] = sum / float(n)


func _road_height(z: float) -> float:
	if _road_grade.is_empty():
		return 0.0
	var f := clampf((z + LAND_REACH) / _ROAD_STEP, 0.0, float(_road_grade.size() - 1))
	var i := mini(int(f), _road_grade.size() - 2)
	# Eased up from the field's edge, where the land is held at nought: the average there already
	# leans on the hills ahead, and would otherwise step the road up off the field.
	return lerpf(_road_grade[i], _road_grade[i + 1], f - float(i)) \
		* smoothstep(field_half.y, field_half.y + 160.0, absf(z))


func _lay_road() -> void:
	var z := -LAND_REACH
	while z <= LAND_REACH:
		var x := road_x(z)
		road.append(Vector3(x, height_at(x, z), z))
		var away := absf(z)
		z += 10.0 if away < 1500.0 else (50.0 if away < 4000.0 else 200.0)


## Whether [param spot] keeps [param clear] metres off the road. Always, with no road.
func _off_road(spot: Vector2, clear: float) -> bool:
	if not with_road:
		return true
	return absf(spot.x - road_x(spot.y)) > ROAD_HALF_WIDTH + clear


# --- Placing and hashing ---------------------------------------------------------

func _put(part: StringName, at: Vector2, yaw: float, size: float, group: StringName,
		sink: float) -> Placement:
	var p := Placement.new()
	p.part = part
	p.group = group
	p.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size),
		Vector3(at.x, height_at(at.x, at.y) - sink, at.y))
	placements.append(p)
	return p


func _weighted(weights: Dictionary, fallback: StringName) -> StringName:
	var total := 0.0
	var keys: Array = weights.keys()
	keys.sort()
	for key: Variant in keys:
		total += maxf(0.0, float(weights[key]))
	if total <= 0.0:
		return fallback
	var roll := _rng.randf() * total
	for key: Variant in keys:
		roll -= maxf(0.0, float(weights[key]))
		if roll < 0.0:
			return StringName(str(key))
	return StringName(str(keys[keys.size() - 1]))


## A stable integer hash of a cell and a seed - the same on every peer and every run, unlike
## anything that depends on a dictionary's order or an address.
static func _hash2(x: int, z: int, s: int) -> int:
	var h := (x * 374761393 + z * 668265263 + s * 982451653) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return (h ^ (h >> 16)) & 0x7FFFFFFF


## How many placements belong to [param group].
func count_of(group: StringName) -> int:
	var n := 0
	for p: Placement in placements:
		if p.group == group:
			n += 1
	return n


## A hash over everything this plan placed: the pick, the rolled numbers, every placement to the
## centimetre and every pad. Two peers that agree on this are drawing the same world.
func digest() -> String:
	var parts := PackedStringArray()
	parts.append(JSON.stringify(pick.to_dict(), "", true))
	parts.append("amp=%.3f road=%s" % [amplitude, with_road])
	for pad: Pad in pads:
		parts.append("pad %.2f,%.2f r%.1f l%.2f v%.2f" % [pad.centre.x, pad.centre.y, pad.radius,
			pad.lift, pad.level])
	for p: Placement in placements:
		var o := p.transform.origin
		var b := p.transform.basis
		parts.append("%s %s %.2f,%.2f,%.2f %.3f,%.3f,%.3f" % [p.part, p.group, o.x, o.y, o.z,
			b.x.x, b.x.z, b.get_scale().x])
	for point in road:
		parts.append("r %.2f,%.2f,%.2f" % [point.x, point.y, point.z])
	return "\n".join(parts).md5_text()
