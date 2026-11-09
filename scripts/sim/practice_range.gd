extends RefCounted
class_name PracticeRange
## Standing dummies at the ladder's ranges: the zeroing half of practice.
##
## [b]Why this exists next to a bot that can also be a dummy.[/b] A chair filled
## by [constant BotDifficulty.Kind.DUMMY] is a rider on a horse, and
## [member RiderTuning.min_speed] is 8 m/s - so the slowest a chair can be is a
## canter closing on you. That is the right target for learning the damage zones
## and the wrong one for learning what 380 m looks like through a scope, which
## needs something that does not move at all and whose range you already know.
## So M7 has both, and they answer different questions.
##
## [b]One dummy per entry on the pass ladder, on each outer edge.[/b]
## docs/DESIGN.md's passes open at 500, 380, 280, 200 and 140 m, and those five
## numbers are the whole vocabulary of the game's ranging: every shot anybody
## takes is near one of them. A dummy stands at each, measured from the mark a
## rider holds at the start of a round - so scoping the 280 m dummy from the
## start line is exactly the shot the third pass opens with.
##
## [b]They stand outside the rails, and that is deliberate.[/b] Beyond the outer
## rail they are clear of every line anybody rides and of every shot anybody
## takes at an enemy, so switching the range on cannot change the outcome of a
## duel. The rail is 0.9 m tall and a body starts at 1.72 m, so the shootable
## part of a dummy stands clear above it.
##
## [b]Nothing here moves, so nothing here is rewound.[/b] That is what makes it
## safe to consult from both halves of the shot path: the shooter's prediction
## and the host's resolution test the same volumes at the same places, so the
## two cannot disagree about a dummy however late a packet was. Derived from
## [ArenaLayout] alone, which every peer already shares.
##
## [b]And a dummy takes no damage.[/b] Its hits come back with no lane, so
## [method MatchSim._outcome_for] has nothing to apply them to - a hit on one is
## a zone and a range and a hit marker, which is all a zeroing target is for.

## How far outside the lane a dummy stands, in metres past
## [member ArenaLayout.lane_width].
const OUTSIDE_M := 2.0


## One standing target.
class Dummy extends RefCounted:
	## Which outer edge it stands on, as a side - so the row on a rider's own
	## side is the one away from the tilt, whichever pass is being ridden.
	var side := RailsPath.LANE_A
	## The separation it was placed for, which is the range it advertises: what
	## the HUD says and what a player is learning to recognise.
	var range_m := 0.0
	## Where its body hangs, already including the post it stands on.
	var pose := Transform3D()

	func describe() -> String:
		return "side %s at %.0f m" % [RailsPath.lane_name(side), range_m]


var layout: ArenaLayout
var dummies: Array[Dummy] = []


static func from_layout(arena: ArenaLayout) -> PracticeRange:
	var range_ := PracticeRange.new()
	range_.layout = arena
	range_.dummies = build(arena)
	return range_


## A row of dummies on each outer edge, one per separation on the ladder.
##
## [b]Placed by the gap a rider would read, not by a position.[/b] A dummy for
## 380 m stands 380 m down the arena from the mark its own side's rider holds at
## the start of a round, so the number it advertises is the number the spyglass
## and the scope will agree on. Working back from the gap rather than forward
## from a coordinate also means the row follows the arena: lengthen the lane and
## the dummies stay at the ranges they are named for.
static func build(arena: ArenaLayout) -> Array[Dummy]:
	var out: Array[Dummy] = []
	if arena == null:
		return out
	var rails := RailsPath.with_layout(arena)
	var lateral := arena.lane_width + OUTSIDE_M

	for side: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		# The mark this side's rider holds for the longest pass, which is where
		# a round starts and so where the ranges are measured from.
		var from := rails.position_at(side, rails.start_distance(_longest(arena)), arena.start_lateral)
		for separation: float in arena.pass_separations:
			if separation <= 0.0:
				continue
			var dummy := Dummy.new()
			dummy.side = side
			dummy.range_m = separation
			# Down the arena in the direction this side rides, and out past the
			# rail on the side away from the tilt.
			var z := from.z + RailsPath.side_z_dir(side) * separation
			var x := RailsPath.side_x_sign(side) * lateral
			# Facing back up the lane, so a dummy presents the silhouette a
			# rider coming the other way does - which is the silhouette the
			# hitboxes were written for.
			dummy.pose = Transform3D(
				Basis.from_euler(Vector3(0.0, rails.heading_yaw(side) + PI, 0.0)),
				Vector3(x, 0.0, z))
			out.append(dummy)
	return out


static func _longest(arena: ArenaLayout) -> float:
	var longest := 0.0
	for separation: float in arena.pass_separations:
		longest = maxf(longest, separation)
	return longest


## Keep the nearest hit on a dummy in [param best].
##
## Tested through [method Hitboxes.consider_seat], so a dummy is shaped exactly
## like a rider rather than like a second description of one - which is what
## makes "head at 280 m" on the range mean the same thing it means in a duel.
## Ascending order with a nearer hit winning, like every other target, so two
## peers walking this list arrive at the same answer.
func consider(best: Hitboxes.Hit, origin: Vector3, dir: Vector3) -> void:
	for i in dummies.size():
		Hitboxes.consider_seat(best, origin, dir, dummies[i].pose, -1, -1, Vector3.ZERO, i)


## The dummy a hit landed on, or null.
func at(index: int) -> Dummy:
	return dummies[index] if index >= 0 and index < dummies.size() else null


## What a hit on [param index] should be called, for a report or a HUD line.
func name_of(index: int) -> String:
	var dummy := at(index)
	return "dummy %s" % dummy.describe() if dummy != null else "dummy"


func count() -> int:
	return dummies.size()
