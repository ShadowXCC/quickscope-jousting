extends Node3D
class_name CameraRig
## The view: a rider's eye, scoped or not (M29), with the old orbit kept as a
## chase camera for spectators and the checks.
##
## Not a child of the rider on purpose: the rider rolls when it leans, and a
## camera parented to it would roll with it. It reads the rider's interpolated
## transform instead, with [member process_priority] pushed late so it runs
## after netfox's [TickInterpolator] has written that transform for the frame.
##
## [b]The view is the shot line, exactly, at every blend.[/b] The camera stands
## at [method Rider.sight_offset_at] - which since M29 is the eye, the same point
## [method Rifle.origin_of] starts the bullet from - and looks along the same
## direction [method Rifle.direction_of] sends it, sway included. So the centre
## of the screen is where the round goes whether the rifle is at the hip or
## shouldered, and scoping in is a zoom and nothing else. That is why sway is
## applied here, to the view, rather than wobbling a crosshair over a steady
## world: the world drifting under a fixed crosshair is both how the reference
## games read and the only version that stays honest.
##
## [b]Until M29 the riding view was an orbit[/b] 7.8 m behind and outboard of
## the rider, damped, that blended onto the sight as the scope came up - so the
## hip mark hung about 26 degrees off centre ([code]aim_uv[/code]) and the rig
## had to lead its position and rotation onto the sight before the snap window
## ([code]position_lead[/code], [code]basis_lead[/code]). All of that retired
## with the orbit. [method orbit_at] is the chase mode now.
##
## [b]The view leads the tick.[/b] For a rider this view drives, the aim is
## [method LocalPlayer.view_aim]: the aim last sampled plus the mouse motion
## since, so the view turns the frame the mouse moves rather than two ticks and
## one interpolation later. Anyone else's aim - a spectator's ride-along, the
## killcam's killer - is interpolated between ticks, which would otherwise step
## at 60 Hz on a faster screen. Never smoothed beyond that: smoothing someone's
## own crosshair is the one thing a shooter may never do.

## The chase camera: behind, above, and off to the outside shoulder so the tilt
## barrier does not fill the frame. The orbit the riding view was until M29.
@export var follow_distance := 7.0
@export var follow_height := 3.2
@export var shoulder_offset := 1.1
## What the chase camera looks at, relative to the rider.
@export var look_height := 2.0
## How quickly the chase camera settles, in units per second.
@export var position_damping := 12.0
@export var aim_damping := 18.0

## Scope blend past which an eye stops drawing its own banner and its own team's
## plate. The helm, the arms and the world rifle are left out at every blend
## (M29): the eye is inside the helm, and the viewmodel replaces the rest.
##
## [b]The plate is drawn at the hip and cleared under any glass.[/b] Its slit
## and window make it see-through from the saddle, but a plate in front of a 14
## degree view is a wall whatever is cut in it (v0.18.3).
@export var hide_own_parts_blend := 0.25

## The roll the eye takes from leaning: about 8 degrees at full lean, a share of
## the mount's 25 (M29). The aim has no roll, and a roll turns the frame about
## the very ray the crosshair marks, so the crosshair stays the shot line.
@export var lean_roll_deg := 8.0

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
## How far past [member clock_tick] the replay has got, 0 to 1, for
## interpolating the aim between the ticks it has.
var clock_fraction := 0.0

## The player driving [member rider] from this view, whose live aim the view
## turns by (M29). Null for anyone else's eyes. Set by [PlayerView].
var driver: LocalPlayer = null

## Whether this is the chase camera rather than the eye (M29): the spectator's
## toggle, and where [code]tools/world_check.sh[/code] stands its chase poses.
var chase := false

## The whole screen's width over height when this is a stacked couch half
## (M29), whose horizontal field of view it keeps; 0 to keep the height, as
## every other view does. See [SplitscreenManager].
var keep_width_aspect := 0.0

## No lean roll (M29, decided at Start M29): Reduced flashing and shake also
## takes the roll off, and turns the fall into a short fade.
var reduced_motion := false

## Every render layer, which is what a camera draws unless it is told otherwise.
const ALL_LAYERS := 0xFFFFF

