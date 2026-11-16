extends RefCounted
class_name CrowdSpec
## The crowd's numbers (M20, docs/DESIGN.md "The crowd"): where the stands go, how full they are,
## what the people in them wear, and what they react to. Numbers, as [DressingSpec]'s are, so the
## generator, the arena and the palette test read the same ones.
##
## [b]Beside the pavilions, outside the near wood[/b]: the wood is seeded anywhere from 3 to 18 m
## past the rail down the whole lane ([constant WorldPlan.WOOD_FROM]), so a stand inside it would
## have trees growing through it in some world, and keeping trees out would move every world's
## placements. So the stands are past the wood's far edge, level with the pavilions, facing the
## lane - off the shooter's line at 500 m by nearly three degrees, and no world changed.
##
## [b]Sided, and muted[/b] (decided at Start M20): each side's people wear their lane's colour on
## their hats, greyed so the riders' own lane colour stays the most saturated thing on screen.

const STAND := &"stand"
const SPECTATOR := &"spectator"
const STAND_LENGTH := 12.0
const TIERS := 4
const TIER_DEPTH := 1.1
const TIER_RISE := 0.7
## Where a spectator's arms hang from, in their own metres: the pivot shaders/crowd.gdshader throws
## them up about. Every vertex further out than [code]z[/code] is an arm.
const SHOULDER := Vector3(0.0, 1.34, 0.17)
## How far past the wood's far edge a stand's front stands.
const PAST_WOOD := 5.0
## Spectators along a tier, a seat this far apart.
const SEAT_M := 0.74
## How full the stands are at each crowd level (none, gallery, tourney, final).
const FILL := [0.0, 0.4, 0.85, 1.0]
## How loud its voice is at each level, relative to the tourney's.
const VOICE_DB := [-80.0, -6.0, 0.0, 4.0]
## How much greyer than the lane a hat is: the lane stays the only saturated thing.
const HAT_GREY := 0.45
const HAT_DARK := 0.82
## What the people wear: undyed and earth-dyed cloth, all under the scenery's saturation ceiling.
const CLOTHES: Array[Color] = [
	Color(0.42, 0.38, 0.32), Color(0.33, 0.30, 0.27), Color(0.47, 0.44, 0.38),
	Color(0.36, 0.33, 0.25), Color(0.30, 0.32, 0.30), Color(0.40, 0.35, 0.30),
	Color(0.28, 0.27, 0.30), Color(0.45, 0.40, 0.34), Color(0.34, 0.36, 0.33),
]


## Where the stands stand, for a lane [param half] long and [param width] wide: one beside each
## pavilion, as [code][centre, side][/code] with side -1 or 1 across the lane.
static func stands(half: float, width: float) -> Array:
	var out := []
	var x := width + WorldPlan.WOOD_TO + PAST_WOOD
	for side: float in [-1.0, 1.0]:
		for end: float in [-1.0, 1.0]:
			out.append([Vector3(side * x, 0.0, end * (half - DressingSpec.PAVILION_BACK)), side])
	return out


## The seats of a stand at [param centre] on side [param side], in arena metres, front row first.
static func seats(centre: Vector3, side: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var turn := Basis.IDENTITY if side > 0.0 else Basis(Vector3.UP, PI)
	var per := int(floor((STAND_LENGTH - 0.6) / SEAT_M))
	for tier in TIERS:
		for i in per:
			var z := -STAND_LENGTH * 0.5 + 0.6 + float(i) * SEAT_M
			var local := Vector3(float(tier) * TIER_DEPTH + TIER_DEPTH * 0.55, float(tier + 1) * TIER_RISE, z)
			out.append(Transform3D(turn, centre + turn * local))
	return out


## Whether seat [param index] of stand [param stand] is taken at crowd [param level], filled to
## [param scale] of what the level holds (M21: the Long Road's crowd grows with renown). A hash, so
## every peer fills the same seats, and a smaller crowd is a subset of a bigger one.
static func filled(stand: int, index: int, level: int, scale := 1.0) -> bool:
	var fill: float = FILL[clampi(level, 0, FILL.size() - 1)] * clampf(scale, 0.0, 1.0)
	return float(_hash(stand * 1000 + index) % 1000) / 1000.0 < fill


static func clothes_for(stand: int, index: int) -> Color:
	return CLOTHES[_hash(stand * 7919 + index * 31) % CLOTHES.size()]


## A side's hat: its lane's colour, greyed and darkened.
static func hat_for(lane: int) -> Color:
	var c := MountView.colour_of(lane)
	var grey := Color(c.get_luminance(), c.get_luminance(), c.get_luminance())
	return c.lerp(grey, HAT_GREY) * Color(HAT_DARK, HAT_DARK, HAT_DARK, 1.0)


## Every colour the crowd is drawn in, for the palette test.
static func colours() -> Dictionary:
	var out := {"hat.a": hat_for(RailsPath.LANE_A), "hat.b": hat_for(RailsPath.LANE_B)}
	for i in CLOTHES.size():
		out["clothes.%d" % i] = CLOTHES[i]
	return out


static func _hash(n: int) -> int:
	var x := (n * 0x9E3779B1 + 0x7F4A7C15) & 0x7FFFFFFF
	x = ((x ^ (x >> 15)) * 0x2C1B3C6D) & 0x7FFFFFFF
	x = ((x ^ (x >> 12)) * 0x297A2D39) & 0x7FFFFFFF
	return x ^ (x >> 15)
