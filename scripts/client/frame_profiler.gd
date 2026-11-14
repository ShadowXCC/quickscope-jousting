extends Node
class_name FrameProfiler
## Frame time and GPU budget, measured while the game is actually being played.
##
## [b]This exists because docs/DESIGN.md schedules Deck-class profiling at M4, M6
## and M11, and M4 did not do it.[/b] M4's frames were captured at 1280x800 on a
## desktop GPU, which answers the layout question - the HUD reads, the 500 m
## silhouette is findable - and says nothing at all about frame time on the
## machine the target is written for. M6 doubles the viewports, which is the
## single most expensive thing this project has ever done to the renderer, so the
## debt is now worth more than it was.
##
## [b]It runs inside the shipped build, which is the whole point.[/b] A profiler
## in [code]tools/[/code] cannot be run on a Deck: the export filter leaves that
## directory out, and a Deck has no checkout, no pinned engine and no shell
## harness. So this is reachable from the exported binary with a flag -
## [code]--profile=SECONDS[/code] - and prints a report anyone can paste back.
##
## [b]What it measures, and what each number is worth.[/b]
## [br]- [b]Frame time[/b], from the frame delta: what the player feels, including
##   everything this program does. The percentiles matter more than the mean - a
##   60 fps average with a 40 ms 99th percentile is a game that hitches twice a
##   second.
## [br]- [b]GPU time per viewport[/b], from Godot's own render-time measurement.
##   This is the number the splitscreen decision is answerable to: two halves at
##   1280x800 are two render passes over the same world, and whether that fits in
##   16.6 ms is not a thing anybody can reason their way to.
## [br]- [b]CPU render time[/b] alongside it, because a frame can miss for either
##   reason and the fix is completely different.
## [br]- [b]Draw calls and primitives[/b] (M11), because those are the two
##   numbers an art pass moves. A frame that got slower is a question - "which
##   of the things I just added did it" - and the answer is almost always one of
##   these two. The arena's dressing is deliberately built to keep the first of
##   them flat (see [ArenaDressing]), and that is a claim this measures rather
##   than asserts.
##
## Measuring is not free - [method RenderingServer.viewport_set_measure_render_time]
## costs a GPU timestamp a frame - so it is on only while this node exists.
##
## [b]Three faults fixed at v0.18.1, found planning the first run on a real Deck.[/b]
## [br]- From M14 the arena's own [method SettingsApply.apply] turned vsync back on under the
##   profiler, so every match measured since read the monitor's refresh and not the frame. The
##   GPU numbers were honest; the frame times were not. [member SettingsApply.pacing_hold] now
##   holds it off.
## [br]- The warmup counted from boot, and from M17 the first world is computed on a worker
##   behind a black veil after the arena is up. On a slow machine the sample could start in the
##   dark. It now starts [member warmup] seconds after the veil lifts, and the time to get there
##   is reported as [code]load_ms[/code].
## [br]- Frame times came from [code]delta[/code], which Godot smooths while vsync is on - and
##   [member shipped] runs with vsync on. They come from the wall clock now.

## Leave vsync and the frame cap as the settings have them (--profile-shipped): the frame a
## player gets, rather than the headroom behind it. Under a 60 Hz cap the frame time can only
## read 16.67 ms, so what this mode is for is [code]dropped_pct[/code].
@export var shipped := false

## Seconds of measurement before the report. The first few are discarded; see
## [member warmup].
@export var seconds := 20.0
## Seconds thrown away before sampling starts.
##
## Shader compilation, the first round forming and netfox finding its clock all
## happen in the first moments and none of them are what the frame budget is
## about. Four seconds is comfortably past all three.
@export var warmup := 4.0
## Ride and scope while measuring, rather than measuring a still arena.
##
## [b]A parked rider is not the frame this is about.[/b] Standing still draws the
## same arena with no interpolation, no sway, no scope blend and a barrier that
## never changes length - and on a Deck the difference between that and a closing
## pass is most of the budget.
@export var drive := true