## Which view's rain this camera draws (M18): one of [constant Weather.VIEW_LAYERS]' bits, set by
## the [PlayerView] that owns the rig. Each view's rain falls on its own layer, so a splitscreen
## pair never sees the other's. A rig with no view draws the first view's.
var weather_bit := 1 << Weather.VIEW_BIT
## Which view's hands this camera draws (M29): one of [constant Viewmodel.LAYERS]' bits. Set by
## the [PlayerView] that owns the rig, through [method set_viewmodel_bit].
var viewmodel_bit := 1 << Viewmodel.FIRST_BIT
## The hands this eye holds (M29). One a rig, so the killcam's rig shows the killer's.
var viewmodel: Viewmodel

## Seconds the view rides the falling helm before it is let go: the slump, the
## topple and the landing ([RiderFall], at a 0.5 s reseat). The [Killcam] waits
## this long before it opens for a player who died here.
const FALL_S := 0.5
## The fade a Reduced flashing and shake fall takes instead.
const FADE_S := 0.35

var _camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
var _started := false
## Where the chase orbit has settled, kept apart from the camera's own position.
var _third_position := Vector3.ZERO
## Scope progress this frame, 0 riding to 1 fully scoped.
var _blend := 0.0
## Where sway has carried the view this frame, radians.
var _sway := Vector2.ZERO
## The aim this frame, relative to the heading, without sway: what the
## viewmodel and the hands point along.
var _aim := Vector2.ZERO
## The heading and lean this frame, interpolated.
var _heading := 0.0
var _lean := 0.0
## The last two ticks' heading, lean and aim, for interpolating, and the tick
## the newer of them is.
var _from := Vector4.ZERO
var _to := Vector4.ZERO
var _sampled_tick := -1
var _sampled_rider: Rider = null
## How far through a fall the view is, 0 with the rider up, and how dark it has
## faded under Reduced flashing and shake.
var _fall := 0.0
var _fade := 0.0
## The view the rider died looking through, held under Reduced flashing and shake.
var _death_view := Transform3D.IDENTITY
var _death_tick := -1


func _ready() -> void:
	# After TickInterpolator, which runs at the default priority.
	process_priority = 100
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	_camera.fov = 75.0
	# Close enough for the hands (M29): the viewmodel is drawn shrunk toward the
	# eye, inside the nearest fifth of a metre - see [Viewmodel].
	_camera.near = 0.02
	# Far enough for the mountains (M17). See Vista.FAR_PLANE.
	_camera.far = Vista.FAR_PLANE
	add_child(_camera)
	viewmodel = Viewmodel.new()
	viewmodel.name = "Viewmodel"
	viewmodel.rig = self
	viewmodel.layer = viewmodel_bit
	add_child(viewmodel)


## Draw this rig's hands on [param bit], the view's own layer (M29).
func set_viewmodel_bit(bit: int) -> void:
	viewmodel_bit = bit
	if viewmodel != null:
		viewmodel.set_layer(bit)
	_apply_cull_mask()


func setup(p_rider: Rider) -> void:
	rider = p_rider
	_started = false
	_sampled_tick = -1
	_death_tick = -1
	# Whatever the last rider was, it goes back to being drawn: this camera is no
	# longer inside it, and in a killcam the rider it just left is about to be
	# seen from outside.
	_apply_cull_mask()


## Scope progress, for the overlay to fade itself in against.
func scope_blend() -> float:
	return _blend


## Where sway has carried the view, for anything that has to agree with it.
func sway() -> Vector2:
	return _sway


## The aim this frame, relative to the heading, without sway (M29).
func aim() -> Vector2:
	return _aim


## The heading this frame, interpolated (M29).
func heading() -> float:
	return _heading


## Whether this camera is a rider's eye this frame: not the chase camera, and
## not riding a fall.
func is_eye() -> bool:
	return not chase and rider != null and _fall <= 0.0


## How dark a Reduced flashing and shake fall has faded the view, 0 to 1.
func fade() -> float:
	return _fade


