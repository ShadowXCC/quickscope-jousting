extends Node3D
class_name Rider
## One person on a horse: a seat on a [Mount], simulated authoritatively.
##
## Part of the strict [code]sim/[/code] boundary in docs/DESIGN.md: this reads
## no input and touches no camera, material or viewport.
##
## [b]What this was, and what it is now.[/b] Through M1 to M4 a rider was the
## horse as well, and carried the rails scalars. M5 put two players on one horse,
## so the horse became a [Mount] and this became a seat on it. The division is
## simple: [b]where the pair are[/b] is the mount's, and [b]who either of them
## is[/b] is the seat's - aim, scope, condition, and whether they are holding the
## rifle or the plate.
##
## [b]There are always two seats, even in 1v1.[/b] netfox addresses replicated
## state by node path, so the tree has to be identical on every peer, and a
## client is told the team size only after its arena is built. So the shape is
## fixed and an unclaimed seat is simply an empty chair - see
## [method Mount.seats]. That is also what makes docs/DESIGN.md's short-handed
## rule, "the round rides 2v1", cost nothing.
##
## [b]The roles are not two classes.[/b] A primary and a second differ in where
## they sit and in what they are holding, both of which are functions of the
## tick ([method Mount.carrier_seat_at], [method Mount.reseated_at]). So a
## handoff moves no objects and copies no state: the survivor starts answering
## yes to [method holds_rifle_at] and the already-tuned 1v1 ruleset takes over,
## which is what docs/DESIGN.md promises of the endgame.

## Where the rider is looking, radians, relative to the mount's heading.
## Replicated so remote riders aim correctly without input broadcast; the rifle
## and the spyglass both hang off these.
var aim_yaw := 0.0
var aim_pitch := 0.0

## Seconds the scope has been coming up, 0 when it is down.
##
## [b]One number for two instruments.[/b] For a rifle carrier this is the
## scope-in the whole accuracy curve is read off - the snap window, the cone and
## the sway. For a second it is the spyglass coming up. Both are "how long has
## this been rising", both are driven by the same held [code]scope[/code] input,
## and both therefore predict, roll back and resimulate exactly as
## [member Mount.lean] does.
##
## Replicated rather than kept locally because the accuracy curve is
## authoritative: the host has to hold the same number. See [Rifle] for what is
## deliberately [i]not[/i] replicated alongside it.
var scope_time := 0.0

## At rest the scope has been down for longer than any cycle, so a rifle that
## has never been fired and a rider who has never scoped both read as a clear
## bolt with no special case anywhere. Mirrors [constant Rifle.NEVER]; the
## release is one tick later so that "down" is the resting answer to
## [code]scope_up_tick > scope_down_tick[/code].
const SCOPE_NEVER_UP := Rifle.NEVER
const SCOPE_DOWN_SINCE := Rifle.NEVER + 1

## When the scope last came up, and when it last went down. The rider is scoped
## exactly while [code]scope_up_tick > scope_down_tick[/code].
##
## [b]The same fact as [member scope_time], in the unit the bolt needs.[/b] The
## accuracy curve asks how long the scope has been rising, which is a duration.
## The bolt asks whether the scope came up after the last shot, which is a
## comparison against a fire tick. Seconds cannot answer the second question
## without being turned back into a tick, so the pair is kept beside the float
## and [method _advance_scope] writes all three in one place - one writer, so
## they cannot drift.
##
## Replicated for the reason [member scope_time] is: the host has to reach the
## same verdict about the bolt and this is what it reads. Two ints a seat a
## frame, and nothing about the bolt itself goes on the wire - see [Rifle].
var scope_up_tick := SCOPE_NEVER_UP
var scope_down_tick := SCOPE_DOWN_SINCE

