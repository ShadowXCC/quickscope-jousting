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
##   tools/godot.sh --headless tools/road_report.tscn -- --purse=CODE     (M22: stock, events, dens)
##   tools/godot.sh --headless tools/road_report.tscn -- --edge=10000     (M22: the house edges)
##   tools/godot.sh --headless tools/road_report.tscn -- --find=1,drover  (M22: a first stretch with
##                                                        two events and a den, and the forks to it)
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
		elif arg.begins_with("--purse="):
			_purse(value)
		elif arg.begins_with("--edge="):
			_edge(int(value))
		elif arg.begins_with("--find="):
			_find(value)
		elif arg.begins_with("--unlocks="):
			_unlocks(value)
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


# --- The purse (M22) ---

const ALL_UNLOCKS := ["kit_marksman", "remount", "great_helm", "glass_cannon", "kit_pilgrim",
	"heavy_plate", "courser", "long_glass", "blood_money", "kit_gambler", "legendary", "kit_pauper"]


## What a code's road sells, holds and deals, with every unlock in the pool: what two processes riding
## the same code must agree on (docs/DESIGN.md: "shops, events and games reproducible from a road
## code").
func _purse(code: String) -> void:
	var r := Road.from_code(code)
	if r == null:
		_fail("%s does not read" % code)
		return
	var run := RoadRun.start(r, RoadUnlocks.PLAIN, ALL_UNLOCKS)
	for s in Road.STRETCHES:
		run.stretch = s
		for place: String in ["smith", "stable"]:
			var key := "town.%d.%s" % [s, place]
			print("PURSE stock %s %s" % [key, ",".join(PackedStringArray(Array(run.stock(key, StringName(place)))))])
		for options: Array in r.stretch(s).steps:
			for stop: Road.Stop in options:
				match stop.kind:
					Road.SHOP:
						print("PURSE stock %s %s" % [stop.key, ",".join(PackedStringArray(Array(run.stock(stop.key, RoadGoods.NOWHERE))))])
					Road.EVENT:
						print("PURSE event %s %s" % [stop.key, RoadEvents.event_at(run, stop)])
					Road.DEN:
						print("PURSE den %s %s" % [stop.key, RoadGames.game_at(run, stop.key)])
				if stop.is_joust():
					print("PURSE perks %s %s" % [stop.key, JSON.stringify(run.perks_of(stop))])
		var gate: Road.Stop = (r.stretch(s).steps.back() as Array)[0]
		print("PURSE spoils %s %s" % [gate.key, ",".join(PackedStringArray(Array(run.spoils_offer(gate.key + "#spoils"))))])


## The house's edge in each game over [param n] plays (decided at planning: "the house keeps a small
## edge"), and the coin's fairness, measured as the unit tests measure them.
func _edge(n: int) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 22
	var back := 0
	for i in n:
		back += RoadGames.crown_scope_return(i % 6, RoadGames.roll_dice(r), 10)
	_say_edge("crown_scope", 1.0 - float(back) / float(10 * n), 0.0, 0.08)
	back = 0
	for i in n:
		back += RoadGames.rota_return(RoadGames.spin(r), 10)
	_say_edge("rota (a stake of the whole purse)", 1.0 - float(back) / float(10 * n), 0.0, 0.10)
	var cap := RoadPurse.stake_cap(3)
	var stake := (cap + RoadPurse.STAKE_MIN) / 2
	back = 0
	for i in n:
		var shuffled := RoadGames.shuffle(r, stake, cap)
		var pick := int(shuffled.end) if r.randf() < 0.6 else (int(shuffled.end) + r.randi_range(1, 2)) % 3
		back += RoadGames.thimblerig_return(shuffled, pick, stake)
	_say_edge("thimblerig (an eye right 6 in 10)", 1.0 - float(back) / float(stake * n), 0.0, 0.15)
	for s: int in [0, 3, 6]:
		var price := RoadGames.box_price(s)
		var worth := 0
		for i in n:
			worth += RoadGames.box_worth(RoadGames.open_box(r, RoadGames.rarity(r), price, [], ALL_UNLOCKS), s)
		_say_edge("reliquary (stretch %d)" % (s + 1), 1.0 - float(worth) / float(price * n), 0.0, 0.12)
	var heads := 0
	for i in n:
		heads += int(RoadGames.toss(r))
	var share := float(heads) / float(n)
	print("PURSE edge heads_or_headshots heads=%.3f" % share)
	if absf(share - 0.5) > 0.015:
		_fail("the coin is not fair: %.3f heads" % share)
	# The dealer will not toss for a last life.
	var run := RoadRun.start(Road.roll(RoadConfig.new(), 1), RoadUnlocks.PLAIN, [])
	run.lives = 1
	var res := RoadGames.play(run, "0.1.0", RoadGames.HEADS, 0, {"heads": true})
	print("PURSE refuse lives=1 refused=%s lives_after=%d line=%s" % [res.get("refused", false), run.lives,
		" / ".join(PackedStringArray(res.lines))])
	if not bool(res.get("refused", false)) or run.lives != 1:
		_fail("the dealer tossed for a last life")


func _say_edge(game: String, edge: float, lo: float, hi: float) -> void:
	print("PURSE edge %s %.1f%%" % [game, edge * 100.0])
	if edge < lo or edge > hi:
		_fail("%s keeps %.1f%%, outside %.0f-%.0f%%" % [game, edge * 100.0, lo * 100.0, hi * 100.0])


## A first stretch with two events and a den on one path, for the purse check's piloted stretch:
## "teams,grade" -> the seed, the code, and the option to take at each fork.
func _find(spec: String) -> void:
	var parts := spec.split(",")
	var c := RoadConfig.new()
	c.teams = int(parts[0])
	c.grade = StringName(parts[1])
	c.settle()
	for seed_value in range(1, 4000):
		var r := Road.roll(c, seed_value)
		var steps: Array = r.stretch(0).steps
		var paths: Array = [[]]
		for options: Array in steps:
			var next: Array = []
			for path: Array in paths:
				for o in options.size():
					next.append(path + [o])
			paths = next
		for path: Array in paths:
			var events := 0
			var dens := 0
			var event_first := false
			for i in steps.size():
				var stop: Road.Stop = (steps[i] as Array)[int(path[i])]
				if stop.kind == Road.EVENT:
					events += 1
					event_first = event_first or dens == 0
				if stop.kind == Road.DEN:
					dens += 1
			if events >= 2 and dens >= 1 and event_first:
				var forks := PackedStringArray()
				for i in steps.size():
					if (steps[i] as Array).size() > 1:
						forks.append(str(path[i]))
				print("PURSE find seed=%d code=%s forks=%s" % [seed_value, r.code, ",".join(forks)])
				return
	_fail("no road in 4,000 seeds has two events and a den in its first stretch")


## What a progression file's seat-1 profile has unlocked, read by a fresh process (M22: "unlocks and
## kits outliving the run").
func _unlocks(path: String) -> void:
	var store := LocalProgressionStore.new(path)
	if store.open() != OK:
		_fail("%s would not open" % path)
		return
	var p := store.seated(0)
	var sheet := store.sheet_for(p.id)
	print("PURSE unlocked %s" % ",".join(PackedStringArray(Array(RoadUnlocks.unlocked(sheet)))))
	print("PURSE kits %s" % ",".join(PackedStringArray(Array(RoadUnlocks.kits_for(sheet)))))
	print("PURSE feats %s" % JSON.stringify(sheet.road.get(RoadRecord.FEATS_KEY, {})))
