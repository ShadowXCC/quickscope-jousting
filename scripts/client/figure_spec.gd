extends RefCounted
class_name FigureSpec
## Where every piece of a generated figure belongs (M12).
##
## [b]One source of numbers, read by two sides that must not disagree.[/b]
## [code]tools/gen_art.gd[/code] bakes the meshes and [MountArt] / [RiderArt]
## assemble them, and those are separate processes: the generator runs once at a
## developer's keyboard and the assembly runs in every client. If the generator
## put a knee at one height and the assembly hinged it at another, the leg would
## be drawn bent away from the joint it pivots on and nothing would catch it -
## the fit report measures the figure at rest, where the two agree by accident.
## So the hinges live here and both sides read them.
##
## [b]Everything is in figure-local metres, 1:1, and that is the whole point of
## the rebuild.[/b] M11's models arrived in their own units and were scaled into
## place ([code]HORSE_SCALE = 0.3085[/code], [code]KNIGHT_SCALE = 0.3214[/code]),
## which made every number in the art pass a number about somebody else's
## export. These are authored in the same space [Hitboxes] is written in, so a
## vertex at [code]y = 2.86[/code] is on the head volume because that is what
## [constant Hitboxes.HEAD_CENTRE] says, not because a scale factor happened to
## land it there.
##
## [b]It also puts the camo back in the space it was tuned for.[/b]
## [code]camo.gdshader[/code] samples triplanar in [i]object[/i] space and
## [member CamoDefinition.pattern_scale] is tiles per unit of it. The greybox was
## authored in metres, so M8 tuned those numbers against metres; M11's horse
## carried a 6.905-unit object space, which multiplied the pattern by 3.24
## without anybody re-tuning anything. Authoring at 1:1 returns the pattern to
## the scale it was chosen at - see [method ArtLibrary.generated].

## --- The parts ---
##
## [b]A rigid part per hinge, and no more.[/b] docs/DESIGN.md's M12 decision is
## that there are no skeletons: the gait is a function of speed and the moving
## pieces are rigid parts turned about named joints. So the split is driven
## entirely by what has to move - a horse's leg bends at the knee, so the cannon
## is its own part; a horse's barrel does not bend anywhere, so it is one.
## The barrel and the tail. The head and the tail are not parts of their own:
## neither bends anywhere, so each is folded into the piece it hangs off.
const HORSE_BODY := &"body"
## The neck and the head together, hinged at the withers so the gait can nod it.
const HORSE_NECK := &"neck"
## One mesh at four hips, and one at four knees. See the note in
## [code]tools/gen_art.gd[/code] on why these two are authored in hinge-local
## space while everything else is authored in the animal's.
const HORSE_THIGH := &"thigh"
const HORSE_SHIN := &"shin"

const HORSE_PARTS: Array[StringName] = [
	HORSE_BODY, HORSE_NECK, HORSE_THIGH, HORSE_SHIN,
]

## The cuirass, the pauldrons and the neck: what twists with the aim (M29).
## Until M29 this carried the arms and the legs too, and nothing on a seated
## rider moved but its head.
const RIDER_TORSO := &"torso"
## The same, hunched, for the second's chair. See [constant CROUCH_PITCH].
const RIDER_TORSO_CROUCHED := &"torso_crouched"
## The legs in the stirrups, which do not twist (M29), upright and hunched.
const RIDER_LEGS := &"legs"
const RIDER_LEGS_CROUCHED := &"legs_crouched"
## One helm for both chairs, because it belongs on
## [constant Hitboxes.HEAD_CENTRE] in either frame.
const RIDER_HELM := &"helm"
## The arms (M29), each piece in its joint's frame along -Z and posed every
## frame from [method Hitboxes.arms_for]: the upper arm, and the forearm with its
## gauntlet. The viewmodel's hands are the same forearm.
const RIDER_UPPER_ARM := &"upper_arm"
const RIDER_FOREARM := &"forearm"
## The second's spyglass (M29), eyepiece at the origin.
const RIDER_SPYGLASS := &"spyglass"

## The Long Road's gear (M22), drawn on whoever carries it: a Great helm over the helm, a
## Breastplate over the cuirass (hunched with the second's), and a Buckler about its own centre.
const RIDER_GREAT_HELM := &"great_helm"
const RIDER_BREASTPLATE := &"breastplate"
const RIDER_BREASTPLATE_CROUCHED := &"breastplate_crouched"
const RIDER_BUCKLER := &"buckler"

const RIDER_PARTS: Array[StringName] = [
	RIDER_TORSO, RIDER_TORSO_CROUCHED, RIDER_LEGS, RIDER_LEGS_CROUCHED, RIDER_HELM,
	RIDER_UPPER_ARM, RIDER_FOREARM, RIDER_SPYGLASS,
]
const GEAR_PARTS: Array[StringName] = [RIDER_GREAT_HELM, RIDER_BREASTPLATE,
	RIDER_BREASTPLATE_CROUCHED, RIDER_BUCKLER]