## The quickscope cycle to drive, in ticks: up, held, down.
const SCOPE_PERIOD := 150
const SCOPE_HOLD := 90

## A frame this much over the 60 Hz budget is one a player sees twice: a dropped frame.
const DROPPED_MS := 1000.0 / 60.0 * 1.5
## A frame this long is a hitch anyone notices.
const HITCH_MS := 50.0

var _sim: MatchSim
var _viewports: Array[Viewport] = []
## When this node started, and when the world was up and the sample's clock began.
var _boot_usec := 0
var _ready_usec := 0
var _load_ms := 0.0
## The wall clock at the last sample, for the frame interval.
var _last_usec := 0
var _sampling := false
var _frames: PackedFloat32Array = []
## Viewport index -> samples, in milliseconds.
var _gpu: Array[PackedFloat32Array] = []
var _cpu: Array[PackedFloat32Array] = []
## Draw calls and primitives a frame, over the whole window (M11).
var _calls: PackedFloat32Array = []
var _prims: PackedFloat32Array = []
var _driving := false
var _reported := false


func _ready() -> void:
	# Last, so a frame's delta covers everything else that ran in it.
	process_priority = 500
	_boot_usec = Time.get_ticks_usec()
	if not shipped:
		# [b]Vsync off, or this measures the monitor.[/b] With it on, every frame
		# that fits in the refresh interval reports as exactly one refresh interval:
		# a first desktop run read 6.06 ms mean and 6.06 ms median, which is a 165 Hz
		# panel and not a frame cost. On a Deck it would read a flat 16.67 ms and
		# answer the one question being asked - is there headroom - with the number
		# that means "cannot tell". Held, because the arena applies the settings again.
		SettingsApply.pacing_hold = true
		SettingsApply.held_vsync = DisplayServer.VSYNC_DISABLED
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	print("[perf] measuring for %.0fs after a %.0fs warmup (%s)" % [seconds, warmup,
		"as shipped" if shipped else "vsync off"])


func _process(_delta: float) -> void:
	if _reported:
		return
	if _sim == null:
		_find_arena()
		return
	if _ready_usec == 0:
		if not _world_up():
			return
		_ready_usec = Time.get_ticks_usec()
		_load_ms = (_ready_usec - _boot_usec) / 1000.0
		print("[perf] the world is up after %.0f ms" % _load_ms)

	var elapsed := (Time.get_ticks_usec() - _ready_usec) / 1000000.0
	if not _sampling:
		_unpace()
		if elapsed < warmup:
			return
		# The first interval is the next frame's: this one is half over.
		_begin()
		return
	_sample()
	if elapsed >= warmup + seconds:
		_report()


## [b]No vsync where there is none to be had.[/b] A Deck in Game Mode offers no immediate present
## mode while tearing is off - gamescope's WSI layer leaves it out, and Godot falls back to vsync
## on with a warning, which the first Deck run read as a flat 16.67 ms over 1.9 ms of GPU work.
## Mailbox is what that machine's "frame limit off" really is: frames as fast as they come, the
## newest shown at each refresh. The fallback only shows once the swapchain is rebuilt, a frame
## after asking, so this looks during the warmup, and the hold carries the answer through the
## arena's own apply.
func _unpace() -> void:
	if shipped or SettingsApply.held_vsync != DisplayServer.VSYNC_DISABLED:
		return
	if DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED:
		print("[perf] no vsync-off present mode here; asking for mailbox")
		SettingsApply.held_vsync = DisplayServer.VSYNC_MAILBOX
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_MAILBOX)


## The world changer of the scene being measured: the arena's, or the menu's attract joust's.
func _swap() -> WorldSwap:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var attract := scene.get_node_or_null("Attract")
	var holder: Node = attract if attract != null else scene
	return holder.call("worlds") as WorldSwap if holder.has_method("worlds") else null


## Whether the first world is in and its veil has lifted. A scene with no world changer (or a
## run with nothing to draw) is up as soon as it is found.
func _world_up() -> bool:
	var swap := _swap()
	return swap == null or (swap.shown != null and not swap.busy())