## Where the second's plate is pointing, radians, relative to its own heading.
##
## [b]Its own state rather than just the aim, for two reasons.[/b] A wound slows
## the swing (docs/DESIGN.md's M5 decision: a wound costs the second what it
## actually does), so the plate lags the aim at a rate; and raising the glass
## freezes the plate where it was, which is the trade the role turns on. Both
## need somewhere to lag from.
##
## Clamped into the arc by [method Hitboxes.shield_plate] rather than here, so
## that the shooter predicting and the host resolving derive the plate from one
## function.
var shield_yaw := 0.0
var shield_pitch := 0.0

## Ticks this rider's own wounds landed on, and the tick a limb was last grazed.
##
## [b]Ticks rather than counts, because a shot is resolved at the tick it was
## fired on.[/b] The host may answer a client's shot several ticks after it was
## taken, and the sway and the bolt that shot was fired with are the ones the
## rider's condition implied [i]then[/i]. Counting instead would make the
## shooter's prediction and the host's resolution disagree about a shot fired
## around the moment a hit landed. See [Damage].
##
## Hits on the horse are not here: the pair share the animal, so they are the
## mount's - see [member Mount.horse_hit_ticks].
var wound_ticks := PackedInt32Array()
var graze_tick := -1
## Tick this rider was killed on, or -1. In 1v1 the round ends on it; in 2v2 it
## hands the rifle to the other seat (see [RoundFlow] and
## [method Mount.carrier_seat_at]), and either way the few ticks between the kill
## and the phase change still have to simulate - so death is a tick like the
## others rather than a flag.
var death_tick := -1

## Tick the second's plate was ripped away on, or -1 while it is whole.
##
## [b]A tick and not a boolean, for the reason a wound is.[/b] docs/DESIGN.md
## gives the second one plate a round, destroyed by the first round it stops. A
## shot is resolved at the tick it was fired on, so "was the plate there at tick
## N" has to have one answer however many times a resimulation asks it. A
## boolean answers about now, which is a different question.
var shield_broken_tick := -1

## A Remount (M22, decided at Start M22: "a fallen second climbs back on a few seconds later, in the
## same round"; the death still costs a life). The tick the fallen rider is back in the saddle, fresh
## and with a whole plate, or -1. Derived on every peer from the kill and the rules, as the death is.
var remount_tick := -1
## A death after remounting: the second time down this round stays down.
var final_death_tick := -1
## The plate broken again after a remount.
var shield_rebroken_tick := -1
## Remounts spent this joust, and Field dressings: counted against what the rules say the chair holds.
var remounts_used := 0
var dressings_used := 0
## The once-a-joust guards (M22): the tick the Great helm broke, the Breastplate took its graze and
## Iron will held, or -1. Kept through the round boundaries of one joust, unlike the condition.
var helm_tick := -1
var breastplate_tick := -1
var iron_will_tick := -1
## Heavy plate's graze is once a round, so it goes with the condition.
var heavy_tick := -1

## What this chair rides with (M22): [constant Gear.NONE] for nothing. Set from the rules by the sim on
## every peer ([method MatchSim.apply_gear]); never state, never sent.
var mods: Gear.Mods = Gear.NONE

## Where this rider's input is filled in, by whichever peer is riding it. On its
## own node because netfox decides where to send input from the owner of the node
## holding the state - see [RiderInput] for what goes wrong otherwise.
@onready var input: RiderInput = $Input

## Which seat this is: [constant Hitboxes.SEAT_PRIMARY] or
## [constant Hitboxes.SEAT_SECOND]. Assigned by the mount when it spawns the
## seat, and fixed for the node's life.
var seat := Hitboxes.SEAT_PRIMARY
## The horse this rider is on. Its parent, and the owner of where they both are.
var mount: Mount

## Identity. Not replicated as state - the host assigns it over RPC, because
## Godot 4.7 hands out random peer ids (M0 spike finding). 0 means the chair is
## empty.
var peer_id := 0

