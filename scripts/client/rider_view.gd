extends Node3D
class_name RiderView
## The visible half of one rider in one seat: the body, the rifle it may be
## holding, and the plate it may be swinging. The meshes are the generated ones
## from [ArtLibrary] since M12; the greybox primitives they replaced are still
## what [code]--greybox[/code] draws.
##
## Kept out of [code]sim/[/code] on purpose, and split from [MountView] in M5:
## the horse and the banner are the team's and are drawn once, while everything
## here is drawn per seat. An unoccupied seat draws nothing at all, which is what
## makes an empty chair in a short-handed 2v2 (docs/DESIGN.md) invisible rather
## than a ghost on the horse.
##
## [b]What this draws is a function of the tick, not of a role flag.[/b] Whether
## a rider is holding the rifle or the plate is [method Rider.holds_rifle_at] and
## [method Rider.holds_shield_at], so a handoff changes the picture by changing
## the answer - nothing is moved or re-parented.

## The rifle's unpainted colour: the gunmetal it had before M8.
const GUNMETAL := Color(0.14, 0.14, 0.16)
## Faster than any horse rides, metres a second. A seat that moved further than
## this in a tick jumped - a reseat, a round start - and was not ridden there.
const MAX_SPEED := 25.0

## The tick this view draws, fractional, when it is not the match's own: the
## [Killcam] sets it on its ghosts each frame, as it sets
## [member CameraRig.clock_tick] on its rig. -1 is the live match.
##
## [b]Needed once a ghost could die (v0.18.2).[/b] Until then nothing this view
## drew changed with the tick in a way a replay could see. Now holding the rifle,
## the reseat and the fall all do, and a ghost read off the live clock would
## have shown the end of the round from the first frame of its replay.
var clock := -1.0

@onready var _body: MeshInstance3D = $Body
@onready var _rifle_mount: Node3D = $RifleMount
@onready var _shield_mount: Node3D = $ShieldMount
@onready var _plate: MeshInstance3D = $ShieldMount/Plate

var _rider: Rider
## The paint this rifle should be wearing. See [method paint].
var _dress: Loadout = null
var _dressed := false
## The drawn knight, the rifle and the plate (M11), or null with no window.
var _art: RiderArt = null
## The gear last put on the figure (M22): when the rules change a chair's, the figure changes too.
var _worn: Gear.Mods = null
var _rifle_art: Node3D = null
var _plate_art: Node3D = null
## Where the greybox torso sits in the seat, for putting it back.
var _body_rest := Transform3D.IDENTITY

# --- The fall (v0.18.2): see [RiderFall] and [method _condition] ---
## The death the current fall belongs to, or -1 with the body in the saddle.
var _fall_death := -1
var _fall_side := 1.0
## The seat's transform and the horse's velocity when the body left the saddle.
var _fall_from := Transform3D.IDENTITY
var _fall_velocity := Vector3.ZERO
var _fallen := false
## Whether this view has drawn the rider in its saddle, alive or slumped, since
## it started or since the [Killcam] last called [method restart]. A body first
## seen already gone fell somewhere this view never saw.
var _seen_seated := false
## The seat's horizontal velocity, smoothed, measured from where it is drawn: a
## ghost horse has no speed of its own to read.
var _velocity := Vector3.ZERO
var _speed_tick := -1
var _speed_from := Vector3.ZERO


