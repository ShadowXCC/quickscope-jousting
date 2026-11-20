extends Node3D
## M17's done-when, the parts a harness can answer (tools/world_check.sh runs every mode).
##
##   --mode=plan    headless: the same seed builds the same placement twice in one process, the
##                  field is flat and solid and one size, the landmarks and mountains stand where a
##                  landscape says, and the road (the endless seam) runs through the ends of the
##                  lists to both horizons - and is never built for a match
##   --mode=edges   windowed: every camera in the game, in all twelve worlds, rendered against a
##                  magenta sky with the fog off. A magenta pixel below the horizon is a ray that
##                  left the world - an edge on screen
##   --mode=raise   windowed: what putting a world up costs, off the frame and on it, against the
##                  budget; and what the Low preset leaves out
##
## Every line it prints that matters starts WORLD; a failure starts WORLD FAIL.

const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")
const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")

## The budget a world is put up in (M17's done-when: "the raise fits a stated time budget, so a
## rematch does not hitch"). Computing is off the frame, on a worker, behind the veil; adopting is
## the only part that stops a frame, and it is what a rematch would hitch on.
const ADOPT_BUDGET_MS := 40.0
const COMPUTE_BUDGET_MS := 400.0

## A pixel this much below the horizon (in the unnormalised height of its ray) counts. Zero would
## do - the rim stands above the horizon - but a ray grazing it is a rounding question.
const BELOW := 0.0005

var _problems := 0
var _mode := "plan"
var _seeds := 1
## Only the worlds whose "landscape/terrain" name contains this (a probe, not the check).
var _only := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.split("=", true, 1)[1]
		elif arg.begins_with("--seeds="):
			_seeds = maxi(1, int(arg.split("=", true, 1)[1]))
		elif arg.begins_with("--only="):
			_only = arg.split("=", true, 1)[1]
	print("WORLD mode=%s" % _mode)
	match _mode:
		"plan":
			_plan_checks()
		"edges":
			ArtLibrary.allow_headless = true
			await _edges()
		"raise":
			ArtLibrary.allow_headless = true
			await _raise()
	print("WORLD problems=%d" % _problems)
	print("WORLD done")
	get_tree().quit(1 if _problems > 0 else 0)


func _fail(line: String) -> void:
	print("WORLD FAIL %s" % line)
	_problems += 1


static func _pick(landscape: StringName, terrain: StringName, seed_value: int) -> WorldPick:
	var pick := WorldPick.new()
	pick.landscape = landscape
	pick.terrain = terrain
	pick.seed = seed_value
	return pick


## The twelve worlds, each with a seed of its own.
static func _worlds(round_index: int) -> Array[WorldPick]:
	var out: Array[WorldPick] = []
	var i := 0
	for l: StringName in WorldPick.LANDSCAPES:
		for t: StringName in WorldPick.TERRAINS:
			out.append(_pick(l, t, 1701 + i * 97 + round_index * 7919))
			i += 1
	return out


# --- plan --------------------------------------------------------------------------

func _plan_checks() -> void:
	var field := WorldPlan.field_of(LAYOUT)
	# The solid field: StaticWorld's ground box is exactly the plan's field, in every world.
	var ground: StaticWorld.Box = null
	for box in StaticWorld.build_boxes(LAYOUT):
		if box.id == StaticWorld.ID_GROUND:
			ground = box
	if ground == null or not is_equal_approx(ground.half.x, field.x) \
			or not is_equal_approx(ground.half.z, field.y):
		_fail("the solid ground is not the flat field (%s against %s)" % [
			ground.half if ground else Vector3.ZERO, field])
	print("WORLD field=%.0fx%.0fm past_rail=%.0fm solid_box=(%.0f,%.0f)" % [field.x * 2.0,
		field.y * 2.0, LAYOUT.ground_margin, ground.half.x * 2.0 if ground else 0.0,
		ground.half.z * 2.0 if ground else 0.0])

	var digests := {}
	for pick in _worlds(0):
		var a := WorldPlan.of(pick, LAYOUT)
		var b := WorldPlan.of(pick.copy(), LAYOUT)
		var name := "%s/%s" % [pick.landscape, pick.terrain]
		if a.digest() != b.digest():
			_fail("%s builds two different plans from one seed" % name)
		if digests.has(a.digest()):
			_fail("%s builds the same plan as %s" % [name, digests[a.digest()]])
		digests[a.digest()] = name
		var other := pick.copy()
		other.seed += 1
		if WorldPlan.of(other, LAYOUT).digest() == a.digest():
			_fail("%s ignores its seed" % name)
		_check_world(a, name)
	print("WORLD plans=%d each_built_twice=identical distinct=%d" % [_worlds(0).size(), digests.size()])
	_check_road()


