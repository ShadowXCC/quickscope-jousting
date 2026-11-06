extends Resource
class_name ArenaLayout
## The arena, as data. docs/DESIGN.md calls for one arena with a data-driven
## lane length, tilt height, gaps and obstacles, so the geometry is built from
## this rather than authored into a scene.
##
## Geometry convention, fixed here and relied on by [RailsPath]:
## the tilt barrier runs along the Z axis at x = 0. Lane A occupies x < 0 and
## rides toward +Z; lane B occupies x > 0 and rides toward -Z. That puts the
## tilt on each rider's left, so they pass left shoulder to left shoulder.

## Rideable rail per lane, in metres. Has to exceed the longest pass separation
## (500 m) by enough that riders have run-up before the crossing and lane left
## after it.
@export var lane_length := 700.0

## Rideable width on each side of the tilt, in metres.
@export var lane_width := 12.0

## The tilt barrier: real low cover, blocks low shots during the crossing.
@export var tilt_height := 1.2
@export var tilt_thickness := 0.4

## How close a rider's centre line may get to the tilt.
@export var rider_clearance := 0.9

## Where a rider sits, measured from the tilt, at the start of a pass.
@export var start_lateral := 2.0

## Separation at the start of each pass. Pass 6 and beyond repeat the last
## value, which is what guarantees a round resolves. Used from M3; kept here now
## so M1 can start riders at the pass-1 distance.
@export var pass_separations: PackedFloat32Array = PackedFloat32Array([500.0, 380.0, 280.0, 200.0, 140.0])

## Ground drawn beyond the lanes, in metres. Cosmetic.
@export var ground_margin := 20.0


## Separation for a pass index, clamping at the last entry. Pass 0 is the first.
func separation_for_pass(pass_index: int) -> float:
	if pass_separations.is_empty():
		return lane_length
	return pass_separations[clampi(pass_index, 0, pass_separations.size() - 1)]
