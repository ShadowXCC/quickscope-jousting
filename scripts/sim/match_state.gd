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
## players on one horse. Format 6 added [member SeatSnapshot.token] and
## [method rebase], which are what M9 finally needed of all this. Format 7 added
## the scope pair, once the bolt began to be worked with the rifle down.
##
## [b]M9 found two things the snapshot could not say, and both are about
## identity rather than about state.[/b]
##
## [br]1. [b]A peer id does not survive a migration.[/b] Godot 4.7 hands them out
##    at random (the M0 spike finding) and a reconnection draws fresh ones, so
##    [member SeatSnapshot.peer_id] names nobody once the host it was issued by
##    is gone. The chair therefore also remembers a
##    [member SeatSnapshot.token] - a name its occupant chose for itself and
##    keeps across the reconnect - and that is what a new host seats people by.
## [br]2. [b]A tick does not survive one either.[/b] netfox resets its counter to
##    zero in [method _NetworkTime.start], and every condition in this game is
##    remembered as the tick it landed on. Restored as they stand, a snapshot's
##    wounds are a thousand ticks in the future and nobody is hurt. See
##    [method rebase].

const FORMAT := 8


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

	## [param p_owners] names chairs by target id; see
	## [method MatchState.capture].
	static func of(mount: Mount, p_owners: Dictionary = {}) -> RiderSnapshot:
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
			var target := Hitboxes.target_id(mount.lane, seat)
			s.seats.append(SeatSnapshot.of(mount.seat_at(seat), seat,
				p_owners.get(target, {})))
		return s

	## Write this snapshot back onto a mount, including the derived transform.
	##
	## [param with_position] false leaves the rails scalars - where the horse is,
	## which way it faces and how fast it is going - as the mount already has
	## them, and restores only what the pair have [i]done[/i]: the ammunition,
	## the horse's degrade and both seats' condition. That is the half a
	## migration wants (M9): the pass is re-ridden from its line, so the line is
	## where the horses belong, while the wounds and the chambered rounds have to
	## be exactly what the old host had. Restoring the position as well would put
	## the pair back mid-pass for the ticks before the hold took hold.
	func apply_to(mount: Mount, with_position: bool = true) -> void:
		mount.lane = lane
		if with_position:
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
			snapshot.apply_to(mount.seat_at(snapshot.seat), with_position)
		if with_position and mount.rails != null:
			mount.apply_transform()


	## Move every tick this snapshot remembers by [param offset]. See
	## [method MatchState.rebase].
	func rebase(offset: int) -> void:
		horse_hit_ticks = MatchState.shift_ticks(horse_hit_ticks, offset)
		for snapshot in seats:
			snapshot.rebase(offset)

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
	## What the occupant calls itself, surviving the reconnection its peer id
	## does not (M9). Empty for an empty chair, and
	## [constant SeatTable.BOT_TOKEN] for one a bot is filling.
	var token := ""
	## Which of that machine's players, for the reason [SeatTable] keeps one: a
	## splitscreen pair is one token holding two chairs, and after a migration
	## they have to go back to the same two.
	var slot := 0
	var aim_yaw := 0.0
	var aim_pitch := 0.0
	var scope_time := 0.0
	## When the scope last came up and last went down. Carried because the bolt
	## is derived from these and a fire tick, so a snapshot without them cannot
	## say whether a restored rifle is loaded.
	var scope_up_tick := Rider.SCOPE_NEVER_UP
	var scope_down_tick := Rider.SCOPE_DOWN_SINCE
	var shield_yaw := 0.0
	var shield_pitch := 0.0
	var wound_ticks := PackedInt32Array()
	var graze_tick := -1
	var death_tick := -1
	## The tick the plate was ripped away on, or -1 while it is whole. A tick
	## rather than the flag this field held before M5, for the reason a wound is
	## one: "was it there at tick N" has to have one answer.
	var shield_broken_tick := -1
	## The Long Road's (M22): a Remount, a second death, the plate broken again, the items spent and
	## the once-a-joust guards. Ticks and counts, all -1 or 0 when nothing happened.
	var gear := {}
	const GEAR_TICKS := ["remount_tick", "final_death_tick", "shield_rebroken_tick", "helm_tick",
		"breastplate_tick", "iron_will_tick", "heavy_tick"]
	const GEAR_COUNTS := ["remounts_used", "dressings_used"]

	## [param p_owner] is [code]{token, slot}[/code]; see
	## [method MatchState.capture].
	static func of(rider: Rider, index: int, p_owner: Dictionary = {}) -> SeatSnapshot:
		var s := SeatSnapshot.new()
		s.seat = index
		if rider == null:
			return s
		s.peer_id = rider.peer_id
		var token: Variant = p_owner.get("token", "")
		s.token = token if token is String else ""
		s.slot = int(p_owner.get("slot", 0))
		s.aim_yaw = rider.aim_yaw
		s.aim_pitch = rider.aim_pitch
		s.scope_time = rider.scope_time
		s.scope_up_tick = rider.scope_up_tick
		s.scope_down_tick = rider.scope_down_tick
		s.shield_yaw = rider.shield_yaw
		s.shield_pitch = rider.shield_pitch
		s.wound_ticks = rider.wound_ticks.duplicate()
		s.graze_tick = rider.graze_tick
		s.death_tick = rider.death_tick
		s.shield_broken_tick = rider.shield_broken_tick
		# Only what happened, so a snapshot of a match without gear reads as it always did.
		for field: String in GEAR_TICKS:
			if int(rider.get(field)) >= 0:
				s.gear[field] = int(rider.get(field))
		for field: String in GEAR_COUNTS:
			if int(rider.get(field)) > 0:
				s.gear[field] = int(rider.get(field))
		return s

	## [param with_position] false leaves the aim and the plate where they are
	## and restores only the condition. See [method RiderSnapshot.apply_to].
	##
	## [b]The peer id is never written back.[/b] It is recorded so a snapshot is
	## a complete account of the match it was taken in, but it names a session
	## rather than a person: after a migration the chair's occupant has a new one
	## and the host re-seats by [member token]. Writing the old id onto a live
	## rider would hand the chair to nobody.
	func apply_to(rider: Rider, with_position: bool = true) -> void:
		if rider == null:
			return
		rider.seat = seat
		if with_position:
			rider.aim_yaw = aim_yaw
			rider.aim_pitch = aim_pitch
			rider.scope_time = scope_time
			rider.scope_up_tick = scope_up_tick
			rider.scope_down_tick = scope_down_tick
			rider.shield_yaw = shield_yaw
			rider.shield_pitch = shield_pitch
		rider.wound_ticks = wound_ticks.duplicate()
		rider.graze_tick = graze_tick
		rider.death_tick = death_tick
		rider.shield_broken_tick = shield_broken_tick
		for field: String in GEAR_TICKS:
			rider.set(field, int(gear.get(field, -1)))
		for field: String in GEAR_COUNTS:
			rider.set(field, int(gear.get(field, 0)))


	func rebase(offset: int) -> void:
		# The rest sentinels are negative, so shift_tick passes them through and
		# only a scope that really came up or went down is moved.
		scope_up_tick = MatchState.shift_tick(scope_up_tick, offset)
		scope_down_tick = MatchState.shift_tick(scope_down_tick, offset)
		wound_ticks = MatchState.shift_ticks(wound_ticks, offset)
		graze_tick = MatchState.shift_tick(graze_tick, offset)
		death_tick = MatchState.shift_event(death_tick, offset)
		shield_broken_tick = MatchState.shift_event(shield_broken_tick, offset)
		for field: String in GEAR_TICKS:
			if gear.has(field):
				gear[field] = MatchState.shift_event(int(gear[field]), offset)

	func to_dict() -> Dictionary:
		var d := {
			"seat": seat, "peer": peer_id, "token": token, "slot": slot,
			"ay": aim_yaw, "ap": aim_pitch, "scope": scope_time,
			"up": scope_up_tick, "down": scope_down_tick,
			"sy": shield_yaw, "sp": shield_pitch,
			"wounds": wound_ticks, "graze": graze_tick, "death": death_tick,
			"shield": shield_broken_tick,
		}
		if not gear.is_empty():
			d["gear"] = gear.duplicate()
		return d

	static func from_dict(d: Dictionary) -> SeatSnapshot:
		var s := SeatSnapshot.new()
		s.seat = int(d.get("seat", Hitboxes.SEAT_PRIMARY))
		s.peer_id = int(d.get("peer", 0))
		# Anything that is not a string reads as no token at all, for the reason
		# M8's loadouts do: this arrives over the wire, and a peer must not be
		# able to stop another one by declaring nonsense.
		var raw: Variant = d.get("token", "")
		s.token = raw if raw is String else ""
		s.slot = clampi(int(d.get("slot", 0)), 0, Hitboxes.SEATS_PER_MOUNT - 1)
		s.aim_yaw = float(d.get("ay", 0.0))
		s.aim_pitch = float(d.get("ap", 0.0))
		s.scope_time = float(d.get("scope", 0.0))
		# Defaulted to rest rather than 0, which would be a scope that came up
		# on tick zero and a bolt nobody can explain.
		s.scope_up_tick = int(d.get("up", Rider.SCOPE_NEVER_UP))
		s.scope_down_tick = int(d.get("down", Rider.SCOPE_DOWN_SINCE))
		s.shield_yaw = float(d.get("sy", 0.0))
		s.shield_pitch = float(d.get("sp", 0.0))
		s.wound_ticks = PackedInt32Array(d.get("wounds", PackedInt32Array()))
		s.graze_tick = int(d.get("graze", -1))
		s.death_tick = int(d.get("death", -1))
		s.shield_broken_tick = int(d.get("shield", -1))
		var g: Variant = d.get("gear", {})
		if g is Dictionary:
			for field: String in GEAR_TICKS + GEAR_COUNTS:
				if (g as Dictionary).has(field):
					s.gear[field] = int((g as Dictionary)[field])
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