var tuning: RiderTuning
var rifle_tuning: RifleTuning
var round_tuning: RoundTuning
## The round timeline, shared with [MatchSim] and every other seat.
var flow: RoundFlow


## The properties netfox replicates for a seat. They are added to the
## synchronizer rooted at the mount, alongside [constant Mount.STATE_PROPERTIES]
## and both seats' input - see [method MatchSim._attach_netfox].
const STATE_PROPERTIES := [
	"aim_yaw", "aim_pitch", "scope_time", "shield_yaw", "shield_pitch",
	"scope_up_tick", "scope_down_tick",
]

## Longest a scope-in is tracked for, in seconds. The accuracy curve has
## nothing left to say after a fraction of a second; this only stops a rider who
## has held the scope for an hour carrying a number whose precision has gone.
const SCOPE_TIME_MAX := 10.0


## Called by the mount once it knows its own tuning and timeline.
func configure_seat(p_mount: Mount) -> void:
	mount = p_mount
	tuning = p_mount.tuning
	rifle_tuning = p_mount.rifle_tuning
	round_tuning = p_mount.round_tuning
	flow = p_mount.flow


## Whether anybody is in this chair.
##
## The lane-and-seat mapping is the host's and is broadcast reliably, so every
## peer agrees about this without latency - which is what lets
## [method Mount.sight_is_raised_at] key the raised sight to it.
func is_occupied() -> bool:
	return peer_id != 0


## The lane this rider rides for, which is its team's. A property, so
## [code]rider.lane[/code] reads as it has since M1, while the number itself
## lives on the horse the pair share.
var lane: int:
	get:
		return mount.lane if mount != null else RailsPath.LANE_A


## This rider's identity as one number, for the rewind's total order. See
## [method Hitboxes.target_id].
func target_id() -> int:
	return Hitboxes.target_id(lane, seat)


# --- The horse's numbers, read through the rider on it ---
#
# [b]Read-only, and that is the whole point of them.[/b] "How fast is this rider
# going" and "how fast is its horse going" are the same question, so the client
# layer, the HUD and the harnesses ask it here rather than reaching for the
# mount. Writing is a different matter: the rails state has one owner, and these
# have no setters so an attempt to assign one fails loudly instead of vanishing
# into a copy.
#
# The one number that is genuinely the rider's own is where its body is, and that
# is the node's own transform - the seat node carries its offset - or
# [method pose_at]. Neither is here.

var distance: float:
	get: return mount.distance if mount != null else 0.0
var lateral: float:
	get: return mount.lateral if mount != null else 0.0
var lateral_velocity: float:
	get: return mount.lateral_velocity if mount != null else 0.0
var speed: float:
	get: return mount.speed if mount != null else 0.0
var lean: float:
	get: return mount.lean if mount != null else 0.0
var side: int:
	get: return mount.side if mount != null else RailsPath.LANE_A
var heading: float:
	get: return mount.heading if mount != null else 0.0
var rails: RailsPath:
	get: return mount.rails if mount != null else null
## Rollback health, which belongs to the synchronizer and so to the mount.
var sim_ticks: int:
	get: return mount.sim_ticks if mount != null else 0
var resim_ticks: int:
	get: return mount.resim_ticks if mount != null else 0


## Put the rider back to how it sits on the line. The mount calls this; the
## condition is cleared separately, because a pass start is not a round start.
func place() -> void:
	aim_yaw = 0.0
	aim_pitch = 0.0
	scope_time = 0.0
	# The rifle is reloaded on the line and the scope is down, so the pair goes
	# back to rest with it: a spent chamber must not be carried into a round.
	scope_up_tick = SCOPE_NEVER_UP
	scope_down_tick = SCOPE_DOWN_SINCE
	shield_yaw = 0.0
	shield_pitch = 0.0
	clear_input()