func _check_world(plan: WorldPlan, name: String) -> void:
	var f := plan.field_half
	# Flat inside the field, at every sample - including the corners and the edge itself.
	var worst := 0.0
	for x in [-f.x, -f.x * 0.5, 0.0, f.x * 0.5, f.x]:
		for z in [-f.y, -f.y * 0.3, 0.0, f.y * 0.7, f.y]:
			worst = maxf(worst, absf(plan.height_at(x, z)))
	if worst > 0.0001:
		_fail("%s: the field is not flat (%.3f m)" % [name, worst])
	# The land past the field is what this world's terrain says: hills and bowls rise, a plain
	# stays a plain until the rim.
	var rise := plan.height_at(f.x + 400.0, 0.0)
	var top := 0.0
	for k in 36:
		var a := TAU * float(k) / 36.0
		top = maxf(top, plan.height_at(sin(a) * 1500.0, cos(a) * 1500.0))
	match plan.pick.terrain:
		&"plain":
			if top > WorldPlan.PLAIN_FOLD + 60.0:
				_fail("%s: the plain rises %.0f m within 1.5 km" % [name, top])
		&"bowl":
			if rise < plan.amplitude * 0.6:
				_fail("%s: the bowl's rim stands only %.0f m of %.0f" % [name, rise, plan.amplitude])
		_:
			if top < WorldPlan.HILL_MIN * 0.5:
				_fail("%s: no hill within 1.5 km (%.0f m)" % [name, top])
	# The rim: higher than every camera in the game well before the mountains.
	var rim := plan.height_at(0.0, WorldPlan.RIM_TO)
	if rim < 100.0:
		_fail("%s: the rim stands %.0f m" % [name, rim])
	# One hero in view, two to four far landmarks.
	var hero_out := plan.outside_field(plan.hero_at.x, plan.hero_at.z)
	if hero_out < WorldPlan.HERO_NEAR - 1.0 or hero_out > WorldPlan.HERO_FAR + 1.0:
		_fail("%s: the hero stands %.0f m out" % [name, hero_out])
	if plan.far_kinds.size() < 2 or plan.far_kinds.size() > 4:
		_fail("%s: %d far landmarks" % [name, plan.far_kinds.size()])
	if plan.count_of(WorldPlan.HERO) == 0:
		_fail("%s: the hero was never placed" % name)
	# Mountains on as much of the horizon as the landscape asks for, all inside the far plane.
	var bearings: Array[float] = []
	for p: WorldPlan.Placement in plan.placements:
		if p.group != WorldPlan.MOUNTAIN:
			continue
		var o := p.transform.origin
		var reach := Vector2(o.x, o.z).length()
		if reach + 2600.0 > Vista.FAR_PLANE:
			_fail("%s: a mountain stands past the far plane (%.0f m)" % [name, reach])
		bearings.append(atan2(o.x, o.z))
	var want := maxi(3, roundi(plan.params.mountain_count * plan.params.mountain_cover))
	if bearings.size() < want - 2:
		_fail("%s: %d mountains, wanted about %d" % [name, bearings.size(), want])
	# Nothing in the field but the tournament: no landmark, tree or hedge stands on it.
	for p: WorldPlan.Placement in plan.placements:
		if p.group == WorldPlan.WOOD:
			continue
		var o := p.transform.origin
		if plan.outside_field(o.x, o.z) <= 0.0:
			_fail("%s: a %s (%s) stands on the field at (%.0f, %.0f)" % [name, p.part, p.group, o.x, o.z])
			break
	print("WORLD plan %-18s amp=%4.0fm hero=%-10s at %4.0fm far=%s mountains=%2d rim=%3.0fm placements=%d" % [
		name, plan.amplitude, plan.hero_kind, hero_out, ",".join(PackedStringArray(plan.far_kinds)),
		bearings.size(), rim, plan.placements.size()])


