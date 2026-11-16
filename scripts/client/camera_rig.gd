extends Node3D
class_name CameraRig
## The view: third person riding, true first person when scoped, and the
## transition between them.
##
## Not a child of the rider on purpose: the rider rolls when it leans, and a
## camera parented to it would roll with it. It reads the rider's interpolated
## transform instead, with [member process_priority] pushed late so it runs
## after netfox's [TickInterpolator] has written that transform for the frame.
##
## [b]The scoped view is the shot line, exactly.[/b] When fully scoped the camera
## sits at [member RifleTuning.sight_offset] - the same point
## [method Rifle.origin_of] starts the bullet from - and looks along the same
## direction [method Rifle.direction_of] sends it, sway included. There is no
## parallax to explain and no "it looked like it was on him": what the scope
## shows is where the round goes. That is why sway is applied here, to the view,
## rather than wobbling a reticle over a steady world - the world drifting under
## a fixed crosshair is both how the reference games read and the only version
## that stays honest.
##
## [b]Damped in third person, undamped in first.[/b] The orbit is smoothed
## because it is a camera; the scoped view is not, because it is the player's
## aim, and smoothing someone's own crosshair is the one thing a shooter may
## never do.

## Where the camera sits relative to the rider when riding: behind, above, and
## off to the outside shoulder so the tilt barrier does not fill the frame.
@export var follow_distance := 7.0
@export var follow_height := 3.2
@export var shoulder_offset := 1.1
## What the camera looks at, relative to the rider.
@export var look_height := 2.0
## How quickly the third-person camera settles, in units per second.
@export var position_damping := 12.0
@export var aim_damping := 18.0

## Scope blend past which this camera stops drawing the parts it is inside: the
## followed rider's own torso, its own horse's banner, and its own horse's plate
## (v0.18.3) - the last held by the second, but standing in front of the
## primary's sight whenever it screens the primary's head.
##
## [b]The horse and its neck stay.[/b] They are not decoration from the sight -
## docs/DESIGN.md has the horse block shots, so a rider has to be able to see
## its own neck in the way of a low one. The torso and the banner are simply
## where the camera is standing.
##
## [b]Left out of this camera rather than hidden from the world (M6).[/b] A
## splitscreen pair has two cameras looking at the same meshes, so this is a
## cull mask: see [method MountView.body_layer] and [RiderView._apply_layers].
@export var hide_own_parts_blend := 0.25

## How much faster the camera's [i]position[/i] reaches the sight than the zoom
## does. 1.0 would move it in step with the blend.
##
## [b]The camera arrives at the sight before the scope finishes zooming, and
## that is deliberate.[/b] docs/DESIGN.md's promise is that the scoped view is
## the shot line exactly - the camera at [member RifleTuning.sight_offset],
## looking where the round goes - and a position that only arrives at blend 1
## spends the whole scope-in a fraction of a metre short of it, which is a
## fraction of a metre inside the rider and its horse. At 1.6 the camera is on
## the sight by about 160 ms, comfortably before the snap window opens at 180,
## so every shot worth taking is taken from the promised point. The field of
## view and the look direction keep the honest linear blend, so the zoom still
## reads as a scope coming up.
@export var position_lead := 1.6

## The same lead for the look [i]direction[/i], and it is needed for the same
## reason the position one is.
##
## [b]A linear rotation blend is wrong exactly where it matters most.[/b] The
## field of view interpolates in magnification, so it is most of the way zoomed
## long before the blend is; the rotation was linear in the blend, so at the
## moment the snap window opens - 180 ms of a 260 ms scope-in, a blend of
## 0.692 - the camera sat at the sight but still pointed about 8 degrees away
## from where the round would go, in a field of view only 18.8 degrees wide.
## That puts the shot line near the rim of the glass for the whole of the window,
## which is to say for every quickscope in the game: the reticle was not a
## prediction of anything, and scoping in moved the aim point out from under it.
##
## Leading the rotation by the same 1.6 puts the camera on the shot line by a
## blend of 0.625, before the window opens, so the docstring at the top of this
## file is true of every shot worth taking rather than only of a held scope.
## Found at M11 by looking at the hip reticle, which had never agreed with the
## shot line either; the two faults were the same fault.
@export var basis_lead := 1.6

var rider: Rider
## The player's hip field of view in degrees, or 0 for the rifle's own
## (v0.13.1). Set by [PlayerView]; see [method RifleTuning.fov_for].
var hip_fov := 0.0

## Tick to read sway and the scope from, or -1 for "now".
##
## [b]A replay is the same view at an older tick, which is why this is one
## number and not a second camera implementation.[/b] Everything this rig
## derives - the scope blend, the sway, the aim it points along - is a function
## of the rider's state and the tick. The [Killcam] rebuilds the state from its
## recording and sets the tick here, and the view it gets is the one the killer
## had, sway included. Left at -1 for the camera the player rides behind.
var clock_tick := -1

## Every render layer, which is what a camera draws unless it is told otherwise.
const ALL_LAYERS := 0xFFFFF