## The gear's steel: a cold grey, a shade lighter than the near-black every other fixed detail is, so
## a helm's slit and a buckler's boss read as metal close up and vanish at range.
const STEEL := Color(0.30, 0.31, 0.33)
## The spyglass's bands, and its leather (M29).
const BRASS := Color(0.62, 0.48, 0.22)
const LEATHER := Color(0.22, 0.14, 0.09)

## --- The horse's joints, in mount-local metres ---
##
## [b]The hip heights are inside the barrel, not under it.[/b] A leg hinged at
## the belly line swings like a pendulum on a hook and reads as a trestle; a leg
## hinged up inside the body swings from a shoulder. The joint is covered by the
## barrel either way, so there is nothing to see at the pivot itself.
const HORSE_HIP_Y := 1.00
## Front and rear, as z. Forward is -Z (see [RailsPath]), so the shoulder is the
## negative one.
const HORSE_HIP_FORE_Z := -0.55
const HORSE_HIP_REAR_Z := 0.62
## How far the legs stand off the centre line. [b]0.16 and not wider, because of
## the one measurement that bites.[/b] Everything above
## [code]y = 0.50[/code] is held to 10 cm of a hit volume (see
## [code]tools/pageant_report.gd[/code]), and that line cuts through the legs.
## At x = 0.16 the thigh is 2.3 cm outside the body capsule where it crosses;
## at x = 0.22 it is 5.6 cm, for a stance nobody reads at 500 m.
const HORSE_HIP_X := 0.16
## The knee, as the height the thigh ends and the shin begins.
const HORSE_KNEE_Y := 0.58
## The ground the hooves stand on. Not zero: a hoof drawn exactly on the plane
## z-fights with the arena floor.
const HORSE_HOOF_Y := 0.02
## Where the neck is hinged onto the body, and the head onto the neck. Both are
## on [constant Hitboxes.HORSE_NECK_A]'s axis, which is what keeps a nodding
## head inside the volume that stops a round.
const HORSE_NECK_PIVOT := Vector3(0.0, 1.88, -0.82)
const HORSE_HEAD_PIVOT := Vector3(0.0, 1.20, -1.42)
const HORSE_TAIL_PIVOT := Vector3(0.0, 1.22, 1.26)

## --- The gait ---
##
## [b]A canter, as four phase offsets.[/b] docs/DESIGN.md: the phase advances off
## [member Mount.distance] rather than the clock, so the hooves cannot skate at
## any speed - which is the failure M11 shipped, where one baked clip was honest
## at 7.2 m/s and the game rides from 8 to 18. A canter is a three-beat gait: the
## near hind leads, the diagonal pair falls together, and the off fore lands
## last. These are turns of the cycle, in the order
## [code][fore_left, fore_right, rear_left, rear_right][/code].
const GAIT_OFFSETS := [0.0, 0.5, 0.62, 0.12]
## Metres of ground per stride. A horse at the charge covers about six.
const STRIDE_LENGTH := 6.0
## How far the legs swing, in radians, and how far the body rises on the beat.
const GAIT_SWING := 0.62
const GAIT_KNEE := 0.75
const GAIT_BOB := 0.045
## Below this speed the animal is standing about rather than cantering.
const WALK_SPEED := 2.0

## --- The rider's joints, in seat-local metres ---
##
## The hip the torso pitches about, and where the thighs hang from it.
const RIDER_HIP := Vector3(0.0, 1.72, 0.1)
const RIDER_HIP_X := 0.17
## Where the helm sits: [constant Hitboxes.HEAD_CENTRE], exactly, because that
## is the volume a headshot is resolved against and the only part of a rider the
## whole game turns on. M11 had to measure the drawn skull and feed the offset
## back into a constant; authoring at 1:1 means the number is simply the volume's
## own centre and cannot drift.
const RIDER_HELM_AT := Hitboxes.HEAD_CENTRE
## The shoulder the arm turns at, per side, taken off the arm capsules.
const RIDER_SHOULDER_X := 0.30
const RIDER_SHOULDER_Y := 2.38

