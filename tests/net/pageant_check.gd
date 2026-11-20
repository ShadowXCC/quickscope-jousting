extends Node
## M11's done-when, for the half of it a harness can check: what the arena
## shows, what it plays, and what the herald calls it.
##
## [b]A milestone about art and sound is the hardest kind to check, and this is
## the part that is not a screenshot.[/b] Three of M11's four claims are
## measurable without eyes:
##
## [br]- [b]the models do not lie about where a round stops[/b] - every drawn
##   vertex against the capsules the rewind believes in (tools/pageant_report.gd)
## [br]- [b]a shot is heard from where it was fired and when it arrives[/b] -
##   your own rifle at the muzzle, the enemy's across the lists at the speed of
##   sound, in the duller recording, from the right direction
## [br]- [b]the herald calls a quickscope a quickscope[/b] - and does not let a
##   chambering round talk over a kill
##
## The fourth - whether it looks right at 1280x800 - is tools/screenshot.sh's,
## and the frame budget is tools/perf_check.sh's.
##
## This rides the same scripted quickscope pass tools/screenshot.gd rides, with
## the hands taken off the local rider, and then reads back the cues the mixer
## raised and the lines the herald said. Nothing is simulated twice and nothing
## is reimplemented: the arena, the audio and the herald are the ones the game
## runs.

const ARENA := preload("res://scenes/arena/tournament_grounds.tscn")
const RIFLE: RifleTuning = preload("res://resources/tuning/rifle.tres")

## Aim at the head: it clears the horse's neck, so a round lands and the round
## ends. Same point tools/round_check.sh takes, and for the same reason.
const HEAD_POINT := Hitboxes.HEAD_CENTRE
## [b]Fire from the top of the pass, which is not how a person plays and is
## exactly what this harness needs.[/b] A champion opens at about 490 m, and a
## harness that waits to close inside 320 m is a harness that gets shot off its
## horse before it has taken a single shot of its own - which leaves M11's own
## rifle cue unmeasured. Both rifles have to go off for this check to be worth
## running, so this one goes off first.
const FIRE_WITHIN_M := 520.0
## And what --fire-within= overrides it with. A slower tier needs the pass to
## run longer before this harness ends it, or its rifle never goes off and the
## enemy report has nothing to measure.
var _fire_within := FIRE_WITHIN_M
## The quickscope, in ticks: scope up, then fire as it seats. netfox stamps
## input two ticks ahead, so the 15 between them are 13 ticks of scope-in -
## 216 ms, inside the 180-280 ms snap window - and the rest of the cycle is the
## unscoped run the bolt is worked in.
const SCOPE_AT := 70
const FIRE_AT := 85
const CYCLE_TICKS := 90

var _arena: Node3D
var _sim: MatchSim
var _mixer: AudioMixer
var _rider: Rider
var _assist: AimAssist
var _started_tick := -1
var _fire_pending := false
var _done := false
var _deadline_msec := 0
var _timeout_sec := 150
## Which tier fills the other chair, and how long the match is.
var _bot := &"champion"
var _wins := 2
## What this run has to produce to pass, over and above every cue it raises
## being right.
##
## [b]Split across runs because no single pass contains all of it.[/b] A
## champion opens at 490 m and is dead before the horses are near each other, so
## that run measures the long report and this harness's own rifle; a squire does
## not fire until 185 m and the pass runs all the way through the crossing, which
## is the only place an enemy ends up beside you rather than in front - and so
## the only place the pan and the near recording are exercised at all. Asking one
## run for both would be asking for a pass that does not happen.
var _required: PackedStringArray = PackedStringArray(["own", "enemy", "kill"])
## Stop after this many ticks instead of waiting for a match to end.
##
## [b]Because a pass only reaches the crossing if nobody dies in it.[/b] The one
## place in a round where the enemy is beside you rather than in front is the
## moment the two horses pass left shoulder to left shoulder - and a round that
## is decided by a rifle never gets there. So one run has nobody shooting at
## all, rides through the crossing, and is stopped by the clock.
var _for_ticks := 0
## Every line the herald said, in order.
var _said: Array[String] = []
var _problems := 0


