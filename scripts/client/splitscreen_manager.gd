extends CanvasLayer
class_name SplitscreenManager
## The screen, divided: one [PlayerView] per local player, and the devices that
## drive them.
##
## [b]Top and bottom by default from M29, side by side as a setting[/b]
## ([member GameSettings.couch_split]), and either way it is arithmetic about the
## scope. [member Camera3D.fov] is vertical under [constant Camera3D.KEEP_HEIGHT],
## so a viewport's height is what maps degrees to pixels: two halves of 640x800
## side by side keep the full screen's vertical 75 degrees over 800 px, and a
## rider at 500 m is exactly as tall as in single player. M6 refused to stack the
## halves for that reason - at the same vertical field of view a 1280x400 half
## halves the silhouette's pixels.
##
## [b]Stacked halves keep the full screen's horizontal field of view instead[/b]
## ([constant Camera3D.KEEP_WIDTH], set through [method PlayerView.set_stacked]):
## about 102 degrees across a 1280 px half at the default hip, which is the full
## screen's degrees per pixel - so a rider's height in pixels is the full
## screen's too, at the hip and through the glass. What stacking costs is
## height: about 42 degrees tall at the hip. M29 made it the default because
## first person wants the width.

## [b]It owns the views and the roster, and nothing else.[/b] Which chair a
## player sits in is the simulation's business ([SeatTable]); which half of the
## screen they see it through is this one's.
##
## [b]A [CanvasLayer] holding a [Control], rather than a Control.[/b] The arena
## is a [Node3D], and a Control parented to one is never given a rect to anchor
## against - it sits at zero by zero for the life of the scene, which draws
## nothing at all and looks exactly like a broken camera. A CanvasLayer is what
## gives its children the viewport to measure themselves against, which is why
## the [Hud] and the scope overlay are ones too. The layer is negative so the
## windows stay underneath every readout drawn over them.

## Pixels between the two halves. Enough to read as a divider at 1280x800 and
## not enough to cost either player anything.
const DIVIDER := 3.0
const DIVIDER_COLOUR := Color(0.04, 0.04, 0.05)
## Beneath every CanvasLayer that draws a readout over the arena.
const LAYER := -1

## Fired when a view's player asks for a different chair, with the target id.
signal seat_requested(target: int, slot: int)
## Fired when a view's player says they are ready.
signal ready_declared(slot: int)
## Fired when either player asks to cut a killcam short.
signal skip_requested()

var sim: MatchSim

var _views: Array[PlayerView] = []
var _devices: Array[InputDevice] = []
## What this machine's players have dialled in (v0.13.1). One set for the
## machine: there is one mouse and one pair of speakers, and the pause menu is
## shared for the same reason.
var _settings: GameSettings
## Full-rect Control the halves are laid out in.
var _root: Control
var _row: BoxContainer
## Whether the HUDs have been fitted to the width they ended up at.
var _fitted := false
## Which device drives each window (M20): a tourney's couch entrants ride in its order, and a
## benched player's window gives way to the rider's. The identity until somebody says otherwise.
var _order: Array[int] = []
var _seam: ColorRect


