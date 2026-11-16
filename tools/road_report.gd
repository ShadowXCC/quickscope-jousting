extends Node
## The Long Road as numbers (M21), for tools/road_check.sh: codes, roads, the ramp, the road clear of
## the stands, the lands blending, and the seasons' palettes, with no arena.
##
##   tools/godot.sh --headless tools/road_report.tscn -- --code=1,drover,12345[,couch|kNNN]
##   tools/godot.sh --headless tools/road_report.tscn -- --road=CODE
##   tools/godot.sh --headless tools/road_report.tscn -- --ramp=1000
##   tools/godot.sh --headless tools/road_report.tscn -- --clearance=200
##   tools/godot.sh --headless tools/road_report.tscn -- --blend=CODE
##   tools/godot.sh --headless tools/road_report.tscn -- --seasons
##
## Prints ROAD lines, in the shape the other reports' lines are.

const FIRST_CHAMPION := {&"pilgrim": 5, &"drover": 3, &"knight": 2, &"king": 1}

var problems := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.split("=", true, 1)[1] if arg.contains("=") else ""
		if arg.begins_with("--code="):
			_code(value)
		elif arg.begins_with("--road="):
			_road(value)
		elif arg.begins_with("--ramp="):
			_ramp(int(value))
		elif arg.begins_with("--clearance="):
			_clearance(int(value))
		elif arg.begins_with("--blend="):
			_blend(value)
		elif arg == "--seasons":
			_seasons()
	print("ROAD problems=%d" % problems)
	get_tree().quit(1 if problems > 0 else 0)


func _fail(text: String) -> void:
	print("ROAD FAIL %s" % text)
	problems += 1


## A code for a setup: teams, grade, seed, and optionally the partner (couch or a knight's id).
func _code(spec: String) -> void:
	var parts := spec.split(",")
	var c := RoadConfig.new()
	c.teams = int(parts[0])
	c.grade = StringName(parts[1])
	if parts.size() > 3:
		c.partner = parts[3]
	c.settle()
	print("ROAD code=%s" % RoadCode.encode(c, int(parts[2])))


## The road a code rolls: what an arena riding it must agree with.
func _road(code: String) -> void:
	var r := Road.from_code(code)
	if r == null:
		_fail("%s does not read" % code)
		return
	print("ROAD road code=%s digest=%s partner=%s capital=%s" % [r.code, r.digest(), r.partner_id,
		r.capital])
	for s in Road.STRETCHES + 1:
		var st := r.stretch(s)
		print("ROAD stretch %d steps=%d town=%s land=%s>%s season=%s first_g=%d" % [s, st.steps.size(),
			st.town, r.land(s), r.land(s + 1), r.season_of(s), st.first_g])
		for options: Array in st.steps:
			for stop: Road.Stop in options:
				print("ROAD stop %s %s rank=%d style=%s wins=%d" % [stop.key, stop.kind, stop.rank,
					BotStyle.name_of(stop.style), stop.wins])
	for g in 50:
		print("ROAD front %d %s" % [g, JSON.stringify(r.front_at(g))])


## Over [param n] roads a grade: the ramp in its spread, Champions not before the table says, and
## the styles arriving in order (docs/DESIGN.md "Settled at Start M21").
func _ramp(n: int) -> void:
	for grade: StringName in RoadConfig.GRADES:
		var inside := 0
		var total := 0
		var early := 0
		var styles_off := 0
		var outside_far := 0
		var by_stretch := []
		for s in Road.STRETCHES:
			by_stretch.append([0.0, 0])
		for i in n:
			var c := RoadConfig.new()
			c.grade = grade
			var r := Road.roll(c, i * 2654435761 + 17)
			for s in Road.STRETCHES:
				var band := r.band_of(s)
				var allowed: Array = r.styles_of(s)
				for options: Array in r.stretch(s).steps:
					for stop: Road.Stop in options:
						if not stop.is_joust() or stop.kind == Road.GATE or stop.kind == Road.CAPITAL:
							continue
						var lo := int(band[0])
						var hi := int(band[1]) + (1 if stop.kind == Road.OFFER else 0)
						total += 1
						if stop.rank >= lo and stop.rank <= hi:
							inside += 1
						elif stop.rank < lo - 1 or stop.rank > mini(hi + 1, 5):
							outside_far += 1
						if s < int(FIRST_CHAMPION[grade]) and stop.rank == 5 and stop.kind != Road.OFFER:
							early += 1
						if stop.kind != Road.SKIRMISH and not allowed.has(stop.style):
							styles_off += 1
						by_stretch[s][0] = float(by_stretch[s][0]) + float(stop.rank)
						by_stretch[s][1] = int(by_stretch[s][1]) + 1
		var means := PackedStringArray()
		for s in Road.STRETCHES:
			means.append("%.2f" % (float(by_stretch[s][0]) / maxf(1.0, float(by_stretch[s][1]))))
		var share := float(inside) / maxf(1.0, float(total))
		print("ROAD ramp grade=%s roads=%d stops=%d inside=%.3f far=%d early_champions=%d styles_off=%d mean_rank=%s" % [
			grade, n, total, share, outside_far, early, styles_off, ",".join(means)])
		if share < 0.85 or outside_far > 0 or early > 0 or styles_off > 0:
			_fail("the %s ramp leaves its grade" % grade)
		# The ramp climbs: every stretch's mean tier at or above the one before.
		for s in range(1, Road.STRETCHES):
			if means[s].to_float() + 0.05 < means[s - 1].to_float():
				_fail("the %s ramp falls at stretch %d" % [grade, s + 1])