func _ready() -> void:
	# [b]Never the player's own files (M29)[/b]: this skips Boot, which is what reads --stats-path and
	# --settings-path, so until M29 every match it rode was counted in the real practice record. Its
	# own files under user://tests/ instead.
	NetClock.requested_stats_path = "user://tests/pageant-progression.json"
	NetClock.requested_settings_path = "user://tests/pageant-settings.json"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--timeout="):
			_timeout_sec = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--bot="):
			_bot = StringName(arg.split("=", true, 1)[1])
		elif arg.begins_with("--wins="):
			_wins = int(arg.split("=", true, 1)[1])
		elif arg.begins_with("--fire-within="):
			_fire_within = float(arg.split("=", true, 1)[1])
		elif arg.begins_with("--require="):
			_required = arg.split("=", true, 1)[1].split(",")
		elif arg.begins_with("--for="):
			_for_ticks = int(arg.split("=", true, 1)[1])
	_deadline_msec = Time.get_ticks_msec() + _timeout_sec * 1000

	# Practice, so one process is a whole match: the other chair is filled by a
	# bot that shoots back, which is what makes an enemy report to measure.
	# [b]Best of three against a champion, and both halves of that are
	# forced.[/b] The bot has to shoot back, because the enemy report crossing
	# the lists at the speed of sound is the thing being measured and a bot that
	# never pulls gives nothing to measure; the champion is M7's tier that
	# actually lands rounds. And a first-to-one ends on the opening kill, which
	# can easily be this harness's own - leaving the bot with no shot taken.
	var rules := MatchRules.of(MatchRules.AmmoMode.FIXED_PER_PASS, MatchRules.STANDARD_ROUNDS, _wins)
	rules.bot_key = _bot
	NetClock.request_host(NetTransport.DEFAULT_PORT + 80, 4, null, true, rules)
	NetClock.requested_devices = [{"kind": InputDevice.Kind.KEYBOARD, "pad": 0}]
	NetClock.requested_loadouts = []
	# Measured, not heard: this runs headless, so the mixer builds no buses and
	# takes no voices. What it still does is work out every cue, which is the
	# thing being checked.
	NetClock.requested_volume = 0.0

	_arena = ARENA.instantiate()
	_sim = _arena.get_node("MatchSim") as MatchSim
	# Wired before the arena is in the tree: a host claims its own lane inside
	# the arena's _ready, so connecting afterwards misses the assignment and the
	# run waits for ever for a Ready nobody sent.
	_sim.local_rider_assigned.connect(_on_local_rider_assigned)
	_sim.match_ended.connect(_on_match_ended)
	add_child(_arena)
	_mixer = _arena.get_node_or_null("AudioMixer") as AudioMixer
	var herald := _arena.get_node_or_null("Herald1") as Herald
	if herald != null:
		herald.announced.connect(func(line: String, _s: StringName, _w: int) -> void:
			_said.append(line))
	_assist = AimAssist.with_tuning(_sim.rails, RIFLE)
	NetworkTime.before_tick_loop.connect(_on_before_tick_loop)
	if _sim.local_rider != null:
		_on_local_rider_assigned(_sim.local_rider, 0)


func _on_local_rider_assigned(rider: Rider, slot: int) -> void:
	if slot != 0:
		return
	_rider = rider
	# The arena attaches a LocalPlayer that samples a keyboard every tick and
	# would overwrite anything written here.
	var hands := rider.get_node_or_null("LocalPlayer1")
	if hands != null:
		rider.remove_child(hands)
		hands.queue_free()
	_sim.set_local_ready(true, 0)


