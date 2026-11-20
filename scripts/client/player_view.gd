extends SubViewportContainer
class_name PlayerView
## One local player's window on the arena: a viewport, a camera, a scope and a
## HUD, all belonging to one pair of hands.
##
## [b]Everything that used to be "the" camera is now one of these.[/b] Until M6
## the arena held a [CameraRig], a [ScopeController] and a [Hud], and they were
## the client layer - because a machine had one player and that was a safe thing
## to assume. A splitscreen pair makes each of them a per-player thing, and this
## is where a player's set of them lives, with the one input device they are
## driven by.
##
## [b]Rendered through a [SubViewport], and in single player too.[/b] A
## splitscreen half has to be its own render target, and the alternative - the
## one view on the root viewport and two views in subviewports - is two rendering
## paths, where the one a person plays most is the one the splitscreen tests
## never touch. So there is one path: one player is one view filling the window.
## The cost is a full-screen blit; the saving is that the only configuration M5's
## verified game can be played under is the one M6's checks exercise.
##
## [b]The world is shared, deliberately.[/b] [member SubViewport.own_world_3d]
## stays false, so both halves draw the same arena, the same mounts and the same
## tracers - and the simulation knows nothing about any of it. The one thing that
## differs between the halves is which camera is looking and what it leaves out;
## see [method MountView.body_layer].

const HUD_SCENE := preload("res://scenes/ui/hud.tscn")

## Which of this machine's players this view belongs to. Slot 0 is on the left.
var slot := 0
## The hands driving it. Never shared with another view: see [InputDevice].
var device: InputDevice
## The chair it is looking out of, or null while waiting for one.
var rider: Rider

## What this player dialled in (v0.13.1). The live object the arena holds, not
## a copy: a slider moved in the pause menu has to reach the camera that is
## already up.
var settings: GameSettings

var _sim: MatchSim
var _viewport: SubViewport
var _rig: CameraRig
var _scope: ScopeController
var _hud: Hud
var _player: LocalPlayer
## The rig a killcam borrows this window with, built on first use.
var _replay_rig: CameraRig
## The line over a replay, built on first use.
var _caption: Label


func setup(p_sim: MatchSim, p_slot: int, p_device: InputDevice, render_scale: float = 1.0,
		p_settings: GameSettings = null) -> void:
	_sim = p_sim
	slot = p_slot
	device = p_device
	settings = p_settings if p_settings != null else GameSettings.new()
	name = "View%d" % (slot + 1)

	stretch = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The container must not eat the events the arena reads its keys from. There
	# is nothing clickable in a view - the HUD is a readout - so this costs
	# nothing and stops a stray press being swallowed by whichever half of the
	# screen the cursor happens to be over.
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_viewport = SubViewport.new()
	_viewport.name = "Viewport"
	# Project settings configure the root viewport only, so everything the
	# renderer decision in docs/DESIGN.md is about has to be restated here or a
	# splitscreen half would quietly be drawn without it. MSAA is the one that
	# matters most: the whole art direction is a silhouette read at 500 m.
	_viewport.msaa_3d = SettingsApply.msaa()
	_viewport.scaling_3d_scale = render_scale
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# This viewport is a window on the world, not a place input arrives: the
	# devices are polled directly, and the arena's keys are read in the main
	# tree. Handling input locally here would give the half under the cursor a
	# second opinion about every event.
	_viewport.handle_input_locally = false
	_viewport.gui_disable_input = true
	add_child(_viewport)

	# A camera from the first frame, so a player still waiting for a chair sees
	# the arena rather than a grey void. [b]The cinematic one (M29)[/b]: until
	# then it was lane A's rider, and in first person that is standing in
	# somebody else's head.
	var waiting := AttractRig.new()
	waiting.name = "CameraRig"
	waiting.sim = _sim
	_rig = waiting
	_rig.weather_bit = weather_bit()
	_viewport.add_child(_rig)
	_rig.set_viewmodel_bit(viewmodel_bit())

	_scope = ScopeController.new()
	_scope.name = "Scope"
	_scope.sim = _sim
	_scope.settings = settings
	_viewport.add_child(_scope)
	# The field of view applies from the first frame, before anybody has a
	# chair: somebody waiting on the line is looking at the arena through the
	# camera this builds.
	_apply_settings()

	_hud = HUD_SCENE.instantiate()
	_viewport.add_child(_hud)
	_hud.setup(_sim, slot)
	# Prompts name this player's own controls: the pad's for a pad player (M16).
	_hud.pad = device != null and not device.is_keyboard()


