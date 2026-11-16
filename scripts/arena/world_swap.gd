extends Node
class_name WorldSwap
## Puts a new world up behind a fade (M17): the arena's, and the menus' attract joust's.
##
## [b]A world is rebuilt live, because nothing else changes.[/b] A room's rematch has no scene
## change ([method Room._conclude] calls [method MatchSim.restart_match]), and neither does Ride
## Again or an attract rematch - but every one of them rolls a new world (decided at planning,
## v0.16.3). So the old world fades out, the new one is computed on a worker thread while the
## screen is dark, and it fades in once it is in the tree.
##
## [b]A killcam is never interrupted.[/b] A match ends on a kill, so the rematch's new world is
## usually published while the final replay is still playing; [member hold] says when to wait.
##
## [b]The first world is waited for rather than guessed.[/b] docs/DESIGN.md planned that a client
## build a default world and swap when the host's pick lands. Built, the pick arrives with the
## first rules a peer is sent - a frame or two after the session is up - so a default world would
## be computed only to be thrown away. The arena starts behind the veil instead, and builds the
## default only if [constant FIRST_WAIT] passes with no pick (a session with no host roll).

## The pick went up and the veil is lifting.
signal swapped(pick: WorldPick)

const FADE_OUT := 0.25
const FADE_IN := 0.5
const FIRST_WAIT := 3.0
## How long a new sky takes to ease in over the same ground (M20).
const EASE_SEC := 3.0

enum State { IDLE, DARKENING, COMPUTING, LIFTING }

var arena: ArenaBuilder
## Returns true while a swap must wait, e.g. through a killcam.
var hold := Callable()
## The world in the tree, or null before the first.
var shown: WorldPick = null
## Milliseconds the last swap spent computing on its worker, and stopping the frame to adopt.
var compute_ms := 0.0
var adopt_ms := 0.0
## Worlds computed, and skies eased in over one already up (M20): a tourney rides every match on
## one ground, so tools/tourney_check.sh holds it to one of the first and none after.
var computed := 0
var eased := 0

var _veil: ColorRect
var _alpha := 1.0
var _state := State.IDLE
var _want: WorldPick = null
var _task := -1
var _built: Vista.Built = null
var _waited := 0.0
var _road := false


## Hang the veil on [param over] (a [CanvasLayer] or [Control] above the 3D views).
func setup(p_arena: ArenaBuilder, over: Node, with_road := false) -> void:
	arena = p_arena
	_road = with_road
	if not Vista.available():
		return
	_veil = ColorRect.new()
	_veil.name = "WorldVeil"
	_veil.color = Color(0.0, 0.0, 0.0, 1.0)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.add_child(_veil)


## Show [param pick] next. A world already shown or already on its way is not built twice.
func want(pick: WorldPick) -> void:
	if pick == null:
		return
	if NetClock.requested_world_log:
		var plan := WorldPlan.of(pick, arena.layout if arena != null else null, _road or pick.road,
			LandscapeParams.for_pick(pick))
		print("[world] plan %s · %d placements · hash %s" % [pick.describe(), plan.placements.size(),
			plan.digest()])
		# The weather's own fingerprint (M18): two peers that print the same one see every bolt of
		# the storm at the same tick (tools/weather_check.sh).
		print("[weather] %s" % Atmosphere.of(pick).describe())
		if Atmosphere.of(pick).lightning:
			print("[weather] lightning %s" % Lightning.digest(pick.storm_seed(), 40,
				int(ProjectSettings.get_setting("netfox/time/tickrate", 60))))
	if not Vista.available():
		# Nothing to draw, but the sound still follows the world (M18): a headless peer's cue log is
		# how the weather's beds are checked.
		if shown == null or not shown.equals(pick):
			# Counted as a window would count it (M20), so a headless check can hold a tourney to one
			# ground: a new ground is a world computed, the same one under a new sky is eased.
			if shown != null and shown.same_ground(pick):
				eased += 1
				print("[world] eased: %s · on the same ground" % pick.describe())
			else:
				computed += 1
			shown = pick
			swapped.emit(pick)
		return
	if (shown != null and shown.equals(pick)) or (_want != null and _want.equals(pick)):
		return
	# [b]The same ground under a new sky is eased, not rebuilt[/b] (M20, decided at planning): a
	# tourney's venue stands for every match, and only the weather and the hour move. Nothing is
	# computed and the veil stays up - the bracket page is over the arena while it happens.
	if shown != null and _want == null and _state == State.IDLE and shown.same_ground(pick):
		_ease(pick)
		return
	_want = pick


func _ease(pick: WorldPick) -> void:
	var weather := arena.weather() if arena != null else null
	if weather != null:
		weather.transition_to(pick, EASE_SEC)
	elif arena != null and arena.daylight() != null:
		arena.daylight().apply(pick)
	shown = pick
	eased += 1
	print("[world] eased: %s · on the same ground" % pick.describe())
	swapped.emit(pick)


## Whether a swap is under way or waiting.
func busy() -> bool:
	return _state != State.IDLE or _want != null


func _process(delta: float) -> void:
	if _veil == null:
		return
	match _state:
		State.IDLE:
			if shown == null and _want == null:
				_waited += delta
				if _waited >= FIRST_WAIT:
					print("[world] no pick arrived; building the default world")
					_want = WorldPick.default_pick()
			if _want != null and not (hold.is_valid() and hold.call()):
				_state = State.DARKENING
		State.DARKENING:
			_alpha = minf(1.0, _alpha + delta / FADE_OUT)
			if _alpha >= 1.0:
				_start()
		State.COMPUTING:
			if WorkerThreadPool.is_task_completed(_task):
				WorkerThreadPool.wait_for_task_completion(_task)
				_task = -1
				_finish()
		State.LIFTING:
			_alpha = maxf(0.0, _alpha - delta / FADE_IN)
			if _want != null:
				_state = State.DARKENING
			elif _alpha <= 0.0:
				_state = State.IDLE
	_veil.color.a = _alpha
	_veil.visible = _alpha > 0.0


func _start() -> void:
	var pick := _want
	# A blend of two lands in a season on the Long Road (M21); the preset everywhere else.
	var params := LandscapeParams.for_pick(pick)
	var layout := arena.layout
	var road := _road or pick.road
	_built = null
	_state = State.COMPUTING
	_task = WorkerThreadPool.add_task(func() -> void:
		_built = Vista.compute(pick, layout, params, road), true, "world")


func _finish() -> void:
	var built := _built
	_built = null
	if built == null:
		_state = State.LIFTING
		return
	arena.adopt_world(built)
	compute_ms = built.millis
	adopt_ms = arena.vista().adopt_ms if arena.vista() != null else 0.0
	shown = built.plan.pick
	computed += 1
	if _want != null and _want.equals(shown):
		_want = null
	print("[world] up: %s · computed %.0f ms off the frame · adopted in %.0f ms" % [
		shown.describe(), compute_ms, adopt_ms])
	_state = State.LIFTING
	swapped.emit(shown)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
