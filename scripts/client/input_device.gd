extends Node
class_name InputDevice
## One player's hands: the keyboard and mouse, or one pad.
##
## [b]A device is a filter over the action map, not a second set of actions.[/b]
## The naive way to give two local players separate controls is to bind
## everything twice - [code]ride_left[/code] and [code]ride_left_p2[/code] - which
## doubles every binding in [code]project.godot[/code] and guarantees the two
## players end up with subtly different controls the first time one is edited. So
## this reads the bindings that are already there, through
## [method InputMap.action_get_events], and keeps only the events that belong to
## one device: key and mouse events for the keyboard-and-mouse player, and the
## pad events of [b]one pad id[/b] for a pad player. An action that gains an
## event gains it for both players at once, because there is only ever one
## binding.
##
## [b]Nothing here may use the [code]Input.is_action_*[/code] family, and that is
## the whole reason this class exists.[/b] Those are global: with two players
## sitting down, either player's trigger reports as both players' trigger, and
## the bug it makes is not a crash - it is two riders firing at once, which looks
## like a netcode fault and is not one. So every question about an action goes
## through a device, down to [Input]'s per-device primitives:
## [method Input.is_physical_key_pressed], [method Input.is_joy_button_pressed]
## and [method Input.get_joy_axis].
##
## [b]Edges are tracked here, for the same reason.[/b]
## [method Input.is_action_just_pressed] is global too, so [method just_pressed]
## compares against this device's own previous frame. Actions are watched from
## the first time they are asked about, and polled once a frame.
##
## [b]Two frames are kept, not one, and that is the whole correctness of it.[/b]
## A single slot polled in [method _process] cannot answer "since last frame" at
## all: whichever priority the poll runs at, it either overwrites the slot before
## the readers see it - making every edge vanish - or after them, making the
## answer depend on an ordering invariant that the next reader added to this
## project silently breaks. So the poll shifts a two-slot history instead:
## [member _now] is this frame, [member _was] is genuinely the one before, and
## the comparison is independent of when anything else runs. See
## [method just_pressed]; this cost the Enter prompt and the trigger for eleven
## milestones, because every automated path in the suite calls the simulation
## directly and no test had ever produced a press.
##
## The mouse is the one input that exists only once. It belongs to whichever
## player claimed the keyboard, and [method take_mouse_motion] is where that
## player's aim comes from; a pad player aims with a stick instead.

enum Kind {
	## The keyboard and the mouse, together. They are one device because they are
	## one pair of hands, and because a player aiming with the mouse is riding
	## with the keys.
	KEYBOARD,
	## One pad, addressed by Godot's joypad device id.
	PAD,
}

## Buttons a pad may claim or release a chair with.
##
## The face buttons and start, deliberately not "anything at all": a pad resting
## in a bag reports axes, and a stick drifting would seat a player who is not
## there. Back releases, so two pads can take both chairs by freeing the
## keyboard first.
const CLAIM_BUTTONS := [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y,
	JOY_BUTTON_START]
const RELEASE_BUTTON := JOY_BUTTON_BACK

var kind := Kind.KEYBOARD
## Joypad device id, or -1 for the keyboard and mouse.
var pad := -1

## While true this device reports nothing held and no edges, whatever the
## player's hands are doing (v0.13.1).
##
## [b]A gate here rather than a swallowed event, because none of this is read
## off the event queue.[/b] Every question below goes down to
## [method Input.is_physical_key_pressed] and friends - that is the whole reason
## this class exists - so [method Viewport.set_input_as_handled] cannot reach
## riding, firing, readiness, the seat keys or the killcam skip, and a d-pad
## used to walk a menu would steer the horse at the same time.
##
## [b]Gated in [method raw_strength], [method just_pressed] and
## [method _just_joy_pressed], which are the three funnels.[/b] Everything else
## - [method strength], [method pressed], [method axis], [method vector],
## [method wants_in], [method wants_out] - is built out of those, so there is no
## reading that goes round this. [method vector] is the one that would have been
## missed: it reads [method raw_strength] directly, so a gate in
## [method strength] alone would have left the aim stick live under the menu.
##
## [b]The poll keeps running, and it records the hands rather than the
## zeroes.[/b] [method _process] shifts [member _was] and [member _now] through
## [method _held], which does not consult this flag - so a key held down right
## through the pause reads as held-and-already-known the moment the gate lifts,
## and no edge fires on resume. Recording zeroes instead would have made the
## first poll after a resume an edge, which is exactly the shot a player would
## not have asked for. A press made [i]during[/i] the pause is refused all the
## same, because [method just_pressed] is gated as well.
##
## Two existing gates work the same way and stay as they are -
## [code]LocalPlayer._process[/code] drops a keyboard player's trigger while the
## mouse is loose, and [method _input] below ignores mouse motion.
var suspended := false:
	set(value):
		suspended = value
		# Whatever was accumulated on the way into the menu is dropped rather
		# than delivered on the way out: mouse motion is consumed a tick at a
		# time, so a flick that happened to land in the same frame as the
		# keypress would otherwise be applied to the aim on resume.
		_mouse_motion = Vector2.ZERO

