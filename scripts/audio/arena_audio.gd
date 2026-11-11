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
var _ambience: Array[AudioStreamPlayer] = []


func attach(sim: MatchSim, p_mixer: AudioMixer, views: Array[PlayerView]) -> void:
	_sim = sim
	mixer = p_mixer
	_views = views
	sim.shot_fired.connect(_on_shot_fired)
	sim.shot_resolved.connect(_on_shot_resolved)
	sim.rounds_chambered.connect(_on_rounds_chambered)
	sim.trigger_refused.connect(_on_trigger_refused)
	_raise_ambience()


## The wind and the gallery, started once and left running.
##
## [b]Started here rather than at boot.[/b] They belong to the arena: the lobby
## and the armory are indoors as far as this game is concerned, and an ambience
## bed under a menu is the sound of a developer who found a loop and liked it.
func _raise_ambience() -> void:
	if mixer == null:
		return
	for pair in [[SoundBank.WIND, WIND_DB], [SoundBank.CROWD, CROWD_DB]]:
		var voice := mixer.loop(pair[0] as StringName, pair[1] as float)
		if voice != null:
			_ambience.append(voice)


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
		var id := SoundBank.impact_for(zone)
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
	for lane: int in _sim.mounts:
		var mount: Mount = _sim.mounts[lane]
		if mount == null:
			continue
		if absf(mount.speed) < HOOF_SPEED:
			_stride[lane] = -1
			continue
		var where := mount.global_position
		var ear := SoundField.nearest(where, here)
		if where.distance_to(ear.origin) > HOOF_RANGE_M:
			continue
		# Four beats to a stride and a stride every six metres.
		var beat := floori(absf(mount.distance) / (STRIDE_M / float(BEATS_PER_STRIDE)))
		if _stride.get(lane, -1) == beat:
			continue
		_stride[lane] = beat
		mixer.play(SoundBank.HOOF,
			SoundField.hear(where, ear, SoundBank.carry(SoundBank.HOOF)))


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


## Play [param id] flat, [param seconds] from now.
func _after(seconds: float, id: StringName) -> void:
	var timer := get_tree().create_timer(seconds)
	timer.timeout.connect(func() -> void:
		if mixer != null:
			mixer.play(id, SoundField.at_hand(0.9)))