## Forget everything a round did to this rider: wounds, the graze, the body and
## the plate. docs/DESIGN.md restores the shield at round start, which is this.
func clear_condition() -> void:
	wound_ticks = PackedInt32Array()
	graze_tick = -1
	death_tick = -1
	shield_broken_tick = -1
	remount_tick = -1
	final_death_tick = -1
	shield_rebroken_tick = -1
	heavy_tick = -1


## Forget what a joust spent (M22): the helm, the breastplate, Iron will, the items. Round 1's.
func clear_joust() -> void:
	helm_tick = -1
	breastplate_tick = -1
	iron_will_tick = -1
	remounts_used = 0
	dressings_used = 0


# --- Condition ---

## Wounds this rider was carrying at [param tick]. Back on after a Remount (M22), only what landed
## since.
func wounds_at(tick: int) -> int:
	if remount_tick >= 0 and tick >= remount_tick:
		var since := 0
		for at: int in wound_ticks:
			if at >= remount_tick and at <= tick:
				since += 1
		return since
	return Damage.count_by(wound_ticks, tick)


func wounds() -> int:
	if remount_tick >= 0:
		return wounds_at(0x3FFFFFFF)
	return wound_ticks.size()


func is_alive_at(tick: int) -> bool:
	if death_tick < 0 or tick < death_tick:
		return true
	# Down, and back on once the Remount lands (M22) until any second death.
	return remount_tick >= 0 and tick >= remount_tick and (final_death_tick < 0 or tick < final_death_tick)


## Alive as things stand, a Remount still to land counting as down.
func is_alive() -> bool:
	if death_tick < 0:
		return true
	return remount_tick >= 0 and final_death_tick < 0 and NetworkTime.tick >= remount_tick


## Whether this rider fell this round and is owed a Remount that has not landed by [param tick].
func remounting_at(tick: int) -> bool:
	return death_tick >= 0 and tick >= death_tick and remount_tick >= 0 and tick < remount_tick


## Hits the horse under this rider had taken by [param tick]. Kept here as well
## as on the mount because every reader of a rider's condition wants both, and
## the pair share the animal.
func horse_hits_at(tick: int) -> int:
	return mount.horse_hits_at(tick) if mount != null else 0


func horse_hits() -> int:
	return mount.horse_hits() if mount != null else 0


func take_wound(tick: int) -> void:
	wound_ticks.append(tick)


func take_graze(tick: int) -> void:
	graze_tick = maxi(graze_tick, tick)


func take_horse_hit(tick: int) -> void:
	if mount != null:
		mount.take_horse_hit(tick)


func die(tick: int) -> void:
	if death_tick < 0:
		death_tick = tick
	elif remount_tick >= 0 and tick >= remount_tick and final_death_tick < 0:
		final_death_tick = tick


## Back on [param delay] ticks after the death at [param tick] (M22). Only a first death, once.
func remount(tick: int, delay: int) -> void:
	if death_tick == tick and remount_tick < 0:
		remount_tick = tick + maxi(1, delay)
		remounts_used += 1


func break_shield(tick: int) -> void:
	if remount_tick >= 0 and tick >= remount_tick:
		if shield_rebroken_tick < 0:
			shield_rebroken_tick = tick
	elif shield_broken_tick < 0:
		shield_broken_tick = tick


func clear_input() -> void:
	input.clear()


# --- The role, as functions of the tick ---

## Whether this rider was holding the rifle at [param tick].
##
## In 1v1 that is always the one occupant. In 2v2 it is the primary until it
## dies, and the second afterwards - docs/DESIGN.md's inheritance, as a question
## rather than a transfer.
func holds_rifle_at(tick: int) -> bool:
	return mount != null and mount.carrier_seat_at(tick) == seat


## Whether this rider was carrying a plate at [param tick]: the second, before it
## inherits the rifle and while the plate is whole.
func holds_shield_at(tick: int) -> bool:
	if mount == null or seat != Hitboxes.SEAT_SECOND or not is_occupied():
		return false
	return not holds_rifle_at(tick) and shield_intact_at(tick) and is_alive_at(tick)