## Bumped whenever the action map is edited ([method Bindings.apply], M16), so every device
## drops what it cached and reads the new bindings.
static var map_generation := 0

## action -> the events of that action that belong to this device.
var _bindings := {}
## The [member map_generation] [member _bindings] was read at.
var _read_at := -1
## action -> whether it was pressed the frame before last. The slot
## [method just_pressed] compares against.
var _was := {}
## action -> whether it was pressed when this device was last polled. Shifted
## into [member _was] on the next poll, so the pair always spans two frames.
var _now := {}
## Pad button -> the same, kept apart from the actions above because these are
## not actions: a claim button is asked about by number, before any chair exists
## to bind an action for.
var _joy_was := {}
## Accumulated between ticks rather than sampled per frame: mouse motion arrives
## as events at frame rate, so sampling it per frame would make aim speed depend
## on the frame rate. See [LocalPlayer], which consumes it at tick time.
var _mouse_motion := Vector2.ZERO


static func keyboard() -> InputDevice:
	var device := InputDevice.new()
	device.kind = Kind.KEYBOARD
	device.name = "KeyboardMouse"
	return device


static func for_pad(pad_id: int) -> InputDevice:
	var device := InputDevice.new()
	device.kind = Kind.PAD
	device.pad = pad_id
	device.name = "Pad%d" % pad_id
	return device


func _ready() -> void:
	# Ahead of everything that reads an edge off this device: LocalPlayer latches
	# the trigger in _process, and the arena reads the seat keys. Both are
	# created at run time and so would otherwise poll in tree order, after this.
	#
	# Running first is safe only because the poll shifts two slots rather than
	# overwriting one - see just_pressed. Running first is also what makes the
	# reading a reader gets the state of the frame it is actually in.
	process_priority = -200
	# [b][constant Node.PROCESS_MODE_ALWAYS], because the poll is the gate.[/b]
	# [member suspended] refuses what the readers ask, but the reason no edge
	# fires on the way out is that [method _process] keeps recording the hands
	# while the menu is up - see that member's comment. An offline pause freezes
	# the tree, which stopped this poll, so a trigger held through the pause was
	# an unheld-to-held edge on the first frame after it and fired a shot nobody
	# asked for. Online never showed it, because an online pause freezes nothing
	# (v0.13.2).
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	# Shift, do not overwrite: this frame's reading becomes the comparison for
	# the next frame, and the previous one is what the readers are compared
	# against now.
	for action: StringName in _now.keys():
		_was[action] = _now[action]
		# [member suspended] deliberately not applied here: see its comment.
		# The poll records the hands, the readers below are what is gated.
		_now[action] = _held(action)


func _input(event: InputEvent) -> void:
	# Only the player holding the mouse, and only while the game has it. Riding
	# carries on when the cursor is handed back - freezing a rider mid-pass
	# because somebody reached for the mouse would be worse - but the motion of
	# a cursor being used as a cursor is not aim.
	if suspended or kind != Kind.KEYBOARD or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		# [b]The screen's counts, not the viewport's (M29).[/b] [code]relative[/code] is scaled by the
		# content scale, so the same hand would turn the view by a different amount in a window and
		# full screen; a sensitivity on Counter-Strike's scale is degrees per count and nothing else.
		_mouse_motion += (event as InputEventMouseMotion).screen_relative


func is_keyboard() -> bool:
	return kind == Kind.KEYBOARD


## Whether this device is the same hands as [param other].
func same_as(other: InputDevice) -> bool:
	return other != null and other.kind == kind and (kind != Kind.PAD or other.pad == pad)


## Mouse motion since it was last taken, without taking it (M29): what the view adds to the aim the
## last tick sampled, so it turns the frame the mouse moves.
func peek_mouse_motion() -> Vector2:
	return _mouse_motion


## Mouse motion since this was last asked, in counts. Zero for a pad.
func take_mouse_motion() -> Vector2:
	var motion := _mouse_motion
	_mouse_motion = Vector2.ZERO
	return motion


