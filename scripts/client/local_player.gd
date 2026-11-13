extends Node
class_name LocalPlayer
## Turns one player's input into the rider's input, and pulls the trigger.
##
## Attached by the client layer to whichever [Rider] the local peer owns. It is
## the only thing that writes [member Rider.input], which is what keeps the sim
## free of input polling (docs/DESIGN.md, the strict [code]sim/[/code] boundary).
##
## [b]Two different clocks, deliberately.[/b]
## [br]- Riding input is sampled on [signal _NetworkTime.before_tick_loop], so
##   exactly one sample feeds each 60 Hz tick. Mouse motion arrives as events at
##   frame rate, so it is accumulated and consumed at tick time; sampling it per
##   frame would make aim speed depend on frame rate.
## [br]- The trigger is pulled on [signal _NetworkTime.after_tick_loop], which is
##   [b]not[/b] interchangeable. By then netfox's rollback has simulated up to
##   [code]NetworkTime.tick - 1[/code] and the rider carries the state the host
##   files under [code]NetworkTime.tick[/code] - so the shooter and the host
##   resolve the shot against the same tick of the rider's life. See
##   [method MatchSim.fire].
##
## [b]Every reading comes from one [InputDevice], and none from [Input].[/b] That
## is the M6 change and it is not cosmetic: [code]Input.get_axis[/code] and
## [code]Input.is_action_just_pressed[/code] are global, so with two players
## sitting down either player's throttle would drive both horses and either
## trigger would fire both rifles. The device is a filter over the same bindings;
## see [InputDevice] for why that beats a second set of actions.

## Degrees of aim per 1000 units of mouse motion.
@export var mouse_sensitivity := 12.0
## Degrees per second of aim from a fully deflected stick.
@export var stick_sensitivity := 180.0
## Extra multiplier on aim speed while scoped, on top of the zoom-proportional
## scaling below. 1.0 keeps the view travelling the same distance across the
## screen for the same input whether scoped or not, which is what most players
## expect from a sniper; below 1.0 makes the scope deliberately heavier.
@export var scoped_aim_multiplier := 1.0

## The player's hip field of view in degrees, or 0 for the rifle's own
## (v0.13.1). Set by [PlayerView] alongside the two sensitivities above, because
## all three decide the same thing: how far the view travels for a given flick.
var hip_fov := 0.0
## Pitch the other way (M14, Settings › Controls).
var invert_y := false
## Scope on a press and off on the next, instead of held (M14). Set by [PlayerView] with the rest.
var scope_toggle := false
## Whether a toggled scope is up.
var _scope_latched := false

## How long a trigger pull is held for while the bolt finishes cycling, in
## ticks. 6 is a tenth of a second.
##
## Only the bolt is buffered, never the snap window: the bolt is a mechanical
## cooldown, so making a player pull again for it is friction with nothing
## skilful in it, while the window is the skill and is timed from the scope-in
## regardless of when the trigger was pulled. A buffered shot that lands outside
## the window is a shot fired late, and the cone ring says so.
const FIRE_BUFFER_TICKS := 6

var rider: Rider
var sim: MatchSim
var assist: AimAssist
## The hands driving this rider. One device, never shared with another player.
var device: InputDevice

var _aim_yaw := 0.0
var _aim_pitch := 0.0
## Tick a trigger pull is still waiting on the bolt from, or -1.
var _fire_wanted_tick := -1


func setup(p_rider: Rider, p_sim: MatchSim, p_device: InputDevice = null) -> void:
	rider = p_rider
	sim = p_sim
	# Falls back to the keyboard and mouse, which is what a single player on a
	# machine that never asked about devices is holding.
	device = p_device if p_device != null else InputDevice.keyboard()
	if device.get_parent() == null:
		add_child(device)
	_aim_yaw = rider.aim_yaw
	_aim_pitch = rider.aim_pitch
	assist = AimAssist.with_tuning(rider.rails, rider.rifle_tuning)


func _ready() -> void:
	NetworkTime.before_tick_loop.connect(_sample)
	# Connected after NetworkRollback's own after_tick_loop handler, because
	# this node is created at run time and that one is an autoload. That
	# ordering is what makes the rider's state current when the shot resolves.
	NetworkTime.after_tick_loop.connect(_shoot)


func _exit_tree() -> void:
	if NetworkTime.before_tick_loop.is_connected(_sample):
		NetworkTime.before_tick_loop.disconnect(_sample)
	if NetworkTime.after_tick_loop.is_connected(_shoot):
		NetworkTime.after_tick_loop.disconnect(_shoot)


## Latched here rather than polled at tick time: at any frame rate above the
## tick rate some frames run no tick loop at all, and a trigger pull in one of
## those would simply be lost.
func _process(_delta: float) -> void:
	# Not while the mouse has been handed back, for the player holding it:
	# riding carries on - freezing a rider mid-pass because someone reached for
	# the mouse would be worse - but the click that recaptures the cursor must
	# not also be a shot.
	#
	# Only for that player. A pad player's trigger has nothing to do with where
	# the cursor is, and in splitscreen the two share a window: pausing one
	# player's rifle because the other one reached for the mouse would be the
	# couch equivalent of a dropped packet.
	if device.is_keyboard() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	# A second has no trigger. The sim refuses the shot anyway
	# ([method MatchSim.can_fire]), but latching a pull it can never spend would
	# leave the buffer ticking down for nothing every time the player pressed it.
	if rider != null and not rider.holds_rifle_at(NetworkTime.tick):
		return
	if device.just_pressed(&"fire"):
		_fire_wanted_tick = NetworkTime.tick