## The road is the endless mode's (decided at Start M17): through the ends of the lists, out to
## both horizons, beside the lists between - and never in a match's plan.
func _check_road() -> void:
	var pick := _pick(&"countryside", &"hills", 4242)
	var bare := WorldPlan.of(pick, LAYOUT)
	if not bare.road.is_empty():
		_fail("a match's world builds a road")
	var plan := WorldPlan.of(pick, LAYOUT, true)
	var road := plan.road
	if road.size() < 10:
		_fail("the road has %d points" % road.size())
		return
	var half := LAYOUT.lane_length * 0.5
	var first := road[0]
	var last := road[road.size() - 1]
	if first.z > -WorldPlan.LAND_REACH + 1.0 or last.z < WorldPlan.LAND_REACH - 1.0:
		_fail("the road stops short of a horizon (%.0f to %.0f)" % [first.z, last.z])
	var worst_gap := 0.0
	var beside := INF
	var ends_on_axis := true
	for i in road.size():
		var p := road[i]
		if i > 0:
			worst_gap = maxf(worst_gap, p.distance_to(road[i - 1]))
		if absf(p.z) <= half:
			beside = minf(beside, absf(p.x) - LAYOUT.lane_width)
		if absf(p.z) > half + WorldPlan.ROAD_EASE_M + 30.0 and absf(p.x) > 0.5:
			ends_on_axis = false
		# Graded to the land: never buried, never flying.
		if absf(p.y - plan.height_at(p.x, p.z)) > 0.5:
			_fail("the road leaves the land at z=%.0f" % p.z)
			break
	if beside < 10.0:
		_fail("the road comes within %.1f m of a lane beside the lists" % beside)
	if not ends_on_axis:
		_fail("the road does not run on along the lists' axis past their ends")
	if worst_gap > 250.0:
		_fail("the road has a %.0f m gap" % worst_gap)
	# And it cuts the hills rather than climbing every one: its grade stays rideable.
	var steep := 0.0
	for i in range(1, road.size()):
		var run := Vector2(road[i].x - road[i - 1].x, road[i].z - road[i - 1].z).length()
		if run > 0.1:
			steep = maxf(steep, absf(road[i].y - road[i - 1].y) / run)
	if steep > 0.25:
		_fail("the road climbs at %.0f%% somewhere" % (steep * 100.0))
	if bare.digest() == plan.digest():
		_fail("a road changes nothing about the plan")
	print("WORLD road points=%d from z=%.0f to z=%.0f beside_lane=%.1fm worst_gap=%.0fm steepest=%.0f%% match_has_road=%s" % [
		road.size(), first.z, last.z, beside, worst_gap, steep * 100.0, not bare.road.is_empty()])


# --- edges -------------------------------------------------------------------------