func _ready() -> void:
	_rider = get_parent() as Rider
	_body_rest = _body.transform
	var colour := MountView.colour_of(_rider.lane if _rider != null else RailsPath.LANE_A)
	_body.material_override = MountView.flat(colour.darkened(0.45))
	# [b]The models, if anybody is looking.[/b] Nothing is loaded on a machine
	# with no window, which is every harness in tests/net/ - see ArtLibrary for
	# why that rule exists and what it cost to learn. The primitives stay in the
	# scene, hidden, as what the art is measured against.
	_art = RiderArt.dress(self, _rider.seat if _rider != null else Hitboxes.SEAT_PRIMARY)
	if _art != null:
		_body.visible = false
		_art.paint(MountView.flat(colour.darkened(0.45)))
		_rifle_art = KitArt.rifle(_rifle_mount)
		for part: String in ["Barrel", "Scope"]:
			var greybox := _rifle_mount.get_node_or_null(part) as MeshInstance3D
			if greybox != null:
				greybox.visible = false
		_plate_art = KitArt.plate(_shield_mount)
		_plate.visible = false
		var face := _plate_art.get_node_or_null("Face") as MeshInstance3D
		if face != null:
			face.material_override = MountView.flat(colour.lightened(0.15))
	# As with the horse: plain gunmetal now, the published camo when it arrives,
	# and nothing loaded on the match-startup path. See MountView._ready.
	_dressed = true
	_apply_dress()
	# Lighter than the body and darker than the banner: the plate has to be
	# findable at 400 m, because baiting it out is the tactic it exists for.
	_plate.material_override = MountView.flat(colour.lightened(0.15))

	# After netfox's TickInterpolator, which runs at the default priority: the
	# rifle hangs off the mount's displayed transform, so it has to be placed
	# once that transform is the one for this frame.
	process_priority = 100


## Paint the rifle with [param choice]'s rifle camo (M8).
##
## [b]The body and the plate are never painted.[/b] Both are the lane's colour
## at two values - the body darkened, the plate lightened - and both are read at
## range for information rather than looked at: the body is how you tell whose
## rider that is, and the plate has to be findable at 400 m because baiting it
## out is the tactic it exists for. A camo on either would be a cosmetic choice
## making a teammate harder to identify or a shield harder to see, which is the
## one thing a cosmetic must not do. Paint goes on the barrel and the scope.
##
## [b]The rifle is painted per chair, unlike the horse.[/b] There is one rifle
## to a team and it passes to the second on a handoff (M5), so whose camo it
## wears is a question with a changing answer - and the answer is simply
## whoever is holding it, because this node draws only the rifle its own rider
## is carrying. A handoff therefore repaints the rifle for free: the second's
## own [RiderView] starts drawing its own barrel in its own camo on the tick the
## rifle changes hands.
## Remembered rather than applied if the meshes are not up yet, for the reason
## [method MountView.paint] gives.
func paint(choice: Loadout) -> void:
	if choice == null:
		return
	_dress = choice
	if _dressed:
		_apply_dress()


func _apply_dress() -> void:
	var camo: ShaderMaterial = null
	if _dress != null:
		camo = CamoPaint.for_id(_dress.rifle, CamoDefinition.Slot.RIFLE, GUNMETAL)
	var finish: Material = camo if camo != null else MountView.flat(GUNMETAL)
	if _rifle_art != null:
		# The barrel, the breech, the scope and the receiver. The woodwork is
		# not painted: see KitArt.painted_parts.
		for part: MeshInstance3D in KitArt.painted_parts(_rifle_art):
			part.material_override = finish
		return
	for part: MeshInstance3D in [$RifleMount/Barrel, $RifleMount/Scope]:
		part.material_override = finish


