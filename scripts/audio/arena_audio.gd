extends Node
class_name ArenaAudio
## What the arena sounds like (M11): shots, strikes, hooves and the ground under
## all of it.
##
## [b]A listener, not a participant.[/b] Everything here is derived from signals
## the simulation already broadcasts and from state every peer already has. No
## sound crosses the wire, nothing here is authoritative, and a peer that was
## wrong about what it could hear would already be wrong about the match. That
## is the same rule the killcam and the camo layer keep.
##
## [b]Your own rifle is instant; everyone else's is late.[/b] A shot is heard
## twice over in this game: [signal MatchSim.shot_fired] fires on the shooter's
## own machine the moment it pulls, which is when its own crack plays, and
## [signal MatchSim.shot_resolved] fires on every peer with the host's answer,
## which is when everybody else's does - delayed by the distance over the speed
## of sound. At the ranges docs/DESIGN.md sets, that delay is 0.4 to 1.5 seconds,
## so an enemy shot arrives, hits or misses, and is then explained by a crack
## from the direction it came from. It is the single most useful thing a player
## can be told without a HUD element.
##
## [b]The strike is placed where the round stopped, not where it was aimed.[/b]
## [member MatchSim.shot_resolved] carries the host's impact point, so the thud
## comes from the horse that blocked it or the turf behind - which is how a
## player learns that the animal is cover without being told.

## How far away a horse's hooves are still worth a voice, in metres.
##
## [b]A cull, not an inaudibility claim.[/b] A galloping horse is faintly
## audible a long way off and [SoundField] would happily play it: at a gallop
## that is nine voices a second per mount, for a sound at -25 dB that no player
## will ever pick out of their own horse. The far team's hooves are dropped
## because they are noise in the voice pool, and that is the honest reason.
const HOOF_RANGE_M := 90.0
## Metres a galloping horse covers in one stride, and beats to a stride.
const STRIDE_M := 6.0
const BEATS_PER_STRIDE := 4
## Below this the animal is not galloping and its feet are not worth a cue.
const HOOF_SPEED := 3.0
## How loud the ground is under everything else.
const WIND_DB := -17.0
const CROWD_DB := -23.0
## The least time between two snorts out of the same horse, in ticks.
##
## [b]Three things ask the horse to snort and two of them are half a second
## apart.[/b] A round forms, and 500 ms later it charges - so the snort at the
## line and the snort as it picks up would land on top of each other, and the
## sound is 0.34 s long. Rather than drop a trigger, the horse is simply not
## allowed to snort twice inside this window: whichever asks first is heard and
## the other is swallowed. On the passes after the first the two are minutes
## apart and both play.
const SNORT_GAP_TICKS := 90
## How often a standing horse snorts, and how far the second one is offset so
## that two horses on the line do not breathe in unison.
const IDLE_SNORT_TICKS := 480
const IDLE_SNORT_STAGGER := 240
## How often the owl calls on a clear night, in ticks, and how far off in the wood it sits.
const OWL_TICKS := 2220
const OWL_M := 150.0
## A roll from nearer than this is heard as a clap: the crack has not been eaten by the air yet.
const CLAP_M := 1500.0

var mixer: AudioMixer
## Lanes one of this machine's players is riding. Rebuilt by the arena, exactly
## as [member ShotView.local_lanes] is and for the same reason.
var local_lanes: Array[int] = []

var _sim: MatchSim
var _views: Array[PlayerView] = []
## lane -> the last beat of its stride that was cued.
var _stride := {}
## Ticks left on each local lane's bolt, as it was last looked at, so the two
## edges worth hearing can be spotted. See _hear_the_bolt.
var _bolt := {}
## lane -> whether it was galloping when it was last looked at, so the moment it
## picks up can be spotted. The same edge-watching _bolt is on.
var _galloping := {}
## lane -> the last idle-snort window it was heard in, and the tick it last
## snorted at for any reason. See _hear_the_horse.
var _idle_snort := {}
var _snorted := {}
var _ambience: Array[AudioStreamPlayer] = []
## The world the beds are for (M18), and the owl's last window.
var _pick: WorldPick = null
var _owl := -1
## How big a crowd is watching (M20): a [method MatchRules.crowd_level], 0 none to 3 a final. The
## gallery until the rules say otherwise, which is every match before M20.
var crowd_level := 1