## Build one view per entry in [param specs], each driven by the device that
## entry names. One spec is single player; two is splitscreen.
func setup(p_sim: MatchSim, specs: Array, render_scale: float = 1.0,
		settings: GameSettings = null) -> void:
	sim = p_sim
	_settings = settings if settings != null else GameSettings.new()
	name = "Splitscreen"
	layer = LAYER

	_root = Control.new()
	_root.name = "Screen"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_row = BoxContainer.new()
	_row.name = "Halves"
	_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override(&"separation", roundi(DIVIDER))
	_root.add_child(_row)

	var wanted := maxi(1, mini(specs.size(), Hitboxes.SEATS_PER_MOUNT))
	for slot in wanted:
		# Each device is a node, because it tracks its own edges a frame at a
		# time. Parented to the manager rather than to the view so that a device
		# keeps answering while its view is being rebuilt.
		var device := InputDevice.from_spec(specs[slot] as Dictionary)
		add_child(device)
		_devices.append(device)

		var view := PlayerView.new()
		_row.add_child(view)
		view.setup(sim, slot, device, render_scale, _settings)
		_views.append(view)

	if wanted > 1:
		# A seam, so the two halves do not read as one wide picture with a join
		# in it. Drawn over the gap the separation leaves rather than between the
		# viewports, which cannot have a sibling.
		var seam := ColorRect.new()
		_seam = seam
		seam.name = "Seam"
		seam.color = DIVIDER_COLOUR
		seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(seam)
	_lay_out()

	for slot in _views.size():
		_order.append(slot)
	sim.local_rider_assigned.connect(_on_local_rider_assigned)
	# A chair claimed before this node existed has already fired the signal.
	for slot in sim.local_riders.size():
		if slot < _views.size():
			_views[slot].bind(sim.local_riders[slot])

	print("[split] %d local player(s): %s" % [
		wanted, ", ".join(_devices.map(func(d: InputDevice) -> String: return d.describe()))])


func _process(_delta: float) -> void:
	# Fitted once the container has a width. Doing it in setup would measure a
	# Control the tree has not laid out yet, and every HUD would be scaled
	# against a size of zero.
	if not _fitted and _root != null and _root.size.x > 0.0:
		_fitted = true
		for view: PlayerView in _views:
			view.fit_hud()
	# A stacked half keeps the whole screen's horizontal field of view (M29),
	# which depends on the window's shape, so it is handed down every frame.
	if _root != null and _root.size.y > 0.0:
		var whole := _root.size.x / _root.size.y
		for view: PlayerView in _views:
			view.set_stacked(whole if stacked() else 0.0)

	_read_keys()


## Each player's own keys, read off their own device.
##
## [b]Nothing here may go through [method Input.is_action_just_pressed].[/b] It
## is global, so one player pressing ready would ready both chairs, one player
## skipping a killcam would skip it for both, and a seat key would move whichever
## player the arena looked at first. Every edge below is this device's own.
func _read_keys() -> void:
	for slot in _views.size():
		if not _views[slot].visible:
			continue
		var device := device_for(slot)
		if device == null or not device.is_connected_device():
			continue
		if device.just_pressed(&"match_ready"):
			ready_declared.emit(slot)
		if device.just_pressed(&"killcam_skip"):
			skip_requested.emit()
		# The chase camera, for a player watching somebody else (M29).
		if device.just_pressed(&"view_toggle"):
			_views[slot].toggle_chase()
		# The roster, by number on a keyboard and by cycling on a pad. A pad has
		# no number row, and a player who cannot change chairs cannot take the
		# one the milestone is about.
		for i in SeatTable.TARGETS.size():
			if device.just_pressed(StringName("seat_%d" % (i + 1))):
				seat_requested.emit(SeatTable.TARGETS[i], slot)
				break
		if device.just_pressed(&"seat_cycle"):
			var next := _next_free_seat(slot)
			if next >= 0:
				seat_requested.emit(next, slot)


## The next chair this player could move to, walking up from the one they are in
## and wrapping. Refused chairs are the host's business; this only has to avoid
## offering the one they are already sitting in.
func _next_free_seat(slot: int) -> int:
	if slot >= _views.size() or sim == null:
		return -1
	var from := _views[slot].target_id()
	var count := SeatTable.TARGETS.size()
	for step in range(1, count + 1):
		var target := (maxi(from, 0) + step) % count
		if target == from:
			continue
		if not SeatTable.is_offered(target, sim.rules.team_size if sim.rules != null else 1):
			continue
		if sim.seats.is_free(target):
			return target
	return -1


func _on_local_rider_assigned(rider: Rider, slot: int) -> void:
	if slot >= _views.size():
		# A chair was claimed for a player this machine is not showing. That
		# means the seat request and the number of views have got out of step,
		# which would leave a rider nobody can drive, so it is said out loud.
		push_warning("[split] seated slot %d with only %d view(s)" % [slot, _views.size()])
		return
	_views[slot].bind(rider)
	print("[split] player %d riding lane %s %s" % [
		slot + 1, RailsPath.lane_name(rider.lane),
		Hitboxes.seat_name(Hitboxes.seat_of_target(rider.target_id()))])


