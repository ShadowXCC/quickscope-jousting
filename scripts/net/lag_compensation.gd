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
## Both walk the volumes in the same order, so if the shooter saw what the host
## had sent them, the two answers are the same zone on the same rider - not
## within a tolerance, the same. That equality is M2's done-when, and
## disagreements are counted rather than smoothed over.
##
## [b]A shooter is never resolved against its own horse.[/b] The whole opposing
## mount is what a shot is tested against, which in 2v2 means a primary cannot
## hit the second riding in front of it. That is deliberate rather than an
## oversight: the screen is cover, not an obstacle, and a game in which standing
## up in the stirrups could shoot your own teammate in the back would make the
## role unplayable. It is also what lets the two seats share one view time.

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
## The standing dummies, when practice has asked for them (M7), or null.
##
## [b]It sits beside the world rather than beside the riders, because that is
## what it is.[/b] A dummy never moves, so there is no history to keep and
## nothing to rewind: both halves of the shot path test the same volumes in the
## same places, and the shooter's prediction and the host's resolution cannot
## disagree about one however late the packet was. See [PracticeRange].
var practice: PracticeRange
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


func record(lane: int, tick: int, mount: Mount) -> void:
	history_for(lane).record(tick, mount)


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

	var samples := {}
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
		samples[lane] = sample

	result.hit = _resolve_samples(origin, dir, samples, tilt_length)
	return result


## Resolve a shot against poses as they are right now: what the shooter's own
## screen was showing. The prediction half of the pair.
##
## [param tick] is what the role questions are asked at - who is holding the
## plate, who has reseated - so that the shooter asks them at exactly the tick
## the host will ask them for the same shot.
func resolve_live(shooter_lane: int, p_mounts: Dictionary, origin: Vector3, dir: Vector3,
		tilt_length: float, tick: int) -> Hitboxes.Hit:
	var best := Hitboxes.Hit.new()
	best.distance = tuning.max_range_m

	var lanes := p_mounts.keys()
	lanes.sort()
	for lane: int in lanes:
		if lane == shooter_lane:
			continue
		var mount: Mount = p_mounts[lane]
		var pose := mount.pose()
		Hitboxes.consider_mount(best, origin, dir, pose, lane)
		for seat: int in Hitboxes.SEATS:
			var rider := mount.seat_at(seat)
			if rider == null or not rider.is_occupied() or not rider.is_alive_at(tick):
				continue
			if rider.holds_shield_at(tick):
				Hitboxes.consider_shield(best, origin, dir,
					pose * Transform3D(Basis(), rider.seat_offset_at(tick)),
					lane, seat, rider.shield_yaw, rider.shield_pitch)
			if rider.buckler_up_at(tick):
				Hitboxes.consider_buckler(best, origin, dir,
					pose * Transform3D(Basis(), rider.seat_offset_at(tick)), lane, seat, rider.aim_yaw)
			Hitboxes.consider_seat(best, origin, dir, pose, lane, seat,
				rider.seat_offset_at(tick), -1, _arms(rider.aim_yaw, rider.aim_pitch,
					rider.scope_time, rider.holds_rifle_at(tick)))

	_consider_static(best, origin, dir, tilt_length)
	return Hitboxes.settle(best, origin, dir)


## The accumulation the host's path uses, over recorded samples.
##
## [b]The order is total, and that is the whole of why it is written out.[/b]
## [method Hitboxes.consider] breaks a distance tie in favour of whatever was
## tested first, so two peers resolving the same shot must walk the same
## sequence. With four bodies on two horses that sequence is: each mount in
## ascending lane order, and within a mount the horse, then the plate, then each
## seat in ascending seat order - and the world last, as it always was.
##
## Two peers resolving in different orders would agree on every shot except the
## ones that graze two volumes at once, which is precisely the class of shot an
## argument about hit registration is ever about. In 2v2 that class got larger,
## not smaller: a second's chest sits directly in front of its primary's, so a
## level shot at a chest is exactly the shot that touches two volumes.
func _resolve_samples(origin: Vector3, dir: Vector3, samples: Dictionary,
		tilt_length: float) -> Hitboxes.Hit:
	var best := Hitboxes.Hit.new()
	best.distance = tuning.max_range_m

	var lanes := samples.keys()
	lanes.sort()
	for lane: int in lanes:
		var sample: HitboxHistory.Sample = samples[lane]
		var pose := sample.pose(rails, lane)
		Hitboxes.consider_mount(best, origin, dir, pose, lane)
		for seat: int in Hitboxes.SEATS:
			var seat_sample := sample.seat(seat)
			if seat_sample == null or not seat_sample.is_target():
				continue
			if seat_sample.has_shield:
				Hitboxes.consider_shield(best, origin, dir,
					pose * Transform3D(Basis(), seat_sample.seat_offset),
					lane, seat, seat_sample.shield_yaw, seat_sample.shield_pitch)
			if seat_sample.has_buckler:
				Hitboxes.consider_buckler(best, origin, dir,
					pose * Transform3D(Basis(), seat_sample.seat_offset), lane, seat, seat_sample.aim_yaw)
			Hitboxes.consider_seat(best, origin, dir, pose, lane, seat,
				seat_sample.seat_offset, -1, _arms(seat_sample.aim_yaw, seat_sample.aim_pitch,
					seat_sample.scope_time, seat_sample.has_rifle))

	_consider_static(best, origin, dir, tilt_length)
	return Hitboxes.settle(best, origin, dir)


## The arm volumes for a seat (M29): the rifle carrier's follow its rifle, which
## the aim and the scope time place; anyone else's are at rest. The same inputs
## on both paths - the live rider, or the sample the history kept of it - so the
## shooter's answer and the host's are one derivation.
func _arms(aim_yaw: float, aim_pitch: float, scope_time: float, holds_rifle: bool) -> Array:
	var blend := 0.0
	if tuning != null and tuning.scope_in_seconds() > 0.0:
		blend = clampf(scope_time / tuning.scope_in_seconds(), 0.0, 1.0)
	var eye := tuning.sight_offset if tuning != null else Vector3.ZERO
	return Hitboxes.arms_for(aim_yaw, aim_pitch, blend, eye, holds_rifle)


## Everything that does not move, tested last: the arena, and the practice
## dummies when there are any.
##
## The barrier is passed in as it stood on the tick being resolved - it is as
## long as the pass and gone through a turnaround, so a fixed one would resolve a
## rear shot against cover that was not there. See
## [method RoundFlow.barrier_length_at].
##
## [b]One function, called from both resolution paths.[/b] That is the only
## reason it is worth having: the shooter's live resolve and the host's rewound
## one walk the same list in the same order, which is what keeps M2's done-when -
## the two agreeing on a zone rather than within a tolerance - true of anything
## new added here.
func _consider_static(best: Hitboxes.Hit, origin: Vector3, dir: Vector3,
		tilt_length: float) -> void:
	if world != null:
		world.consider(best, origin, dir, tilt_length)
	if practice != null:
		practice.consider(best, origin, dir)