## The crowd reacted (M20): what to, and how excited it is, 0 to 1. [ArenaStands] stands up to it.
signal crowd_reacted(kind: StringName, amount: float)

## The crowd's reactions, as dB at a tourney's level, and how excited each makes the stands.
const REACTIONS := {
	SoundBank.CROWD_CHEER: [-14.0, 0.85], SoundBank.CROWD_GASP: [-17.0, 0.45],
	SoundBank.CROWD_GROAN: [-16.0, 0.35], SoundBank.CROWD_ROAR: [-11.0, 1.0],
}
## A beat after what they react to.
const REACTION_BEAT := 0.22
## A miss this close to a rider's head is a near one.
const NEAR_MISS_M := 1.1
## The underdog's kill is louder by this.
const UNDERDOG_DB := 3.0
var _heard_shots := {}


func attach(sim: MatchSim, p_mixer: AudioMixer, views: Array[PlayerView]) -> void:
	_sim = sim
	mixer = p_mixer
	_views = views
	sim.shot_fired.connect(_on_shot_fired)
	sim.shot_resolved.connect(_on_shot_resolved)
	sim.rounds_chambered.connect(_on_rounds_chambered)
	sim.trigger_refused.connect(_on_trigger_refused)
	sim.round_started.connect(_on_round_started)
	sim.match_ended.connect(_on_match_ended_crowd)
	sim.rules_published.connect(_on_rules_published)
	_pick = sim.world_pick
	if sim.rules != null:
		crowd_level = sim.rules.crowd_level()
	_raise_ambience()


## The rules say how big a crowd is watching (M20). The beds follow it.
func _on_rules_published(rules: MatchRules) -> void:
	if rules == null or rules.crowd_level() == crowd_level:
		return
	crowd_level = rules.crowd_level()
	_raise_ambience()


## The beds: the wind and the gallery, and from M18 the weather and the hour.
##
## [b]Started here rather than at boot.[/b] They belong to the arena: the lobby
## and the armory are indoors as far as this game is concerned, and an ambience
## bed under a menu is the sound of a developer who found a loop and liked it.
##
## [b]Changed when the world does[/b] ([method set_world]), not when it is published: a rematch's
## world is published while the final killcam plays and goes up behind a fade afterwards, and the
## rain should start when it can be seen.
func _raise_ambience() -> void:
	if mixer == null:
		return
	for voice in _ambience:
		voice.stop()
		voice.queue_free()
	_ambience.clear()
	for pair: Array in beds_for(_pick, crowd_level):
		var voice := mixer.loop(pair[0] as StringName, pair[1] as float)
		if voice != null:
			_ambience.append(voice)


## The world now drawn (M18): its weather and hour choose the beds.
func set_world(pick: WorldPick) -> void:
	if pick != null and _pick != null and pick.weather == _pick.weather \
			and pick.time_key() == _pick.time_key() and is_equal_approx(pick.intensity, _pick.intensity):
		_pick = pick
		return
	_pick = pick
	_raise_ambience()


## What plays under a match in [param pick]'s weather and hour, as [code][id, dB][/code] pairs
## (docs/DESIGN.md, "Time and weather"). A pure function, so the cue log and a unit test can both
## ask it. With no world, the wind and the gallery, which is every match before M18.
static func beds_for(pick: WorldPick, crowd := 1) -> Array:
	var out := _weather_beds(pick)
	# The gallery's murmur follows the crowd (M20): silent with nobody watching (a Duel, the Yard),
	# as it always was in a gallery, and fuller in a tourney and its final.
	var gallery: float = CROWD_DB + [0.0, 0.0, 3.0, 6.0][clampi(crowd, 0, 3)]
	var kept: Array = []
	for pair: Array in out:
		if pair[0] == SoundBank.CROWD:
			if crowd > 0:
				kept.append([SoundBank.CROWD, float(pair[1]) - CROWD_DB + gallery])
		else:
			kept.append(pair)
	return kept


