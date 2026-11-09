extends RefCounted
class_name RayMath
## Analytic ray tests: ray vs sphere, capsule, oriented box and plane.
##
## [b]Why analytic and not the physics world.[/b] Lag-compensated hit
## registration means resolving a shot against where the targets were up to
## 250 ms ago (docs/DESIGN.md, "Lag-compensated hitscan"). Godot's physics world
## cannot be rewound, and moving every collider back, querying, and moving it
## forward again would be both expensive and visible to everything else using
## the world. So the hitboxes are never colliders at all: they are numbers, and
## these functions are the intersection tests.
##
## The result is deterministic, allocation-free, costs microseconds, and can be
## unit tested against hand-computed answers with no scene, no window and no
## physics step - which is what tests/sim/ray_math_test.gd does.
##
## [b]Conventions, relied on by every caller.[/b]
## [br]- [param dir] must be normalised. Nothing here normalises it, because a
##   shot resolves against several volumes and normalising once at the call site
##   is both cheaper and the only way the returned distances are comparable.
## [br]- The return value is the distance along the ray to the first surface, or
##   [constant MISS].
## [br]- A ray whose origin is already [i]inside[/i] a volume returns 0.0, not
##   the exit point. Point blank is a hit at zero range, which is what the
##   crossing at 140 m separation will eventually produce.

## No intersection. Negative so it can never be confused with a distance, and
## checked with [method is_hit] rather than by comparing to -1 everywhere.
const MISS := -1.0

## Below this, a quadratic is treated as degenerate and the caller falls back to
## a simpler test. Not an epsilon for comparing distances - those are metres,
## these are squared lengths of directions, so the scales are unrelated.
const DEGENERATE := 1e-12


static func is_hit(distance: float) -> bool:
	return distance >= 0.0


## Nearer of two results, either of which may be [constant MISS]. The ordering
## is strict, so when two volumes are hit at exactly the same distance the one
## tested first wins - which is what makes zone priority deterministic across
## processes rather than dependent on float noise.
static func nearer(a: float, b: float) -> float:
	if not is_hit(a):
		return b
	if not is_hit(b):
		return a
	return a if a <= b else b


# --- Sphere: the head ---

## [b]The discriminant is the radius against the ray's perpendicular miss
## distance, and it must be computed that way rather than as the textbook
## [code]b*b - (mm - rr)[/code].[/b] M7 found this, and it was load-bearing.
##
## Godot's [Vector3] holds 32-bit components, so every dot product here carries
## about seven significant figures. At 500 m, [code]mm[/code] and
## [code]b*b[/code] are both around 250,000, where the spacing between
## representable values is 0.031 - and the whole answer for a head is
## [code]rr[/code], which is 0.029. Subtracting the two large numbers therefore
## threw away the entire result: measured against a 0.17 m head at 500 m, the old
## form returned +0.031 dead centre, exactly 0.000 at 0.14 m and 0.169 m off, and
## -0.031 at 0.25 m off. It had no resolution at all inside the head, so whether
## a 500 m headshot registered was decided by rounding rather than by aim.
##
## That is the shot the game is named after: [Hitboxes] puts a 0.17 m head at
## 0.019 degrees of aim at 500 m and calls it the reason the scope matters. It
## was arriving as float noise, in the quietest possible way - the zone came back
## plausible, the shooter and the host agreed (they ran the same broken
## arithmetic, so M2's done-when was satisfied), and the only symptom was long
## shots that felt like they should have landed.
##
## [code]m - dir * b[/code] cancels the large components as a [b]vector[/b],
## which is exact to the inputs, and leaves a quantity the size of the miss
## itself. The new form tracks the true answer smoothly and changes sign exactly
## at the radius: +0.0289 dead centre, +0.00036 at 0.169 m off, -0.00032 at
## 0.171 m off. Mathematically it is the same equation - [code]mm - b*b[/code] is
## the squared perpendicular distance - so nothing about the hit model moved.
static func ray_sphere(origin: Vector3, dir: Vector3, centre: Vector3, radius: float) -> float:
	var m := origin - centre
	var rr := radius * radius
	if m.length_squared() <= rr:
		return 0.0
	var b := m.dot(dir)
	if b > 0.0:
		# Outside and pointing away.
		return MISS
	# How far the ray passes from the centre, squared, without ever forming a
	# number larger than the volume being tested.
	var perp := m - dir * b
	var disc := rr - perp.length_squared()
	if disc < 0.0:
		return MISS
	# Outside and pointing at it, so the near root is always ahead of us.
	return -b - sqrt(disc)


static func point_in_sphere(point: Vector3, centre: Vector3, radius: float) -> bool:
	return point.distance_squared_to(centre) <= radius * radius


# --- Capsule: torso, arms, horse body, horse neck ---