## The road clear of the stands (decided at Start M21: the road moved out past them): in [param n]
## road worlds, the nearest the road's edge comes to a stand's back.
func _clearance(n: int) -> void:
	var layout := load("res://resources/tuning/arena_layout.tres") as ArenaLayout
	var stands := CrowdSpec.stands(layout.lane_length * 0.5, layout.lane_width)
	var back := 0.0
	var reach := 0.0
	for st: Array in stands:
		back = maxf(back, absf((st[0] as Vector3).x) + float(CrowdSpec.TIERS) * CrowdSpec.TIER_DEPTH)
		reach = maxf(reach, absf((st[0] as Vector3).z) + CrowdSpec.STAND_LENGTH * 0.5)
	var nearest := INF
	var lane_gap := INF
	for i in n:
		var pick := WorldPick.new()
		pick.seed = i * 7919 + 1
		pick.terrain = WorldPick.TERRAINS[i % 3]
		pick.landscape = WorldPick.LANDSCAPES[i % 4]
		pick.road = true
		var plan := WorldPlan.of(pick, layout, true)
		for z in range(-int(reach), int(reach) + 1, 2):
			var edge := plan.road_x(float(z)) - WorldPlan.ROAD_HALF_WIDTH
			if absf(float(z)) <= reach:
				nearest = minf(nearest, edge - back)
			if absf(float(z)) <= layout.lane_length * 0.5:
				lane_gap = minf(lane_gap, edge - layout.lane_width - WorldPlan.WOOD_TO)
	print("ROAD clearance worlds=%d stands_back=%.1f nearest=%.1f past_wood=%.1f" % [n, back, nearest,
		lane_gap])
	if nearest < 3.0:
		_fail("the road comes within %.1f m of a stand" % nearest)


## The lands drifting along a stretch: from its land toward the next, a little further at every
## stop, and the next stretch picking up where it ended.
func _blend(code: String) -> void:
	var r := Road.from_code(code)
	if r == null:
		_fail("%s does not read" % code)
		return
	for s in 3:
		var st := r.stretch(s)
		var last := -1.0
		for i in st.steps.size():
			var pick := r.pick_for(st.first_g + i, 12.0)
			var params := LandscapeParams.for_pick(pick)
			print("ROAD blend %d.%d %s>%s %.3f season=%s turf=%s place=%s" % [s, i, pick.landscape,
				pick.land_b, pick.blend, pick.season, params.turf.to_html(false), pick.place])
			if pick.blend <= last:
				_fail("stretch %d does not drift at stop %d" % [s + 1, i + 1])
			last = pick.blend


## Autumn and spring stay under the scenery's ceiling in every land, as summer and winter do.
func _seasons() -> void:
	var worst := 0.0
	for key: StringName in WorldPick.LANDSCAPES:
		var colours := LandscapeParams.preset(key).colours()
		for name: String in colours:
			var c := colours[name] as Color
			worst = maxf(worst, c.s)
			if c.s > DressingSpec.SCENERY_CEILING:
				_fail("%s %s carries %.2f saturation" % [key, name, c.s])
	for variant: StringName in DressingSpec.FOLIAGE:
		var c := DressingSpec.FOLIAGE[variant] as Color
		worst = maxf(worst, c.s)
		if c.s > DressingSpec.SCENERY_CEILING:
			_fail("the %s crown carries %.2f saturation" % [variant, c.s])
	print("ROAD seasons lands=%d crowns=%d worst=%.3f ceiling=%.2f" % [WorldPick.LANDSCAPES.size(),
		DressingSpec.FOLIAGE.size(), worst, DressingSpec.SCENERY_CEILING])
