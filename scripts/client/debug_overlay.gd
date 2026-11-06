extends CanvasLayer
class_name DebugOverlay
## Numbers an M1 ride has to be judged on, on screen.
##
## Not the HUD - that is M4, and it shows the player what they need to fight
## with. This shows what the netcode is doing: link settings, measured RTT,
## resimulation counts, separation. It is here because "two clients ride
## convincingly at a simulated 80 ms / 5% loss" is a claim that needs evidence
## while riding, not just in a test log.

@onready var _label: Label = $Label

var _sim: MatchSim


func setup(sim: MatchSim) -> void:
	_sim = sim


func _process(_delta: float) -> void:
	if _sim == null:
		return
	_label.text = "\n".join(_lines())


func _lines() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("%s  —  M1 rails riding" % ProjectSettings.get_setting("application/config/version", "?"))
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

	lines.append("")
	lines.append("W/S throttle · A/D weave · Q/E lean · mouse aim · R reset · Esc release")
	return lines
