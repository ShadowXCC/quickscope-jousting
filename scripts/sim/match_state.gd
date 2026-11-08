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
## was this rider at tick N". M5 filled the plate, as a tick for the same
## reason.
##
## [member FORMAT] is bumped whenever the shape changes, so a migration or a
## loaded save can refuse a snapshot it does not understand instead of
## misreading one. Format 2 added [member RiderSnapshot.scope_time] in M2;
## format 3 added the round timeline and the condition M3 keeps on a rider,
## format 4 added [member RiderSnapshot.side], the rail its distance is measured
## along, and format 5 split a rider into a mount and its seats when M5 put two
## players on one horse.

const FORMAT := 5


## One mount's state, and both its riders'. Mirrors [Mount]'s replicated
## properties plus identity.
##
## [b]Renamed in nothing and reshaped once.[/b] It is still keyed by lane, and a
## lane is still a team - M5 put two riders on one horse rather than two horses
## on a team, so the snapshot grew seats inside a mount instead of growing
## entries. Format 5 is that change.
class RiderSnapshot extends RefCounted:
	var lane := RailsPath.LANE_A
	## Which side of the tilt the mount was on. Replicated state, because the
	## distance below is measured along that side's rail - see [member Mount.side].
	var side := RailsPath.LANE_A
	var distance := 0.0
	var lateral := 0.0
	var speed := 0.0
	var lateral_velocity := 0.0
	var lean := 0.0
	var heading := 0.0
	var ammo := 0
	## The horse's, because the pair share it. Ticks rather than counts,
	## matching [Mount]: the effects of damage are read off the tick they landed
	## on, so a restored mount has to carry the same answer to "how degraded was
	## this at tick N".
	var horse_hit_ticks := PackedInt32Array()
	## Both chairs, in seat order.
	var seats: Array[SeatSnapshot] = []

	static func of(mount: Mount) -> RiderSnapshot:
		var s := RiderSnapshot.new()
		s.lane = mount.lane
		s.side = mount.side
		s.distance = mount.distance
		s.lateral = mount.lateral
		s.speed = mount.speed
		s.lateral_velocity = mount.lateral_velocity
		s.lean = mount.lean
		s.heading = mount.heading
		s.ammo = mount.rifle.ammo if mount.rifle != null else 0
		s.horse_hit_ticks = mount.horse_hit_ticks.duplicate()
		for seat: int in Hitboxes.SEATS:
			s.seats.append(SeatSnapshot.of(mount.seat_at(seat), seat))
		return s

	## Write this snapshot back onto a mount, including the derived transform.
	func apply_to(mount: Mount) -> void:
		mount.lane = lane
		mount.side = side
		mount.distance = distance
		mount.lateral = lateral
		mount.speed = speed
		mount.lateral_velocity = lateral_velocity
		mount.lean = lean
		mount.heading = heading
		mount.horse_hit_ticks = horse_hit_ticks.duplicate()
		if mount.rifle != null:
			mount.rifle.ammo = ammo
		for snapshot in seats:
			snapshot.apply_to(mount.seat_at(snapshot.seat))
		if mount.rails != null:
			mount.apply_transform()

	func to_dict() -> Dictionary:
		var seat_dicts := []
		for snapshot in seats:
			seat_dicts.append(snapshot.to_dict())
		return {
			"lane": lane, "side": side,
			"d": distance, "lat": lateral, "v": speed, "latv": lateral_velocity,
			"lean": lean, "head": heading, "ammo": ammo,
			"horse": horse_hit_ticks, "seats": seat_dicts,
		}

	static func from_dict(d: Dictionary) -> RiderSnapshot:
		var s := RiderSnapshot.new()
		s.lane = int(d.get("lane", RailsPath.LANE_A))
		s.side = int(d.get("side", RailsPath.LANE_A))
		s.distance = float(d.get("d", 0.0))
		s.lateral = float(d.get("lat", 0.0))
		s.speed = float(d.get("v", 0.0))
		s.lateral_velocity = float(d.get("latv", 0.0))
		s.lean = float(d.get("lean", 0.0))
		s.heading = float(d.get("head", 0.0))
		s.ammo = int(d.get("ammo", 0))
		s.horse_hit_ticks = PackedInt32Array(d.get("horse", PackedInt32Array()))
		for item: Variant in d.get("seats", []):
			if item is Dictionary:
				s.seats.append(SeatSnapshot.from_dict(item))
		return s


