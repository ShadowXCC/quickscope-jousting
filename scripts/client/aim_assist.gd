extends RefCounted
class_name AimAssist
## Reticle magnetism: friction and pull, applied to the local player's own aim.
##
## [b]Why this is client-side and has to be.[/b] docs/DESIGN.md calls for
## classic reticle magnetism so that a controller - and a Steam Deck - stays
## competitive against a mouse. The only way that works is for the assist to
## change the player's aim [i]before[/i] it becomes input: the aim a rider sends
## the host is the player's intent, and magnetism is part of how a thumbstick
## expresses intent. The host receives an aim and resolves a shot along it,
## exactly as if a mouse had produced it, and never has to know. Applying
## magnetism host-side instead would mean the server bending bullets, which is
## the version players can feel and resent.
##
## [b]Two mechanisms, because one is not enough.[/b]
## [br]- [b]Friction[/b] slows incoming aim input while it crosses a target.
##   This is what gives a target weight on a stick, and it does nothing a player
##   has not asked for: stop moving and it stops acting.
## [br]- [b]Pull[/b] draws the aim toward the target. This is what closes the
##   last fraction of a degree, and it ramps hard inside the snap window, which
##   is where docs/DESIGN.md puts the strength.
##
## It aims at the chest, never at the head - see [method offset_to].

var tuning: RifleTuning
var rails: RailsPath


static func with_tuning(p_rails: RailsPath, p_tuning: RifleTuning) -> AimAssist:
	var assist := AimAssist.new()
	assist.rails = p_rails
	assist.tuning = p_tuning
	return assist


## The aim after this tick's input, with friction and pull applied.
##
## [param aim] is where the player is looking now, [param aim_delta] is what
## their mouse and stick just asked for, both in radians relative to the lane
## heading.
func adjust(rider: Rider, mounts: Dictionary, aim: Vector2, aim_delta: Vector2, delta: float) -> Vector2:
	if tuning == null or rider == null or rider.rails == null:
		return aim + aim_delta

	var target := _nearest_target(rider, mounts, aim)
	var radius := deg_to_rad(tuning.magnetism_radius_deg)
	if target == null or radius <= 0.0:
		return aim + aim_delta

	var away := offset_to(rider, target, aim)
	var closeness := 1.0 - clampf(away.length() / radius, 0.0, 1.0)
	if closeness <= 0.0:
		return aim + aim_delta

	# Friction first: it scales what the player asked for rather than adding to
	# it, so a still stick stays still.
	var friction := 1.0 - tuning.magnetism_friction * closeness
	var adjusted := aim + aim_delta * friction

	# Then pull, bounded by how far there is left to go, so it settles on the
	# target instead of oscillating across it.
	var boost := tuning.magnetism_window_boost if rider.rifle.in_snap_window(rider.scope_time, rider.mods) else 1.0
	var step := deg_to_rad(tuning.magnetism_pull_deg) * boost * closeness * delta
	return adjusted + away.limit_length(step)


## Whichever rider the aim is nearest to, or null if there is nobody to assist
## toward.
##
## [b]Every opposing rider, not every opposing horse.[/b] From M5 a team can have
## two people on one mount and they are 0.7 m apart, so the one the aim is
## nearest to is a real question - and the answer has to be the rider a shot
## would actually find. A dead body and an empty chair are not targets, for the
## same reason [method LagCompensation.resolve_live] skips them.
func _nearest_target(rider: Rider, mounts: Dictionary, aim: Vector2) -> Rider:
	var best: Rider = null
	var best_angle := INF
	var tick := NetworkTime.tick
	for lane: int in mounts:
		if lane == rider.lane:
			continue
		var mount: Mount = mounts[lane]
		if mount == null or not is_instance_valid(mount):
			continue
		for seat: int in Hitboxes.SEATS:
			var target := mount.seat_at(seat) as Rider
			if target == null or not target.is_occupied() or not target.is_alive_at(tick):
				continue
			var angle := offset_to(rider, target, aim).length()
			if angle < best_angle:
				best_angle = angle
				best = target
	return best


## How far the aim is from a target's chest, in radians of yaw and pitch.
##
## The chest, never the head: pulling toward the head would be an aimbot handed
## out as a feature. The headshot has to be the player's, which is the whole
## point of a game about quickscoping.
##
## [b]The upper chest, and M7 found out why that matters.[/b] This aimed at the
## torso capsule's centre until then, which measures as a hit on the [i]horse[/i]
## at every separation on the ladder: the neck tops out at 2.135 m, a sight sits
## at 2.12 m, and the centre of the capsule is 2.05 m, so a level shot at it is
## stopped by the animal. The assist was therefore dragging a pad player's
## reticle onto cover - in the one feature that exists to keep a thumbstick and a
## Deck competitive with a mouse. See [constant Hitboxes.CHEST_POINT], and
## tests/client/aim_assist_test.gd, which states it in metres at each range.
func offset_to(rider: Rider, target: Rider, aim: Vector2) -> Vector2:
	# The target's own seat, which in 2v2 is not the horse's origin.
	var pose := target.pose_at(NetworkTime.tick)
	var centre: Vector3 = pose * Hitboxes.CHEST_POINT
	var wanted := aim_at(rider, centre)
	# Yaw wraps, so the difference has to as well - at the turnaround (M3) a
	# rider can be looking almost backwards.
	return Vector2(wrapf(wanted.x - aim.x, -PI, PI), wanted.y - aim.y)


## The aim that would point [param rider] at [param point], in radians relative
## to the lane heading - the same frame [member Rider.aim_yaw] is measured in.
##
## Public because tests/net/shot_check.gd aims with it: to find out whether hit
## registration is honest, something has to put the reticle exactly on a target
## and fire, which is this function used as a perfect aim rather than as an
## assist.
func aim_at(rider: Rider, point: Vector3) -> Vector2:
	if rider == null or rider.mount == null:
		return Vector2.ZERO
	# [b]From this rider's own sight, at this tick.[/b] This read
	# [code]rider.pose() * tuning.sight_offset[/code] until M6 found it: M5 split
	# the horse out as [Mount], so [code]pose()[/code] stopped existing on a
	# [Rider] - and the flat tuning offset stopped being the whole answer, since
	# a primary with a second in front of it shoots from a raised sight
	# ([method Rider.sight_offset_at]). The same two numbers the shot itself
	# starts from; see [method Rifle.origin_of].
	var tick := NetworkTime.tick
	return aim_from(rider.heading, rider.mount.pose() * rider.sight_offset_at(tick), point)


## The same, from a heading and a sight position given directly rather than
## taken from a rider's current pose. From M3 the heading is a rider's own
## business rather than its lane's - a lane is ridden both ways.
##
## Separated so that tests/net/shot_check.gd can aim from where a rider
## [i]will[/i] be: netfox delays input, so a harness that aims at the present
## has already missed by the time the shot goes.
func aim_from(heading: float, origin: Vector3, point: Vector3) -> Vector2:
	# Into the rider's heading frame, where forward is -Z, matching
	# Rifle.direction_of.
	var local := Basis.from_euler(Vector3(0.0, -heading, 0.0)) * (point - origin)
	var flat := Vector2(local.x, local.z).length()
	return Vector2(atan2(-local.x, -local.z), atan2(local.y, flat))