## Which view's rain this camera draws (M18): one of [constant Weather.VIEW_LAYERS]' bits, set by
## the [PlayerView] that owns the rig. Each view's rain falls on its own layer, so a splitscreen
## pair never sees the other's. A rig with no view draws the first view's.
var weather_bit := 1 << Weather.VIEW_BIT

var _camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
var _started := false
## Where the third-person orbit has settled, kept apart from the camera's own
## position.
##
## [b]Not read back off the camera, which is the bug this replaced.[/b] The
## camera's position is this orbit lerped toward the sight by the scope blend,
## so damping the orbit from "where the camera is" feeds the scoped position
## back into the orbit and collapses it onto the rider. Fully scoped nothing
## shows, because the aim basis has weight 1 by then - but at any blend in
## between, the orbit has fallen to within a metre of the pivot and
## [code]looking_at[/code] from there points almost straight down, so a
## fraction of a steep downward basis is mixed into the view. A quickscope
## fires inside the snap window, 180-280 ms, which is exactly that in-between -
## so every shot a killcam replays was taken through it.
var _third_position := Vector3.ZERO
## Scope progress this frame, 0 riding to 1 fully scoped.
var _blend := 0.0
## Where sway has carried the view this frame, radians.
var _sway := Vector2.ZERO
## Where the shot line crosses this camera's screen, in viewport UV, and whether
## it is in front of the camera at all. See [method aim_uv].
var _aim_uv := Vector2(0.5, 0.5)
var _aim_ahead := false


func _ready() -> void:
	# After TickInterpolator, which runs at the default priority.
	process_priority = 100
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	_camera.fov = 75.0
	# Far enough for the mountains (M17). See Vista.FAR_PLANE.
	_camera.far = Vista.FAR_PLANE
	add_child(_camera)


func setup(p_rider: Rider) -> void:
	# Whatever the last rider was, it goes back to being drawn whole: this rig
	# is no longer inside it, and in a killcam the rider it just left is about
	# to be seen from outside.
	rider = p_rider
	_started = false
	# Whatever the last rider was, it goes back to being drawn: this camera is no
	# longer inside it, and in a killcam the rider it just left is about to be
	# seen from outside.
	_apply_cull_mask(false)


## Scope progress, for the overlay to fade itself in against.
func scope_blend() -> float:
	return _blend


## Where sway has carried the view, for anything that has to agree with it.
func sway() -> Vector2:
	return _sway


## Where the shot line crosses the screen, in this viewport's UV, for the
## overlay to hang the reticle and the cone ring on.
##
## [b]The reticle goes where the round goes, not where the camera points.[/b]
## Riding, the camera is an orbit 7.8 m behind and outboard of the sight and
## looks about 26 degrees away from the shot line, so a mark at the middle of
## the screen is a mark at nothing: it was the only aiming cue the game drew
## unscoped - the cone ring, centred on the viewport - and it pointed a quarter
## of a turn away from where the rifle was aimed. Scoping in then appeared to
## jump the aim somewhere else entirely, when in truth the aim had never moved
## and only the view had arrived.
##
## Built from the same two terms [method Rifle.line_for] builds the ray from -
## the sight transform and the aim angles, sway included - and deliberately
## [b]without[/b] [method Rifle.cone_deviation], which is the per-shot scatter.
## That belongs in the ring drawn around this point, never in the point itself:
## a reticle that jittered with the cone would be showing the player a number
## they cannot act on as though it were their aim.
func aim_uv() -> Vector2:
	return _aim_uv


## Whether [method aim_uv] means anything this frame: false when the shot line
## passes behind the camera, which an orbit swung round in front of the rider
## can do.
func aim_ahead() -> bool:
	return _aim_ahead


