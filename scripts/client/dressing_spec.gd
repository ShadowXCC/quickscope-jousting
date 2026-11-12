extends RefCounted
class_name DressingSpec
## Where every piece of the tournament ground belongs, and what colour it is
## (M13).
##
## [b]The counterpart to [FigureSpec], and it is a different kind of
## document.[/b] A figure is answerable to [Hitboxes]: a rider's helm is at
## [constant Hitboxes.HEAD_CENTRE] because that is the volume a headshot is
## resolved against, and [code]tools/pageant_report.gd[/code] fails a build where
## it is not. Nothing here stops a bullet. What stops one is [StaticWorld]'s box
## list, and the dressing is a coat over it - so the ground's art is answerable
## to something else instead: [b]the placement numbers [ArenaDressing] already
## uses[/b].
##
## That is what [constant EXTENTS] is. The dressing lays fence panels end to end
## a metre apart, stacks tower courses every 1.6 m and flies a pennant off a
## 2.2 m post, and every one of those numbers was written against a downloaded
## model of a particular size. A generated prop that is not that size does not
## fail a fit report - it leaves a gap between every fence panel down 700 m of
## rail, or floats a tower roof a metre over its own parapet. So each prop
## declares the box it must fit in, [code]tools/gen_art.gd[/code] measures what it
## built against that box, and a prop that outgrows its placement cannot be
## committed.
##
## [b]And the scale factors are gone, which is the same proof M12 printed.[/b]
## M11's dressing scaled somebody else's export into place -
## [code]0.9 / 1.45[/code] for a fence panel, [code]tilt_height / 1.31[/code] for
## a lists panel, [code]1.6[/code] for a tower course, [code]2.6[/code] for a
## tree. Every one of those was arithmetic about a file this repository did not
## write. The props below are authored in the arena's own metres, so the dressing
## instances them at 1.0 and the only scales left in [ArenaDressing] are the ones
## that mean something: the layout's own [member ArenaLayout.tilt_height] and the
## random size jitter that keeps a seeded wood from looking stamped.

## --- The props ---
##
## One mesh per repeated thing, because every repeated thing is a [MultiMesh]
## (see [ArenaDressing]). There is no hinge anywhere in the dressing - nothing
## on the ground moves - so unlike [FigureSpec] the split here is driven by
## placement rather than by motion.
const TREE_LARGE := &"tree_large"
const TREE_SMALL := &"tree_small"
const ROCK_LARGE := &"rock_large"
const ROCK_SMALL := &"rock_small"
## One metre of the wooden fence that tops the outer rails.
const FENCE := &"fence"
## One panel of the lists, authored as a unit cube so the layout's own
## [member ArenaLayout.tilt_height] and [member ArenaLayout.tilt_thickness] are
## what size it. See [method ArenaDressing._barrier].
const LISTS := &"lists"
## A tower course, a parapet course, and the roof over them.
const TOWER_BASE := &"tower_base"
const TOWER_MID := &"tower_mid"
const TOWER_ROOF := &"tower_roof"
## The range pennant flown off [ArenaBuilder]'s posts, every hundred metres.
const PENNANT := &"pennant"
## The rider's own heraldic banner, which is the one prop here that is not on
## the ground. See [method MountView._raise_cloth].
const BANNER := &"banner"
## A pavilion behind each start line (M13).
const PAVILION := &"pavilion"

const DRESSING_PARTS: Array[StringName] = [
	TREE_LARGE, TREE_SMALL, ROCK_LARGE, ROCK_SMALL, FENCE, LISTS,
	TOWER_BASE, TOWER_MID, TOWER_ROOF, PENNANT, BANNER, PAVILION,
]

## --- The sizes the placement numbers expect ---
##
## The box each prop must fit inside, in metres. Measured by
## [code]tools/gen_art.gd[/code] as it builds: a prop over the box fails the
## generator, and a prop under 80% of it on any axis fails too, because a tree
## that quietly shrank to a shrub is the same bug seen from the other side.
##
## [b]These are not suggestions, they are the arena's own spacing.[/b]
## [constant FENCE] is one metre long because the rail loop steps a metre;
## [constant TOWER_BASE] is 1.6 m tall because the stack steps 1.6 m;
## [constant LISTS] is a unit cube because the barrier scales it by the layout.
## Change one here and the matching number in [ArenaDressing] has to move with
## it - which is exactly the relationship [Hitboxes] has with the figures.
const EXTENTS := {
	TREE_LARGE: Vector3(3.20, 6.40, 3.20),
	TREE_SMALL: Vector3(2.20, 4.00, 2.20),
	ROCK_LARGE: Vector3(1.90, 1.15, 1.80),
	ROCK_SMALL: Vector3(1.05, 0.55, 1.00),
	FENCE: Vector3(0.16, 0.90, 1.00),
	LISTS: Vector3(1.00, 1.00, 1.00),
	TOWER_BASE: Vector3(1.60, 1.60, 1.60),
	TOWER_MID: Vector3(1.70, 1.60, 1.70),
	TOWER_ROOF: Vector3(1.95, 1.35, 1.95),
	PENNANT: Vector3(1.15, 0.48, 0.16),
	BANNER: Vector3(0.74, 2.60, 0.74),
	PAVILION: Vector3(3.40, 3.15, 3.40),
}