## Whether this device is currently holding [param action].
func pressed(action: StringName) -> bool:
	return strength(action) > 0.0


## Whether this device pressed [param action] since the last frame.
func just_pressed(action: StringName) -> bool:
	if not _now.has(action):
		# Watched from the first question, and answered false for this frame: a
		# device that has never been polled has no previous frame to compare
		# with, and guessing "not pressed before" would fire every key that
		# happened to be down the moment a menu appeared.
		_now[action] = _held(action)
		_was[action] = _now[action]
		return false
	if suspended:
		return false
	# Both readings come from the poll, never from Input at this moment: asking
	# again here would read the same frame as _now and compare a value with
	# itself. The poll is also unconditional, which is what keeps a click that
	# only recaptured the cursor from arriving as a shot the frame after - see
	# TournamentGrounds._unhandled_input and LocalPlayer._process.
	return bool(_now[action]) and not bool(_was[action])


## How hard [param action] is held, 0 to 1, with the action's own deadzone
## applied.
func strength(action: StringName) -> float:
	var deadzone := InputMap.action_get_deadzone(action) if InputMap.has_action(action) else 0.0
	var raw := raw_strength(action)
	return 0.0 if raw < deadzone else raw


## [method strength] without the deadzone, which is what a two-axis reading needs
## before it can apply a round one. See [method vector].
func raw_strength(action: StringName) -> float:
	return 0.0 if suspended else _raw_held(action)


## [method raw_strength] without the suspension gate: what this device's events
## actually say right now.
##
## [b]The one place the gate is not applied, and everything else funnels through
## here.[/b] [method strength] is a deadzone over it, [method axis] and
## [method vector] are built from both, and [method pressed] from
## [method strength] - so suspending at this single point suspends every reading
## in the class, and the poll can still see past it.
func _raw_held(action: StringName) -> float:
	var best := 0.0
	for event: InputEvent in _bindings_for(action):
		best = maxf(best, _event_strength(event))
		if best >= 1.0:
			break
	return best


## Whether [param action] is held, suspension ignored. What the poll records.
func _held(action: StringName) -> bool:
	var deadzone := InputMap.action_get_deadzone(action) if InputMap.has_action(action) else 0.0
	var raw := _raw_held(action)
	return raw >= deadzone and raw > 0.0


## One axis from two actions, as [method Input.get_axis] does it.
func axis(negative: StringName, positive: StringName) -> float:
	return strength(positive) - strength(negative)


## Two axes from four actions, with a round deadzone.
##
## [b]Round rather than per-axis, which matters on a stick and not on keys.[/b]
## Deadzoning each axis separately makes a stick pushed diagonally snap to the
## nearest cardinal at low deflection, which on an aim stick reads as the aim
## catching. This is [method Input.get_vector]'s own treatment, reimplemented
## here because that one cannot be asked about a single pad.
func vector(negative_x: StringName, positive_x: StringName,
		negative_y: StringName, positive_y: StringName) -> Vector2:
	var raw := Vector2(
		raw_strength(positive_x) - raw_strength(negative_x),
		raw_strength(positive_y) - raw_strength(negative_y))
	var deadzone := 0.25 * (
		_deadzone(negative_x) + _deadzone(positive_x)
		+ _deadzone(negative_y) + _deadzone(positive_y))
	var length := raw.length()
	if length <= deadzone:
		return Vector2.ZERO
	if length > 1.0:
		return raw / length
	# Re-spread what is left of the range over 0..1, so the first movement past
	# the deadzone is a small one rather than a jump to the deadzone's width.
	return raw * (inverse_lerp(deadzone, 1.0, length) / length)


## Whether this device is asking to take a chair. See [constant CLAIM_BUTTONS].
func wants_in() -> bool:
	if kind == Kind.KEYBOARD:
		return just_pressed(&"local_join")
	for button: int in CLAIM_BUTTONS:
		if _just_joy_pressed(button):
			return true
	return false


## Whether this device is asking to give one up.
func wants_out() -> bool:
	if kind == Kind.KEYBOARD:
		return just_pressed(&"local_join")
	return _just_joy_pressed(RELEASE_BUTTON)


## Whether this device is still there to be read. A pad unplugged mid-match
## stops answering; the keyboard is always present.
func is_connected_device() -> bool:
	return kind == Kind.KEYBOARD or Input.get_connected_joypads().has(pad)