## A camera: [name, position, look target or basis, fov].
func _poses(mount: Mount, rig: CameraRig, rifle: RifleTuning) -> Array:
	var out := []
	var rails := mount.rails
	var half := LAYOUT.lane_length * 0.5
	var spots := [["start", rails.start_distance(LAYOUT.separation_for_pass(0))],
		["crossing", half], ["end", LAYOUT.lane_length - 0.5]]
	var riders := {}
	for lane: int in [RailsPath.LANE_A, RailsPath.LANE_B]:
		for spot: Array in spots:
			_put(mount, lane, spot[1] as float)
			var seat := mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider
			var pivot := seat.global_position + Vector3(0.0, rig.look_height, 0.0)
			riders["%s_%s" % [lane, spot[0]]] = mount.global_position
			# The chase camera (the spectator's toggle from M29, and the riding view
			# until then), as it was.
			for aim_deg: float in [0.0, 90.0, -90.0, 170.0]:
				for pitch_deg: float in [0.0, 25.0]:
					var yaw := mount.heading + deg_to_rad(aim_deg)
					var pitch := deg_to_rad(pitch_deg)
					var at := rig.orbit_at(pivot, yaw, pitch)
					out.append(["chase_%s_%s_aim%d_up%d" % [RailsPath.lane_name(lane), spot[0], aim_deg,
						pitch_deg], at, Transform3D(Basis.IDENTITY, at).looking_at(pivot, Vector3.UP).basis, 75.0])
			# The rider's eye (M29), at the hip field of view, through the whole of
			# the ±85 degrees of pitch it can look.
			var eye := mount.global_transform * seat.sight_offset_at(0)
			for aim_deg: float in [0.0, 90.0, -90.0, 170.0]:
				for pitch_deg: float in [-85.0, -30.0, 0.0, 25.0, 85.0]:
					var basis := Basis.from_euler(Vector3(deg_to_rad(pitch_deg),
						mount.heading + deg_to_rad(aim_deg), 0.0))
					out.append(["rider_%s_%s_aim%d_up%d" % [RailsPath.lane_name(lane), spot[0], aim_deg,
						pitch_deg], eye, basis, rifle.fov_for(0.0)])
			if spot[0] == "start":
				var sight := mount.global_transform * seat.sight_offset_at(0)
				for aim_deg: float in [0.0, 90.0, -90.0]:
					for pitch_deg: float in [0.0, 25.0]:
						var basis := Basis.from_euler(Vector3(deg_to_rad(pitch_deg),
							mount.heading + deg_to_rad(aim_deg), 0.0))
						out.append(["scope_%s_aim%d_up%d" % [RailsPath.lane_name(lane), aim_deg, pitch_deg],
							sight, basis, rifle.fov_for(1.0)])
	# The attract joust and the lobby's spectator (the same rig), at three moments of a pass.
	for spot: Array in spots:
		var pa: Vector3 = riders["%s_%s" % [RailsPath.LANE_A, spot[0]]]
		var pb: Vector3 = riders["%s_%s" % [RailsPath.LANE_B, spot[0]]]
		var axis := Vector3(pb.x - pa.x, 0.0, pb.z - pa.z)
		axis = axis.normalized() if axis.length() > 6.0 else Vector3.BACK
		for shot: int in AttractRig.Shot.values():
			var framed := AttractRig.framing(shot as AttractRig.Shot, pa, pb, axis)
			var at := framed[0] as Vector3
			out.append(["attract_%s_%s" % [String(AttractRig.Shot.keys()[shot]).to_lower(), spot[0]], at,
				Transform3D(Basis.IDENTITY, at).looking_at(framed[1] as Vector3, Vector3.UP).basis, 75.0])
	var still := AttractJoust.STILL_AT
	out.append(["menu_still", still, Transform3D(Basis.IDENTITY, still).looking_at(
		AttractJoust.STILL_LOOK, Vector3.UP).basis, AttractJoust.STILL_FOV])
	return out


func _put(mount: Mount, lane: int, distance: float) -> void:
	mount.lane = lane
	mount.side = RailsPath.side_for(lane, 0)
	mount.distance = distance
	mount.lateral = mount.rails.clamp_lateral(LAYOUT.start_lateral)
	mount.heading = mount.rails.heading_yaw(mount.side)
	mount.apply_transform()


func _edges() -> void:
	var arena := ArenaBuilder.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(LAYOUT)
	var mount := MOUNT_SCENE.instantiate() as Mount
	mount.configure(RailsPath.LANE_A, RailsPath.with_layout(LAYOUT), RiderTuning.new(), RifleTuning.new())
	add_child(mount)
	var rig := CameraRig.new()
	var rifle := RifleTuning.new()
	var camera := Camera3D.new()
	camera.far = Vista.FAR_PLANE
	add_child(camera)
	camera.current = true
	await get_tree().process_frame
	var poses := _poses(mount, rig, rifle)
	mount.visible = false
	var frames := 0
	var built := 0
	var escaped_total := 0
	var worst := ["", 0]
	for round_index in _seeds:
		for pick in _worlds(round_index):
			if _only != "" and not ("%s/%s" % [pick.landscape, pick.terrain]).contains(_only):
				continue
			arena.raise_world(pick)
			built += 1
			var env := arena.daylight().environment
			# The probe: the sky is magenta and nothing is fogged, so a ray that meets nothing is
			# unmistakable. The rim and the mountains are what every ray below the horizon must meet.
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color(1.0, 0.0, 1.0)
			env.fog_enabled = false
			var name := "%s/%s" % [pick.landscape, pick.terrain]
			var escaped_world := 0
			for pose: Array in poses:
				camera.global_transform = Transform3D(pose[2] as Basis, pose[1] as Vector3)
				camera.fov = pose[3] as float
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				var escaped := _count_escaped(camera)
				frames += 1
				if escaped > 0:
					escaped_world += escaped
					if escaped > (worst[1] as int):
						worst = ["%s %s" % [name, pose[0]], escaped]
					_fail("%s: %s sees %d px of sky below the horizon" % [name, pose[0], escaped])
			escaped_total += escaped_world
			print("WORLD edges %-18s seed=%d poses=%d escaped_px=%d" % [name, pick.seed, poses.size(),
				escaped_world])
	print("WORLD edges worlds=%d poses_each=%d frames=%d escaped_px=%d worst=%s" % [
		built, poses.size(), frames, escaped_total, worst[0] if worst[1] else "none"])


