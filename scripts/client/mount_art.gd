extends Node3D
class_name MountArt
## The drawn horse (M11): a CC0 model fitted to the hit volumes, galloping at
## the speed the simulation says it is going.
##
## Built by code rather than authored into mount.tscn, for the reason
## [ArtLibrary] gives: the models must not load on a machine with no window,
## because every net harness in [code]tests/net/[/code] is one and their timings
## are verified.
##
## [b]The gallop is driven, not played.[/b] The clip is one stride and the
## animal's speed is a replicated number, so the playback rate is
## [member Mount.speed] over [constant ArtLibrary.HORSE_STRIDE_SPEED] - the speed
## the stride is honest at. Hooves that skate are the usual tell of a looping
## animation on a moving body, and this is the one place in the project where a
## cosmetic layer can read the simulation for free: nothing is sent, nothing is
## stored, and a peer that disagreed about the speed would already be wrong about
## the match.
##
## [b]It never decides anything.[/b] No hitbox, no collision, no authority. A
## horse drawn with its legs mid-stride is resolved against the same two capsules
## it was when it was a grey pill.

## Below this, the animal is standing about rather than galloping.
const WALK_SPEED := 2.0
## How fast a dead rider's horse settles out of its gallop, per second.
const EASE := 4.0

## Where the head is held, in mount-local metres: down and forward, along
## [constant Hitboxes.HORSE_NECK_A].
##
## [b]The neck is tucked every frame, and the hit volume is why.[/b] Quaternius's
## horse stands with its head up at 2.14 m; the neck capsule runs from the
## withers at 1.875 m [i]down[/i] and forward to 1.125 m, which is a horse at the
## charge with its head extended low. Left alone, the drawn head stood 26 cm
## clear of anything solid - at 2.14 m, which is the band a rifle is levelled
## through. A round would have gone through the animal's skull and into the chest
## behind it. So the neck is aimed down the capsule, which is both what stops the
## round and what a galloping horse actually does.
const HEAD_JOINT := Vector3(0.0, 1.33, -1.28)
const HEAD_TIP := Vector3(0.0, 1.14, -1.48)

var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _hide: MeshInstance3D
var _rate := 1.0


## Raise the model under [param parent] and return it, or null with no window.
static func dress(parent: Node3D) -> MountArt:
	var model := ArtLibrary.instance(ArtLibrary.HORSE_SCENE)
	if model == null:
		return null
	var art := MountArt.new()
	art.name = "HorseArt"
	art.transform = Transform3D(
		Basis.from_euler(Vector3(0.0, ArtLibrary.HORSE_YAW, 0.0)).scaled(
			Vector3.ONE * ArtLibrary.HORSE_SCALE),
		ArtLibrary.HORSE_OFFSET)
	art.add_child(model)
	parent.add_child(art)
	art._adopt(model)
	return art


func _ready() -> void:
	# After the AnimationPlayer, which runs at the default priority: the gallop
	# animates the neck, and the tuck below has to be the last word on where the
	# head is. See HEAD_JOINT.
	process_priority = 200


func _process(_delta: float) -> void:
	_tuck()


func _adopt(model: Node3D) -> void:
	_player = ArtLibrary.player_under(model)
	_skeleton = ArtLibrary.skeleton_under(model)
	var meshes := ArtLibrary.meshes_under(model)
	if not meshes.is_empty():
		_hide = meshes[0]
	ArtLibrary.flatten(meshes)
	if _player == null:
		return
	# The imported clips do not loop - a gallop that plays once and stops is a
	# horse that freezes mid-stride. Set on the shared Animation, so it is done
	# once for every horse in the arena.
	for clip: StringName in [ArtLibrary.HORSE_GALLOP, ArtLibrary.HORSE_IDLE]:
		if _player.has_animation(clip):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if _player.has_animation(ArtLibrary.HORSE_IDLE):
		_player.play(ArtLibrary.HORSE_IDLE)


## Put [param material] on the hide, or null for the model's own colouring.
##
## [b]One surface of two.[/b] The import gives the hide as surface 0 and the
## mane, hooves and eyes as surface 1, which is exactly the division
## docs/DESIGN.md asked a mask channel for: the paintable surface is marked in
## the model, and it turns out to be marked by being its own surface. So the
## shader keeps its [code]paint[/code] uniform at 1 and the choice of [i]what[/i]
## is painted is a surface override rather than a texture read - one fewer
## texture fetch than the plan, and no channel to author.
func paint(material: Material) -> void:
	if _hide == null:
		return
	_hide.set_surface_override_material(ArtLibrary.HORSE_HIDE_SURFACE, material)


## Run the legs at [param speed] metres a second. [param riding] is false when
## the lists are being set or the round is over, which is when a horse should be
## shifting its weight rather than galloping on the spot.
func drive(speed: float, riding: bool, delta: float) -> void:
	if _player == null:
		return
	var want := ArtLibrary.HORSE_IDLE
	var rate := 1.0
	if riding and absf(speed) > WALK_SPEED:
		want = ArtLibrary.HORSE_GALLOP
		rate = absf(speed) / ArtLibrary.HORSE_STRIDE_SPEED
	if _player.has_animation(want) and _player.current_animation != String(want):
		_player.play(want)
	# Eased, so a horse pulled up at the end of a pass slows into its stride
	# rather than cutting to a stand.
	_rate = lerpf(_rate, rate, clampf(delta * EASE, 0.0, 1.0))
	_player.speed_scale = maxf(0.05, _rate)


## Hold the head down the neck capsule, whatever the gallop did to it.
##
## Aimed at a point rather than turned by an angle, for the reason [BonePose]
## gives: this is a second artist's armature and the two do not agree about
## which way a bone's axes run.
func _tuck() -> void:
	if _skeleton == null:
		return
	var frame := get_parent_node_3d()
	BonePose.aim(_skeleton, "Neck", "Head", BonePose.world_of(frame, HEAD_JOINT))
	BonePose.aim(_skeleton, "Head", "Head_end", BonePose.world_of(frame, HEAD_TIP))


## Every mesh drawn by this model, for the fit report and for the layer rules.
func meshes() -> Array[MeshInstance3D]:
	return ArtLibrary.meshes_under(self)