## Short enough for a lobby line and a HUD corner.
func describe() -> String:
	return describe_spec(to_spec())


## The same, without building a device to ask.
##
## [b]Static because an [InputDevice] is a [Node].[/b] Making one to read its
## name and dropping it leaks it - Node is not reference counted - and the boot
## screen redraws its report on every status change.
static func describe_spec(spec: Dictionary) -> String:
	if int(spec.get("kind", Kind.KEYBOARD)) != Kind.PAD:
		return "keyboard + mouse"
	var pad_id := int(spec.get("pad", 0))
	var pad_name := Input.get_joy_name(pad_id)
	if pad_name == "":
		return "pad %d (not connected)" % (pad_id + 1)
	return "pad %d — %s" % [pad_id + 1, pad_name]


## This device as something that survives a scene change.
##
## Changing scenes in Godot frees the lobby and everything in it, so the claim a
## player made there cannot be carried over as a node. It travels as two numbers
## instead and the arena builds the device again. Same reasoning as
## [member NetClock.requested_practice].
func to_spec() -> Dictionary:
	return {"kind": kind, "pad": pad}


static func from_spec(spec: Dictionary) -> InputDevice:
	if int(spec.get("kind", Kind.KEYBOARD)) == Kind.PAD:
		return for_pad(int(spec.get("pad", 0)))
	return keyboard()


## Every connected pad, plus the keyboard and mouse, as devices nobody has
## claimed yet. What the lobby offers.
static func available() -> Array[InputDevice]:
	var devices: Array[InputDevice] = [keyboard()]
	for pad_id in Input.get_connected_joypads():
		devices.append(for_pad(pad_id))
	return devices


# --- The filter ---

func _deadzone(action: StringName) -> float:
	return InputMap.action_get_deadzone(action) if InputMap.has_action(action) else 0.0


## The events of [param action] that this device can produce, cached.
##
## Cached rather than walked every frame because this runs for a dozen actions a
## tick. The Bindings page (M16) edits the map - from the pause menu too, mid-match - and bumps
## [member map_generation], which empties the cache here.
func _bindings_for(action: StringName) -> Array:
	if _read_at != map_generation:
		_bindings.clear()
		_read_at = map_generation
	if _bindings.has(action):
		return _bindings[action]
	var mine: Array = []
	if InputMap.has_action(action):
		for event: InputEvent in InputMap.action_get_events(action):
			if _is_mine(event):
				mine.append(event)
	_bindings[action] = mine
	return mine


func _is_mine(event: InputEvent) -> bool:
	if kind == Kind.KEYBOARD:
		return event is InputEventKey or event is InputEventMouseButton
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


## How hard one bound event is being held, 0 to 1, on this device only.
func _event_strength(event: InputEvent) -> float:
	if event is InputEventKey:
		var key := event as InputEventKey
		# Physical first, so a binding made on QWERTY still lands under the same
		# finger on AZERTY - which is how project.godot stores these.
		var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		return 1.0 if code != KEY_NONE and Input.is_physical_key_pressed(code) else 0.0
	if event is InputEventMouseButton:
		return 1.0 if Input.is_mouse_button_pressed(
			(event as InputEventMouseButton).button_index) else 0.0
	if event is InputEventJoypadButton:
		return 1.0 if Input.is_joy_button_pressed(
			pad, (event as InputEventJoypadButton).button_index) else 0.0
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		var value := Input.get_joy_axis(pad, motion.axis)
		# An axis event names a direction as well as an axis, so a stick pulled
		# the other way is not this action at all. Triggers rest at -1 on some
		# pads and 0 on others; Godot's own normalisation has already made both
		# read as 0 by the time get_joy_axis answers.
		if signf(value) != signf(motion.axis_value):
			return 0.0
		return minf(absf(value), 1.0)
	return 0.0


## An edge on one pad button, by number.
##
## [b]Latched on the call rather than in [method _process][/b], because these are
## asked about from the lobby for a device that may not be in the tree yet - a
## pad offered to a player who has not claimed it is not processing anything.
## That makes two calls in one frame answer differently, which is why there is
## exactly one caller per button.
func _just_joy_pressed(button: int) -> bool:
	if kind != Kind.PAD:
		return false
	var now := Input.is_joy_button_pressed(pad, button)
	var before := bool(_joy_was.get(button, false))
	# Latched even while suspended, and then refused. Not latching would make
	# the Start press that opened a menu read as an edge the moment it closed,
	# which is the one button this gate is most likely to be holding.
	_joy_was[button] = now
	if suspended:
		return false
	return now and not before
