extends RefCounted
class_name LagCompensation
## Resolving a shot against where the targets were when the shooter fired.
##
## [b]The problem.[/b] A client sees its opponent where the host last told it
## they were, which is half a round trip ago. Aim at the head on screen, fire,
## and by the time the host hears about it the opponent has ridden on - at 18
## m/s and 250 ms, by four and a half metres. Resolve the shot against the
## present and the shooter misses everything they aim at; the worse their
## connection, the less the game works.
##
## [b]The fix.[/b] Favour the shooter: the host rewinds the target to the state
## the shooter was looking at and resolves there. The shooter does not have to
## lead their own latency, which is what makes aim feel honest.
##
## [b]What that costs, and the cap.[/b] Rewinding means a target who has since
## reached cover can still be hit - the "shot me behind cover" complaint, and it
## is a real unfairness, not a perception. So the rewind is capped at
## [member RifleTuning.rewind_window_ms], 250 ms. Past that the shooter's view
## time is clamped and they are resolved against a target newer than the one
## they saw: a 400 ms-ping client has to lead, and cannot kill someone who got
## behind the tilt 300 ms ago. Both halves of that are checked -
## tests/sim/lag_compensation_test.gd for the geometry, tools/shot_check.sh for
## the clamp firing on a real link.
##
## [b]Where the two peers meet.[/b] The shooter resolves its own shot the moment
## it fires, against the poses on its screen, through [method resolve_live]. The
## host resolves the same shot against its history through [method resolve_at].
## Both funnel into the same accumulation in the same order, so if the shooter
## saw what the host had sent them, the two answers are the same zone - not
## within a tolerance, the same. That equality is M2's done-when, and
## disagreements are counted rather than smoothed over.

## Why a shot was resolved where it was, alongside the hit itself. Carried back
## so divergence can be reported rather than guessed at.
class Resolution extends RefCounted:
	var hit: Hitboxes.Hit
	## Tick the targets were rewound to.
	var rewound_to := -1
	## Ticks of rewind actually applied.
	var rewind_ticks := 0
	## The shooter asked for a rewind past the window and was refused it.
	var clamped := false
	## No sample was kept for the tick asked for, so the nearest was used. Worth
	## knowing: it means the window or the buffer is mis-sized, not that the
	## shot was wrong.
	var approximated := false

	func describe() -> String:
		var note := ""
		if clamped:
			note = " (rewind clamped)"
		elif approximated:
			note = " (nearest sample)"
		return "%s, rewound %d ticks%s" % [hit.describe(), rewind_ticks, note]


var rails: RailsPath
var world: StaticWorld
var tuning: RifleTuning
## lane -> HitboxHistory. Host-side; see [HitboxHistory].
var histories := {}


static func create(p_rails: RailsPath, p_world: StaticWorld, p_tuning: RifleTuning) -> LagCompensation:
	var lag := LagCompensation.new()
	lag.rails = p_rails
	lag.world = p_world
	lag.tuning = p_tuning
	return lag


func history_for(lane: int) -> HitboxHistory:
	if not histories.has(lane):
		histories[lane] = HitboxHistory.new()
	return histories[lane]


func record(lane: int, tick: int, rider: Rider) -> void:
	history_for(lane).record(tick, rider)


## The rewind cap, in ticks.
func rewind_limit() -> int:
	return maxi(0, floori(tuning.rewind_window_seconds() * NetworkTime.tickrate))


## Resolve a shot from the host's history.
##
## [param view_tick] is the tick of the state the shooter was looking at - for a
## client, the newest state it had received for the target. It is clamped into
## the rewind window relative to [param fire_tick], which is the whole fairness
## bound.
func resolve_at(shooter_lane: int, fire_tick: int, view_tick: int,
		origin: Vector3, dir: Vector3, tilt_length: float) -> Resolution:
	var result := Resolution.new()
	var limit := rewind_limit()
	var oldest_allowed := fire_tick - limit
	var wanted := mini(view_tick, fire_tick)
	result.clamped = wanted < oldest_allowed
	result.rewound_to = maxi(wanted, oldest_allowed)
	result.rewind_ticks = maxi(0, fire_tick - result.rewound_to)

	var poses := {}
	for lane: int in histories:
		if lane == shooter_lane:
			continue
		var history: HitboxHistory = histories[lane]
		var sample := history.at(result.rewound_to)
		if sample == null:
			sample = history.nearest(result.rewound_to)
			if sample == null:
				continue
			result.approximated = true
		poses[lane] = sample.pose(rails, lane)

	result.hit = _resolve(origin, dir, poses, tilt_length)
	return result


## Resolve a shot against poses as they are right now: what the shooter's own
## screen was showing. The prediction half of the pair.
func resolve_live(shooter_lane: int, riders: Dictionary, origin: Vector3, dir: Vector3,
		tilt_length: float) -> Hitboxes.Hit:
	var poses := {}
	for lane: int in riders:
		if lane == shooter_lane:
			continue
		var rider: Rider = riders[lane]
		poses[lane] = Hitboxes.pose_of(rails, rider.side, rider.distance, rider.lateral,
			rider.lean, rider.heading)
	return _resolve(origin, dir, poses, tilt_length)


## The one accumulation, shared by both paths above.
##
## Riders in ascending lane order and then the world, always, because
## [method Hitboxes.consider] breaks a distance tie in favour of whatever was
## tested first. Two peers resolving the same shot in different orders would
## agree on every shot except the ones that graze two volumes at once - which is
## precisely the class of shot an argument about hit registration is ever about.
func _resolve(origin: Vector3, dir: Vector3, poses: Dictionary, tilt_length: float) -> Hitboxes.Hit:
	var best := Hitboxes.Hit.new()
	best.distance = tuning.max_range_m

	var lanes := poses.keys()
	lanes.sort()
	for lane: int in lanes:
		Hitboxes.consider_rider(best, origin, dir, poses[lane], lane)

	if world != null:
		# The barrier as it stood on the tick being resolved: it is as long as
		# the pass and gone through a turnaround, so a fixed one would resolve a
		# rear shot against cover that was not there. See
		# RoundFlow.barrier_length_at.
		world.consider(best, origin, dir, tilt_length)

	return Hitboxes.settle(best, origin, dir)