## Point the rifle where the rider is aiming, swing the plate to where the
## simulation has it, and show only what this rider is actually carrying.
##
## [b]The rifle mount's basis is set globally, not locally.[/b] The horse rolls
## when it leans, and a mount inheriting that roll would swing the barrel off the
## line the shot travels on - [method Rifle.direction_of] deliberately leaves
## lean out of the direction, because rolling about the way you are looking does
## not change the way you are looking. Lean still moves the muzzle, because the
## mount's [i]position[/i] is carried by the horse's transform, which is exactly
## the asymmetry the sim implements: leaning changes where you shoot from, not
## where you shoot.
func _process(_delta: float) -> void:
	if _rider == null or _rider.mount == null or _rider.mount.rails == null:
		return
	_apply_layers()
	var occupied := _rider.is_occupied()
	var now := _now()
	var tick := floori(now)
	var alive := _rider.is_alive_at(tick)
	var has_rifle := occupied and _rider.holds_rifle_at(tick)
	var has_plate := occupied and _rider.holds_shield_at(tick)

	# [b]The greybox torso is drawn only when there is no model over it
	# (M12).[/b] [ArtLibrary] says the primitives "stay in the scene, hidden, as
	# the thing the fit is checked against", and [method _ready] hides this one
	# the moment the art comes up - but this line ran every frame afterwards and
	# put it straight back. So M11 drew a 3,456-triangle capsule inside every
	# occupied chair, invisible because the knight was over it: 6,912 triangles a
	# mount, which is two thirds of the 10,400 the art pass was measured at and
	# the reason M12's budget looked unreachable.
	#
	# [code]_art == null[/code] rather than a flag of its own, because that is
	# exactly the condition the greybox is for: [code]--greybox[/code] and a
	# machine with no window both leave it null, and both want the primitive.
	var drawn := occupied and _condition(now, tick, alive)
	_body.visible = drawn and _art == null
	# [b]The knight obeys the same empty-chair rule as the capsule (v0.16.2).[/b]
	# The line above only ever hid the primitive, so from M11 on every 1v1 drew a
	# hunched second on the front seat of both horses - a body with no hitboxes,
	# so shots went through it. Nothing caught it because every harness that
	# checks occupancy runs headless, where there is no art to hide.
	if _art != null:
		_art.visible = drawn
	_rifle_mount.visible = has_rifle
	_shield_mount.visible = has_plate

	if not occupied:
		return

	var heading: float = _rider.mount.heading
	if has_rifle:
		_rifle_mount.global_position = _rider.mount.global_transform \
			* _rider.sight_offset_at(tick)
		_rifle_mount.global_basis = Basis.from_euler(
			Vector3(_rider.aim_pitch, heading + _rider.aim_yaw, 0.0))
	if has_plate:
		# Through the same function the rewind resolves the plate with, so what
		# a shot stops on is what the other rider can see.
		var plate := Hitboxes.shield_plate(_rider.pose_at(tick),
			_rider.shield_yaw, _rider.shield_pitch)
		_shield_mount.global_basis = plate[0] as Basis
		_shield_mount.global_position = (plate[1] as Vector3) \
			- (plate[0] as Basis) * Vector3(0.0, 0.0, -Hitboxes.SHIELD_REACH)
	if _art != null:
		_dress_gear(tick, alive, drawn)
		# The head follows the aim and nothing else turns: see [RiderArt] for
		# why the shoulders stay square. A dead one stops looking.
		if alive:
			_art.look(_rider.aim_yaw, _rider.aim_pitch)
		# A second that has reseated sits up in the main saddle (v0.18.2).
		_art.posture(_rider.seat == Hitboxes.SEAT_SECOND
			and _rider.mount.reseated_at(tick))
	# A dead rider stops holding things: the rifle has already moved to the
	# other seat by answer, and the plate goes with the rider who was swinging
	# it.
	if not alive:
		_rifle_mount.visible = false
		_shield_mount.visible = false


## The Long Road's gear on the figure (M22): put on whatever the chair's rules say it carries, the
## Great helm gone once broken, and the Buckler where its hit volume is - across the chest toward the
## aim while the scope is down, lowered to the hip while it is up, and gone once it has stopped a shot.
func _dress_gear(tick: int, alive: bool, drawn: bool) -> void:
	if _rider.mods != _worn:
		_worn = _rider.mods
		_art.wear(_worn)
		# On the body's layer, as the rest of the figure is, so a scoped rider does not see the inside
		# of their own Great helm.
		var layer := MountView.body_layer(_rider.target_id())
		for mesh: MeshInstance3D in ArtLibrary.meshes_under(_art):
			mesh.layers = layer
		# The Buckler's face is the plate's colour, not the body's: lighter, so it is findable at range
		# and does not vanish into the chest it covers (found in a figure sheet).
		if _art.buckler != null:
			_art.buckler.set_surface_override_material(FigureSpec.PAINTED_SURFACE,
				MountView.flat(MountView.colour_of(_rider.lane).lightened(0.15)))
		_art.plate_paint(MountView.flat(MountView.colour_of(_rider.lane).darkened(0.15)))
	if _worn == null or _worn.is_plain():
		return
	_art.helm_broken(_rider.helm_tick >= 0 and tick >= _rider.helm_tick)
	var b := _art.buckler
	if b == null:
		return
	b.visible = drawn and alive and _rider.holds_rifle_at(tick) and _rider.shield_intact_at(tick)
	if not b.visible:
		return
	if _rider.buckler_up_at(tick):
		var plate := Hitboxes.buckler_plate(_rider.pose_at(tick), _rider.aim_yaw)
		b.global_transform = Transform3D(plate[0] as Basis, plate[1] as Vector3)
	else:
		# Lowered: hanging flat at the off hip, out of the way of the rifle.
		var pose := _rider.pose_at(tick)
		b.global_transform = Transform3D(pose.basis * Basis(Vector3.UP, PI * 0.5),
			pose * Vector3(-0.34, 1.95, 0.05))