static func _weather_beds(pick: WorldPick) -> Array:
	if pick == null:
		return [[SoundBank.WIND, WIND_DB], [SoundBank.CROWD, CROWD_DB]]
	var out: Array = []
	var time := pick.time_key()
	match pick.weather:
		&"snow":
			# The hush: muffled wind instead of the wind, and a quieter gallery.
			out.append([SoundBank.HUSH, WIND_DB + 1.0])
			out.append([SoundBank.CROWD, CROWD_DB - 6.0])
		&"storm":
			out.append([SoundBank.WIND, WIND_DB + 5.0])
			out.append([SoundBank.STORM, -11.0])
			out.append([SoundBank.CROWD, CROWD_DB - 2.0])
		&"rain":
			out.append([SoundBank.WIND, WIND_DB])
			out.append([SoundBank.RAIN, -19.0 + 6.0 * pick.intensity])
			out.append([SoundBank.CROWD, CROWD_DB])
		_:
			out.append([SoundBank.WIND, WIND_DB])
			out.append([SoundBank.CROWD, CROWD_DB])
	if pick.weather == &"clear" and (time == &"dawn" or time == &"noon"):
		out.append([SoundBank.BIRDS, -19.0 if time == &"dawn" else -23.0])
	if (time == &"night" or time == &"dusk") \
			and (pick.weather == &"clear" or (pick.weather == &"rain" and pick.intensity < 0.5)):
		out.append([SoundBank.CRICKETS, -21.0 if time == &"night" else -25.0])
	if time != &"noon" or pick.weather == &"storm":
		out.append([SoundBank.TORCH, -27.0])
	return out


## Lightning landed (M18, from [signal Weather.struck]): thunder from where it struck, delayed by
## the distance as a rifle is. Close by, the clap; far off, the roll.
func thunder(strike: Lightning.Strike, at: Vector3) -> void:
	if mixer == null:
		return
	var here := ears()
	if here.is_empty():
		return
	var ear := SoundField.nearest(at, here)
	var near := strike.kind == Lightning.Kind.NEAR or at.distance_to(ear.origin) < CLAP_M
	var id := SoundBank.THUNDER_CLAP if near else SoundBank.THUNDER_ROLL
	mixer.play(id, SoundField.hear(at, ear, SoundBank.carry(id)))


## The owl on a clear night, on a cadence of ticks every peer shares, from somewhere in the wood.
func _hear_the_owl(here: Array[Transform3D]) -> void:
	if _pick == null or _pick.weather != &"clear" or _pick.time_key() != &"night":
		return
	var window := floori(float(NetworkTime.tick) / float(OWL_TICKS))
	var last := _owl
	_owl = window
	if last < 0 or window == last:
		return
	var bearing := float(posmod(window * 7919, 360)) * PI / 180.0
	var where := Vector3(sin(bearing), 0.4, cos(bearing)) * OWL_M + Vector3(0.0, 8.0, 0.0)
	mixer.play(SoundBank.OWL, SoundField.hear(where, SoundField.nearest(where, here),
		SoundBank.carry(SoundBank.OWL)))


## Where this machine's ears are. One per player, in world space.
func ears() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for view: PlayerView in _views:
		var rig := view.rig()
		if rig == null:
			continue
		var camera := rig.camera()
		if camera != null:
			out.append(camera.global_transform)
	return out


## This machine pulled a trigger. Heard at the muzzle, because that is where the
## ear is.
##
## [b]Only for a chair somebody here is sitting in, and a bot is what forced
## that.[/b] [signal MatchSim.shot_fired] fires on the shooter's own machine -
## and a bot's machine is the host, so on a practice run the host is "the
## shooter" for a knight 300 m down the lane. Without this guard its rifle went
## off at the player's own muzzle and then again, correctly, 877 ms later from
## where it actually was. The cue log is what showed it: two reports for one
## trigger.
func _on_shot_fired(shot: Dictionary) -> void:
	if mixer == null or not local_lanes.has(int(shot.get("lane", -1))):
		return
	mixer.play(SoundBank.RIFLE_NEAR, SoundField.at_hand(1.0))
	# The bolt is not played here any more. It used to be a fixed third of a
	# second after the shot, which is now the wrong moment twice over: the cycle
	# does not start until the carrier comes off the scope, and the round going
	# home is worth hearing as well. Both are transitions in replicated state,
	# so they are watched in _process - the same discipline the hoofbeats are
	# on. See _hear_the_bolt.


