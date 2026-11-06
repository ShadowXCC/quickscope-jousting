extends RefCounted
class_name MatchState
## A complete, serializable snapshot of the authoritative simulation.
##
## docs/DESIGN.md requires this from the first commit, and the reason is host
## migration (M9): if the full sim state can always be written out and read
## back, migration is "serialize, elect, transfer, re-handshake" rather than an
## archaeology project. The same snapshot is what a ranked
## [code]ServerProgressionStore[/code] would validate against later.
##
## So the fields M1 could not fill were declared anyway rather than being added
## later and reshaping the format. M3 filled the ammunition and the wounds, and
## reshaped them once: a wound is remembered as the tick it landed on rather
## than as a count, because that is what [Rider] needs to answer "how wounded
## was this rider at tick N". [member RiderSnapshot.shield_intact] waits for M5.
##
## [member FORMAT] is bumped whenever the shape changes, so a migration or a
## loaded save can refuse a snapshot it does not understand instead of
## misreading one. Format 2 added [member RiderSnapshot.scope_time] in M2;
## format 3 added the round timeline and the condition M3 keeps on a rider, and
## format 4 added [member RiderSnapshot.side], the rail its distance is measured
## along.

const FORMAT := 4


## One rider's state. Mirrors [Rider]'s replicated properties plus identity.
class RiderSnapshot extends RefCounted:
	var lane := RailsPath.LANE_A
	var peer_id := 0
	## Which side of the tilt the rider was on. Replicated state, because the
	## distance below is measured along that side's rail - see [member Rider.side].
	var side := RailsPath.LANE_A
	var distance := 0.0
	var lateral := 0.0
	var speed := 0.0
	var lateral_velocity := 0.0
	var lean := 0.0
	var aim_yaw := 0.0
	var aim_pitch := 0.0
	var scope_time := 0.0
	var ammo := 0
	## Ticks rather than counts, matching [Rider]: the effects of damage are
	## read off the tick it landed on, so a restored rider has to carry the same
	## answer to "how wounded was this at tick N".
	var wound_ticks := PackedInt32Array()
	var horse_hit_ticks := PackedInt32Array()
	var graze_tick := -1
	var death_tick := -1
	## M5, when the second gets a plate to swing.
	var shield_intact := false

	static func of(rider: Rider) -> RiderSnapshot:
		var s := RiderSnapshot.new()
		s.lane = rider.lane
		s.peer_id = rider.peer_id
		s.side = rider.side
		s.distance = rider.distance
		s.lateral = rider.lateral
		s.speed = rider.speed
		s.lateral_velocity = rider.lateral_velocity
		s.lean = rider.lean
		s.aim_yaw = rider.aim_yaw
		s.aim_pitch = rider.aim_pitch
		s.scope_time = rider.scope_time
		s.ammo = rider.rifle.ammo
		s.wound_ticks = rider.wound_ticks.duplicate()
		s.horse_hit_ticks = rider.horse_hit_ticks.duplicate()
		s.graze_tick = rider.graze_tick
		s.death_tick = rider.death_tick
		return s

	## Write this snapshot back onto a rider, including the derived transform.
	func apply_to(rider: Rider) -> void:
		rider.lane = lane
		rider.peer_id = peer_id
		rider.side = side
		rider.distance = distance
		rider.lateral = lateral
		rider.speed = speed
		rider.lateral_velocity = lateral_velocity
		rider.lean = lean
		rider.aim_yaw = aim_yaw
		rider.aim_pitch = aim_pitch
		rider.scope_time = scope_time
		rider.wound_ticks = wound_ticks.duplicate()
		rider.horse_hit_ticks = horse_hit_ticks.duplicate()
		rider.graze_tick = graze_tick
		rider.death_tick = death_tick
		if rider.rifle != null:
			rider.rifle.ammo = ammo
		if rider.rails != null:
			rider.apply_transform()

	func to_dict() -> Dictionary:
		return {
			"lane": lane, "peer": peer_id, "side": side,
			"d": distance, "lat": lateral, "v": speed, "latv": lateral_velocity,
			"lean": lean, "ay": aim_yaw, "ap": aim_pitch, "scope": scope_time,
			"ammo": ammo, "shield": shield_intact,
			"wounds": wound_ticks, "horse": horse_hit_ticks,
			"graze": graze_tick, "death": death_tick,
		}

	static func from_dict(d: Dictionary) -> RiderSnapshot:
		var s := RiderSnapshot.new()
		s.lane = int(d.get("lane", RailsPath.LANE_A))
		s.peer_id = int(d.get("peer", 0))
		s.side = int(d.get("side", RailsPath.LANE_A))
		s.distance = float(d.get("d", 0.0))
		s.lateral = float(d.get("lat", 0.0))
		s.speed = float(d.get("v", 0.0))
		s.lateral_velocity = float(d.get("latv", 0.0))
		s.lean = float(d.get("lean", 0.0))
		s.aim_yaw = float(d.get("ay", 0.0))
		s.aim_pitch = float(d.get("ap", 0.0))
		s.scope_time = float(d.get("scope", 0.0))
		s.ammo = int(d.get("ammo", 0))
		s.wound_ticks = PackedInt32Array(d.get("wounds", PackedInt32Array()))
		s.horse_hit_ticks = PackedInt32Array(d.get("horse", PackedInt32Array()))
		s.graze_tick = int(d.get("graze", -1))
		s.death_tick = int(d.get("death", -1))
		s.shield_intact = bool(d.get("shield", false))
		return s


