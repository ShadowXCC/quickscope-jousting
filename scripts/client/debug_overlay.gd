extends CanvasLayer
class_name DebugOverlay
## Numbers a ride and a shot have to be judged on, on screen.
##
## Not the HUD - that is M4, and it shows the player what they need to fight
## with. This shows what the netcode and the round are doing: link settings,
## measured RTT, resimulation counts, the gap, whether the host agreed with this
## machine about where its last shot went (M2), and the phase, pass, ammunition
## and wounds (M3). It is here because "hit registration is honest at 250 ms" is
## a claim that needs evidence while riding, not only in a test log.

@onready var _label: Label = $Label

var _sim: MatchSim
## Whether the numbers are on screen. Toggled with F3.
##
## [b]A playtest needs both states.[/b] The counters are evidence and have to be
## visible while riding - that is why this overlay exists - but M4 put a HUD
## underneath them, and the question "is the HUD readable" cannot be answered
## with ten lines of netcode diagnostics over the top of it.
var _shown := true
## The last authoritative answer about a shot from this machine.
var _last_shot := ""


func setup(sim: MatchSim) -> void:
	_sim = sim
	sim.shot_resolved.connect(_on_shot_resolved)


func _on_shot_resolved(shot: Dictionary) -> void:
	if int(shot.get("lane", -1)) != (_sim.local_rider.lane if _sim.local_rider != null else -2):
		return
	if shot.get("reject", "") != "":
		_last_shot = "refused: %s" % shot["reject"]
		return
	_last_shot = "%s at %.0f m, rewound %d ticks%s" % [
		Hitboxes.ZONE_NAMES.get(int(shot.get("zone", 0)), "?"),
		float(shot.get("range", 0.0)),
		int(shot.get("rewind", 0)),
		"  CLAMPED" if shot.get("clamped", false) else "",
	]


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_F3:
		_shown = not _shown
		_label.visible = _shown


func _process(_delta: float) -> void:
	if _sim == null or not _shown:
		return
	_label.text = "\n".join(_lines())


func _lines() -> PackedStringArray:
	var lines := PackedStringArray()
	# The version comes from the project; the milestone blurb is hand-written and
	# has to be changed with it. M12 shipped a frame captioned "M11" because only
	# the number updates itself, and it is in the top-left of every screenshot.
	lines.append("%s  —  Esc opens the pause menu  ·  F3 hides this" % ProjectSettings.get_setting("application/config/version", "?"))
	lines.append("%s  ·  %s" % [NetClock.describe(), _sim.rules.describe()])
	lines.append("peer %d  tick %d  rtt %.0f ms  %.0f fps" % [
		multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 0,
		NetworkTime.tick,
		NetworkTime.remote_rtt * 1000.0,
		Engine.get_frames_per_second(),
	])
	var entry := _sim.flow.at(NetworkTime.tick)
	lines.append("round %d  pass %d  %s  %+d ticks  ·  gap %.1f m  ·  score %d:%d" % [
		entry.round_number, entry.pass_index + 1,
		RoundFlow.PHASE_NAMES.get(entry.phase, "?").to_upper(),
		NetworkTime.tick - entry.tick, _sim.separation(),
		int(_sim.round_wins[RailsPath.LANE_A]), int(_sim.round_wins[RailsPath.LANE_B]),
	])
	# The handover, and whether this peer could survive one: a succession order
	# and a snapshot are what a migration is made of, and both are invisible
	# until the moment they are needed. See HostMigration.
	if _sim.migration != null:
		lines.append("migrate: %s  ·  next %s" % [
			_sim.migration.describe(), _sim.migration.describe_order()])

	# Every chair, not every lane: a 2v2 has four people and the empty ones say
	# so, which is how a short-handed team is read off the screen.
	for target: int in MatchSim.TARGETS:
		var rider := _sim.rider_for_target(target)
		if rider == null:
			continue
		var mine := " (you)" if rider == _sim.local_rider else ""
		lines.append("%s %s%s  resim %d/%d" % [
			RailsPath.lane_name(Hitboxes.lane_of_target(target)), rider.describe(), mine,
			rider.resim_ticks, rider.sim_ticks])

	var me := _sim.local_rider
	if me != null:
		# The accuracy curve, as the three numbers it actually comes down to.
		var state := "HIP"
		if me.rifle.in_snap_window(me.scope_time, me.mods):
			state = "SNAP"
		elif me.scope_time > 0.0:
			state = "SCOPED"
		lines.append("rifle: %s  cone %.2f deg  sway %.0f%%  bolt %d ticks%s  ammo %d  shots %d" % [
			state,
			me.rifle.cone_deg(me.scope_time, me.mods),
			me.rifle.total_sway_scale(me.scope_time, me.speed, me.tuning,
				NetworkTime.tick, me.wounds(), me.graze_tick, me.mods,
				me.separation_at(NetworkTime.tick)) * 100.0,
			me.bolt_remaining_at(NetworkTime.tick),
			# 0 ticks and a spent chamber are not the same thing: the cycle has
			# not started, and will not until the scope comes down.
			"  (spent, scope up)" if me.spent_and_scoped() else "",
			me.rifle.ammo,
			me.rifle.shots_fired,
		])
		if me.wounds() > 0 or me.horse_hits() > 0 or not me.is_alive():
			lines.append("condition: %s  ·  speed x%.2f  ·  handling x%.2f" % [
				"DOWN" if not me.is_alive() else "%d wound(s), %d horse hit(s)" % [
					me.wounds(), me.horse_hits()],
				me.tuning.speed_scale(me.wounds(), me.horse_hits()),
				me.tuning.handling_scale(me.horse_hits()),
			])

	# The honesty counters. Divergences are the number M2 exists to keep at
	# zero, so they are shown whether or not there are any.
	lines.append("shots %d fired / %d resolved · diverged %d · clamped %d · refused %d · dry %d" % [
		_sim.shots_fired, _sim.shots_resolved, _sim.shot_divergences,
		_sim.shot_clamps, _sim.shot_rejections, _sim.shots_dry,
	])
	if _last_shot != "":
		lines.append("last shot: %s" % _last_shot)

	lines.append("")
	# Two lines, each short enough to stay on a 1280x800 half. "Esc release" was
	# on the second one until v0.13.2 and had been wrong since v0.13.1, which
	# gave Escape to the pause menu - and the line above this block already says
	# so (v0.13.2).
	lines.append("W/S throttle · A/D weave · Q/E lean · RMB scope · LMB fire")
	lines.append("Enter ready · Space skip · R restart · B target")
	return lines