## Whether the plate was still there at [param tick]. One shot stops it, and it
## is then gone until the round ends (docs/DESIGN.md, "Shield lifecycle"). A
## Remount (M22) comes back with a whole one.
func shield_intact_at(tick: int) -> bool:
	if remount_tick >= 0 and tick >= remount_tick:
		return shield_rebroken_tick < 0 or tick < shield_rebroken_tick
	return shield_broken_tick < 0 or tick < shield_broken_tick


## Whether this rider's Buckler was up at [param tick] (M22, decided at Start M22): carried, whole, the
## rifle in hand, and the scope down. "Quickscoping keeps you covered; hardscoping leaves you bare."
##
## [b]The scope is read off [member scope_time], as [method glass_up_at] reads it[/b]: what the rider
## is doing at the tick this is asked about, which the hitbox history records at every tick.
func buckler_up_at(tick: int) -> bool:
	if not mods.has(Gear.BUCKLER) or not is_occupied() or not is_alive_at(tick):
		return false
	return holds_rifle_at(tick) and shield_intact_at(tick) and scope_time <= 0.0


## Whether the glass was up at [param tick]: the second's scope input, which is
## the spyglass rather than a rifle sight.
##
## [b]And why it matters to the plate.[/b] A second with the glass up is reading
## a range for its primary and is not swinging the plate - M5's decision, and the
## trade the role is built on. See [method _advance_shield].
func glass_up_at(tick: int) -> bool:
	return not holds_rifle_at(tick) and scope_time > 0.0


## The rider's own rifle, which is the team's: one mount, one rifle.
##
## [b]A property rather than a method, deliberately.[/b] It reads as "this
## rider's rifle" everywhere it always did - the HUD, the overlay, the camera,
## the harnesses - while the object itself lives on the horse, where the shared
## chamber count belongs. Who is actually holding it is a different question and
## has a different name: [method holds_rifle_at].
var rifle: Rifle:
	get:
		return mount.rifle if mount != null else null


## Whether this rider's bolt is clear at [param tick] - the bolt alone, saying
## nothing about ammunition or about the round being armed.
##
## These three exist so that nobody has to hold both halves of the question to
## ask it: the scope pair belongs to the seat, the fire tick belongs to the
## rifle, and [Rifle] is where they are weighed against each other.
func bolt_clear_at(tick: int) -> bool:
	var r := rifle
	return r != null and r.can_fire(tick, scope_up_tick, scope_down_tick,
		wounds_at(tick), mods)


## Ticks this rider's bolt still has to run: 0 if it is home, and 0 as well if
## the chamber is spent and the scope is still up. See [method spent_and_scoped].
func bolt_remaining_at(tick: int) -> int:
	var r := rifle
	if r == null:
		return 0
	return r.bolt_remaining(tick, scope_up_tick, scope_down_tick, wounds_at(tick), mods)


## A round is spent and this rider has not let the scope down to work the bolt.
func spent_and_scoped() -> bool:
	var r := rifle
	return r != null and r.spent_and_scoped(scope_up_tick, scope_down_tick)


## Where this rider sits on the horse at [param tick], in mount-local metres.
##
## [b]It moves exactly once, and late on purpose.[/b] A second whose primary has
## died clambers back into the saddle - docs/DESIGN.md's handoff - which makes
## the pair's last rider the already-tuned 1v1 silhouette. See
## [method Mount.reseated_at] for why the move waits on a delay rather than
## happening on the death tick.
func seat_offset_at(tick: int) -> Vector3:
	if seat == Hitboxes.SEAT_SECOND and mount != null and mount.reseated_at(tick):
		return Hitboxes.SEAT_OFFSETS[Hitboxes.SEAT_PRIMARY]
	return Hitboxes.SEAT_OFFSETS[seat]