## Sim tick this snapshot was taken at.
var tick := 0
## Rounds won so far, by lane. First to 3 takes the match (M4).
var round_wins := {RailsPath.LANE_A: 0, RailsPath.LANE_B: 0}
## Which round and which pass within it. Both advance from M3.
var round_number := 1
var pass_index := 0
## Seeded so a migrated host continues the same sequence rather than starting a
## new one. Nothing consumes it until there is something random to decide.
var rng_seed := 0
## Riders, keyed by lane.
var riders := {}
## The round timeline, as [method RoundFlow.to_array] writes it. A migrated host
## republishes it unchanged, which is what keeps the new host's riders in the
## same phase of the same pass as the old one's.
var timeline := []


static func capture(p_tick: int, p_riders: Dictionary) -> MatchState:
	var state := MatchState.new()
	state.tick = p_tick
	for lane: int in p_riders:
		state.riders[lane] = RiderSnapshot.of(p_riders[lane])
	return state


## Restore onto live riders. Lanes present in the snapshot but missing from
## [param p_riders] are ignored rather than fatal, so a migration into a
## differently-populated arena degrades instead of crashing.
func restore(p_riders: Dictionary) -> void:
	for lane: int in riders:
		if p_riders.has(lane):
			(riders[lane] as RiderSnapshot).apply_to(p_riders[lane])


func to_dict() -> Dictionary:
	var rider_dicts := {}
	for lane: int in riders:
		rider_dicts[lane] = (riders[lane] as RiderSnapshot).to_dict()
	return {
		"format": FORMAT,
		"tick": tick,
		"round": round_number,
		"pass": pass_index,
		"wins": round_wins.duplicate(),
		"seed": rng_seed,
		"riders": rider_dicts,
		"timeline": timeline,
	}


## Returns null if the snapshot is from a format this build does not know.
static func from_dict(d: Dictionary) -> MatchState:
	if int(d.get("format", 0)) != FORMAT:
		push_error("MatchState format %s, expected %d" % [d.get("format", "missing"), FORMAT])
		return null
	var state := MatchState.new()
	state.tick = int(d.get("tick", 0))
	state.round_number = int(d.get("round", 1))
	state.pass_index = int(d.get("pass", 0))
	state.rng_seed = int(d.get("seed", 0))
	var wins: Dictionary = d.get("wins", {})
	for lane: int in wins:
		state.round_wins[int(lane)] = int(wins[lane])
	var rider_dicts: Dictionary = d.get("riders", {})
	for lane: int in rider_dicts:
		state.riders[int(lane)] = RiderSnapshot.from_dict(rider_dicts[lane])
	state.timeline = d.get("timeline", [])
	return state


## Bytes, for sending over the wire during a migration or writing to disk.
func to_bytes() -> PackedByteArray:
	return var_to_bytes(to_dict())


static func from_bytes(bytes: PackedByteArray) -> MatchState:
	var parsed = bytes_to_var(bytes)
	if parsed is not Dictionary:
		push_error("MatchState bytes did not decode to a dictionary")
		return null
	return from_dict(parsed)