## --- The crouched second (M12) ---
##
## [b]The second is drawn crouched, and only the torso may crouch.[/b]
## docs/DESIGN.md's M5 note calls the second "a spotter crouched forward over the
## withers behind a plate, not a passenger sitting up straight", and until M12
## that posture existed only in [constant Hitboxes.SEAT_OFFSETS] - the same
## upright figure, moved. Now the torso pitches.
##
## [b]But the head and the arms do not, and that is forced rather than chosen.[/b]
## A seat's volumes are one description of a body translated to two places: the
## second's head is still a sphere at [constant Hitboxes.HEAD_CENTRE] in its own
## frame, and its arms are still [constant Hitboxes.ARMS]. Pitching the whole
## figure forward 12 degrees carries the helm 24 cm off that sphere - 27 cm
## outside it once the helm's own radius is counted, against a 10 cm budget. So
## the crouch is a hunch: the shoulders come down and forward, the neck bridges
## the gap, and the head stays on the volume people shoot at.
const CROUCH_PITCH := 0.21
## The second's legs, which cannot simply be the primary's.
##
## [b]The horse does not move with the seat.[/b] A seat's own volumes translate
## by [constant Hitboxes.SEAT_OFFSETS], but the animal's capsule does not - so in
## the second's frame the horse sits 0.50 m higher and 0.70 m further back, and
## the primary's boot placement ends up 11.9 cm outside it, hanging in front of
## the horse's chest. A crouched jockey has its knees up anyway, so the targets
## come up and back until they are inside the barrel again.
const CROUCH_KNEE := Vector3(0.34, 1.45, -0.30)
const CROUCH_BOOT := Vector3(0.38, 1.25, 0.05)

## --- Colour ---
##
## [b]Flat, unlit-looking, and desaturated except where it carries meaning.[/b]
## The hide is what a camo replaces, so it is the plain hide the camo definitions
## were written against. Everything on surface 1 is dark: mane, hooves, eyes and
## the visor are the places a silhouette needs a hard edge, and a dark edge is
## the one that survives being 20 px tall.
const HIDE := Color(0.34, 0.30, 0.26)
const DARK := Color(0.09, 0.08, 0.08)
const HOOF := Color(0.13, 0.12, 0.12)

## --- The surface split ---
##
## [b]Surface 0 takes the paint and nothing above it ever does.[/b]
## docs/DESIGN.md asked for the paintable area to be marked in the model, and
## M11 found the division already drawn for it: the hide was its own surface, so
## a camo is a surface override rather than a mask channel and there is no extra
## texture read. M12 keeps that contract by construction instead of by luck -
## every generated part puts its paintable geometry in surface 0 and its fixed
## detail above it.
##
## A part with nothing fixed about it has one surface, which satisfies the rule
## trivially: there is no surface 1 to keep paint off. Inventing a scrap of
## geometry to fill one would be inventing geometry.
const PAINTED_SURFACE := 0


## What surface 1 of [param part] is painted, for the parts that have one.
##
## [b]These live in code because the meshes carry no materials.[/b]
## [code]tools/gen_art.gd[/code] bakes geometry and nothing else - a material
## embedded in a saved mesh is a sub-resource, and a sub-resource is an
## unpinnable random id, which is what made the binary unreproducible. So the
## fixed colours are applied at assembly, which is also where they belong: a
## flat colour in a constant is readable and diffable, and the same colour
## inside a committed mesh file is neither.
##
## Everything is the same near-black except the hooves, which are a shade up
## from it so a hoof reads against a cannon bone at close range.
static func fixed_colour(part: StringName) -> Color:
	if part == RIDER_BUCKLER or part == RIDER_BREASTPLATE or part == RIDER_BREASTPLATE_CROUCHED \
			or part == RIDER_UPPER_ARM or part == RIDER_FOREARM:
		return STEEL
	if part == RIDER_SPYGLASS:
		return BRASS
	return HOOF if part == HORSE_SHIN else DARK


## Put the fixed colour on [param node]'s surface 1, if it has one.
##
## A part with nothing fixed about it - a horse's thigh is all hide - has a
## single surface and there is nothing to do. See
## [constant PAINTED_SURFACE].
static func dress_fixed(node: MeshInstance3D, part: StringName) -> void:
	if node.mesh == null or node.mesh.get_surface_count() <= PAINTED_SURFACE + 1:
		return
	node.set_surface_override_material(
		PAINTED_SURFACE + 1, MountView.flat(fixed_colour(part)))


## The four legs, as [code][name, x_sign, z][/code].
##
## Returned rather than held as a constant because the two hips are different
## numbers and a typo in a literal table of four is the kind of thing that draws
## three legs forward and one back.
static func legs() -> Array:
	return [
		["FL", -1.0, HORSE_HIP_FORE_Z], ["FR", 1.0, HORSE_HIP_FORE_Z],
		["RL", -1.0, HORSE_HIP_REAR_Z], ["RR", 1.0, HORSE_HIP_REAR_Z],
	]


## Where a hip is, for leg [param index] of [method legs].
static func hip_of(index: int) -> Vector3:
	var leg: Array = legs()[index]
	return Vector3(HORSE_HIP_X * (leg[1] as float), HORSE_HIP_Y, leg[2] as float)


## How far through its stride leg [param index] is, from the ground covered.
##
## [param distance] is [member Mount.distance] - the replicated scalar the whole
## movement state is rebuilt from - so every peer draws the same leg in the same
## place without a byte being sent about it.
static func gait_phase(index: int, distance: float) -> float:
	return fposmod(distance / STRIDE_LENGTH + (GAIT_OFFSETS[index] as float), 1.0)