## Swap the camera for `rig` (M14): the attract joust's cinematic one, which has no player
## behind it. The old rig goes; a killcam still borrows the window through [method enter_replay]
## and hands it back to this one.
## A dead 2v2 rider rides along in its teammate's eyes once its own fall is seen
## (M29), and comes back to its own when the round puts it on the line again.
func _process(_delta: float) -> void:
	if rider == null or not is_instance_valid(rider) or _rig == null or _rig is AttractRig \
			or rider.mount == null:
		return
	var tick := NetworkTime.tick
	var want := rider
	if not rider.is_alive_at(tick) and rider.death_tick >= 0 \
			and float(tick - rider.death_tick) / NetworkTime.tickrate > CameraRig.FALL_S + 0.2:
		for seat: int in Hitboxes.SEATS:
			var mate := rider.mount.seat_at(seat)
			if mate != null and mate != rider and mate.is_occupied() and mate.is_alive_at(tick):
				want = mate
	if _rig.rider != want:
		_rig.setup(want)
		if want == rider:
			_rig.chase = false
	# The crosshair is whoever's eyes these are, unless a replay has the window.
	var replaying := _replay_rig != null and _replay_rig.camera() != null \
		and _replay_rig.camera().current
	if not replaying and _scope != null and _scope.rider != want:
		_scope.setup(want, _rig)


## Draw as a stacked half (M29): [param whole_aspect] is the whole screen's width
## over height, whose horizontal field of view this half keeps; 0 for a view that
## keeps its height, as single player and side by side do.
func set_stacked(whole_aspect: float) -> void:
	for rig: CameraRig in [_rig, _replay_rig]:
		if rig != null:
			rig.keep_width_aspect = whole_aspect
	if _scope != null:
		_scope.stacked = whole_aspect > 0.0


## Switch between a rider's eyes and the chase camera (M29), for anyone watching
## somebody else: a spectator riding along, or a dead 2v2 rider with its
## teammate. Your own living eyes stay your own.
func toggle_chase() -> void:
	if _rig == null or _rig is AttractRig or _rig.rider == null:
		return
	if _rig.rider == rider and rider.is_alive():
		return
	_rig.chase = not _rig.chase


func use_rig(rig: CameraRig) -> void:
	if _rig != null:
		_rig.queue_free()
	_rig = rig
	_rig.weather_bit = weather_bit()
	_viewport.add_child(rig)
	_rig.set_viewmodel_bit(viewmodel_bit())
	_apply_settings()
	_rig.make_current()
	if _scope != null:
		_scope.setup(null, _rig)


## Lend this window to [param camera] (M21: the Long Road's ride between stops and its capital's
## ceremony): it is drawn from there until [method give_back]. The rig stays, so the player's own
## view comes back exactly as it was.
func lend(camera: Camera3D) -> void:
	_viewport.add_child(camera)
	camera.make_current()


func give_back(camera: Camera3D) -> void:
	if camera != null and is_instance_valid(camera):
		camera.queue_free()
	if _rig != null:
		_rig.make_current()


## The killcam's rig while one is playing, else null. The attract joust turns it for a trick shot.
func replay_rig() -> CameraRig:
	return _replay_rig


## The camera this window is drawn from this frame: the player's, or a killcam's (M18, for the
## rain that follows it).
func camera() -> Camera3D:
	return _viewport.get_camera_3d() if _viewport != null else null


## How far the scope is up in this window, 0 to 1.
func scoped() -> float:
	var rig := _replay_rig if _replay_rig != null and _replay_rig.camera() != null \
		and _replay_rig.camera().current else _rig
	return rig.scope_blend() if rig != null else 0.0


## This window's rain layer (M18). See [constant Weather.VIEW_BIT].
func weather_bit() -> int:
	return 1 << (Weather.VIEW_BIT + clampi(slot, 0, Weather.VIEWS - 1))


## The layer this view's hands are drawn on (M29).
func viewmodel_bit() -> int:
	return 1 << (Viewmodel.FIRST_BIT + clampi(slot, 0, 1))


## Have [param weather] rain on this window.
func watch_weather(weather: Weather) -> void:
	if weather != null:
		weather.watch(slot, camera, scoped)


## The 3D resolution, again (M14: it became a setting).
func set_render_scale(scale: float) -> void:
	if _viewport != null:
		_viewport.scaling_3d_scale = scale


## Put the HUD at the size this view is actually being drawn at. Called once the
## container has been laid out, because until then its width is nothing.
func fit_hud() -> void:
	if _hud != null:
		_hud.set_ui_scale(Hud.for_width(size.x))


## Take over this window for [param new_rider]: the camera, the scope, the HUD
## and the input that drives it.
func bind(new_rider: Rider) -> void:
	rider = new_rider
	# A spectator's cinematic camera (M15) has no player behind it: somebody seated from the bench
	# gets a rider's camera back before it is pointed at their rider.
	if _rig is AttractRig:
		var own := CameraRig.new()
		own.name = "CameraRig"
		use_rig(own)
	_rig.setup(rider)
	_rig.make_current()
	_scope.setup(rider, _rig)

	# The input lives on the rider rather than in the view, because that is
	# where it has lived since M1: it writes the rider's input node and nothing
	# else, and the sim is what owns the rider. What M6 adds is which hands.
	if _player != null:
		_player.queue_free()
	_player = LocalPlayer.new()
	_player.name = "LocalPlayer%d" % (slot + 1)
	_player.setup(rider, _sim, device)
	rider.add_child(_player)
	# The view turns by this player's live aim, the frame the mouse moves (M29).
	_rig.driver = _player
	# [b]Here and not only in [method setup].[/b] This node is rebuilt every
	# time the chair changes hands, so a sensitivity applied once would be lost
	# at the next seat change and the player would be left wondering why the
	# setting stopped taking.
	_apply_settings()


