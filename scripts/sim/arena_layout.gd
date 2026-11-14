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

## How near the next pass's start line counts as being on it, in metres. The
## pass ends once both riders are there (see [method RoundFlow.turn_due]), and
## this keeps the last few centimetres from deciding when.
@export var line_tolerance := 1.0

## How close a rider's centre line may get to the tilt.
@export var rider_clearance := 0.9

## Where a rider sits, measured from the tilt, at the start of a pass.
@export var start_lateral := 2.0

## Separation at the start of each pass. Pass 6 and beyond repeat the last
## value, which is what guarantees a round resolves. Used from M3; kept here now
## so M1 can start riders at the pass-1 distance.
@export var pass_separations: PackedFloat32Array = PackedFloat32Array([500.0, 380.0, 280.0, 200.0, 140.0])

## How far the flat, solid field reaches past each rail and past each end of the lane, in metres
## (M17, decided at Start M17: about 100 m).
##
## [b]Solid, and one size in every world.[/b] [StaticWorld]'s ground box is this big, so a stray
## round anywhere near the lists stops on it and kicks up dust; past it the land is scenery
## ([Vista]) and a round flies on. The world rolled for a match never moves it, which is what
## keeps the simulation from ever reading a cosmetic roll. Until M17 it was 20 m of drawn turf,
## and a round that missed low past it simply left the world.
@export var ground_margin := 100.0


## Separation for a pass index, clamping at the last entry. Pass 0 is the first.
func separation_for_pass(pass_index: int) -> float:
	if pass_separations.is_empty():
		return lane_length
	return pass_separations[clampi(pass_index, 0, pass_separations.size() - 1)]


## How much of the arena the tilt runs down on a given pass, in metres, centred
## on the crossing.
##
## [b]The barrier is exactly as long as the pass.[/b] Riders begin a pass level
## with its two ends and close alongside it the whole way, so the lists define
## the pass rather than decorating its middle - and they visibly close in as the
## ladder descends, from 500 m down to 140 m.
##
## It is shorter than the lane, which is also what makes the turnaround possible:
## riders swap sides at every turn (see [method RailsPath.side_for]), so they
## have to get past the end of the barrier, and the pass does not end until they
## have. During the turnaround itself the barrier is
## withdrawn altogether and re-laid at the next pass's length - see
## [method RoundFlow.barrier_length_at], which is the only thing that should be
## asked what the barrier is right now.
func barrier_length_for_pass(pass_index: int) -> float:
	return separation_for_pass(pass_index)


## Half of it: where the barrier ends, as a distance from the crossing.
func barrier_reach_for_pass(pass_index: int) -> float:
	return barrier_length_for_pass(pass_index) * 0.5
