extends Node
## The tourney as numbers (M20), for tools/tourney_check.sh: codes, draws, plans, the ramp and the
## odds, with no arena.
##
##   tools/godot.sh --headless tools/tourney_report.tscn -- --code=4,fair,1,12345[,weather,time]
##   tools/godot.sh --headless tools/tourney_report.tscn -- --draw=CODE
##   tools/godot.sh --headless tools/tourney_report.tscn -- --ramp=1000
##   tools/godot.sh --headless tools/tourney_report.tscn -- --odds=10000
##
## Prints TOURNEY lines, in the shape the other reports' lines are.

var problems := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--code="):
			_code(arg.split("=", true, 1)[1])
		elif arg.begins_with("--draw="):
			_draw(arg.split("=", true, 1)[1])
		elif arg.begins_with("--ramp="):
			_ramp(int(arg.split("=", true, 1)[1]))
		elif arg.begins_with("--odds="):
			_odds(int(arg.split("=", true, 1)[1]))
	print("TOURNEY problems=%d" % problems)
	get_tree().quit(1 if problems > 0 else 0)


## A code for a setup: size, grade, teams, seed, and optionally a weather and a time.
func _code(spec: String) -> void:
	var parts := spec.split(",")
	var c := TourneyConfig.new()
	c.size = int(parts[0])
	c.grade = StringName(parts[1])
	c.teams = int(parts[2])
	# Then any of: a weather, a time, "third", "bo5", "couch", "second" (the couch as your second).
	for extra in parts.slice(4):
		var word := StringName(extra)
		if TourneyConfig.WEATHERS.has(word):
			c.weather = word
		elif TourneyConfig.TIMES.has(word):
			c.time = word
		elif extra == "third":
			c.third_place = true
		elif extra == "bo5":
			c.final_bo5 = true
		elif extra == "couch":
			c.couch = true
		elif extra == "second":
			c.partner = TourneyConfig.PARTNER_COUCH
	c.settle()
	print("TOURNEY code=%s" % TourneyCode.encode(c, int(parts[3])))


## The draw a code makes, and its plan: what an arena riding it must agree with.
func _draw(code: String) -> void:
	var t := Tourney.from_code(code)
	if t == null:
		print("TOURNEY FAIL %s does not read" % code)
		problems += 1
		return
	var body := JSON.stringify([t.entrants, t.slots, t.venue])
	print("TOURNEY draw=%s venue=%s" % [body.sha256_text().left(16), t.venue])
	var people := PackedStringArray()
	for player in t.config.person_entrants():
		people.append("p%d@%d" % [player, t.slots.find(t.entrant_of(player))])
	print("TOURNEY people=%s first=%s lineup=%s" % [",".join(people), t.next_ride(),
		str(t.lineup_for(t.next_ride()))])
	for key in t.keys():
		var pick := t.pick_for(key)
		var storm := Lightning.digest(pick.storm_seed(), 40, 60) if pick.weather == &"storm" else "-"
		print("TOURNEY plan key=%s pick=%s storm=%s" % [key, JSON.stringify(pick.to_dict()),
			storm.sha256_text().left(12) if storm != "-" else "-"])


## The ramp never falls, over [param n] draws per grade at 32: the mean tier of the entrants a
## person would meet in each round climbs, and so does the mean tier of the one they actually meet
## if they win every match.
func _ramp(n: int) -> void:
	for grade: StringName in TourneyConfig.GRADES:
		var met := {}
		var met_n := {}
		var field := {}
		var field_n := {}
		for s in n:
			var c := TourneyConfig.new()
			c.size = 32
			c.grade = grade
			var t := Tourney.draw(c, s * 2654435 + 17)
			var home := t.slots.find(t.entrant_of(0))
			for leaf in t.slots.size():
				var e := t.slots[leaf]
				if t.is_person(e):
					continue
				var d := Tourney.distance(leaf, home)
				field[d] = float(field.get(d, 0.0)) + float(t.entrants[e].rank)
				field_n[d] = int(field_n.get(d, 0)) + 1
			# The person wins every match: who did they meet?
			while t.next_ride() != "":
				var key := t.next_ride()
				var sides := t.sides_of(key)
				var mine := sides.find(t.entrant_of(0))
				var r := Tourney.round_of(key, t.round_count())
				met[r] = float(met.get(r, 0.0)) + float(t.entrants[sides[1 - mine]].rank)
				met_n[r] = int(met_n.get(r, 0)) + 1
				var score := [0, 0]
				score[mine] = 2
				t.record_ride(key, mine, score)
		var line := PackedStringArray()
		var last := -1.0
		for d in range(1, 6):
			var mean := float(field[d]) / float(field_n[d])
			line.append("%.2f" % mean)
			if mean < last - 0.001:
				print("TOURNEY FAIL %s: the field falls at round %d" % [grade, d])
				problems += 1
			last = mean
		var met_line := PackedStringArray()
		last = -1.0
		for r in range(0, 5):
			var mean := float(met[r]) / float(met_n[r])
			met_line.append("%.2f" % mean)
			if mean < last - 0.001:
				print("TOURNEY FAIL %s: the opponent falls at round %d" % [grade, r + 1])
				problems += 1
			last = mean
		print("TOURNEY ramp grade=%s field=%s met=%s" % [grade, " ".join(line), " ".join(met_line)])


## The odds land within 3 points over [param n] rolls, for every gap and a style edge each way.
func _odds(n: int) -> void:
	var cases := [
		[3, BotStyle.Style.WEAVER, 3, BotStyle.Style.WEAVER],
		[4, BotStyle.Style.WEAVER, 3, BotStyle.Style.WEAVER],
		[5, BotStyle.Style.WEAVER, 3, BotStyle.Style.WEAVER],
		[5, BotStyle.Style.WEAVER, 0, BotStyle.Style.WEAVER],
		[3, BotStyle.Style.RUSHER, 3, BotStyle.Style.MARKSMAN],
		[2, BotStyle.Style.AMBUSHER, 3, BotStyle.Style.RUSHER],
		[1, BotStyle.Style.MARKSMAN, 2, BotStyle.Style.RUSHER],
	]
	for wins in [2, 3]:
		for spec: Array in cases:
			var rng := RandomNumberGenerator.new()
			rng.seed = 991 + wins
			var won := 0
			for i in n:
				var out := TourneyOdds.roll(int(spec[0]), int(spec[1]), int(spec[2]), int(spec[3]), wins, rng)
				if int(out.winner) == 0:
					won += 1
			var want := TourneyOdds.chance(int(spec[0]), int(spec[1]), int(spec[2]), int(spec[3]))
			var got := float(won) / float(n)
			var ok := absf(got - want) <= 0.03
			if not ok:
				problems += 1
			print("TOURNEY odds bo%d %s want=%.3f got=%.3f %s" % [wins * 2 - 1, str(spec), want, got,
				"ok" if ok else "FAIL"])
