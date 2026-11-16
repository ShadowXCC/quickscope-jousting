extends Resource
class_name LandscapeParams
## A landscape, as numbers (M17): its palette, how wooded it is, how its hills and mountains
## stand, which landmarks suit it, and what it looks like under snow.
##
## [b]Numbers rather than a scene, because the endless mode has to blend them[/b] (docs/DESIGN.md,
## "The endless-mode seam"). A road that drifts from Countryside into Valley is
## [method blend] at a fraction that moves - which only works if a landscape is a thing that can
## be averaged. Four presets live in [code]resources/world/[/code], one per
## [constant WorldPick.LANDSCAPES] key.
##
## [b]Every colour here is held to the scenery's ceiling by a test[/b]
## ([code]tests/client/dressing_palette_test.gd[/code], [constant DressingSpec.SCENERY_CEILING]),
## because the whole read of this game is a lane colour against a desaturated world, and the world
## just got a great deal bigger.

const DIR := "res://resources/world"

## The Long Road's autumn and spring (M21, decided at Start M21: "mixed woods"), as what the
## summer colours lean toward: stubble and dry grass, then fresh green. Derived from each land's own
## palette rather than authored four times over, so a land keeps its character in every season, and
## held to the scenery's ceiling by the same test as the rest.
const AUTUMN_TURF := Color(0.43, 0.39, 0.29)
const AUTUMN_LEAN := 0.5
const AUTUMN_STUBBLE := Color(0.50, 0.45, 0.34)
const AUTUMN_PLOUGHED := Color(0.34, 0.29, 0.24)
const SPRING_TURF := Color(0.31, 0.39, 0.26)
const SPRING_LEAN := 0.45
const SPRING_SHOOTS := Color(0.36, 0.42, 0.29)
const SEASONS: Array[StringName] = [&"summer", &"autumn", &"winter", &"spring"]

@export var key: StringName = &"countryside"

@export_group("Palette")
## The flat field and the ground near it.
@export var turf := Color(0.31, 0.35, 0.24)
## The hills further out, which the haze lifts toward the sky anyway.
@export var turf_far := Color(0.34, 0.37, 0.28)
## Steep faces: a cut bank or a scarp, where grass gives way.
@export var earth := Color(0.36, 0.32, 0.26)
## Farmland: one of these per field of the patchwork, empty for none.
@export var field_tints := PackedColorArray()
## The mountains' rock and their snow caps.
@export var rock := Color(0.44, 0.44, 0.45)
@export var snow := Color(0.90, 0.91, 0.93)

@export_group("Winter")
## What the same ground is under snow (M18): the field, the hills, the steep faces.
@export var winter_turf := Color(0.86, 0.87, 0.89)
@export var winter_far := Color(0.82, 0.84, 0.87)
@export var winter_earth := Color(0.55, 0.53, 0.52)

@export_group("Wood")
## Trees in the near wood beside the rails, as a multiple of the tournament ground's own (M13).
@export var wood_density := 1.0
## Rocks in the near wood, likewise.
@export var rock_density := 1.0
## Of the trees, how many are pines.
@export var pine_share := 0.0
## Trees a hectare scattered over the land beyond the field.
@export var scatter_density := 0.6
## A treeline walling the field (the Forest), and how deep it is in metres.
@export var treeline := false
@export var treeline_depth := 70.0
## Hedgerows across the land beyond the field (the Countryside).
@export var hedgerows := false

@export_group("Land")
## A multiple on the hill height the world rolls (decided at Start M17: 15-80 m, per match).
@export var hill_scale := 1.0
## How much of the horizon carries mountains, from 0 to 1, and in how many ranges.
@export var mountain_cover := 1.0
@export var mountain_ranges := Vector2i(1, 1)
## Peaks, all round, before the cover thins them.
@export var mountain_count := 16
## A multiple on a mountain's size: the Moor's are low and far.
@export var mountain_scale := 1.0

@export_group("Landmarks")
## Which landmarks suit this land, as weights: castle, village, farm, windmill, watchtower,
## forest. One is rolled as the hero in view of the lists; two to four more stand far off.
@export var landmark_weights := {}
## Which of those may be the hero - the one landmark in view of the lists - as weights. Separate
## because a farm or a forest a mile off is scenery, while the hero has to read from the saddle
## (decided at Start M17: "like a castle on a hill").
@export var hero_weights := {}


## The preset for [param landscape_key], or the countryside for a key with none.
static func preset(landscape_key: StringName) -> LandscapeParams:
	var path := "%s/%s.tres" % [DIR, landscape_key]
	if ResourceLoader.exists(path):
		var found := load(path) as LandscapeParams
		if found != null:
			return found
	push_warning("[world] no landscape preset at %s" % path)
	return LandscapeParams.new()


## Every colour this landscape draws, as [code]name -> Color[/code], for the palette test: its
## summer, its winter, and from M21 its autumn and spring.
func colours() -> Dictionary:
	var out := {
		"turf": turf, "turf_far": turf_far, "earth": earth, "rock": rock, "snow": snow,
		"winter_turf": winter_turf, "winter_far": winter_far, "winter_earth": winter_earth,
	}
	for i in field_tints.size():
		out["field_%d" % i] = field_tints[i]
	for season: StringName in [&"autumn", &"spring"]:
		var seasoned_copy := seasoned(season)
		out["%s_turf" % season] = seasoned_copy.turf
		out["%s_far" % season] = seasoned_copy.turf_far
		out["%s_earth" % season] = seasoned_copy.earth
		for i in seasoned_copy.field_tints.size():
			out["%s_field_%d" % [season, i]] = seasoned_copy.field_tints[i]
	return out