func _sample() -> void:
	# Authority over the input node, not the rider: the rider belongs to the
	# host for its whole life. See RiderInput.
	if rider == null or not rider.input.is_multiplayer_authority():
		return

	rider.input.throttle = device.axis(&"ride_brake", &"ride_sprint")
	# The tilt is always on the rider's left, so "left" means "toward the tilt"
	# on both lanes and this needs no per-lane flip.
	rider.input.strafe = device.axis(&"ride_left", &"ride_right")
	# "Lean in" is one roll on every pass, because riders swap sides at the
	# turnaround rather than riding back down their own: the barrier is on the
	# rider's left all match, so this needs no per-pass flip. See
	# [method RailsPath.side_for].
	rider.input.lean = device.axis(&"ride_lean_out", &"ride_lean_in")
	# For a rifle carrier this is the scope coming up; for a second it raises the
	# spyglass instead, and freezes the plate where it stands. One input, because
	# it is the same gesture: bring the instrument to the eye. See
	# [method Rider.glass_up_at].
	if scope_toggle:
		# A press flips it. The unscope-to-cycle rule is unchanged: the bolt works when the scope
		# comes down, and with a toggle that is the second press.
		if device.just_pressed(&"scope"):
			_scope_latched = not _scope_latched
		rider.input.scope = _scope_latched
	else:
		_scope_latched = false
		rider.input.scope = device.pressed(&"scope")

	_advance_aim()
	rider.input.aim_yaw = _aim_yaw
	rider.input.aim_pitch = _aim_pitch


func _shoot() -> void:
	if rider == null or sim == null or _fire_wanted_tick < 0:
		return
	if NetworkTime.tick - _fire_wanted_tick > FIRE_BUFFER_TICKS:
		# Waited out the buffer: the bolt was not going to clear in time, and
		# holding the request any longer would fire a shot the player no longer
		# asked for.
		_fire_wanted_tick = -1
		return
	if not rider.input.is_multiplayer_authority():
		return
	if sim.fire(rider):
		_fire_wanted_tick = -1
		return
	# A chamber that is spent with the scope still up is not a bolt about to
	# clear: no amount of buffering changes it, because the cycle does not even
	# start until the player comes off the scope. Dropped now rather than
	# retried for six ticks, which also makes the dry click one per press.
	if rider.spent_and_scoped():
		_fire_wanted_tick = -1


func _advance_aim() -> void:
	var tick_delta := NetworkTime.ticktime

	# Scale with the zoom, so the view travels the same distance across the
	# screen for the same input and a flick learned at the hip still works
	# scoped.
	var scale := 1.0
	if rider.rifle_tuning != null:
		var blend := rider.rifle.scope_blend(rider.scope_time)
		scale = rider.rifle_tuning.aim_scale_for(blend, hip_fov) \
			* lerpf(1.0, scoped_aim_multiplier, blend)

	# Mouse: a fixed amount of aim per unit of motion, frame rate independent.
	# Accumulated by the device between ticks, and nothing at all for a pad
	# player - the mouse exists once and belongs to whoever claimed it.
	var motion := device.take_mouse_motion()
	var wanted := Vector2(
		-deg_to_rad(motion.x * mouse_sensitivity * 0.001),
		-deg_to_rad(motion.y * mouse_sensitivity * 0.001),
	)

	# Stick: a rate, so it has to be scaled by the tick it feeds.
	var stick := device.vector(&"aim_left", &"aim_right", &"aim_up", &"aim_down")
	if stick != Vector2.ZERO:
		var rate := deg_to_rad(stick_sensitivity) * tick_delta
		wanted -= stick * rate
	if invert_y:
		wanted.y = -wanted.y

	wanted *= scale

	# Magnetism, on this machine only and before the aim becomes input. See
	# AimAssist for why that is the only place it can go.
	#
	# [b]A second gets none of it.[/b] Magnetism exists to make a rifle hittable
	# on a thumbstick; a second is pointing a plate and a glass, and sticking its
	# aim to the enemy's chest would fight it every time it tried to cover its
	# own primary's head.
	var aim := Vector2(_aim_yaw, _aim_pitch)
	if assist != null and sim != null and rider.holds_rifle_at(NetworkTime.tick):
		aim = assist.adjust(rider, sim.mounts, aim, wanted, tick_delta)
	else:
		aim += wanted

	# Clamped here as well as in the sim: the sim's clamp is what authority
	# enforces, this one stops the local value drifting past it and then
	# feeling dead until it winds back.
	#
	# By the instrument, not by the rifle (M7): a second holding the plate may
	# bring it to the plate's own arc, and clamping to a rifle's pitch here would
	# leave the simulation willing to swing a plate the player cannot ask for.
	# See Rider.clamped_aim_at.
	var clamped := rider.clamped_aim_at(aim.x, aim.y, NetworkTime.tick)
	_aim_yaw = clamped.x
	_aim_pitch = clamped.y