## The tick being drawn, with the fraction of the next one: the replay's when
## [member clock] is set, the match's otherwise.
func _now() -> float:
	if clock >= 0.0:
		return clock
	return float(NetworkTime.tick) + NetworkTime.tick_factor


## Keep the body where its condition puts it, and say whether to draw it at all.
##
## [b]A live rider sits in its saddle; a dead one leaves the horse (v0.18.2).[/b]
## It slumps where it sat, then topples off a side [RiderFall] rolls, and lies
## where it landed until the round ends. All of it is a function of the time
## since the death tick, so the killcam replays the fall the match drew, and a
## client told of a death late joins the fall part-way through.
##
## [b]The body is lifted out of the seat's frame to fall,[/b] with
## [member Node3D.top_level], because the horse rides on without it. Visibility
## still comes from the parent, so the killcam hiding a live mount hides its
## fallen rider too.
##
## False only for a body this view first saw already off the horse: a killcam
## opening after a death, or a peer arriving mid-round. Where it fell is not
## something it can know, so it is not drawn rather than drawn in the wrong place.
func _condition(now: float, tick: int, alive: bool) -> bool:
	if alive:
		_seen_seated = true
		if _fall_death >= 0:
			_settle()
		_track_speed(tick)
		return true

	var death: int = _rider.death_tick
	if death != _fall_death:
		_settle()
		_fall_death = death
		_fall_side = RiderFall.side_for(death, _rider.target_id(),
			_rider.mount.lateral, _rider.mount.rails.layout)
	var t := (now - float(death)) / float(NetworkTime.tickrate)
	var reseat_s := _rider.mount.round_tuning.reseat_ms / 1000.0 \
		if _rider.mount.round_tuning != null else 0.5
	if _art != null:
		_art.slump(RiderFall.slump_at(t, reseat_s), _fall_side)
	if not _fallen:
		if t < RiderFall.topple_at(reseat_s):
			_seen_seated = true
			return true
		if not _seen_seated:
			return false
		_fall_from = global_transform
		_fall_velocity = _velocity
		_fallen = true
		_lying().top_level = true
	var at := RiderFall.pose(_fall_from, _fall_velocity, _fall_side, t, reseat_s)
	if _art != null:
		_art.global_transform = at
	else:
		_body.global_transform = at * _body_rest
	return true


## Forget everything drawn so far: the [Killcam] opening a new replay on a
## ghost. Nothing the last replay saw belongs to this one.
func restart() -> void:
	_seen_seated = false
	_speed_tick = -1
	_velocity = Vector3.ZERO
	_settle()


## Put the body back in the saddle, sitting up.
func _settle() -> void:
	_fall_death = -1
	_fallen = false
	if _art != null:
		_art.top_level = false
		_art.transform = Transform3D.IDENTITY
		_art.slump(0.0, 1.0)
	_body.top_level = false
	_body.transform = _body_rest


## Whichever body is drawn: the model, or the greybox capsule without one.
func _lying() -> Node3D:
	return _art if _art != null else _body