func _process(delta: float) -> void:
	if rider == null or not is_instance_valid(rider) or rider.mount == null \
			or rider.mount.rails == null:
		return

	var mount: Mount = rider.mount
	var rifle := rider.rifle
	var tick := NetworkTime.tick if clock_tick < 0 else clock_tick
	var fraction := NetworkTime.tick_factor if clock_tick < 0 else clock_fraction
	_blend = rifle.scope_blend(rider.scope_time)
	# The same clock the sim reads at the fire tick, so the view and the bullet
	# share one sway value. At 60 Hz a 0.37 Hz sine moves by hundredths of a
	# percent a tick, so this needs no interpolating to look smooth.
	_sway = rifle.sway_at(float(tick) / NetworkTime.tickrate,
		rifle.total_sway_scale(rider.scope_time, mount.speed, rider.tuning,
			tick, rider.wounds(), rider.graze_tick, rider.mods, rider.separation_at(tick)))

	_sample(tick, fraction)
	var leading := driver != null and is_instance_valid(driver) and driver.rider == rider \
		and clock_tick < 0
	if leading:
		_aim = driver.view_aim()
	var aim_yaw := _heading + _aim.x + _sway.x
	var aim_pitch := _aim.y + _sway.y

	_follow_fall(tick, delta)
	_apply_cull_mask()

	if chase:
		_chase(aim_yaw, aim_pitch, delta)
		_set_fov(75.0)
		return
	_started = false
	if _fall > 0.0:
		return

	# [b]The mount's place with this frame's heading and lean, times the seat's
	# own eye[/b] - exactly the sim's transform, built from interpolated numbers
	# rather than read off the node, whose rotation netfox lerps as a plain
	# vector and spins through a wrap at the turnaround. See
	# Rider.sight_offset_at, which also carries the seat offset.
	var pose := Transform3D(Basis.from_euler(Vector3(0.0, _heading, _lean)),
		mount.global_position)
	var eye := pose * rider.sight_offset_at(tick)
	var view := Basis.from_euler(Vector3(aim_pitch, aim_yaw, 0.0))
	if not reduced_motion and rider.tuning != null and rider.tuning.lean_max() > 0.0:
		view = view * Basis(Vector3.BACK,
			_lean / rider.tuning.lean_max() * deg_to_rad(lean_roll_deg))
	_camera.global_transform = Transform3D(view, eye)
	_set_fov(rider.rifle_tuning.fov_for(_blend, hip_fov))


## Put a vertical field of view of [param vertical] degrees on the camera: as it
## stands, or for a stacked half as the whole screen's horizontal one.
func _set_fov(vertical: float) -> void:
	if keep_width_aspect > 0.0:
		_camera.keep_aspect = Camera3D.KEEP_WIDTH
		_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(vertical) * 0.5) * keep_width_aspect))
	else:
		_camera.keep_aspect = Camera3D.KEEP_HEIGHT
		_camera.fov = vertical


## The camera's vertical field of view in degrees, whichever way it is kept:
## what the crosshair's gap and the hands' squash are measured against.
func vertical_fov() -> float:
	if _camera == null:
		return 75.0
	if _camera.keep_aspect == Camera3D.KEEP_HEIGHT:
		return _camera.fov
	var viewport := _camera.get_viewport()
	var size := viewport.get_visible_rect().size if viewport != null else Vector2(16.0, 10.0)
	var aspect := size.x / maxf(1.0, size.y)
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(_camera.fov) * 0.5) / aspect))


## Bring the interpolation forward to [param tick] and read this frame's
## heading, lean and aim off it.
func _sample(tick: int, fraction: float) -> void:
	var mount := rider.mount
	var now := Vector4(mount.heading, mount.lean, rider.aim_yaw, rider.aim_pitch)
	if rider != _sampled_rider or _sampled_tick < 0 or tick < _sampled_tick \
			or tick > _sampled_tick + 1:
		_from = now
		_to = now
	elif tick == _sampled_tick + 1:
		_from = _to
		_to = now
	else:
		_to = now
	_sampled_tick = tick
	_sampled_rider = rider
	var f := clampf(fraction, 0.0, 1.0)
	_heading = lerp_angle(_from.x, _to.x, f)
	_lean = lerpf(_from.y, _to.y, f)
	_aim = Vector2(lerp_angle(_from.z, _to.z, f), lerpf(_from.w, _to.w, f))