## This landscape in [param season] (M21): autumn's dry grass and stubble, spring's fresh green.
## Summer, winter (whose white is laid over by the snow, M18) and an unknown season are the land as
## it is. A copy; the preset is never changed.
func seasoned(season: StringName) -> LandscapeParams:
	if season != &"autumn" and season != &"spring":
		return self
	var out := blend(self, self, 0.0)
	out.field_tints = PackedColorArray()
	if season == &"autumn":
		out.turf = turf.lerp(AUTUMN_TURF, AUTUMN_LEAN)
		out.turf_far = turf_far.lerp(AUTUMN_TURF, AUTUMN_LEAN * 0.8)
		out.earth = earth.lerp(AUTUMN_PLOUGHED, 0.3)
		# Harvested: most fields stubble, the odd one ploughed.
		for i in field_tints.size():
			out.field_tints.append(field_tints[i].lerp(
				AUTUMN_PLOUGHED if i % 3 == 1 else AUTUMN_STUBBLE, 0.65))
	else:
		out.turf = turf.lerp(SPRING_TURF, SPRING_LEAN)
		out.turf_far = turf_far.lerp(SPRING_TURF, SPRING_LEAN * 0.8)
		out.earth = earth
		# Sown: young shoots, and the odd field still bare.
		for i in field_tints.size():
			out.field_tints.append(field_tints[i].lerp(
				AUTUMN_PLOUGHED if i % 3 == 1 else SPRING_SHOOTS, 0.55))
	return out


## The landscape [param pick] is built in: its preset, or from M21 a blend of two lands in a season.
## Every pick without them (every match but the Long Road's) is its preset exactly.
static func for_pick(pick: WorldPick) -> LandscapeParams:
	var base := preset(pick.landscape)
	if pick.land_b != &"" and pick.land_b != pick.landscape:
		base = blend(base, preset(pick.land_b), pick.blend)
	return base.seasoned(pick.season)


## The landscape [param t] of the way from [param a] to [param b] (the endless seam).
##
## Colours and amounts are averaged; what cannot be averaged - a treeline, hedgerows, which key
## it is - follows whichever side of half way the blend is. Landmark weights are averaged key by
## key, so a landmark only one of them has fades out rather than vanishing at the midpoint.
static func blend(a: LandscapeParams, b: LandscapeParams, t: float) -> LandscapeParams:
	t = clampf(t, 0.0, 1.0)
	var near := a if t < 0.5 else b
	var out := LandscapeParams.new()
	out.key = near.key
	out.turf = a.turf.lerp(b.turf, t)
	out.turf_far = a.turf_far.lerp(b.turf_far, t)
	out.earth = a.earth.lerp(b.earth, t)
	out.rock = a.rock.lerp(b.rock, t)
	out.snow = a.snow.lerp(b.snow, t)
	out.winter_turf = a.winter_turf.lerp(b.winter_turf, t)
	out.winter_far = a.winter_far.lerp(b.winter_far, t)
	out.winter_earth = a.winter_earth.lerp(b.winter_earth, t)
	out.field_tints = near.field_tints.duplicate()
	out.wood_density = lerpf(a.wood_density, b.wood_density, t)
	out.rock_density = lerpf(a.rock_density, b.rock_density, t)
	out.pine_share = lerpf(a.pine_share, b.pine_share, t)
	out.scatter_density = lerpf(a.scatter_density, b.scatter_density, t)
	out.treeline = near.treeline
	out.treeline_depth = lerpf(a.treeline_depth, b.treeline_depth, t)
	out.hedgerows = near.hedgerows
	out.hill_scale = lerpf(a.hill_scale, b.hill_scale, t)
	out.mountain_cover = lerpf(a.mountain_cover, b.mountain_cover, t)
	out.mountain_ranges = near.mountain_ranges
	out.mountain_count = roundi(lerpf(a.mountain_count, b.mountain_count, t))
	out.mountain_scale = lerpf(a.mountain_scale, b.mountain_scale, t)
	var weights := {}
	for kind: Variant in a.landmark_weights:
		weights[kind] = 0.0
	for kind: Variant in b.landmark_weights:
		weights[kind] = 0.0
	for kind: Variant in weights:
		weights[kind] = lerpf(float(a.landmark_weights.get(kind, 0.0)),
			float(b.landmark_weights.get(kind, 0.0)), t)
	out.landmark_weights = weights
	var heroes := {}
	for kind: Variant in a.hero_weights:
		heroes[kind] = 0.0
	for kind: Variant in b.hero_weights:
		heroes[kind] = 0.0
	for kind: Variant in heroes:
		heroes[kind] = lerpf(float(a.hero_weights.get(kind, 0.0)), float(b.hero_weights.get(kind, 0.0)), t)
	out.hero_weights = heroes
	return out