## Where a shot of this rider's starts, in mount-local metres.
##
## [b]The raised sight.[/b] A primary with a second in front of it stands in the
## stirrups so that the view and the shot line clear that rider's head - M5's
## decision, and the reason the screen costs the primary nothing but a
## silhouette. See [method Mount.sight_is_raised_at] for why it keys off the
## formation rather than off who is alive.
func sight_offset_at(tick: int) -> Vector3:
	var raised := mount != null and mount.sight_is_raised_at(tick) \
		and seat == Hitboxes.SEAT_PRIMARY
	var offset := rifle_tuning.sight_offset_raised if raised else rifle_tuning.sight_offset
	return seat_offset_at(tick) + offset


# --- The simulation ---

## Called by netfox's rollback loop, after the mount has advanced the rails for
## the same tick. Pure in (state, input, delta).
## Advance this rider for [param tick], or put its instruments down.
##
## [b]Called by the mount, not by netfox.[/b] A [Rider] deliberately has no
## [code]_rollback_tick[/code]: a mount is managed by two synchronizers, one per
## rider (see [method MatchSim._attach_netfox]), and a node that is rollback-aware
## under both would be simulated twice a tick. So the horse is the only
## rollback-aware node on a team and it steps its riders itself - which is also
## the order the simulation wants, the rails being current before an aim is
## advanced against them.
func step(delta: float, tick: int) -> void:
	if mount == null:
		return
	if mount.is_riding(tick) and is_alive_at(tick):
		advance(delta, tick)
	else:
		# [b]The rifle comes down when the horse stops.[/b] Scope time is only
		# advanced while riding, so without this it freezes at whatever it held
		# when the round ended - and a player who was scoped as the kill landed
		# then watches the killcam and the scoreboard through a stuck scope,
		# with the overlay's blend reading 1 and the view locked to the sight.
		# Zeroed rather than decayed, because that is what releasing the scope
		# already does (see _advance_scope), and because it has to be a pure
		# function of the tick to survive a resimulation.
		#
		# It applies to a dead rider too: a body does not hold a rifle up, and
		# does not hold a plate up either.
		#
		# Recorded as a release rather than only zeroed, because the bolt is
		# worked with the rifle down: a rider who died or was stopped holding a
		# spent chamber has had the rifle taken out of its hands, and the cycle
		# runs through the aftermath instead of the chamber surviving into the
		# next pass.
		scope_time = 0.0
		if scope_up_tick > scope_down_tick:
			scope_down_tick = tick + 1
		apply_seat_transform(tick)


## The seat's own simulation, separable from netfox so it can be unit tested and
## so a future headless server can step it directly - the same reason
## [method Mount.advance] is separable, and gated from the same place: the
## riding check lives in [method _rollback_tick] on both of them.
##
## Runs after the mount has advanced the rails for the same tick.
func advance(delta: float, tick: int) -> void:
	_advance_aim(tick)
	_advance_scope(delta, tick)
	_advance_shield(delta, tick)
	apply_seat_transform(tick)


func _advance_aim(tick: int) -> void:
	var aim := clamped_aim_at(input.aim_yaw, input.aim_pitch, tick)
	aim_yaw = aim.x
	aim_pitch = aim.y


## An aim pair brought inside what a rider can physically bring the rifle to.
##
## Public because the shot path needs it: the host clamps a shooter's reported
## aim the same way the sim would have, so a report outside the limits resolves
## to the same line the simulation would have produced rather than to a
## different one.
func clamped_aim(yaw: float, pitch: float) -> Vector2:
	var yaw_limit := deg_to_rad(tuning.aim_yaw_limit_deg)
	return Vector2(
		clampf(yaw, -yaw_limit, yaw_limit),
		clampf(pitch, deg_to_rad(tuning.aim_pitch_min_deg), deg_to_rad(tuning.aim_pitch_max_deg)),
	)