## Ray against the capsule swept from [param a] to [param b].
##
## The cylinder body and the two end caps are tested separately and the nearest
## accepted. Solving the cylinder alone would accept intersections past the ends
## and reject the rounded caps, which at a 0.17 m head and 500 m of range is the
## difference between a kill and a miss.
static func ray_capsule(origin: Vector3, dir: Vector3, a: Vector3, b: Vector3, radius: float) -> float:
	var ba := b - a
	var baba := ba.length_squared()
	if baba <= DEGENERATE:
		# Degenerate capsule: it is a sphere.
		return ray_sphere(origin, dir, a, radius)

	if point_in_capsule(origin, a, b, radius):
		return 0.0

	var oa := origin - a
	var bard := ba.dot(dir)
	var baoa := ba.dot(oa)

	# [b]The same quadratic as the textbook one, written as cross products so
	# that nothing large is ever subtracted from anything large.[/b] See
	# [method ray_sphere] for what M7 measured: at 500 m a dot product of
	# positions is around 250,000, and a 0.12 m arm asks for an answer of 0.014,
	# which is four orders of magnitude below the precision left in it. The old
	# form lost a dead-centre hit on an arm at 500 m outright.
	#
	# The identities, with [code]|dir| = 1[/code]:
	# [br]- [code]|ba x dir|^2 = baba - bard^2[/code]
	# [br]- [code](ba x dir) . (ba x oa) = baba * (dir . oa) - bard * baoa[/code]
	# [br]- [code]|ba x oa|^2 = baba * oaoa - baoa^2[/code]
	#
	# Every component of a cross product here is one small number times one large
	# one, so there is no cancellation to lose.
	var bad := ba.cross(dir)
	var bao := ba.cross(oa)
	var qa := bad.length_squared()
	var qb := bad.dot(bao)
	var qc := bao.length_squared() - radius * radius * baba

	var best := MISS
	# qa is zero when the ray runs parallel to the axis; then only the caps can
	# be hit, which the two sphere tests below cover.
	if qa > DEGENERATE:
		var h := qb * qb - qa * qc
		if h >= 0.0:
			var root := sqrt(h)
			for t: float in [(-qb - root) / qa, (-qb + root) / qa]:
				if t < 0.0:
					continue
				# Only where the hit lands between the two end planes; past
				# them it belongs to a cap.
				var y := baoa + t * bard
				if y >= 0.0 and y <= baba:
					best = nearer(best, t)

	best = nearer(best, ray_sphere(origin, dir, a, radius))
	best = nearer(best, ray_sphere(origin, dir, b, radius))
	return best


static func point_in_capsule(point: Vector3, a: Vector3, b: Vector3, radius: float) -> bool:
	return distance_to_segment(point, a, b) <= radius


static func distance_to_segment(point: Vector3, a: Vector3, b: Vector3) -> float:
	var ba := b - a
	var baba := ba.length_squared()
	if baba <= DEGENERATE:
		return point.distance_to(a)
	var t := clampf((point - a).dot(ba) / baba, 0.0, 1.0)
	return point.distance_to(a + ba * t)


# --- Oriented box: the tilt barrier, the ground slab, the second's shield (M5) ---

## Ray against a box of half-extents [param half] centred at [param centre],
## oriented by [param basis]. [param basis] must be orthonormal - it is
## inverted by transposing, which is both exact and free.
static func ray_obb(origin: Vector3, dir: Vector3, basis: Basis, centre: Vector3, half: Vector3) -> float:
	var inv := basis.transposed()
	var lo := inv * (origin - centre)
	var ld := inv * dir

	# Slab test: the ray is clipped against each pair of parallel faces in turn
	# and survives only if some stretch of it is inside all three.
	var tmin := -INF
	var tmax := INF
	for i in 3:
		if absf(ld[i]) < 1e-9:
			# Parallel to this pair of faces: either always between them or
			# never.
			if absf(lo[i]) > half[i]:
				return MISS
			continue
		var scale := 1.0 / ld[i]
		var t1 := (-half[i] - lo[i]) * scale
		var t2 := (half[i] - lo[i]) * scale
		tmin = maxf(tmin, minf(t1, t2))
		tmax = minf(tmax, maxf(t1, t2))

	if tmax < maxf(tmin, 0.0):
		return MISS
	# Negative tmin means the origin is inside, which is a hit at zero range.
	return maxf(tmin, 0.0)


static func ray_aabb(origin: Vector3, dir: Vector3, centre: Vector3, half: Vector3) -> float:
	return ray_obb(origin, dir, Basis.IDENTITY, centre, half)


# --- Plane: the ground, where it is not worth a slab ---

## Ray against the horizontal plane at [param y]. Only counts from above, so a
## shot fired upward from the saddle is not stopped by the ground it is over.
static func ray_ground(origin: Vector3, dir: Vector3, y: float) -> float:
	if dir.y >= -1e-9:
		return MISS
	var t := (y - origin.y) / dir.y
	return t if t >= 0.0 else MISS
