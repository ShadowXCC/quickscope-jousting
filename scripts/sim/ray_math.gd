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

static func ray_sphere(origin: Vector3, dir: Vector3, centre: Vector3, radius: float) -> float:
	var m := origin - centre
	var mm := m.length_squared()
	var rr := radius * radius
	if mm <= rr:
		return 0.0
	var b := m.dot(dir)
	if b > 0.0:
		# Outside and pointing away.
		return MISS
	var disc := b * b - (mm - rr)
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
	var rdoa := dir.dot(oa)
	var oaoa := oa.length_squared()

	var qa := baba - bard * bard
	var qb := baba * rdoa - baoa * bard
	var qc := baba * oaoa - baoa * baoa - radius * radius * baba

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