## The same, with the limits of whatever this rider is actually holding at
## [param tick]: a rifle, or a plate.
##
## [b]M7 found that the plate could not reach what M5 says it covers.[/b]
## docs/DESIGN.md's M5 decision is that the plate covers the primary's head
## [i]or[/i] the second's chest, and tests/sim/second_test.gd pins both - but it
## pins them by writing [member shield_pitch] directly. Through input the plate
## could only ever reach the first of them: [method _advance_shield] swings
## toward the [i]clamped[/i] aim, and a rifle's pitch stops at
## [member RiderTuning.aim_pitch_max_deg], 25 degrees. The plate's own arc is 60.
## From a pivot at 1.95 m and a 0.55 m arm that is a plate topping out at 2.68 m
## against a head at 2.86 - 0.18 m short, every time, for the whole of M5 and M6.
## It took a bot second asking for the cover to show it, because a person would
## read it as the plate simply not working and swing it somewhere else.
##
## [b]So the limit follows the instrument.[/b] What a rifle can be brought to is
## a fact about a rifle, and an arm holding a plate overhead is not holding a
## rifle. The cost is paid honestly: aim is also where a rider is looking, so a
## second screening high is looking high, and cannot read the field or the glass
## while it does. That is a trade the role should have.
##
## Yaw is left alone. The plate's arc is narrower than the rifle's travel, and
## [method _advance_shield] already clamps the swing to it.
func clamped_aim_at(yaw: float, pitch: float, tick: int) -> Vector2:
	if not holds_shield_at(tick):
		return clamped_aim(yaw, pitch)
	var yaw_limit := deg_to_rad(tuning.aim_yaw_limit_deg)
	return Vector2(
		clampf(yaw, -yaw_limit, yaw_limit),
		clampf(pitch, -Hitboxes.SHIELD_ARC, Hitboxes.SHIELD_ARC),
	)


## Scope-in progress, which is the spyglass coming up for a second.
##
## Releasing resets it to zero rather than winding it down, so letting go and
## re-scoping always starts a fresh snap window. That is the quickscope loop:
## the window is earned by a new scope-in, never by holding one.
##
## [b]And the scope will not come up while the bolt is cycling.[/b] A shot
## leaves a spent chamber, the cycle only runs with the rifle down, and until it
## is home a held [code]scope[/code] input is ignored - which is what makes a
## missed shot cost a scope-out rather than nothing. A held button therefore
## brings the scope up the tick the block lifts, on a fresh snap window: the
## unscoped cycle is paid in full either way, and the scope has never been a
## press anywhere in this codebase (see [member RiderInput.scope]).
##
## [b]The block is the proof that the bolt was worked, so it may not be
## softened.[/b] [method Rifle.cycle_start] reads "the scope came up after the
## shot" as "the cycle must have finished", and that holds only because nothing
## else can lift this gate. Relaxing it here makes that function wrong rather
## than lenient.
##
## [b]Only for whoever is holding the rifle.[/b] A spyglass is not a
## bolt-action, so a second reading a range for its primary is never blocked.
## The bookkeeping below is unconditional even so, or a second inheriting the
## rifle would inherit a stale pair with it.
func _advance_scope(delta: float, tick: int) -> void:
	# Simulating tick N files its state under N + 1, the convention
	# Mount._on_mount_simulated carries, while a fire tick is the label
	# MatchSim.fire read off NetworkTime. The pair is compared against fire
	# ticks, so it is stored in label units. One off here and the gate releases
	# a tick away from the predicate.
	var at := tick + 1
	var wanted := input.scope
	if wanted and holds_rifle_at(tick) and rifle != null \
			and rifle.bolt_remaining(at, scope_up_tick, scope_down_tick,
				wounds_at(tick), mods) > 0:
		wanted = false
	if wanted:
		if scope_down_tick >= scope_up_tick:
			scope_up_tick = at
		scope_time = minf(scope_time + delta, SCOPE_TIME_MAX)
	else:
		if scope_up_tick > scope_down_tick:
			scope_down_tick = at
		scope_time = 0.0