## Take a changed setting, or the same one changed in place (v0.13.1).
##
## Called by [SplitscreenManager] when the pause menu moves a slider, and by
## this view whenever it rebuilds something that carries one of these numbers.
func apply_settings(p_settings: GameSettings) -> void:
	if p_settings != null:
		settings = p_settings
	_apply_settings()


func _apply_settings() -> void:
	if settings == null:
		return
	if _viewport != null:
		# Both became settings at M14 (SettingsApply): the render scale, held by --render-scale
		# when the command line names one, and multisampling, which the quality preset decides.
		_viewport.scaling_3d_scale = SettingsApply.render_scale()
		_viewport.msaa_3d = SettingsApply.msaa()
	for rig: CameraRig in [_rig, _replay_rig]:
		if rig == null:
			continue
		# The replay too: a killcam shown through a different field of view
		# from the one the shot was taken on is a picture of a different shot.
		rig.hip_fov = settings.fov_hip
		# M29: no lean roll and a faded fall under Reduced flashing and shake, and
		# the player's own viewmodel.
		rig.reduced_motion = settings.reduced_flashing
		if rig.viewmodel != null:
			rig.viewmodel.bob = settings.viewmodel_bob
			rig.viewmodel.fov = settings.viewmodel_fov
	if _scope != null:
		_scope.settings = settings
	if _player != null:
		_player.mouse_sensitivity = settings.mouse_sensitivity
		_player.stick_sensitivity = settings.stick_sensitivity
		_player.scoped_aim_multiplier = settings.scoped_sensitivity
		_player.hip_fov = settings.fov_hip
		_player.invert_y = settings.invert_y
		_player.scope_toggle = settings.scope_toggle


## Hand this window to a killcam, looking out of [param ghost]'s eyes.
##
## [b]Both halves watch the same kill, each through a rig of its own.[/b] A
## camera is current in one viewport, so a replay cannot be shown in two windows
## with one rig - but it is the same ghost, the same recording and the same tick,
## so the two halves show the same thing rather than two replays. See [Killcam].
func enter_replay(ghost: Rider) -> CameraRig:
	if _replay_rig == null:
		_replay_rig = CameraRig.new()
		_replay_rig.name = "ReplayRig"
		_replay_rig.weather_bit = weather_bit()
		_viewport.add_child(_replay_rig)
		_replay_rig.set_viewmodel_bit(viewmodel_bit())
		_apply_settings()
	_replay_rig.setup(ghost)
	_replay_rig.make_current()
	# For the length of a replay the scope belongs to the killer, not to the
	# viewer: the overlay reads its rider's scope state and its rig's field of
	# view, so pointing both at the ghost makes the replay show the scope coming
	# up exactly as it did for the player who took the shot.
	_scope.setup(ghost, _replay_rig)
	return _replay_rig


## Take the window back. Snapped rather than swept; see
## [method CameraRig.make_current].
func leave_replay() -> void:
	_rig.make_current()
	_scope.setup(rider, _rig)


## The line over a replay, in this window.
##
## [b]Per window rather than one across the screen.[/b] A single caption centred
## on a 1280 px window lands on the seam between the two halves, with half of
## each word in a different player's view. It is the same text in both, because
## it is the same kill.
## A key a prompt can name for this view's player (M16): "SPACE", or "B" for a pad.
func key_for(action: StringName) -> String:
	return Hud.key_name(action, device != null and not device.is_keyboard())


func show_replay_caption(text: String) -> void:
	if _caption == null:
		_caption = Label.new()
		_caption.name = "Caption"
		_caption.anchor_right = 1.0
		_caption.anchor_top = 1.0
		_caption.anchor_bottom = 1.0
		_caption.offset_top = -148.0
		_caption.offset_bottom = -96.0
		_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_caption.add_theme_font_size_override(&"font_size",
			maxi(16, roundi(28.0 * Hud.for_width(size.x))))
		_caption.add_theme_color_override(&"font_color", Color(1.0, 0.96, 0.88))
		_caption.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
		_caption.add_theme_constant_override(&"outline_size", 7)
		_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var layer := CanvasLayer.new()
		layer.name = "CaptionLayer"
		# Above the HUD, which takes layer 2: for the length of the replay this
		# is what the screen is about.
		layer.layer = 3
		layer.add_child(_caption)
		_viewport.add_child(layer)
	_caption.text = text
	_caption.visible = true


func hide_replay_caption() -> void:
	if _caption != null:
		_caption.visible = false


## This player's herald line. Each half has its own, because what just happened
## to one of them did not necessarily happen to the other.
func say(text: String) -> void:
	if _hud != null:
		_hud.say(text)


func hud() -> Hud:
	return _hud


func rig() -> CameraRig:
	return _rig


func scope() -> ScopeController:
	return _scope


## The chair this view is looking out of, as a target id, or -1.
func target_id() -> int:
	return rider.target_id() if rider != null else -1