## Measure how fast the seat is moving, once a tick, so a fall can carry it.
func _track_speed(tick: int) -> void:
	if tick == _speed_tick:
		return
	var at := global_position
	if _speed_tick >= 0 and tick > _speed_tick and tick - _speed_tick <= 10:
		var seen := (at - _speed_from) * float(NetworkTime.tickrate) / float(tick - _speed_tick)
		seen.y = 0.0
		if seen.length() <= MAX_SPEED:
			_velocity = _velocity.lerp(seen, 0.35)
	elif _speed_tick < 0:
		_velocity = Vector3.ZERO
	_speed_tick = tick
	_speed_from = at


## Put this rider's torso on the layer its own camera can leave out.
##
## [b]Why the torso is hideable at all.[/b] The scope-in sweeps the camera from
## the third-person orbit to the sight over
## [member RifleTuning.scope_in_ms], and it arrives standing in the rider's own
## chest: the sight sits a few centimetres outside a 0.32 m capsule, so from
## anywhere near fully scoped the torso fills the view. This went unnoticed until
## M4's killcam froze a frame in the middle of that sweep - a quickscope fires
## inside the snap window, 180-280 ms, which is exactly there.
##
## [b]Hidden from one camera, not from the world, and M6 is what forced the
## difference.[/b] This used to set [code]visible = false[/code], which is the
## same thing while there is one camera. With a splitscreen pair it is not: the
## other player may be the second riding in front of this torso, and blanking it
## for them would be hiding a team-mate. See [method MountView.body_layer].
##
## [b]The rider in front is never hidden, and that is the M5 decision.[/b] A
## primary shoots over its second from a raised sight rather than through it, so
## the screen is visible to the person it is protecting. Hiding it would mean
## shooting past something you cannot see.
## [b]The plate goes with the torso, and the first rendered second's-eye view is
## what found that.[/b] A second holds a 1.2 x 1.0 m plate at arm's length in the
## direction it is aiming, so a camera at its own sight is looking straight into
## it: raising the glass filled the whole window with the back of its own shield.
## Nothing had ever drawn that view - M5's second rode in a headless harness, and
## the screenshot tool only ever rendered a primary - so the role shipped
## unplayable from the one seat it is played from.
##
## [b]Hidden only while the glass is up, which is exactly when it costs
## nothing.[/b] M5 froze the plate where it stands for as long as the glass is
## raised (docs/DESIGN.md: "a glass up is a shield not swinging"), so the player
## is not steering it at the moment it stops being drawn. Lowered, the second is
## in third person and watches its own plate swing, which is the mechanic.
##
## [b]The plate is the horse's layer, not the chair's (v0.18.3).[/b] A plate
## screening the primary's head stands right in front of the primary's sight, and
## on the second's layer it filled the primary's glass with maroon. So it moves
## to [method MountView.plate_layer], which both riders' scoped cameras leave
## out. The second's body stays on its own layer and stays drawn: the screen is
## still the M5 rule above.
func _apply_layers() -> void:
	if _rider == null or _body == null:
		return
	var layer := MountView.body_layer(_rider.target_id())
	if _body.layers == layer:
		return
	_body.layers = layer
	var plate_layer := MountView.plate_layer(_rider.lane)
	if _plate != null:
		_plate.layers = plate_layer
	# The models take the same layer the primitives they replaced were on, or a
	# scoped rider would be looking at the inside of its own helmet and a second
	# at the back of its own plate.
	#
	# [b]The rifle joins them, which the greybox never needed.[/b] A box barrel
	# 5 cm across read as a thin line down the middle of the scope; a modelled
	# rifle has a fore-end, a scope mount and a breech, and at 14 degrees of
	# field of view 40 cm from the camera they fill the bottom third of the
	# glass. The camera is at the sight (docs/DESIGN.md: the scoped view is the
	# shot line exactly), so the rifle is behind the eye rather than in front of
	# it - and [member CameraRig.hide_own_parts_blend] already draws these parts
	# in third person and drops them as the scope comes up, which is the rule
	# this wants.
	for drawn: Node3D in [_art, _plate_art, _rifle_art]:
		if drawn == null:
			continue
		for mesh: MeshInstance3D in ArtLibrary.meshes_under(drawn):
			mesh.layers = plate_layer if drawn == _plate_art else layer
