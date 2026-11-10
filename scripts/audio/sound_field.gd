extends RefCounted
class_name SoundField
## Where a sound reaches a listener from, and when (M11).
##
## [b]Pure arithmetic, and that is the point.[/b] Every decision about how a
## sound reaches a player - how late, how loud, how far across the stereo field,
## and whether it is the near recording or the far one - is made here, in
## functions that take numbers and return numbers. A machine with no sound card
## can therefore be asked what it [i]would[/i] have played, which is how
## tools/pageant_check.sh checks the audio without a speaker. The engine is left
## with nothing to decide.
##
## [b]A shot is heard after it has landed, and that is the whole feature.[/b]
## This game is played at 140 to 500 m, where sound takes 0.4 to 1.5 seconds to
## cross the lists. A rifle 480 m away is a round that has already hit you
## followed, most of a second later, by the crack that tells you where it came
## from - which is exactly what being shot at from a distance is like, and it
## turns the enemy's fire into information rather than into noise. Your own
## rifle is not delayed: your ear is at the muzzle.
##
## [b]Panned in five buckets rather than continuously.[/b] Godot pans a voice by
## its bus, so a continuous pan would need a bus per voice. Five is inaudible as
## quantisation on sounds this short and it costs five buses - the same call
## docs/DESIGN.md's camo shader makes when it bands a mask into a palette
## instead of interpolating it.

## Metres a second. Dry air at about 15 degrees.
const SPEED_OF_SOUND := 343.0

## The distance a sound of carry 1.0 is still at full volume at. Carry scales it:
## a rifle carries 12, so it is undiminished out to 144 m and falls away from
## there.
const REFERENCE_M := 12.0

## Below this it is not worth a voice.
const FLOOR_DB := -34.0

## Past this, the duller long-distance recording is used. Roughly where the top
## of a rifle report has been eaten by the air.
const FAR_M := 120.0

## Where a voice can be panned to. See the class comment.
const PAN := [-1.0, -0.5, 0.0, 0.5, 1.0]
const PAN_CENTRE := 2
## How far off the ear's axis a source has to be to move a bucket.
const PAN_EDGES := [-0.62, -0.2, 0.2, 0.62]


## One sound, as one listener will receive it.
class Heard extends RefCounted:
	## Seconds between the event and hearing it.
	var delay := 0.0
	var gain_db := 0.0
	## An index into [constant PAN].
	var pan := PAN_CENTRE
	## Whether the long-distance recording is the right one.
	var far := false
	var distance := 0.0
	## False when it is too quiet to be worth playing at all.
	var audible := false

	func describe() -> String:
		return "%.0fm %+.1fdB pan %+.1f after %.0fms%s" % [
			distance, gain_db, SoundField.PAN[pan], delay * 1000.0,
			" far" if far else ""]


## How [param source] reaches an ear at [param listener], for a sound that
## carries [param carry] times the reference distance.
static func hear(source: Vector3, listener: Transform3D, carry: float) -> Heard:
	var out := Heard.new()
	out.distance = source.distance_to(listener.origin)
	out.delay = out.distance / SPEED_OF_SOUND
	out.far = out.distance > FAR_M
	out.gain_db = level_db(out.distance, carry)
	out.audible = out.gain_db > FLOOR_DB
	out.pan = bucket_for(source, listener)
	return out


## A sound made at the ear itself: your own rifle, your own bolt, the herald.
static func at_hand(carry: float = 1.0) -> Heard:
	var out := Heard.new()
	out.gain_db = linear_to_db(clampf(carry, 0.0, 1.0))
	out.audible = true
	return out


## How loud, in decibels, at [param distance] metres.
##
## Inverse distance past the reference and flat inside it, which is the usual
## model and the one that does not divide by zero on top of a muzzle. The floor
## is a clamp rather than a cutoff so that a sound fading out of range does not
## jump the last 20 dB.
static func level_db(distance: float, carry: float) -> float:
	var reference := REFERENCE_M * maxf(0.01, carry)
	return maxf(FLOOR_DB - 1.0,
		linear_to_db(clampf(reference / maxf(distance, reference), 0.0, 1.0)))


## Which pan bucket [param source] falls in, from [param listener]'s facing.
##
## [b]Measured against the ear's own right, so it follows the camera.[/b] A
## rider's head is on a horse that leans, turns at the end of a pass and swaps
## sides of the tilt; a pan fixed to the lane would put the enemy on the wrong
## side of the player for a whole leg of the round.
static func bucket_for(source: Vector3, listener: Transform3D) -> int:
	var toward := source - listener.origin
	if toward.length_squared() < 0.0001:
		return PAN_CENTRE
	var lateral := listener.basis.x.normalized().dot(toward.normalized())
	var bucket := 0
	for edge: float in PAN_EDGES:
		if lateral < edge:
			return bucket
		bucket += 1
	return bucket


## The nearer of two ears, for a machine with two players on it.
##
## [b]One voice, not one per player.[/b] A splitscreen pair share a set of
## speakers, so playing every shot twice - once for each listener, a few
## milliseconds apart - would not be two viewpoints, it would be a comb filter.
## The pair are usually two seats on one horse, 0.7 m apart, so the nearer ear is
## the right answer and the other one is within a hundredth of a second of it.
static func nearest(source: Vector3, ears: Array[Transform3D]) -> Transform3D:
	var best := Transform3D.IDENTITY
	var closest := INF
	for ear: Transform3D in ears:
		var span := source.distance_squared_to(ear.origin)
		if span < closest:
			closest = span
			best = ear
	return best