func _process(delta: float) -> void:
	if rider == null or not is_instance_valid(rider) or rider.mount == null \
			or rider.mount.rails == null:
		return

	var mount: Mount = rider.mount
	var rifle := rider.rifle
	var rifle_tuning := rider.rifle_tuning
	var tick := NetworkTime.tick if clock_tick < 0 else clock_tick
	_blend = rifle.scope_blend(rider.scope_time)
	# The same clock the sim reads at the fire tick, so the view and the bullet
	# share one sway value. At 60 Hz a 0.37 Hz sine moves by hundredths of a
	# percent a tick, so this needs no interpolating to look smooth.
	_sway = rifle.sway_at(float(tick) / NetworkTime.tickrate,
		rifle.total_sway_scale(rider.scope_time, mount.speed, rider.tuning,
			tick, rider.wounds(), rider.graze_tick, rider.mods, rider.separation_at(tick)))

	# This camera does not draw the parts it is inside: the followed rider's own
	# torso, and the banner of the horse under it. Done here rather than in the
	# views because only the rig knows whose eyes these are, how far in they have
	# come - and, from M6, that there may be another camera that wants both.
	_apply_cull_mask(_blend > hide_own_parts_blend)

	var heading: float = mount.heading
	var aim_yaw := heading + rider.aim_yaw + _sway.x
	var aim_pitch := rider.aim_pitch + _sway.y

	# --- third person: a damped orbit around the rider ---
	# Whether the rig was already running when this frame began: the flag is set
	# on the way through, and the orbit below has to know which it was.
	var settled := _started
	if not _started:
		_yaw = aim_yaw
		_pitch = aim_pitch
		_started = true
	else:
		var blend := minf(1.0, aim_damping * delta)
		_yaw = lerp_angle(_yaw, aim_yaw, blend)
		_pitch = lerpf(_pitch, aim_pitch, blend)

	# The seat's own position, so the orbit sits behind the person the camera is
	# following rather than behind the horse - which in 2v2 are 0.7 m apart.
	var pivot := rider.global_position + Vector3(0.0, look_height, 0.0)
	var want := orbit_at(pivot, _yaw, _pitch)

	var move := minf(1.0, position_damping * delta)
	if settled:
		_third_position = _third_position.lerp(want, move)
	else:
		_third_position = want
	var third_basis := Transform3D(Basis.IDENTITY, _third_position).looking_at(pivot, Vector3.UP).basis

	# --- first person: the sight, looking down the shot line ---
	# [b]The mount's transform with the seat's own sight offset, which is exactly
	# what the simulation uses.[/b] The seat node already carries its offset, so
	# multiplying the seat's transform by the sight would count that offset
	# twice - and the camera being anywhere but on the shot line is the one thing
	# this whole rig exists to prevent. See Rider.sight_offset_at, which is also
	# what raises the sight when a second is riding in front.
	var sight := mount.global_transform * rider.sight_offset_at(tick)
	var aim_basis := Basis.from_euler(Vector3(aim_pitch, aim_yaw, 0.0))

	_camera.global_position = _third_position.lerp(sight, minf(1.0, _blend * position_lead))
	_camera.global_basis = Basis(third_basis.get_rotation_quaternion().slerp(
		aim_basis.get_rotation_quaternion(), minf(1.0, _blend * basis_lead)))
	_camera.fov = rifle_tuning.fov_for(_blend, hip_fov)

	_track_shot_line(sight, aim_basis * Vector3.FORWARD, mount, rifle_tuning)


## Where the third-person camera wants to be for a rider whose pivot is [param pivot], aiming
## along [param yaw] and [param pitch] - the orbit before any damping. Public so
## tools/world_check.sh can stand a camera exactly where this one stands (M17).
func orbit_at(pivot: Vector3, yaw: float, pitch: float) -> Vector3:
	return pivot + Basis.from_euler(Vector3(pitch, yaw, 0.0)) \
		* Vector3(shoulder_offset, follow_height, follow_distance)


## Work out where the shot line crosses the screen, for [method aim_uv].
##
## [b]A line has to be sampled at a distance, and which distance matters.[/b]
## The ray is a line, but the screen is a projection from a point, and riding,
## that point is 7.8 m off the ray - so the line crosses the screen in a
## different place depending on how far along it is sampled. The honest sample
## is the range the player is actually shooting at, which on rails is the gap
## still to close: [method RailsPath.gap_between] off this mount's own distance,
## taken symmetrically, because both riders are on the same schedule and this
## rig has no business reaching for the other one.
##
## The error this leaves is bounded and lands where it costs nothing. Sampling
## at the gap instead of at what the round eventually hits is worth under a
## degree at 500 m, against a hip cone of six - and it falls to nothing as the
## rifle comes up, because by then the camera is at the sight and there is no
## parallax left to be wrong about.
func _track_shot_line(sight: Vector3, direction: Vector3, mount: Mount,
		rifle_tuning: RifleTuning) -> void:
	var viewport := _camera.get_viewport()
	if viewport == null:
		_aim_ahead = false
		return
	var size := viewport.get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		_aim_ahead = false
		return

	# Floored well short of the crossing: the gap goes through zero as the riders
	# pass, and a sample at zero metres is a sample at the muzzle, which projects
	# to wherever the camera happens to be standing rather than to an aim point.
	var gap := mount.rails.gap_between(mount.distance, mount.distance)
	var range_m := clampf(gap, 20.0, rifle_tuning.max_range_m)
	var point := sight + direction * range_m

	_aim_ahead = not _camera.is_position_behind(point)
	if not _aim_ahead:
		return
	var screen := _camera.unproject_position(point)
	_aim_uv = Vector2(screen.x / size.x, screen.y / size.y)


## Draw everything, or everything but the parts this camera is standing in.
func _apply_cull_mask(hide_own: bool) -> void:
	if _camera == null:
		return
	var mask := (ALL_LAYERS & ~Weather.VIEW_LAYERS) | weather_bit
	if hide_own and rider != null and rider.mount != null:
		mask &= ~MountView.body_layer(rider.target_id())
		mask &= ~MountView.banner_layer(rider.mount.lane)
		mask &= ~MountView.plate_layer(rider.mount.lane)
	if _camera.cull_mask != mask:
		_camera.cull_mask = mask


## The point the camera is looking from. The killcam swaps between two of these.
func camera() -> Camera3D:
	return _camera


## Make this rig's camera the one being rendered.
##
## Also resets the damping, so taking the view back after a replay snaps to the
## rider rather than sweeping across the arena to find it.
func make_current() -> void:
	_started = false
	if _camera != null:
		_camera.current = true