## The host has answered for a shot - anybody's. What plays is the strike, and,
## for a shot that was not this machine's, the report that is still crossing the
## lists.
func _on_shot_resolved(shot: Dictionary) -> void:
	if mixer == null or String(shot.get("reject", "")) != "":
		return
	_crowd_hears(shot)
	var here := ears()
	if here.is_empty():
		return
	var mine := local_lanes.has(int(shot.get("lane", -1)))

	# The report, from the muzzle, at the speed of sound. Not for your own shot:
	# that one played when the trigger moved.
	if not mine:
		var muzzle := shot.get("origin", Vector3.ZERO) as Vector3
		var ear := SoundField.nearest(muzzle, here)
		var heard := SoundField.hear(muzzle, ear, SoundBank.carry(SoundBank.RIFLE_NEAR))
		mixer.play(SoundBank.rifle_for(heard.distance), heard)

	# The strike, where the round actually stopped.
	var zone := int(shot.get("zone", Hitboxes.ZONE_NONE))
	if zone != Hitboxes.ZONE_NONE:
		var point := shot.get("point", Vector3.ZERO) as Vector3
		# The surface is carried only for a world hit, and only when the sim
		# named one; everything else falls through to the turf it always was.
		var id := SoundBank.impact_for(zone, shot.get("surface", &"") as StringName)
		var ear := SoundField.nearest(point, here)
		mixer.play(id, SoundField.hear(point, ear, SoundBank.carry(id)))

	# And the marker, which is not a sound in the world at all. Only for a shot
	# this machine fired, and only when it found a rider: the whole point of it
	# is telling a shooter that the round went home while the crack is still in
	# the air.
	if mine and zone != Hitboxes.ZONE_NONE and zone != Hitboxes.ZONE_WORLD:
		mixer.play_flat(SoundBank.MARKER, AudioMixer.HERALD, -5.0)


## A round chambered, which in this game is a thing the distance decides rather
## than the player. Only for a chamber this machine's players will be firing.
func _on_rounds_chambered(_tick: int, rounds: int) -> void:
	if mixer == null or rounds <= 0 or local_lanes.is_empty():
		return
	mixer.play(SoundBank.CHAMBER, SoundField.at_hand(0.8))


## Hooves, from the ground each horse has covered.
##
## [b]Counted off the distance ridden, not off the frame clock.[/b] The obvious
## implementation integrates speed times delta in [method Node._process], which
## is a cadence that depends on the frame rate: the same pass gives a different
## set of hoofbeats on a 60 Hz machine and a 160 Hz one, and the harness that
## checks them cannot reproduce its own result. [member Mount.distance] is a
## replicated number that moves with the simulation, so a beat every
## stride-over-four metres of lane is the same beat on every machine - and it
## cannot skate, because it is the ground itself that is counting.
func _process(_delta: float) -> void:
	if mixer == null or _sim == null:
		return
	_hear_the_bolt()
	var here := ears()
	if here.is_empty():
		return
	_hear_the_owl(here)
	for lane: int in _sim.mounts:
		var mount: Mount = _sim.mounts[lane]
		if mount == null:
			continue
		var where := mount.global_position
		var ear := SoundField.nearest(where, here)
		var galloping := absf(mount.speed) >= HOOF_SPEED
		_hear_the_horse(lane, where, ear, galloping)
		if not galloping:
			_stride[lane] = -1
			continue
		if where.distance_to(ear.origin) > HOOF_RANGE_M:
			continue
		# Four beats to a stride and a stride every six metres.
		var beat := floori(absf(mount.distance) / (STRIDE_M / float(BEATS_PER_STRIDE)))
		if _stride.get(lane, -1) == beat:
			continue
		_stride[lane] = beat
		mixer.play(SoundBank.HOOF,
			SoundField.hear(where, ear, SoundBank.carry(SoundBank.HOOF)))


## A round has formed and the horses are on the line.
##
## One snort each, which is the first of the three things that ask for one. The
## herald blows [constant SoundBank.HORN_SHORT] on this same signal, but flat on
## the herald bus while this is positional on the sfx one, so they sit beside
## each other rather than on top.
func _on_round_started(_number: int) -> void:
	_heard_shots.clear()
	if mixer == null or _sim == null:
		return
	var here := ears()
	if here.is_empty():
		return
	for lane: int in _sim.mounts:
		var mount: Mount = _sim.mounts[lane]
		if mount == null:
			continue
		var where := mount.global_position
		_snort(lane, where, SoundField.nearest(where, here))