## How much over its box a prop may measure, in metres. A centimetre, because
## these are authored numbers rather than fitted ones: a prop that misses its
## own box by more than that missed it on purpose.
const EXTENT_SLACK := 0.01
## How little of its box a prop may fill on any axis.
const EXTENT_FILL := 0.80

## The props that stand on the turf, whose base must therefore be at y = 0.
##
## Everything else is placed at a height by [ArenaDressing]: a parapet course
## sits on three courses of wall, a roof on the parapet, a pennant on a post and
## a banner on a rider's pole.
const GROUNDED: Array[StringName] = [
	TREE_LARGE, TREE_SMALL, ROCK_LARGE, ROCK_SMALL, FENCE, LISTS,
	TOWER_BASE, PAVILION,
]

## --- The numbers the props are built from ---
##
## Named rather than written into the geometry, so the geometry and
## [constant EXTENTS] cannot disagree by a typo: a canopy is built to
## [constant TREE_LARGE_SPREAD] and its box is the same number doubled.
const TREE_LARGE_HEIGHT := 6.40
const TREE_LARGE_SPREAD := 1.60
const TREE_SMALL_HEIGHT := 4.00
const TREE_SMALL_SPREAD := 1.10
## How tall the fence that tops the outer rails is. The rail box under it is
## 0.9 m (see [StaticWorld]), and the fence is the rail: a panel taller than the
## thing it dresses is a fence a rider can see over the top of from the saddle.
const FENCE_HEIGHT := 0.90
const FENCE_LENGTH := 1.00
## A tower course, which is also the step the stack is built on.
const TOWER_COURSE := 1.60
## How far a pennant flies off its post, and how deep the cloth is.
const PENNANT_REACH := 1.15
const PENNANT_DROP := 0.48
## The rider's banner: 2.6 m of cloth, which is the number docs/DESIGN.md asks
## be readable at 500 m unscoped, and the width of the greybox plate it replaces.
const BANNER_DROP := 2.60
const BANNER_WIDTH := 0.72
## Where the cloth's bottom edge sits, in mount-local metres.
##
## [b]Inherited from M11 unchanged, pole included.[/b] The greybox plate in
## mount.tscn hangs from a 3.6 m pole at z = 0.62, the cloth was fitted to it by
## screenshot, and [code]--greybox[/code] still A/Bs against that plate - so the
## generated banner hangs from exactly where the downloaded one did. A banner is
## the one silhouette docs/DESIGN.md names by range, and moving it would make the
## A/B a comparison of two different arenas.
const BANNER_FOOT := Vector3(0.0, 1.85, 0.62)
## The pavilion: a hexagonal canvas over a ring of poles.
const PAVILION_SPAN := 1.70
const PAVILION_EAVES := 1.40
const PAVILION_PEAK := 3.15

## --- Colour ---
##
## [b]Desaturated, and held to it by a test.[/b] docs/DESIGN.md's M13 done-when
## is that "the scenery is desaturated enough that lane colour is the only
## saturated thing on screen", which is a claim about every colour in the build
## at once and therefore not a thing a comment can keep true.
## [code]tests/client/dressing_palette_test.gd[/code] reads the table below,
## [constant ArenaBuilder.COLOURS] and the sky, and holds all of them under
## [constant SCENERY_CEILING] while requiring both lane colours to clear
## [constant LANE_FLOOR].
##
## The reason is the same one the camo palettes are held to a luminance spread
## for: the whole read of this game is a silhouette at 400-500 m, and lane colour
## is how a rider is told from the ground it is riding over. Anything else on
## screen with that much colour in it is competing for the one signal the art
## direction exists to protect.
const TRUNK := Color(0.27, 0.23, 0.19)
const CANOPY := Color(0.27, 0.33, 0.24)
const CANOPY_LIGHT := Color(0.31, 0.35, 0.26)
const STONE := Color(0.55, 0.53, 0.49)
const STONE_DARK := Color(0.44, 0.42, 0.39)
const ROOF := Color(0.34, 0.29, 0.26)
const TIMBER := Color(0.42, 0.36, 0.30)
const TIMBER_DARK := Color(0.32, 0.27, 0.23)
const ROCK := Color(0.46, 0.46, 0.44)
const ROCK_DARK := Color(0.40, 0.40, 0.39)
const CANVAS := Color(0.70, 0.68, 0.62)
const CANVAS_SHADE := Color(0.55, 0.53, 0.48)