## The view falls with the body (M29): from the death, the camera rides the
## helm through [RiderFall] until the killcam opens. Under Reduced flashing and
## shake it holds the last view and fades instead.
func _follow_fall(tick: int, delta: float) -> void:
	if chase or rider.is_alive_at(tick) or rider.death_tick < 0:
		_fall = 0.0
		_fade = 0.0
		_death_tick = -1
		return
	if _death_tick != rider.death_tick:
		_death_tick = rider.death_tick
		_death_view = _camera.global_transform
	var since := (float(tick) - float(rider.death_tick)) / NetworkTime.tickrate
	_fall = maxf(since, 0.001)
	if reduced_motion:
		_fade = clampf(since / FADE_S, 0.0, 1.0)
		_camera.global_transform = _death_view
		return
	_fade = 0.0
	var visual := rider.get_node_or_null("Visual") as RiderView
	var head := visual.head_transform() if visual != null else Transform3D.IDENTITY
	if head == Transform3D.IDENTITY:
		_camera.global_transform = _death_view
		return
	# The eye in the helm's frame: where it sits from the head's centre.
	var eye := head * (rider.rifle_tuning.sight_offset - Hitboxes.HEAD_CENTRE)
	var want := Transform3D(head.basis.orthonormalized(), eye)
	_camera.global_transform = _camera.global_transform.interpolate_with(want,
		minf(1.0, 20.0 * delta))


## The chase camera: a damped orbit behind the rider, which the riding view was
## until M29.
func _chase(aim_yaw: float, aim_pitch: float, delta: float) -> void:
	var settled := _started
	if not _started:
		_yaw = aim_yaw
		_pitch = clampf(aim_pitch, deg_to_rad(-30.0), deg_to_rad(25.0))
		_started = true
	else:
		var blend := minf(1.0, aim_damping * delta)
		_yaw = lerp_angle(_yaw, aim_yaw, blend)
		_pitch = lerpf(_pitch, clampf(aim_pitch, deg_to_rad(-30.0), deg_to_rad(25.0)), blend)

	# The seat's own position, so the orbit sits behind the person the camera is
	# following rather than behind the horse - which in 2v2 are 0.7 m apart.
	var pivot := rider.global_position + Vector3(0.0, look_height, 0.0)
	var want := orbit_at(pivot, _yaw, _pitch)
	var move := minf(1.0, position_damping * delta)
	_third_position = _third_position.lerp(want, move) if settled else want
	_camera.global_transform = Transform3D(Basis.IDENTITY, _third_position).looking_at(pivot,
		Vector3.UP)


## Where the chase camera wants to be for a rider whose pivot is [param pivot],
## aiming along [param yaw] and [param pitch] - the orbit before any damping.
## Public so tools/world_check.sh can stand a camera exactly where this one
## stands (M17).
func orbit_at(pivot: Vector3, yaw: float, pitch: float) -> Vector3:
	return pivot + Basis.from_euler(Vector3(pitch, yaw, 0.0)) \
		* Vector3(shoulder_offset, follow_height, follow_distance)


## Draw everything this camera should, and leave out what it is standing in.
##
## [b]The layers, from M29:[/b] 0-1 shared - including every rider's torso and
## legs, so looking down you see your chest, your legs in the stirrups and your
## horse; 2-5 each chair's helm, arms and world rifle, which an eye is inside or
## the viewmodel replaces; 6-7 each horse's banner; 8-9 each horse's plate;
## 10-13 each view's weather; 14-15 each view's hands. Left out of the camera
## rather than hidden from the world (M6): a splitscreen pair has two cameras
## looking at the same meshes.
func _apply_cull_mask() -> void:
	if _camera == null:
		return
	var mask := (ALL_LAYERS & ~Weather.VIEW_LAYERS & ~Viewmodel.LAYERS) | weather_bit
	var eye := not chase and rider != null and rider.mount != null and _fall <= 0.0
	if eye:
		mask |= viewmodel_bit
		mask &= ~MountView.body_layer(rider.target_id())
		if _blend > hide_own_parts_blend:
			mask &= ~MountView.banner_layer(rider.mount.lane)
			mask &= ~MountView.plate_layer(rider.mount.lane)
	elif rider != null and rider.mount != null and _fall > 0.0:
		# Riding a falling helm: inside it.
		mask &= ~MountView.body_layer(rider.target_id())
	if _camera.cull_mask != mask:
		_camera.cull_mask = mask


## Place the camera and the hands now, rather than at this frame's process (M29).
##
## [b]A rig made current inside the tick loop has not run yet that frame[/b]: the killcam opens on
## the host's answer, which arrives inside netfox's loop, so its first frame was drawn from wherever
## the camera was created - the world's origin. Found in a picture of the killer's eyes.
func snap() -> void:
	_process(0.0)
	if viewmodel != null:
		viewmodel._process(0.0)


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