## The horse itself: snorting as it picks up, and again while it stands.
##
## [b]Both are read off replicated state, for the reason the hoofbeats are.[/b]
## Picking up is an edge on [member Mount.speed], watched the way _hear_the_bolt
## watches the bolt. Standing is a cadence counted in [member NetworkTime.tick],
## which every peer has the same value of - a frame-clock timer here would be
## the first cue in this game that tools/pageant_check.sh could not reproduce.
##
## The idle window is seeded without playing the first time a lane is seen, so
## that entering the arena is not itself a snort.
func _hear_the_horse(lane: int, where: Vector3, ear: Transform3D, galloping: bool) -> void:
	var was := bool(_galloping.get(lane, galloping))
	_galloping[lane] = galloping
	if galloping:
		if not was:
			_snort(lane, where, ear)
		return
	# Standing between rounds, rather than merely slow inside one: a horse
	# hauling up into a turnaround is still riding and has other things to do.
	if _sim.flow == null or _sim.flow.rides_at(NetworkTime.tick):
		return
	var window := floori(float(NetworkTime.tick + lane * IDLE_SNORT_STAGGER)
		/ float(IDLE_SNORT_TICKS))
	var seen: bool = _idle_snort.has(lane)
	var last := int(_idle_snort.get(lane, window))
	_idle_snort[lane] = window
	if seen and window != last:
		_snort(lane, where, ear)


## One snort from the horse in [param lane], if it has not just had one.
func _snort(lane: int, where: Vector3, ear: Transform3D) -> void:
	var now := NetworkTime.tick
	if now - int(_snorted.get(lane, now - SNORT_GAP_TICKS)) < SNORT_GAP_TICKS:
		return
	_snorted[lane] = now
	mixer.play(SoundBank.SNORT,
		SoundField.hear(where, ear, SoundBank.carry(SoundBank.SNORT)))


## The trigger pulled on a chamber that is spent with the scope still up.
##
## Local lanes only, for the reason the rifle report is: a bot's machine is the
## host, so without the guard the host hears a dry click for a knight 300 m
## down the lane.
func _on_trigger_refused(lane: int) -> void:
	if mixer == null or not local_lanes.has(lane):
		return
	mixer.play(SoundBank.DRY, SoundField.at_hand(0.7))


## The bolt, heard where it is actually worked.
##
## Two edges, and both matter to play. [b]The cycle starting[/b] is the rifle
## coming down off a spent chamber - the moment the player gave something up
## for the shot they took. [b]The round going home[/b] is the one cue they
## cannot see: the cycle runs while they are unscoped and watching the field, so
## "ready" has to arrive by ear or they put the scope up early and find out the
## slow way.
##
## A dry chamber says so instead of the first, which is the same substitution
## the old fixed-delay cue made.
func _hear_the_bolt() -> void:
	for lane: int in local_lanes:
		var mount: Mount = _sim.mounts.get(lane)
		if mount == null or mount.rifle == null:
			_bolt.erase(lane)
			continue
		var carrier := mount.carrier_at(NetworkTime.tick) as Rider
		if carrier == null:
			_bolt.erase(lane)
			continue
		var left := carrier.bolt_remaining_at(NetworkTime.tick)
		var was := int(_bolt.get(lane, 0))
		_bolt[lane] = left
		if was <= 0 and left > 0:
			mixer.play(SoundBank.DRY if mount.rifle.ammo <= 0 else SoundBank.BOLT,
				SoundField.at_hand(0.9))
		elif was > 0 and left <= 0 and mount.rifle.ammo > 0:
			mixer.play(SoundBank.CHAMBER, SoundField.at_hand(0.8))



# --- The crowd (M20) ---