## The arena, once it is up. Found rather than injected, because this node is
## added before the scene it measures exists.
func _find_arena() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	_sim = scene.get_node_or_null("MatchSim") as MatchSim
	if _sim == null:
		# The attract joust behind the main menu (M14, --profile-menu): the same sim and the same
		# art in Boot, with the menus drawn over it - which is the frame the Deck owes a number for.
		_sim = scene.get_node_or_null("Attract/MatchSim") as MatchSim
		if _sim == null:
			return
		drive = false
		print("[perf] the menu's attract joust is up")
		return
	# After LocalPlayer, which samples input on the same signal: this overwrites
	# what it wrote, leaving its cost in the measurement but not its idle rider.
	if drive:
		NetworkTime.before_tick_loop.connect(_drive_riders)
	print("[perf] arena up")


func _begin() -> void:
	_sampling = true
	_viewports = [get_viewport()]
	var split := get_tree().current_scene.get_node_or_null("Splitscreen") as SplitscreenManager
	if split != null:
		for view: PlayerView in split.views():
			var sub := view.get_node_or_null("Viewport") as Viewport
			if sub != null:
				_viewports.append(sub)
	# The menu's attract joust draws through a view of its own (M14), which is most of that frame.
	var attract := get_tree().current_scene.get_node_or_null("Attract") as AttractJoust
	if attract != null and attract.view != null:
		var sub := attract.view.get_node_or_null("Viewport") as Viewport
		if sub != null:
			_viewports.append(sub)
	for viewport: Viewport in _viewports:
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
		_gpu.append(PackedFloat32Array())
		_cpu.append(PackedFloat32Array())
	_last_usec = Time.get_ticks_usec()
	print("[perf] sampling %d viewport(s) at %dx%d" % [
		_viewports.size(), get_viewport().get_visible_rect().size.x,
		get_viewport().get_visible_rect().size.y])