## [param p_owners] names each chair's occupant by target id, as
## [code]{target: {"token": String, "slot": int}}[/code] - a name that survives
## the reconnection a peer id does not, and which of that machine's players it
## belongs to. [method SeatTable.to_owners] builds it. Omitted where nothing is
## going to migrate: every unit test, and the disk format a ranked store would
## validate.
static func capture(p_tick: int, p_mounts: Dictionary, p_owners: Dictionary = {}) -> MatchState:
	var state := MatchState.new()
	state.tick = p_tick
	for lane: int in p_mounts:
		state.riders[lane] = RiderSnapshot.of(p_mounts[lane], p_owners)
	return state


## Restore onto live riders. Lanes present in the snapshot but missing from
## [param p_riders] are ignored rather than fatal, so a migration into a
## differently-populated arena degrades instead of crashing.
##
## [param with_position] false restores only what the match did to the pair and
## not where they are. See [method RiderSnapshot.apply_to].
func restore(p_mounts: Dictionary, with_position: bool = true) -> void:
	for lane: int in riders:
		if p_mounts.has(lane):
			(riders[lane] as RiderSnapshot).apply_to(p_mounts[lane], with_position)


## Who was in the chair at [param target], as [code]{token, slot}[/code]. An
## empty token means nobody.
func owner_of(target: int) -> Dictionary:
	var snapshot: RiderSnapshot = riders.get(Hitboxes.lane_of_target(target))
	if snapshot == null:
		return {"token": "", "slot": 0}
	var seat := Hitboxes.seat_of_target(target)
	for entry in snapshot.seats:
		if entry.seat == seat:
			return {"token": entry.token, "slot": entry.slot}
	return {"token": "", "slot": 0}