## A shot, as the crowd takes it: a cheer for a kill (louder for the underdog's), a groan for a
## plate broken, a gasp for a near miss. Once a shot, though a resolution can arrive twice.
func _crowd_hears(shot: Dictionary) -> void:
	if crowd_level <= 0 or _sim == null:
		return
	var key := "%d:%d" % [int(shot.get("shooter", -1)), int(shot.get("requested", 0))]
	if _heard_shots.has(key):
		return
	_heard_shots[key] = true
	var heads: Array[Vector3] = []
	for target: int in SeatTable.TARGETS:
		if Hitboxes.lane_of_target(target) == int(shot.get("lane", -1)):
			continue
		var rider := _sim.rider_for_target(target)
		if rider != null and _sim.seats.peer_of(target) != SeatTable.NOBODY:
			heads.append(rider.global_position + Vector3.UP * Hitboxes.HEAD_CENTRE.y)
	var kind := reaction_to(shot, heads)
	if kind == &"":
		return
	var extra := 0.0
	if kind == SoundBank.CROWD_CHEER:
		var lane := int(shot.get("lane", -1))
		if lane_rank(_sim, lane) < lane_rank(_sim, 1 - lane):
			extra = UNDERDOG_DB
	_react(kind, extra)


## What the crowd makes of [param shot], given where the heads it was aimed among are: a cheer, a
## groan, a gasp, or nothing. Static and pure, for the unit test.
static func reaction_to(shot: Dictionary, heads: Array[Vector3]) -> StringName:
	if String(shot.get("reject", "")) != "" or int(shot.get("dummy", -1)) >= 0:
		return &""
	match int(shot.get("damage", Damage.OUTCOME_NONE)):
		Damage.OUTCOME_KILL:
			return SoundBank.CROWD_CHEER
		Damage.OUTCOME_SHIELD:
			return SoundBank.CROWD_GROAN
	var zone := int(shot.get("zone", Hitboxes.ZONE_NONE))
	if zone != Hitboxes.ZONE_NONE and zone != Hitboxes.ZONE_WORLD:
		return &""
	var origin := shot.get("origin", Vector3.ZERO) as Vector3
	var dir := (shot.get("dir", Vector3.FORWARD) as Vector3).normalized()
	for head in heads:
		var to := head - origin
		var along := to.dot(dir)
		if along > 0.0 and (to - dir * along).length() < NEAR_MISS_M:
			return SoundBank.CROWD_GASP
	return &""


## Where lane [param lane] stands on the ladder, for the crowd's underdog: its primary's tier, or
## the middle of the ladder for a person ([constant TourneyOdds.PERSON_RANK]).
static func lane_rank(sim: MatchSim, lane: int) -> int:
	if sim == null or sim.rules == null or lane < 0:
		return TourneyOdds.PERSON_RANK
	var target := Hitboxes.target_id(lane, Hitboxes.SEAT_PRIMARY)
	if sim.seats.peer_of(target) != MatchSim.BOT_PEER_ID:
		return TourneyOdds.PERSON_RANK
	var bot := sim.rules.bot_for(target)
	if bot == null or bot.kind != BotDifficulty.Kind.DUEL:
		return TourneyOdds.PERSON_RANK
	return BotDifficulty.rank_of(bot.tier)


## The match is over: a cheer for the winner, or a roar and the airhorn if the underdog took it.
func _on_match_ended_crowd(winner_lane: int, _wins: Dictionary) -> void:
	if crowd_level <= 0 or winner_lane < 0:
		return
	if lane_rank(_sim, winner_lane) < lane_rank(_sim, 1 - winner_lane):
		_react(SoundBank.CROWD_ROAR, 0.0)
		if mixer != null:
			mixer.play_flat_after(SoundBank.AIRHORN, AudioMixer.HERALD, -8.0, REACTION_BEAT + 0.3)
	else:
		_react(SoundBank.CROWD_CHEER, 0.0)


func _react(kind: StringName, extra_db: float) -> void:
	var spec: Array = REACTIONS.get(kind, [-16.0, 0.5])
	var level_db: float = CrowdSpec.VOICE_DB[clampi(crowd_level, 0, 3)]
	if mixer != null:
		mixer.play_flat_after(kind, AudioMixer.AMBIENCE, float(spec[0]) + level_db + extra_db,
			REACTION_BEAT)
	crowd_reacted.emit(kind, float(spec[1]) * (1.0 if extra_db <= 0.0 else 1.2))