## One person on the horse. What differs between the two of them.
class SeatSnapshot extends RefCounted:
	var seat := Hitboxes.SEAT_PRIMARY
	var peer_id := 0
	var aim_yaw := 0.0
	var aim_pitch := 0.0
	var scope_time := 0.0
	var shield_yaw := 0.0
	var shield_pitch := 0.0
	var wound_ticks := PackedInt32Array()
	var graze_tick := -1
	var death_tick := -1
	## The tick the plate was ripped away on, or -1 while it is whole. A tick
	## rather than the flag this field held before M5, for the reason a wound is
	## one: "was it there at tick N" has to have one answer.
	var shield_broken_tick := -1

	static func of(rider: Rider, index: int) -> SeatSnapshot:
		var s := SeatSnapshot.new()
		s.seat = index
		if rider == null:
			return s
		s.peer_id = rider.peer_id
		s.aim_yaw = rider.aim_yaw
		s.aim_pitch = rider.aim_pitch
		s.scope_time = rider.scope_time
		s.shield_yaw = rider.shield_yaw
		s.shield_pitch = rider.shield_pitch
		s.wound_ticks = rider.wound_ticks.duplicate()
		s.graze_tick = rider.graze_tick
		s.death_tick = rider.death_tick
		s.shield_broken_tick = rider.shield_broken_tick
		return s

	func apply_to(rider: Rider) -> void:
		if rider == null:
			return
		rider.seat = seat
		rider.peer_id = peer_id
		rider.aim_yaw = aim_yaw
		rider.aim_pitch = aim_pitch
		rider.scope_time = scope_time
		rider.shield_yaw = shield_yaw
		rider.shield_pitch = shield_pitch
		rider.wound_ticks = wound_ticks.duplicate()
		rider.graze_tick = graze_tick
		rider.death_tick = death_tick
		rider.shield_broken_tick = shield_broken_tick

	func to_dict() -> Dictionary:
		return {
			"seat": seat, "peer": peer_id,
			"ay": aim_yaw, "ap": aim_pitch, "scope": scope_time,
			"sy": shield_yaw, "sp": shield_pitch,
			"wounds": wound_ticks, "graze": graze_tick, "death": death_tick,
			"shield": shield_broken_tick,
		}

	static func from_dict(d: Dictionary) -> SeatSnapshot:
		var s := SeatSnapshot.new()
		s.seat = int(d.get("seat", Hitboxes.SEAT_PRIMARY))
		s.peer_id = int(d.get("peer", 0))
		s.aim_yaw = float(d.get("ay", 0.0))
		s.aim_pitch = float(d.get("ap", 0.0))
		s.scope_time = float(d.get("scope", 0.0))
		s.shield_yaw = float(d.get("sy", 0.0))
		s.shield_pitch = float(d.get("sp", 0.0))
		s.wound_ticks = PackedInt32Array(d.get("wounds", PackedInt32Array()))
		s.graze_tick = int(d.get("graze", -1))
		s.death_tick = int(d.get("death", -1))
		s.shield_broken_tick = int(d.get("shield", -1))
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
## Mounts, keyed by lane, each carrying its seats.
var riders := {}
## The round timeline, as [method RoundFlow.to_array] writes it. A migrated host
## republishes it unchanged, which is what keeps the new host's riders in the
## same phase of the same pass as the old one's.
var timeline := []


static func capture(p_tick: int, p_mounts: Dictionary) -> MatchState:
	var state := MatchState.new()
	state.tick = p_tick
	for lane: int in p_mounts:
		state.riders[lane] = RiderSnapshot.of(p_mounts[lane])
	return state


## Restore onto live riders. Lanes present in the snapshot but missing from
## [param p_riders] are ignored rather than fatal, so a migration into a
## differently-populated arena degrades instead of crashing.
func restore(p_mounts: Dictionary) -> void:
	for lane: int in riders:
		if p_mounts.has(lane):
			(riders[lane] as RiderSnapshot).apply_to(p_mounts[lane])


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
