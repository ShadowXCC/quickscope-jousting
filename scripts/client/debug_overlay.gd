extends CanvasLayer
class_name DebugOverlay
## Numbers a ride and a shot have to be judged on, on screen.
##
## Not the HUD - that is M4, and it shows the player what they need to fight
## with. This shows what the netcode is doing: link settings, measured RTT,
## resimulation counts, separation, and from M2 whether the host agreed with
## this machine about where its last shot went. It is here because "hit
## registration is honest at 250 ms" is a claim that needs evidence while
## riding, not only in a test log.

@onready var _label: Label = $Label

var _sim: MatchSim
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


func _process(_delta: float) -> void:
	if _sim == null:
		return
	_label.text = "\n".join(_lines())


func _lines() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("%s  —  M2 rifle and hitscan" % ProjectSettings.get_setting("application/config/version", "?"))
	lines.append(NetClock.describe())
	lines.append("peer %d  tick %d  rtt %.0f ms  %.0f fps" % [
		multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 0,
		NetworkTime.tick,
		NetworkTime.remote_rtt * 1000.0,
		Engine.get_frames_per_second(),
	])
	lines.append("separation %.1f m" % _sim.separation())

	for lane: int in MatchSim.LANES:
		var rider: Rider = _sim.rider_for_lane(lane)
		var mine := " (you)" if rider == _sim.local_rider else ""
		lines.append("%s%s  resim %d/%d" % [rider.describe(), mine, rider.resim_ticks, rider.sim_ticks])

	var me := _sim.local_rider
	if me != null:
		# The accuracy curve, as the three numbers it actually comes down to.
		var state := "HIP"
		if me.rifle.in_snap_window(me.scope_time):
			state = "SNAP"
		elif me.scope_time > 0.0:
			state = "SCOPED"
		lines.append("rifle: %s  cone %.2f deg  sway %.0f%%  bolt %d ticks  shots %d" % [
			state,
			me.rifle.cone_deg(me.scope_time),
			me.rifle.sway_scale(me.scope_time) * me.rifle.speed_factor(me.speed, me.tuning) * 100.0,
			me.rifle.bolt_remaining(NetworkTime.tick),
			me.rifle.shots_fired,
		])

	# The honesty counters. Divergences are the number M2 exists to keep at
	# zero, so they are shown whether or not there are any.
	lines.append("shots %d fired / %d resolved · diverged %d · clamped %d · refused %d" % [
		_sim.shots_fired, _sim.shots_resolved, _sim.shot_divergences,
		_sim.shot_clamps, _sim.shot_rejections,
	])
	if _last_shot != "":
		lines.append("last shot: %s" % _last_shot)

	lines.append("")
	lines.append("W/S throttle · A/D weave · Q/E lean · RMB scope · LMB fire · R reset · B target · Esc release")
	return lines