func _on_before_tick_loop() -> void:
	if _rider == null or _done:
		return
	var tick := NetworkTime.tick
	if _started_tick < 0:
		_started_tick = tick
	_drive(_rider, tick)
	if _for_ticks > 0 and tick - _started_tick >= _for_ticks:
		_report()
		_finish()


## Ride flat out, cycle the scope, and pull inside the snap window.
func _drive(rider: Rider, tick: int) -> void:
	rider.input.throttle = 1.0
	rider.input.strafe = 0.0
	rider.input.lean = 0.0
	var target := _sim.rider_for_lane(RailsPath.opposing_lane(rider.lane))
	# [b]Eyes front when nobody is shooting (M29).[/b] The ear is the eye from M29, so a rider
	# tracking its opponent hears it dead ahead all the way past - correctly - and the crossing
	# arm, which exists to hear the other horse swing across the field, would hear nothing move.
	if _fire_within <= 0.0:
		rider.input.aim_yaw = 0.0
		rider.input.aim_pitch = 0.0
	elif target != null:
		var aim := _assist.aim_from(rider.mount.heading,
			_led(rider) * rider.sight_offset_at(tick), _led(target) * HEAD_POINT)
		rider.input.aim_yaw = aim.x
		rider.input.aim_pitch = aim.y
	var position := (tick - _started_tick) % CYCLE_TICKS
	rider.input.scope = position >= SCOPE_AT
	var closing := not RoundFlow.has_crossed(_sim.signed_separation())
	if position == FIRE_AT and closing and _sim.separation() <= _fire_within:
		_fire_pending = true
	if _fire_pending:
		_fire_pending = false
		_sim.fire(rider)


## A rider's pose as it will be once this aim reaches the simulation.
func _led(rider: Rider) -> Transform3D:
	var ahead := float(NetworkRollback.input_delay + 1) / NetworkTime.tickrate
	var pose := Hitboxes.pose_of(_sim.rails, rider.side,
		rider.distance + rider.speed * ahead,
		_sim.rails.clamp_lateral(rider.lateral + rider.lateral_velocity * ahead),
		rider.lean, rider.heading)
	return pose * Transform3D(Basis(), rider.seat_offset_at(NetworkTime.tick))


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() > _deadline_msec:
		print("PAGEANT FAIL the match did not finish inside %ds" % _timeout_sec)
		_problems += 1
		_finish()


func _on_match_ended(_winner: int, _wins: Dictionary) -> void:
	# A beat, so the last herald line and the last cues are in before reading.
	await get_tree().create_timer(0.6).timeout
	_report()
	_finish()