## The views, left to right. What the killcam borrows and the arena reads.
func views() -> Array[PlayerView]:
	return _views


## How many players are at this machine.
func count() -> int:
	return _views.size()


## The device driving [param slot], or null.
func device_for(slot: int) -> InputDevice:
	var which: int = _order[slot] if slot < _order.size() else slot
	return _devices[which] if which < _devices.size() else null


## Ride in [param order] (M20): window [i]i[/i] is driven by player [code]order[i][/code]'s device,
## and a window past the end is a benched player's, hidden, so the rider's takes the screen. Each
## window that keeps a rider is rebound, so its hands are the new player's at once.
func set_lineup(order: Array[int]) -> void:
	_order.clear()
	for slot in _views.size():
		_order.append(order[slot] if slot < order.size() else slot)
	for slot in _views.size():
		var view := _views[slot]
		view.visible = slot < maxi(1, order.size())
		view.device = device_for(slot)
		if view.rider != null and is_instance_valid(view.rider) and view.visible:
			view.bind(view.rider)
		view.fit_hud.call_deferred()
	if _seam != null:
		_seam.visible = order.size() > 1
	_lay_out()
	print("[split] lineup %s" % str(order))


## Take every local player's hands off the controls, or give them back
## (v0.13.1).
##
## [b]Every device at this machine, from one key.[/b] The pause menu is shared -
## one window, one menu, either player opens it - so suspending one half of a
## sofa and leaving the other riding would be worse than not suspending at all.
## See [member InputDevice.suspended] for why swallowing the event cannot do
## this job.
func set_input_suspended(value: bool) -> void:
	for device: InputDevice in _devices:
		if device != null:
			device.suspended = value


## Whether this machine's hands are off the controls.
func input_suspended() -> bool:
	for device: InputDevice in _devices:
		if device != null and device.suspended:
			return true
	return false


## Put the settings a player dialled in onto every window (v0.13.1). See
## [method PlayerView.apply_settings].
func apply_settings(settings: GameSettings) -> void:
	if settings != null:
		_settings = settings
	for view: PlayerView in _views:
		view.apply_settings(settings)
	_lay_out()


## Whether the halves are stacked: two players riding, and the couch split
## setting says top and bottom (M29).
func stacked() -> bool:
	var riding := 0
	for view: PlayerView in _views:
		if view.visible:
			riding += 1
	return riding > 1 and _settings != null \
		and _settings.couch_split == GameSettings.CouchSplit.TOP_AND_BOTTOM


## Stack the halves or put them side by side, and run the seam between them.
func _lay_out() -> void:
	if _row == null:
		return
	var vertical := stacked()
	_row.vertical = vertical
	if _seam != null:
		_seam.anchor_left = 0.0 if vertical else 0.5
		_seam.anchor_right = 1.0 if vertical else 0.5
		_seam.anchor_top = 0.5 if vertical else 0.0
		_seam.anchor_bottom = 0.5 if vertical else 1.0
		_seam.offset_left = 0.0 if vertical else -DIVIDER * 0.5
		_seam.offset_right = 0.0 if vertical else DIVIDER * 0.5
		_seam.offset_top = -DIVIDER * 0.5 if vertical else 0.0
		_seam.offset_bottom = DIVIDER * 0.5 if vertical else 0.0
	for view: PlayerView in _views:
		view.fit_hud.call_deferred()


## Whether any local player is aiming with the mouse. What decides whether the
## arena captures the cursor.
func uses_mouse() -> bool:
	for device: InputDevice in _devices:
		if device != null and device.is_keyboard():
			return true
	return false


## A line to every half.
func say(text: String) -> void:
	for view: PlayerView in _views:
		view.say(text)