## How much colour anything on the tournament ground may carry, as HSV
## saturation.
const SCENERY_CEILING := 0.35
## The sky and the fog get a little more, because they are not on the ground and
## a grey sky is a different game. Still well under the lanes.
const SKY_CEILING := 0.45
## What a lane colour must carry, so the gap to the scenery is a stated margin
## rather than an accident of two tables.
const LANE_FLOOR := 0.60

## What each prop's two surfaces are painted: [code][body, accent][/code].
##
## [b]Applied to the mesh's surfaces rather than to the instance, and that is
## forced by the [MultiMesh].[/b] [FigureSpec.dress_fixed] puts a figure's fixed
## colour on a [MeshInstance3D] with
## [method GeometryInstance3D.set_surface_override_material], which a
## [MultiMeshInstance3D] has no equivalent of - it has one
## [member GeometryInstance3D.material_override] for the whole batch. So the
## colours go onto the shared [Mesh] when it is loaded (see
## [method ArtLibrary.prop]), once, for every instance of it in the arena.
##
## A prop with one surface takes the body colour and nothing else. The pennant
## and the banner have one surface and are not in this table at all: they are
## coloured per lane by the view that hangs them.
const PALETTE := {
	TREE_LARGE: [TRUNK, CANOPY],
	TREE_SMALL: [TRUNK, CANOPY_LIGHT],
	ROCK_LARGE: [ROCK, ROCK_DARK],
	ROCK_SMALL: [ROCK, ROCK_DARK],
	FENCE: [TIMBER, TIMBER_DARK],
	LISTS: [STONE, STONE_DARK],
	TOWER_BASE: [STONE, STONE_DARK],
	TOWER_MID: [STONE, STONE_DARK],
	TOWER_ROOF: [ROOF, TIMBER_DARK],
	# Canvas over timber: the poles are the accent, because a pole the colour of
	# shaded canvas is a pole nobody can see holding the tent up.
	PAVILION: [CANVAS, TIMBER_DARK],
}

## --- The pavilions (M13) ---
##
## [b]New placement numbers, and the only ones in M13 that are.[/b] Everything
## else in the dressing is instanced where [ArenaDressing] already put it. A
## pavilion is behind a start line, outside the rail and short of the tower, so
## that the end of a 700 m lane reads as somewhere a tournament is being held
## rather than as where the ground stops.
##
## [b]Off the lane and out of the shot.[/b] A rider's whole world is the corridor
## between the rails, and the longest pass starts 250 m from the crossing with
## the opponent dead ahead - so anything new on screen has to be beside that
## corridor and behind the start line, never in it. These stand at
## [code]lane_width + PAVILION_OUT[/code], which is past the rail and inside the
## tower ring, and at [code]PAVILION_BACK[/code] metres behind each end line.
const PAVILION_OUT := 7.5
const PAVILION_BACK := 9.0
## How far a tree or a rock keeps away from a pavilion's centre, in metres.
##
## [b]Because the wood is seeded and the tents are not.[/b] The scenery is placed
## from [constant ArenaDressing.SEED] anywhere between the rail and the edge of
## the drawn ground, which is exactly where the pavilions now stand - so without
## this a large tree grows through a tent roof, in the same place on every peer,
## for ever. Rejecting a placement keeps the arena identical everywhere, because
## the rejection is a function of the same seed.
const PAVILION_CLEAR := 3.6


## Where the pavilions stand, in arena metres, for a lane [param half] long and
## [param width] wide.
##
## Four of them: one each side of each end line. Returned rather than held as a
## constant because both numbers come from the layout, and a tent placed from a
## literal would stay put when the arena was lengthened.
static func pavilions(half: float, width: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for x in [-(width + PAVILION_OUT), width + PAVILION_OUT]:
		for z in [-(half - PAVILION_BACK), half - PAVILION_BACK]:
			out.append(Vector3(x, 0.0, z))
	return out


## Whether [param where] is clear of every pavilion. See
## [constant PAVILION_CLEAR].
static func clear_of_pavilions(where: Vector3, half: float, width: float) -> bool:
	for tent in pavilions(half, width):
		if Vector2(where.x - tent.x, where.z - tent.z).length() < PAVILION_CLEAR:
			return false
	return true


## The body and accent colours for [param part], or the body twice when it has
## only one.
static func palette_of(part: StringName) -> Array:
	return PALETTE.get(part, [CANVAS, CANVAS_SHADE]) as Array


## Every colour the tournament ground is drawn in, as [code]name -> Color[/code].
##
## For [code]tests/client/dressing_palette_test.gd[/code], which has to be able
## to enumerate them: a ceiling that each new colour has to be remembered to be
## added to is a ceiling that holds until the next prop.
static func scenery_colours() -> Dictionary:
	var out := {}
	for part: StringName in PALETTE:
		var pair := PALETTE[part] as Array
		out["%s.body" % part] = pair[0] as Color
		out["%s.accent" % part] = pair[1] as Color
	return out