## Swing the plate toward where the second is looking (M5).
##
## [b]It lags the aim, and a wound makes it lag more.[/b] docs/DESIGN.md's M5
## decision is that a wound costs the second what it actually does, and what it
## does is swing this. [b]And it freezes while the glass is up[/b], because the
## second cannot read a range and hold a plate across the arc at the same time -
## which is the decision the role turns on every pass.
##
## A rider holding the rifle has no plate, so this leaves its numbers alone: a
## survivor who has inherited the rifle keeps the plate where it last stood,
## which does not matter, because [method holds_shield_at] has already stopped
## answering yes and nothing resolves against it.
func _advance_shield(delta: float, tick: int) -> void:
	if not holds_shield_at(tick):
		return
	if glass_up_at(tick):
		return
	var rate := tuning.shield_swing_rate(wounds_at(tick))
	shield_yaw = move_toward(shield_yaw, clampf(aim_yaw, -Hitboxes.SHIELD_ARC, Hitboxes.SHIELD_ARC),
		rate * delta)
	shield_pitch = move_toward(shield_pitch,
		clampf(aim_pitch, -Hitboxes.SHIELD_ARC, Hitboxes.SHIELD_ARC), rate * delta)


## Place the seat's node under the mount, so the visuals ride where the hitboxes
## are. Called from [method Mount.apply_transform], because the offset can move.
##
## [b][param tick] rather than the live clock.[/b] This runs inside
## [method Mount._rollback_tick] as well as after it, and
## [method seat_offset_at] is not a constant - it answers with the primary's
## offset once the pair have reseated. Reading [member _NetworkTime.tick] here
## meant that a tick being resimulated drew the seat where it is now instead of
## where it was then, which is the one disagreement [method pose_at] exists to
## prevent. Only the drawing was ever wrong - the volumes a shot resolves
## against take their own tick - but a 0.7 m pop through a handoff is worth not
## having (v0.13.2).
func apply_seat_transform(tick: int) -> void:
	position = seat_offset_at(tick)


## The transform this rider's own volumes hang off: the mount's pose, moved to
## this seat.
##
## Identical by construction to what the hitbox path uses, because it is the same
## two numbers - a disagreement between where a rider is drawn and where it can
## be shot is the one bug that whole system exists to avoid.
func pose_at(tick: int) -> Transform3D:
	return mount.pose() * Transform3D(Basis(), seat_offset_at(tick))


## The length of the pass being ridden at [param tick], for gear that reads the range (M22: Long
## glass). 0 when there is no layout to ask.
func separation_at(tick: int) -> float:
	if mount == null or mount.rails == null or mount.rails.layout == null or flow == null:
		return 0.0
	return mount.rails.layout.separation_for_pass(flow.at(tick).pass_index)


## Everything that decides how much this rider's aim wanders at [param tick], gear included: the one
## product the sim, the camera and the scope's ring all read ([method Rifle.total_sway_scale]).
func sway_scale_at(tick: int, at_scope_time: float) -> float:
	var r := rifle
	if r == null:
		return 0.0
	return r.total_sway_scale(at_scope_time, speed, tuning, tick, wounds_at(tick), graze_tick, mods,
		separation_at(tick))


func describe() -> String:
	if not is_occupied():
		return "%s empty" % Hitboxes.seat_name(seat)
	var condition := ""
	if not is_alive():
		condition = " DOWN"
	elif wounds() > 0:
		condition = " wounds %d" % wounds()
	if seat == Hitboxes.SEAT_SECOND and shield_broken_tick >= 0:
		condition += " plate gone"
	if remount_tick >= 0:
		condition += " remounted"
	return "%s peer %d scope=%.0f ms%s" % [
		Hitboxes.seat_name(seat), peer_id, scope_time * 1000.0, condition]