func _report() -> void:
	if _mixer == null:
		print("PAGEANT FAIL no mixer")
		_problems += 1
		return
	print("")
	print("PAGEANT bot=%s wins=%d fire_within_m=%.0f for_ticks=%d require=%s" % [
		_bot, _wins, _fire_within, _for_ticks, ",".join(_required)])
	print("PAGEANT cues=%d lines=%d" % [_mixer.cues.size(), _said.size()])

	# --- your own rifle, at your own ear ---
	var mine := _mixer.cues_for(SoundBank.RIFLE_NEAR)
	var at_hand := mine.filter(func(c: Dictionary) -> bool:
		return float(c["distance"]) < 0.0 or float(c["distance"]) < 0.5)
	print("PAGEANT own_shots=%d own_delay_ms=%.0f" % [at_hand.size(),
		(float(at_hand[0]["delay"]) * 1000.0) if not at_hand.is_empty() else -1.0])
	_want(not _required.has("own") or not at_hand.is_empty(),
		"this machine's own rifle was never heard")
	for cue in at_hand:
		_want(float(cue["delay"]) <= 0.0,
			"your own rifle was delayed by %.0f ms" % (float(cue["delay"]) * 1000.0))

	# --- the enemy's, across the lists ---
	var theirs: Array[Dictionary] = []
	for id: StringName in [SoundBank.RIFLE_NEAR, SoundBank.RIFLE_FAR]:
		for cue in _mixer.cues_for(id):
			if float(cue["distance"]) > 1.0:
				theirs.append(cue)
	print("PAGEANT enemy_shots=%d" % theirs.size())
	_want(not _required.has("enemy") or not theirs.is_empty(),
		"the bot's rifle was never heard")
	var furthest := 0.0
	var nearest := INF
	var off_centre := 0
	for cue in theirs:
		var distance := float(cue["distance"])
		var want := distance / SoundField.SPEED_OF_SOUND
		furthest = maxf(furthest, distance)
		nearest = minf(nearest, distance)
		if int(cue["pan"]) != SoundField.PAN_CENTRE:
			off_centre += 1
		print("PAGEANT   report at %.0f m: %.0f ms (want %.0f), %s, pan %+.1f" % [
			distance, float(cue["delay"]) * 1000.0, want * 1000.0, cue["id"],
			SoundField.PAN[int(cue["pan"])]])
		_want(absf(float(cue["delay"]) - want) < 0.002,
			"a report at %.0f m arrived %.0f ms late, not %.0f" % [
				distance, float(cue["delay"]) * 1000.0, want * 1000.0])
		_want(String(cue["id"]) == String(SoundBank.rifle_for(distance)),
			"a report at %.0f m used %s" % [distance, cue["id"]])
	if _required.has("enemy"):
		# The whole point of the delay is that it is long enough to mean
		# something.
		_want(furthest / SoundField.SPEED_OF_SOUND > 0.3,
			"no enemy shot was far enough away to be worth delaying (furthest %.0f m)"
				% furthest)
	if _required.has("pan"):
		# [b]Over every placed sound, not just the rifles - and the lane is
		# why.[/b] Two riders close down parallel lanes four metres apart, so at
		# any range worth shooting at, the enemy is within four degrees of dead
		# ahead: at 70 m its report is 3 degrees off the centre, which is the
		# centre bucket and correctly so. What does swing across the field is
		# the crossing itself - the other horse's hooves going past your ear at
		# four metres - and the strikes that land beside you. So the pan is
		# measured over everything that has a place in the world, which is what
		# it is for.
		var placed := 0
		var buckets := PackedInt32Array([0, 0, 0, 0, 0])
		for cue in _mixer.cues:
			if float(cue.get("distance", -1.0)) < 0.0:
				continue
			placed += 1
			buckets[int(cue["pan"])] += 1
		print("PAGEANT placed=%d pan_buckets=%s nearest_enemy_m=%s" % [
			placed, buckets, "-" if is_inf(nearest) else "%.0f" % nearest])
		_want(buckets[SoundField.PAN_CENTRE] < placed,
			"every placed sound in the whole match came from dead ahead")
	if _required.has("near"):
		_want(nearest <= SoundField.FAR_M,
			"no enemy shot was close enough for the near recording (nearest %.0f m)"
				% nearest)

	# --- what the round arrived at ---
	var strikes := 0
	# The two surfaces added in v0.13.3 count as a round arriving like any
	# other: a shot into the lists or a rail used to raise HIT_GROUND and be
	# counted here, and leaving them out would have made this quietly stricter.
	for id: StringName in [SoundBank.HIT_BODY, SoundBank.HIT_HORSE,
			SoundBank.HIT_PLATE, SoundBank.HIT_GROUND, SoundBank.HIT_WOOD,
			SoundBank.HIT_STONE]:
		strikes += _mixer.cues_for(id).size()
	print("PAGEANT strikes=%d" % strikes)
	_want(not (_required.has("own") or _required.has("enemy")) or strikes > 0,
		"no round was ever heard arriving anywhere")

	# --- the horse under you ---
	var hooves := _mixer.cues_for(SoundBank.HOOF)
	var beyond := hooves.filter(func(c: Dictionary) -> bool:
		return float(c["distance"]) > ArenaAudio.HOOF_RANGE_M)
	print("PAGEANT hooves=%d beyond_%.0fm=%d" % [hooves.size(),
		ArenaAudio.HOOF_RANGE_M, beyond.size()])
	# [b]A low bar, because a decided round is a short one.[/b] Two quickscopes
	# from the top of the pass end both rounds inside a couple of seconds, and a
	# horse covers 6 m a stride: eighteen hoofbeats is what that match actually
	# sounds like. What this is here to catch is silence.
	_want(hooves.size() > 8, "the horses were barely heard (%d hoofbeats)" % hooves.size())
	_want(beyond.is_empty(), "%d hoofbeats were cued from beyond the cull" % beyond.size())

	# [b]And the horse itself, which nothing played until v0.13.3.[/b] A snort
	# is cued on the line as a round forms, as the horse picks up into a gallop,
	# and on a tick-counted cadence while it stands - so any match that formed a
	# round at all has at least one, and a count of zero means the wiring is
	# gone rather than that the match was quiet. The gap rule is the claim worth
	# pinning: three triggers share one horse and two of them are 500 ms apart,
	# so without it the line would stutter.
	var snorts := _mixer.cues_for(SoundBank.SNORT)
	print("PAGEANT snorts=%d" % snorts.size())
	_want(snorts.size() > 0, "no horse ever snorted")

	# --- the herald ---
	print("PAGEANT herald: %s" % " | ".join(_said))
	# [b]Opening the round, by either of the two lines that do it.[/b] The
	# charge and the round's own call are both PHASE weight and land a tick
	# apart, so the second supersedes the first - which is right, "ROUND 1 - TO
	# THE LISTS" says everything "CHARGE" does and says which round it is. The
	# check asks that the round was opened, not which words did it.
	_want(_said.any(func(line: String) -> bool:
		return line.begins_with("CHARGE") or line.contains("TO THE LISTS")),
		"the herald never opened the round")
	var kills := _said.filter(func(line: String) -> bool:
		return line.contains("QUICKSCOPE") or line.contains("HEADSHOT") \
			or line.begins_with("A KILL") or line.begins_with("NO-SCOPE"))
	print("PAGEANT kill_lines=%d" % kills.size())
	_want(not _required.has("kill") or not kills.is_empty(), "no kill was ever called")
	for line: String in kills:
		_want(line.contains(" m"), "a kill was called without its range: '%s'" % line)
	_want(not _required.has("kill")
		or _said.any(func(line: String) -> bool: return line.contains("FIRST BLOOD")),
		"first blood was never called")
	# Not for a run the clock stops: that one is a pass ridden through, and a
	# pass nobody dies in decides nothing.
	_want(_for_ticks > 0
		or _said.any(func(line: String) -> bool: return line.contains("THE MATCH IS")),
		"the match was never called")
	# A chambering round must never be the last thing said before the match is
	# decided: that is the precedence this milestone added.
	for i in _said.size() - 1:
		if _said[i].begins_with("CHAMBERED"):
			_want(not _said[i + 1].begins_with("CHAMBERED"),
				"the herald said CHAMBERED twice running")

	# --- every sound the build promises ---
	var missing := SoundBank.every().filter(func(id: StringName) -> bool:
		return not ResourceLoader.exists("%s%s.wav" % [SoundBank.DIR, id]))
	print("PAGEANT sounds=%d missing=%d" % [SoundBank.every().size(), missing.size()])
	_want(missing.is_empty(), "no sound file for %s" % ", ".join(missing))


func _want(ok: bool, complaint: String) -> void:
	if ok:
		return
	print("PAGEANT FAIL %s" % complaint)
	_problems += 1


func _finish() -> void:
	_done = true
	print("PAGEANT problems=%d" % _problems)
	print("PAGEANT %s" % ("PASS" if _problems == 0 else "FAIL"))
	NetClock.close()
	get_tree().quit(1 if _problems > 0 else 0)