## Magenta pixels whose ray points below the horizon, sampled every other pixel each way.
func _count_escaped(camera: Camera3D) -> int:
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var w := image.get_width()
	var h := image.get_height()
	var data := image.get_data()
	# A ray's world height is linear in the pixel: basis * (u, v, -1) with the vertical field of
	# view fixed (KEEP_HEIGHT) and the horizontal one following the aspect.
	var b := camera.global_transform.basis
	var t := tan(deg_to_rad(camera.fov) * 0.5)
	var aspect := float(w) / float(h)
	var count := 0
	for y in range(0, h, 2):
		var v := (1.0 - 2.0 * (float(y) + 0.5) / float(h)) * t
		var row := b.y.y * v - b.z.y
		for x in range(0, w, 2):
			var u := (2.0 * (float(x) + 0.5) / float(w) - 1.0) * t * aspect
			if b.x.y * u + row >= -BELOW:
				continue
			var k := (y * w + x) * 3
			if data[k] > 200 and data[k + 1] < 70 and data[k + 2] > 200:
				count += 1
	return count


# --- raise ---------------------------------------------------------------------------

func _raise() -> void:
	var arena := ArenaBuilder.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(LAYOUT)
	var camera := Camera3D.new()
	camera.far = Vista.FAR_PLANE
	add_child(camera)
	camera.current = true
	camera.global_position = Vector3(-2.0, 5.0, -260.0)
	camera.look_at(Vector3(0.0, 2.0, 0.0), Vector3.UP)
	await get_tree().process_frame
	var worst_compute := 0.0
	var worst_adopt := 0.0
	for pick in _worlds(0):
		var params := LandscapeParams.preset(pick.landscape)
		var built: Array = [null]
		var started := Time.get_ticks_usec()
		var task := WorkerThreadPool.add_task(func() -> void:
			built[0] = Vista.compute(pick, LAYOUT, params), true, "world")
		while not WorkerThreadPool.is_task_completed(task):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(task)
		var wall := float(Time.get_ticks_usec() - started) / 1000.0
		SettingsApply.quality = GameSettings.Quality.HIGH
		arena.adopt_world(built[0] as Vista.Built)
		var vista := arena.vista()
		var full := _instances(vista)
		await RenderingServer.frame_post_draw
		# The same world on a Low machine.
		SettingsApply.quality = GameSettings.Quality.LOW
		arena.adopt_world(Vista.compute(pick, LAYOUT, params))
		var low := _instances(arena.vista())
		SettingsApply.quality = GameSettings.Quality.HIGH
		worst_compute = maxf(worst_compute, vista.compute_ms)
		worst_adopt = maxf(worst_adopt, vista.adopt_ms)
		var name := "%s/%s" % [pick.landscape, pick.terrain]
		print("WORLD raise %-18s compute=%5.0fms (worker, %4.0fms wall) adopt=%4.1fms land_tris=%d instances=%d low=%d" % [
			name, vista.compute_ms, wall, vista.adopt_ms, (built[0] as Vista.Built).triangles, full, low])
		if low >= full and full > 0:
			_fail("%s: the Low preset draws as much as High (%d)" % [name, low])
		await RenderingServer.frame_post_draw
	print("WORLD raise worst_compute=%.0fms (budget %.0f, off the frame) worst_adopt=%.1fms (budget %.0f, on it)" % [
		worst_compute, COMPUTE_BUDGET_MS, worst_adopt, ADOPT_BUDGET_MS])
	if worst_compute > COMPUTE_BUDGET_MS:
		_fail("computing a world took %.0f ms" % worst_compute)
	if worst_adopt > ADOPT_BUDGET_MS:
		_fail("putting a world up stopped the frame for %.1f ms" % worst_adopt)


static func _instances(vista: Vista) -> int:
	var n := 0
	for count: int in vista.drawn().values():
		n += count
	return n