## What the chair at [param target] was called, or empty.
func token_of(target: int) -> String:
	return String(owner_of(target).get("token", ""))


## Move every tick this snapshot remembers into a new epoch (M9).
##
## [b]Why a snapshot has an epoch at all.[/b] Everything discrete in this game is
## remembered as the tick it happened on - a wound, a death, a ripped plate, a
## scheduled phase - because keying to a tick is what makes an event idempotent
## and rollback-safe. The ticks themselves are netfox's counter, and
## [method _NetworkTime.start] sets that counter back to zero: a migrated host's
## first tick is 0 however long the match has been running. So a snapshot taken
## at tick 9000 and restored as it stands describes a match whose every wound
## lands nine thousand ticks from now, which reads as a pair of unhurt riders
## with full plates.
##
## Rebasing moves the whole account by one offset, which preserves what every
## one of those ticks is actually asked: how long ago, and in what order. Ticks
## that mean "never" ([code]-1[/code]) stay that way, and a scheduled phase still
## in the future stays in the future.
func rebase(offset: int) -> void:
	if offset == 0:
		return
	tick += offset
	for lane: int in riders:
		(riders[lane] as RiderSnapshot).rebase(offset)
	var moved := []
	for item: Variant in timeline:
		if item is not Array or (item as Array).is_empty():
			moved.append(item)
			continue
		var entry := (item as Array).duplicate()
		entry[0] = int(entry[0]) + offset
		moved.append(entry)
	timeline = moved


## A tick moved into a new epoch, leaving "never" alone.
static func shift_tick(value: int, offset: int) -> int:
	return value if value < 0 else value + offset


## The tick a lasting state began on - a death, a ripped plate, a piece of gear spent - moved into
## a new epoch, and never earlier than its start.
##
## [b]Negative is "never" for these, so a state older than the new epoch has to land on 0.[/b] A
## successor's clock starts at zero, so [method shift_tick] moved a plate ripped away 46 ticks
## before the snapshot to tick -46, which reads as a plate that was never touched: M29's
## migration_check found both seconds' plates whole again after a handover. A wound list and a
## graze keep their true age - a list is counted rather than tested for "never", and a graze decays,
## so clamping one would make an old graze fresh.
static func shift_event(value: int, offset: int) -> int:
	return value if value < 0 else maxi(0, value + offset)


static func shift_ticks(values: PackedInt32Array, offset: int) -> PackedInt32Array:
	var moved := PackedInt32Array()
	for value: int in values:
		moved.append(shift_tick(value, offset))
	return moved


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