func _sample() -> void:
	# The wall clock between two of these calls, which is the frame: delta is smoothed under vsync.
	var now := Time.get_ticks_usec()
	_frames.append((now - _last_usec) / 1000.0)
	_last_usec = now
	_calls.append(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	_prims.append(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	for i in _viewports.size():
		var rid := _viewports[i].get_viewport_rid()
		_gpu[i].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		_cpu[i].append(RenderingServer.viewport_get_measured_render_time_cpu(rid))


## Full throttle and a scope on a cycle, for every chair at this machine.
func _drive_riders(_tick: int = 0) -> void:
	if _sim == null:
		return
	if not _driving:
		_driving = true
		# Nobody is going to press anything on a Deck being profiled.
		for slot in _sim.local_riders.size():
			_sim.set_local_ready(true, slot)
	var tick := NetworkTime.tick
	for slot in _sim.local_riders.size():
		var rider := _sim.local_riders[slot]
		if rider == null or not rider.input.is_multiplayer_authority():
			continue
		rider.input.throttle = 1.0
		rider.input.strafe = sin(float(tick) * 0.01 + slot)
		rider.input.scope = ((tick + slot * 40) % SCOPE_PERIOD) < SCOPE_HOLD


func _report() -> void:
	_reported = true
	for viewport: Viewport in _viewports:
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), false)

	var size := get_viewport().get_visible_rect().size
	print("")
	print("PERF resolution=%dx%d" % [size.x, size.y])
	print("PERF viewports=%d" % maxi(0, _viewports.size() - 1))
	print("PERF scale=%.2f" % NetClock.requested_render_scale)
	print("PERF gpu_name=%s" % RenderingServer.get_video_adapter_name())
	print("PERF art=%s" % ("greybox" if ArtLibrary.greybox else "models"))
	print("PERF renderer=%s" % RenderingServer.get_current_rendering_method())
	print("PERF version=%s" % ProjectSettings.get_setting("application/config/version", "?"))
	# Read back rather than assumed: what the frame was actually paced by while it was measured.
	print("PERF pacing=%s vsync=%s fps_cap=%d" % ["shipped" if shipped else "uncapped",
		{DisplayServer.VSYNC_DISABLED: "off", DisplayServer.VSYNC_MAILBOX: "mailbox",
			DisplayServer.VSYNC_ADAPTIVE: "adaptive"}.get(DisplayServer.window_get_vsync_mode(), "on"),
		Engine.max_fps])
	print("PERF quality=%s weather_fx=%s torch_shadows=%s" % [
		String(GameSettings.Quality.find_key(SettingsApply.quality)).to_lower(),
		String(GameSettings.WeatherEffects.find_key(SettingsApply.weather_effects)).to_lower(),
		"on" if SettingsApply.torch_shadows else "off"])
	var swap := _swap()
	var pick: WorldPick = _sim.world_pick if _sim != null and _sim.world_pick != null \
		else (swap.shown if swap != null else null)
	if pick != null:
		print("PERF world=%s/%s/%s/%s" % [pick.landscape, pick.terrain, pick.weather, pick.time_key()])
	print("PERF load_ms=%.0f world_compute_ms=%.0f world_adopt_ms=%.0f" % [_load_ms,
		swap.compute_ms if swap != null else 0.0, swap.adopt_ms if swap != null else 0.0])
	print("PERF frames=%d" % _frames.size())
	if _frames.is_empty():
		print("PERF FAIL no frames were sampled")
		_finish()
		return

	var sorted := _frames.duplicate()
	sorted.sort()
	print("PERF frame_mean_ms=%.2f" % _mean(sorted))
	print("PERF frame_median_ms=%.2f" % _percentile(sorted, 0.50))
	print("PERF frame_p95_ms=%.2f" % _percentile(sorted, 0.95))
	print("PERF frame_p99_ms=%.2f" % _percentile(sorted, 0.99))
	print("PERF frame_worst_ms=%.2f" % sorted[sorted.size() - 1])
	print("PERF fps_mean=%.1f" % (1000.0 / maxf(0.001, _mean(sorted))))
	# The share of frames that made a 60 Hz budget. The honest headline: a mean
	# can sit under 16.6 ms while a quarter of the frames miss.
	print("PERF under_60hz_pct=%.1f" % (100.0 * _share_under(sorted, 1000.0 / 60.0)))
	# Under a 60 Hz cap a frame that only just misses still lands on the next refresh, so the
	# share above is noise there: these are the frames a player sees held, and the ones they feel.
	print("PERF dropped_pct=%.1f hitches=%d" % [100.0 * (1.0 - _share_under(sorted, DROPPED_MS)),
		sorted.size() - roundi(_share_under(sorted, HITCH_MS) * sorted.size())])

	var calls := _calls.duplicate()
	var prims := _prims.duplicate()
	calls.sort()
	prims.sort()
	print("PERF draw_calls=%.0f draw_calls_p95=%.0f primitives=%.0f video_mem_mb=%.1f" % [
		_mean(calls), _percentile(calls, 0.95), _mean(prims),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
			/ 1048576.0])

	for i in _viewports.size():
		var label := "window" if i == 0 else "view%d" % i
		var gpu := _gpu[i].duplicate()
		var cpu := _cpu[i].duplicate()
		gpu.sort()
		cpu.sort()
		print("PERF %s_gpu_ms=%.2f %s_gpu_p95_ms=%.2f %s_cpu_ms=%.2f" % [
			label, _mean(gpu), label, _percentile(gpu, 0.95), label, _mean(cpu)])
	_finish()


func _finish() -> void:
	print("PERF done")
	NetClock.close()
	get_tree().quit()


func _mean(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += value
	return total / values.size()


## [param at] of the way through a sorted list. Nearest rank, which for a few
## thousand frames is the same answer as interpolating and is harder to get
## wrong.
func _percentile(sorted: PackedFloat32Array, at: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(roundi(at * (sorted.size() - 1)), 0, sorted.size() - 1)]


func _share_under(sorted: PackedFloat32Array, budget_ms: float) -> float:
	if sorted.is_empty():
		return 0.0
	var made := 0
	for value in sorted:
		if value <= budget_ms:
			made += 1
	return float(made) / sorted.size()
