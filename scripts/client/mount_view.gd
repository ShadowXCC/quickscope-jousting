extends Node3D
class_name MountView
## The visible half of a horse: the animal, and the team's heraldry.
##
## Kept out of [code]sim/[/code] on purpose - this and [RiderView] are the only
## places a material is touched - and split from [RiderView] in M5 for the same
## reason the simulation split: two riders share one horse and one banner, and
## one set of meshes should not be drawn twice.
##
## The banner is not decoration. At the 14 degree scoped FOV a rider at 500 m is
## about 20 px tall and all but invisible unscoped, so docs/DESIGN.md gives each
## team a tall heraldic banner authored to stay readable without the scope. It
## doubles as the team colour, which is why it lives on the mount: in 2v2 the
## pair are one team and fly one standard.

## Lane colours. Distinct in hue and in value, so they survive both the Mobile
## renderer's flat shading and a colour-blind viewer.
const LANE_COLOURS := {
	RailsPath.LANE_A: Color(0.78, 0.22, 0.24),
	RailsPath.LANE_B: Color(0.20, 0.38, 0.76),
}

## Render layers reserved for the parts a camera has to be able to stop drawing
## for its [i]own[/i] rider without stopping drawing them for anybody else.
##
## [b]A cull mask rather than a visibility flag, and splitscreen is why.[/b] M4
## stopped a rider drawing its own torso once the camera was standing inside it,
## and did it with [code]visible = false[/code] - which is correct with one
## camera and wrong with two: it would blank a body the player on the other half
## of the screen can legitimately see, and in a 2v2 that body may be the second
## sitting 0.7 m in front of them. Visibility is a property of a mesh;
## "don't draw this for me" is a property of a camera. So each hideable part
## gets a layer of its own and a view clears exactly the bits of the rider it is
## following. One mesh, two cameras, two answers.
##
## Four body bits (one per chair) and two banner bits (one per horse), from bit
## 2 up, leaving the first two layers to everything that is drawn for everyone.
const OWN_BODY_BIT := 2
const OWN_BANNER_BIT := 6

## What the animal is when it is wearing no camo: the grey it had before M8, so
## [constant Loadout.BARE] is exactly the old look rather than an approximation.
const HIDE_COLOUR := Color(0.34, 0.33, 0.31)

@onready var _banner: MeshInstance3D = $Banner
@onready var _pole: MeshInstance3D = $BannerPole
@onready var _horse: MeshInstance3D = $Horse
@onready var _neck: MeshInstance3D = $Neck

var _mount: Mount
## The paint this horse should be wearing, which may have been handed over
## before the meshes existed. See [method paint].
var _dress: Loadout = null
var _dressed := false


func _ready() -> void:
	_mount = get_parent() as Mount
	_banner.material_override = flat(colour_of(_mount.lane if _mount != null else RailsPath.LANE_A))
	# [b]The bare hide until the host says otherwise, and deliberately not the
	# starter camo.[/b] This runs inside MatchSim._spawn_mounts, before the
	# session connects, so anything it loads is on the match-startup path -
	# asking for a camo here cost M2's shot check its coverage floor once
	# already. See CamoLibrary. A flat colour loads nothing, and the published
	# table lands long before anybody rides.
	_dressed = true
	_apply_dress()


static func colour_of(lane: int) -> Color:
	return LANE_COLOURS.get(lane, Color.WHITE)


## The layer one chair's body is drawn on. See [constant OWN_BODY_BIT].
static func body_layer(target: int) -> int:
	return 1 << (OWN_BODY_BIT + clampi(target, 0, SeatTable.TARGETS.size() - 1))


## The layer one horse's heraldry is drawn on.
##
## [b]Per horse rather than per chair, because the banner is the team's.[/b] Two
## local players on one mount need different answers about it: the primary
## scoping in has it swinging through the view, while its second - not scoped,
## sitting in front of it - should still see the standard it rides under.
static func banner_layer(lane: int) -> int:
	return 1 << (OWN_BANNER_BIT + clampi(lane, 0, 1))


## Put the heraldry on its own layer, so a camera can leave it out.
##
## The horse and its neck are never hidden from anybody: docs/DESIGN.md has the
## horse block shots, so a rider has to be able to see its own neck in the way of
## a low one. Nor is any of this ever done to the opponent - its banner is the
## unscoped spotting aid the long passes are read by.
func _apply_layers() -> void:
	if _mount == null or _banner == null or _pole == null:
		return
	var layer := banner_layer(_mount.lane)
	if _banner.layers == layer:
		return
	_banner.layers = layer
	_pole.layers = layer


## Assigned every frame rather than once, because the lane arrives with
## [method Mount.configure] and that can run either side of this node's
## [code]_ready[/code]. Guarded above, so it reaches the rendering server once.
func _process(_delta: float) -> void:
	_apply_layers()


static func flat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## Paint the animal with [param choice]'s horse camo (M8).
##
## [b]The banner and its pole are never painted, and that is the one rule the
## horse camo has.[/b] docs/DESIGN.md gives each team a tall heraldic banner
## because at the 14 degree scoped FOV a rider at 500 m is about 20 px tall, and
## the banner is what makes a team readable at that range. A camo is a
## silhouette-breaking device by definition. Letting one onto the heraldry would
## be letting a cosmetic choice degrade the thing the art direction exists to
## protect - so paint goes on the hide and the neck, and the standard stays the
## lane's colour.
##
## [b]The pair share one animal, so one of them paints it.[/b] Two riders on one
## horse can have chosen two horse camos and the horse can only wear one. The
## primary's wins: it is the chair that carries the rifle at the start of the
## round, the one the killcam frames, and the only one of the two that exists in
## a 1v1 - which makes it the seat whose choice is visible in every match type.
## The second's horse camo is simply not shown, and their rifle camo is, because
## the rifle is inherited on a handoff.
##
## [b]Remembered rather than applied, if the meshes are not up yet.[/b] The
## table of who is wearing what is published by the host on the same cadence as
## the seat mapping, and a horse spawned in the same frame may be told before its
## own [method Node._ready] has run. Storing the choice and applying it on both
## paths means the order of those two cannot matter.
func paint(choice: Loadout) -> void:
	if choice == null:
		return
	_dress = choice
	if _dressed:
		_apply_dress()


func _apply_dress() -> void:
	if _dress == null:
		# Nothing published yet: the greybox, from a colour, touching no
		# resource at all.
		var bare := flat(HIDE_COLOUR)
		_horse.material_override = bare
		_neck.material_override = bare
		return
	var camo := CamoPaint.for_id(_dress.horse, CamoDefinition.Slot.HORSE, HIDE_COLOUR)
	# One material instance on both meshes - see CamoPaint for why they are
	# shared rather than built per mesh.
	#
	# [b]It does not make the pattern continuous across the neck joint, and
	# nothing here could.[/b] The mask is sampled in each mesh's own object
	# space, and the hide and the neck are separate MeshInstance3Ds at different
	# transforms, so the pattern restarts at the joint however the material is
	# shared. On a capsule neck at a 40 degree angle that reads as a change of
	# blotch rather than as a seam, which is why it is left alone: M11's real
	# models are one mesh, and a single mesh is continuous for free.
	var dress: Material = camo if camo != null else flat(HIDE_COLOUR)
	_horse.material_override = dress
	_neck.material_override = dress
