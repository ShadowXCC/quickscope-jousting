extends SceneTree
## Bakes the combatants from the numbers this repository already holds (M12).
##
##   tools/godot.sh --headless --script tools/gen_art.gd
##   GEN_ART_OUT=/tmp/forge tools/godot.sh --headless --script tools/gen_art.gd
##
## [b]The art is generated because the numbers came first.[/b] [Hitboxes] says
## what a rider and a horse [i]are[/i], and says in as many words that the model
## and those constants move together "or the game lies". M11 bought CC0 models
## and spent the whole milestone trimming somebody else's proportions back to
## these constants - scaling by height, turning the model to face the lane,
## shifting it 3 cm so it sat centred in its own volume, then overriding the neck
## bone every frame because the drawn head stood 26 cm clear of anything solid.
## What that proved is that the fit discipline works. What it also showed is that
## the trimming [i]was[/i] the art pass. So M12 builds the figures from the
## constants instead, and the trimming has nothing left to do.
##
## [b]Baked and committed, not assembled at load.[/b] The deal is the one
## [code]tools/gen_audio.py[/code]'s sounds already have: the meshes are written
## to [code].res[/code], the files are committed, and
## [code]tools/forge_check.sh[/code] regenerates them and diffs the bytes. A
## generated asset that cannot be regenerated is a binary blob with a story
## attached.
##
## [b]Byte-for-byte is why these are [code].tres[/code] and not
## [code].res[/code], and that is the one place M12 departs from the plan.[/b]
## docs/DESIGN.md said binary. Binary cannot be reproduced: Godot's binary writer
## mints a random five-character id for every resource it puts in a file, so the
## same [ArrayMesh] saved twice gives two files of identical length differing in
## exactly five bytes - [code]local://ArrayMesh_kh6jk[/code] against
## [code]local://ArrayMesh_eagbx[/code]. That id cannot be pinned from script:
## assigning [code]scene_unique_id[/code] is rejected outright on an
## [ArrayMesh], and on a material 4.7.2 silently swallows it as a Godot 3.x
## [code]SpatialMaterial[/code] remap. Dropping the embedded materials removed
## four of the five differences and left the mesh's own id, which nothing can
## reach.
##
## The text writer has no internal-resource table for a single resource, so it
## mints nothing and the file is identical run to run - measured, not assumed.
## Text also costs about 89 KB for the whole figure set and is readable in a
## diff, which for a generated asset is strictly better than a reproducible
## binary: the check proves it regenerates, and a reviewer can also see what
## changed.
##
## [b]Both halves of that are load-bearing, so do not "optimise" either.[/b]
## Saving to [code].res[/code] breaks the regeneration section, and embedding a
## material in the mesh breaks it again by a different route. Neither failure
## looks like a mistake at the call site, which is why the reason is written
## here rather than only in Changes.md.
##
## [b]Flat-shaded and non-indexed, which is the art direction paying for
## itself.[/b] Faceted means every triangle has one normal, so vertices cannot be
## shared between faces anyway: an index buffer would address nothing twice.
## Emitting triangles directly makes the geometry trivially deterministic and
## makes [code]tools/pageant_report.gd[/code]'s triangle count - which divides
## the vertex count by three when there is no index array - exactly right.
##
## [b]The generator measures its own output.[/b] Every part is checked against
## the volumes a shot is resolved against as it is built, and the worst excursion
## is printed per part. That is not a substitute for
## [code]tools/pageant_report.gd[/code], which measures the assembled figure in
## the pose the game puts it in and is the instrument M11 was held to - it is how
## the geometry below was tuned without a full scene, and it fails the run so a
## bad number cannot be committed by a generator that reported success.

## Where the models go. Overridable so the check can regenerate into a temp
## directory and diff, rather than overwriting what it is checking.
const OUT_DEFAULT := "res://resources/art/generated/figures"

## Sides on a faceted cross-section. [b]Six, not eight, and the saving is
## real.[/b] A horse's barrel is the one surface wide enough to want eight; a
## leg, a neck and an arm at this size are a handful of pixels, and the whole
## figure is drawn twice for a splitscreen pair on a machine with a frame budget.
const SIDES := 6
const SIDES_BARREL := 8

## The two surfaces. See [constant FigureSpec.PAINTED_SURFACE].
const PAINT := 0
const FIXED := 1


## Triangles, accumulated per surface, with a normal per face.
class Forge extends RefCounted:
	var verts: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var norms: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]

	## One triangle, wound a-b-c, with the flat normal that winding implies.
	func tri(a: Vector3, b: Vector3, c: Vector3, surface: int) -> void:
		var normal := (b - a).cross(c - a)
		if normal.length_squared() < 1e-12:
			# Degenerate: a ring that tapered to a point meets itself here. It
			# would contribute a triangle with no area and an undefined normal,
			# which is a NaN in a vertex buffer waiting to happen.
			return
		normal = normal.normalized()
		for point in [a, b, c]:
			verts[surface].append(point)
			norms[surface].append(normal)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, surface: int) -> void:
		tri(a, b, c, surface)
		tri(a, c, d, surface)

	## Bridge two rings of the same length with a band of quads.
	func bridge(from: PackedVector3Array, to: PackedVector3Array, surface: int) -> void:
		var n := mini(from.size(), to.size())
		for i in n:
			var j := (i + 1) % n
			quad(from[i], from[j], to[j], to[i], surface)

	## Close a ring with a fan. [param flip] reverses the winding, for the end of
	## a tube whose faces point the other way.
	func cap(ring: PackedVector3Array, surface: int, flip: bool) -> void:
		var centre := Vector3.ZERO
		for point in ring:
			centre += point
		centre /= maxf(1.0, float(ring.size()))
		for i in ring.size():
			var j := (i + 1) % ring.size()
			if flip:
				tri(centre, ring[j], ring[i], surface)
			else:
				tri(centre, ring[i], ring[j], surface)

	## A run of rings, bridged in order and optionally closed at each end.
	func tube(rings: Array, surface: int, cap_first: bool = true,
			cap_last: bool = true) -> void:
		if rings.size() < 2:
			return
		if cap_first:
			cap(rings[0] as PackedVector3Array, surface, true)
		for i in rings.size() - 1:
			bridge(rings[i] as PackedVector3Array, rings[i + 1] as PackedVector3Array, surface)
		if cap_last:
			cap(rings[rings.size() - 1] as PackedVector3Array, surface, false)

	## An axis-aligned box, as six quads.
	func box(centre: Vector3, half: Vector3, surface: int) -> void:
		var x := Vector3(half.x, 0.0, 0.0)
		var y := Vector3(0.0, half.y, 0.0)
		var z := Vector3(0.0, 0.0, half.z)
		# Each face wound so its normal points outward.
		quad(centre - x - y - z, centre + x - y - z, centre + x + y - z, centre - x + y - z, surface)
		quad(centre + x - y + z, centre - x - y + z, centre - x + y + z, centre + x + y + z, surface)
		quad(centre - x - y + z, centre - x - y - z, centre - x + y - z, centre - x + y + z, surface)
		quad(centre + x - y - z, centre + x - y + z, centre + x + y + z, centre + x + y - z, surface)
		quad(centre - x + y - z, centre + x + y - z, centre + x + y + z, centre - x + y + z, surface)
		quad(centre - x - y + z, centre + x - y + z, centre + x - y - z, centre - x - y - z, surface)

	## Every point in the forge, for the fit measurement.
	func points() -> PackedVector3Array:
		var out := PackedVector3Array()
		for surface in verts:
			out.append_array(surface)
		return out

	func triangles() -> int:
		@warning_ignore("integer_division")
		var total := (verts[PAINT].size() + verts[FIXED].size()) / 3
		return total

	## The mesh: geometry and surface names, and deliberately nothing else.
	##
	## [b]No materials are baked in, and that is what makes the file
	## reproducible.[/b] See this file's header: Godot mints a random
	## [code]scene_unique_id[/code] for every resource inside a saved file, and
	## that id cannot be pinned from script - assigning it is rejected outright
	## on an [ArrayMesh] and silently swallowed on a material, which 4.7.2
	## remaps as a Godot 3.x [code]SpatialMaterial[/code] parameter. So the only
	## way to a byte-identical save is to give the file nothing to mint an id
	## for: one resource, no sub-resources.
	##
	## The colours therefore live in [FigureSpec] and are applied by the
	## assembly, which is the better place for them anyway - a flat colour in
	## code is readable, reviewable and diffable, and a flat colour inside a
	## committed binary is none of those things.
	func build(part: String) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for surface in [PAINT, FIXED]:
			if verts[surface].is_empty():
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts[surface]
			arrays[Mesh.ARRAY_NORMAL] = norms[surface]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			# Named so the split is legible in the file itself and assertable by
			# tools/forge_check.sh: surface "paint" takes a camo, "fixed" never
			# does. See FigureSpec.PAINTED_SURFACE.
			mesh.surface_set_name(mesh.get_surface_count() - 1,
				"paint" if surface == PAINT else "fixed")
		return mesh


## A ring of [param sides] points about [param centre], in the plane spanned by
## [param u] and [param v], with a radius on each.
##
## General in the axes rather than per-plane, because these rings are needed
## along z for a barrel, along y for a leg and along an arbitrary direction for a
## neck and an arm - and a neck built from a special case is a neck that does not
## follow its own capsule.
static func ring(centre: Vector3, u: Vector3, v: Vector3, ru: float, rv: float,
		sides: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in sides:
		# Half a step of phase, so a six-sided tube presents a flat to the
		# viewer rather than an edge - a horse seen from the side should show a
		# face, not a crease down the middle of it.
		var t := TAU * (float(i) + 0.5) / float(sides)
		out.append(centre + u * (ru * cos(t)) + v * (rv * sin(t)))
	return out


## Rings along a straight axis from [param from] to [param to].
##
## [param profile] is a list of [code][t, ru, rv][/code], t running 0 at
## [param from] to 1 at [param to], and may run outside that range to extend past
## either end.
static func along(from: Vector3, to: Vector3, profile: Array, sides: int) -> Array:
	var axis := to - from
	var length := axis.length()
	if length < 1e-9:
		return []
	var dir := axis / length
	# Two directions across the axis. The "up" one is chosen in the plane of the
	# axis and the world's up, so a sloping neck's profile is deep where a horse's
	# neck is deep rather than deep in whichever direction a cross product
	# happened to point.
	var across := Vector3.RIGHT
	if absf(dir.dot(Vector3.RIGHT)) > 0.95:
		across = Vector3.FORWARD
	across = (across - dir * dir.dot(across)).normalized()
	var up := dir.cross(across).normalized()
	var rings := []
	for step: Array in profile:
		rings.append(ring(from + dir * (length * (step[0] as float)), across, up,
			step[1] as float, step[2] as float, sides))
	return rings


## Rings along a bent path, from [code][centre, ru, rv][/code] nodes.
##
## [b]Because a horse is not made of straight tubes, and the first one was.[/b]
## [method along] runs a profile down a straight axis, which is right for a leg,
## a barrel and an arm. Built that way, the neck came off the front of the chest
## as a uniform diagonal pole and the animal read as a cow - every measurement
## green, the picture wrong, which is the exact failure docs/DESIGN.md warns is
## likely for this one model. A neck needs to leave the withers rising, arch, and
## then reach forward and down.
##
## Each ring is square to the average of the directions in and out of its node,
## so a bend is mitred rather than pinched.
static func path_rings(nodes: Array, sides: int) -> Array:
	var rings := []
	for i in nodes.size():
		var node: Array = nodes[i]
		var centre := node[0] as Vector3
		var ahead := centre
		var behind := centre
		if i + 1 < nodes.size():
			ahead = (nodes[i + 1] as Array)[0] as Vector3
		if i > 0:
			behind = (nodes[i - 1] as Array)[0] as Vector3
		var dir := (ahead - behind)
		if dir.length_squared() < 1e-9:
			continue
		dir = dir.normalized()
		var across := Vector3.RIGHT
		if absf(dir.dot(Vector3.RIGHT)) > 0.95:
			across = Vector3.FORWARD
		across = (across - dir * dir.dot(across)).normalized()
		var up := dir.cross(across).normalized()
		rings.append(ring(centre, across, up, node[1] as float, node[2] as float, sides))
	return rings


## How far [param point] lies outside a capsule, in metres. Negative inside.
## The same arithmetic [code]tools/pageant_report.gd[/code] measures with.
static func outside(point: Vector3, a: Vector3, b: Vector3, radius: float) -> float:
	var along_ab := b - a
	var t := 0.0
	if along_ab.length_squared() > 1e-9:
		t = clampf((point - a).dot(along_ab) / along_ab.length_squared(), 0.0, 1.0)
	return (point - (a + along_ab * t)).length() - radius


## The volumes the horse's own geometry is answerable to.
static func horse_volumes() -> Array:
	return [
		[Hitboxes.HORSE_BODY_A, Hitboxes.HORSE_BODY_B, Hitboxes.HORSE_BODY_RADIUS],
		[Hitboxes.HORSE_NECK_A, Hitboxes.HORSE_NECK_B, Hitboxes.HORSE_NECK_RADIUS],
	]


## The volumes a seated rider's geometry is answerable to, in seat-local metres.
##
## [param seat_offset] is where this seat sits on the mount, and the horse's
## capsule is pushed back by it: the animal does not move when a rider does, so
## in the second's frame the barrel is 0.50 m higher and 0.70 m further back.
## This is the subtlety that makes the crouched second a different figure rather
## than the same one lower down - see [constant FigureSpec.CROUCH_KNEE].
static func rider_volumes(seat_offset: Vector3) -> Array:
	var horse := -seat_offset
	return [
		[Hitboxes.HEAD_CENTRE, Hitboxes.HEAD_CENTRE, Hitboxes.HEAD_RADIUS],
		[Hitboxes.TORSO_A, Hitboxes.TORSO_B, Hitboxes.TORSO_RADIUS],
		[Hitboxes.ARMS[0][0], Hitboxes.ARMS[0][1], Hitboxes.ARM_RADIUS],
		[Hitboxes.ARMS[1][0], Hitboxes.ARMS[1][1], Hitboxes.ARM_RADIUS],
		[Hitboxes.HORSE_BODY_A + horse, Hitboxes.HORSE_BODY_B + horse,
			Hitboxes.HORSE_BODY_RADIUS],
		[Hitboxes.HORSE_NECK_A + horse, Hitboxes.HORSE_NECK_B + horse,
			Hitboxes.HORSE_NECK_RADIUS],
	]


var _problems := 0
var _tris := 0
var _out := OUT_DEFAULT


func _init() -> void:
	var env := OS.get_environment("GEN_ART_OUT")
	if env != "":
		_out = env
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_out)):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	print("")
	print("GEN out=%s" % _out)

	_horse()
	_rider()

	# Mesh data, not what a mount costs to draw: a leg mesh is counted once here
	# and stands at four hips. The drawn total is tools/pageant_report.gd's
	# mount_tris, which walks the assembled figure's instances.
	print("GEN tris_meshes=%d" % _tris)
	print("GEN problems=%d" % _problems)
	print("GEN done")
	quit(1 if _problems > 0 else 0)


# --- The horse ---------------------------------------------------------------
#
# Authored in mount-local metres, forward -Z, which is the space Hitboxes is
# written in and the space camo.gdshader samples in. Nothing here is scaled by
# anything.

## The barrel and the tail, as one rigid mesh.
##
## [b]One part because nothing in it bends, and that is a draw call saved twice
## over.[/b] A splitscreen pair draws every mount in the arena twice, so a part
## that moves has to earn its instance. The barrel does not bend; the tail could
## swing, and does not, because a swinging tail is a cosmetic nicety and a
## separate draw call per horse per viewport is not.
func _horse() -> void:
	var body := Forge.new()
	# The barrel: an eight-sided section, deeper than it is wide, the way a horse
	# is. Every ring sits inside the body capsule with room to spare - the
	# capsule is a 0.55 m radius about y = 1.05 and the deepest section here
	# reaches 0.34, so the shape is free to be a horse rather than a pill.
	#
	# [b]A chest, a waist and a croup, rather than one extrusion.[/b] The first
	# build ran a near-constant section from end to end and capped it, which drew
	# a log: flat-sided, flat-ended, with a stick of a tail off the back. A horse
	# is deepest at the girth just behind the shoulder, tucks up at the flank,
	# and falls away round at the croup - so the profile does that, and the rear
	# rings step in and down instead of stopping at a face.
	var barrel := []
	for step: Array in [
			[-1.22, 1.10, 0.15, 0.21], [-1.05, 1.08, 0.205, 0.29],
			[-0.78, 1.05, 0.245, 0.355], [-0.40, 1.04, 0.245, 0.355],
			[0.05, 1.05, 0.225, 0.325], [0.48, 1.08, 0.235, 0.335],
			[0.86, 1.11, 0.225, 0.315], [1.12, 1.15, 0.175, 0.235],
			[1.28, 1.17, 0.095, 0.115]]:
		barrel.append(ring(Vector3(0.0, step[1] as float, step[0] as float),
			Vector3.RIGHT, Vector3.UP, step[2] as float, step[3] as float, SIDES_BARREL))
	body.tube(barrel, PAINT)

	# The tail, hanging close behind the rump. [b]It has to hang close.[/b]
	# Everything above y = 0.50 is measured, and the body capsule's rear cap
	# falls away fast: a tail carried out to z = 1.42 at y = 0.80 stands 11.8 cm
	# outside it, over the 10 cm the fit report fails at. Dropping it almost
	# straight down keeps the worst point near 6 cm, and is what a tail does.
	# A dock at the croup and then the hair, rather than one thin stick: the
	# first build started at 0.07 and read as a length of cable.
	var tail := []
	# The lower nodes come back in as they fall: the body capsule's rear cap
	# drops away faster than a tail hangs, so carrying the hair out at a constant
	# z puts it 14 cm outside by the time it is level with the stifle.
	for step: Array in [[1.20, 1.21, 0.085], [1.02, 1.24, 0.105], [0.80, 1.22, 0.09],
			[0.58, 1.16, 0.065], [0.34, 1.10, 0.04], [0.20, 1.06, 0.018]]:
		tail.append(ring(Vector3(0.0, step[0] as float, step[1] as float),
			Vector3.RIGHT, Vector3.FORWARD, step[2] as float, step[2] as float, SIDES))
	body.tube(tail, FIXED)
	_save(body, FigureSpec.HORSE_BODY, horse_volumes())

	# The neck and the head, hinged at the withers so the gait can nod it.
	#
	# Authored along Hitboxes.HORSE_NECK's own axis rather than at an angle
	# chosen by eye: M11's horse stood with its head up at 2.14 m while the neck
	# capsule ran down and forward to 1.125 m, which left a drawn head 26 cm
	# clear of anything solid at exactly the height a rifle is levelled through.
	# A round would have passed through the skull and into the chest behind it.
	# Built down the capsule, that cannot happen.
	# [b]Arched, and the arch is the whole difference between a horse and a
	# cow.[/b] The capsule's own axis is a straight line running down and forward
	# at 40 degrees, and a tube extruded along it draws a diagonal pole coming
	# out of the front of the chest. What a horse has is a crest: the neck leaves
	# the withers thick and rising, arches over, and only then reaches forward and
	# down to the poll.
	#
	# The arch is small - about 8 cm off the axis at mid-length - because that is
	# all there is room for. [constant Hitboxes.HORSE_NECK_B] is the top of the
	# capsule, so anything carried above and forward of it leaves the volume
	# fast: a crest at y = 2.00, z = -0.95 measures 11 cm outside and fails. 8 cm
	# of bulge inside a 26 cm capsule is free, and it is enough, because what the
	# eye reads is the curvature and not the amplitude.
	var neck := Forge.new()
	var b := Hitboxes.HORSE_NECK_B
	var a := Hitboxes.HORSE_NECK_A
	neck.tube(path_rings([
		# The withers: wide and low, sunk into the barrel's topline so the neck
		# grows out of the back rather than being stuck on the chest.
		#
		# [b]Low because there is nothing above it to be inside.[/b] A withers at
		# y = 1.78 reaches 16 cm outside everything: the barrel's capsule tops out
		# at 1.60 and the neck capsule's own top end is at z = -0.835, so the
		# space over the shoulder at z = -0.62 is covered by neither. Sunk to
		# 1.52 the ring sits inside the barrel where it meets it and inside the
		# neck capsule where it leaves, which is the only seam available.
		[Vector3(0.0, 1.52, -0.68), 0.215, 0.245],
		[Vector3(0.0, 1.80, -0.86), 0.195, 0.228],
		[Vector3(0.0, 1.80, -1.05), 0.175, 0.200],
		[Vector3(0.0, 1.66, -1.21), 0.155, 0.176],
		[Vector3(0.0, 1.46, -1.33), 0.135, 0.155],
		[Vector3(0.0, 1.26, -1.42), 0.115, 0.130],
	], SIDES), PAINT)
	# The head: a cheek at the poll narrowing to a muzzle, with a jaw under it.
	# A plain taper read as a beak, so the jowl is its own short section.
	var poll := FigureSpec.HORSE_HEAD_PIVOT
	var muzzle := Vector3(0.0, 1.05, -1.71)
	neck.tube(path_rings([
		[Vector3(0.0, 1.27, -1.40), 0.105, 0.125],
		[Vector3(0.0, 1.20, -1.49), 0.098, 0.118],
		[Vector3(0.0, 1.12, -1.58), 0.078, 0.092],
		[muzzle, 0.062, 0.070],
	], SIDES), PAINT)
	# The jowl, filling the angle under the cheek where a plain cone leaves a
	# hollow.
	neck.tube(path_rings([
		[Vector3(0.0, 1.21, -1.36), 0.090, 0.075],
		[Vector3(0.0, 1.15, -1.45), 0.080, 0.062],
		[Vector3(0.0, 1.10, -1.53), 0.058, 0.040],
	], SIDES), PAINT)
	# The mane, a crest of flat plates up the neck's top line, and the ears. Both
	# on the fixed surface: a camo over a mane would paint the one edge that
	# tells a galloping horse from a sawhorse at range.
	#
	# [b]Raised along the neck's own perpendicular, not along world up.[/b] The
	# neck runs down and forward at 40 degrees, so "up" from the crest is not
	# +Y - and a mane pushed 0.215 m straight up off the withers lands 10.8 cm
	# outside the neck capsule, which fails the fit. Along the perpendicular the
	# same crest sits inside the volume for its whole length, and tapering the
	# offset keeps it 1-2 cm proud of the hide the whole way, which is what makes
	# it visible at all.
	#
	# It follows the arch rather than the capsule's axis: a mane laid along the
	# straight line would lift off the crest at the withers and sink into the
	# hide at the poll, which is what the first arched neck drew.
	var crest := [
		[Vector3(0.0, 1.52, -0.68), 0.245], [Vector3(0.0, 1.80, -0.86), 0.228],
		[Vector3(0.0, 1.80, -1.05), 0.200], [Vector3(0.0, 1.66, -1.21), 0.176],
		[Vector3(0.0, 1.46, -1.33), 0.155], [Vector3(0.0, 1.26, -1.42), 0.130],
	]
	for i in crest.size() - 1:
		var n0: Array = crest[i]
		var n1: Array = crest[i + 1]
		var c0 := n0[0] as Vector3
		var c1 := n1[0] as Vector3
		# Square to the run of the neck at this point, so the plate stands off
		# the top of the arch instead of leaning with it.
		var run := (c1 - c0).normalized()
		var up := Vector3(0.0, -run.z, run.y).normalized()
		if up.y < 0.0:
			up = -up
		var r0 := n0[1] as float
		var r1 := n1[1] as float
		# [b]Tapered, because the budget runs out before the poll does.[/b] The
		# neck capsule is a cylinder about a straight axis and the arch rides
		# above it, so by mid-neck the hide is already using most of the 10 cm.
		# A mane of constant depth put the forward plates 10.4 cm out. Thickest
		# at the crest and thinning to the ears is both what fits and what a
		# mane does.
		var span := maxf(1.0, float(crest.size() - 1))
		var lift0 := lerpf(0.030, 0.005, float(i) / span)
		var lift1 := lerpf(0.030, 0.005, float(i + 1) / span)
		neck.quad(c0 + up * r0, c1 + up * r1,
			c1 + up * (r1 + lift1), c0 + up * (r0 + lift0), FIXED)
	for side in [-1.0, 1.0]:
		var base := Vector3(0.05 * side, 1.26, -1.40)
		neck.tri(base, base + Vector3(0.03 * side, 0.0, -0.05),
			base + Vector3(0.005 * side, 0.11, 0.03), FIXED)
		neck.tri(base + Vector3(0.03 * side, 0.0, -0.05), base,
			base + Vector3(0.005 * side, 0.11, 0.03), FIXED)
		# An eye, as a dark quad flat against the cheek.
		var eye := Vector3(0.093 * side, 1.19, -1.49)
		neck.quad(eye + Vector3(0.0, 0.028, 0.03), eye + Vector3(0.0, 0.028, -0.03),
			eye + Vector3(0.0, -0.028, -0.03), eye + Vector3(0.0, -0.028, 0.03), FIXED)
	_save(neck, FigureSpec.HORSE_NECK, horse_volumes())

	# The legs, authored at their own hinge rather than in the animal's space.
	#
	# [b]The one place the camo is deliberately allowed to restart.[/b] Every
	# other part is authored in mount-local metres so that object-space triplanar
	# gives one continuous pattern across the whole animal. A leg cannot be: one
	# mesh stands at four hips, so its vertices have to be hinge-local, and the
	# pattern therefore begins again on each leg. At 0.8 tiles per metre a
	# 0.17 m leg spans a fifth of a tile - it is a flat band either way, and four
	# identical flat bands is not a thing anyone can see. Four distinct leg
	# meshes would buy continuity nobody could notice for four times the mesh
	# data.
	#
	# [b]Mass at the top, and it is not decoration.[/b] The first pair ran 0.105
	# to 0.065 over their whole length, which drew four table legs under a box.
	# A horse carries almost all of its leg muscle in the first third - the
	# forearm and the gaskin - and is bone from the knee down, so the taper is
	# steep and early rather than even. That one change does more for reading it
	# as an animal than anything else below the barrel.
	var thigh := Forge.new()
	thigh.tube(along(Vector3.ZERO, Vector3(0.0, FigureSpec.HORSE_KNEE_Y - FigureSpec.HORSE_HIP_Y, 0.0), [
		[0.0, 0.135, 0.155], [0.30, 0.115, 0.135], [0.68, 0.082, 0.092],
		[1.0, 0.058, 0.062]], SIDES), PAINT)
	_save(thigh, FigureSpec.HORSE_THIGH, [])

	var shin := Forge.new()
	var hoof_y := FigureSpec.HORSE_HOOF_Y - FigureSpec.HORSE_KNEE_Y
	shin.tube(along(Vector3.ZERO, Vector3(0.0, hoof_y + 0.06, 0.0), [
		[0.0, 0.058, 0.062], [0.30, 0.044, 0.050], [0.78, 0.036, 0.042],
		[1.0, 0.048, 0.048]], SIDES), PAINT)
	shin.box(Vector3(0.0, hoof_y + 0.03, 0.0), Vector3(0.058, 0.032, 0.062), FIXED)
	_save(shin, FigureSpec.HORSE_SHIN, [])


# --- The rider ---------------------------------------------------------------

func _rider() -> void:
	for crouched in [false, true]:
		var seat := Hitboxes.SEAT_OFFSETS[1] as Vector3 if crouched else Vector3.ZERO
		_save(_rider_body(crouched), _rider_part(crouched),
			rider_volumes(seat))
	# The helm is one mesh for both seats, because it belongs on
	# Hitboxes.HEAD_CENTRE in either frame - which is the whole reason the crouch
	# stops at the shoulders. See FigureSpec.CROUCH_PITCH.
	_save(_helm(), FigureSpec.RIDER_HELM, rider_volumes(Vector3.ZERO))


static func _rider_part(crouched: bool) -> StringName:
	return FigureSpec.RIDER_TORSO_CROUCHED if crouched else FigureSpec.RIDER_TORSO


## The cuirass, the arms and the legs, as one rigid mesh.
##
## [b]Nothing on a seated rider moves except its head, so nothing else is its own
## part.[/b] M11's note still holds: the head is a sphere in the hit volumes, so
## turning it changes nothing a bullet can tell, while the torso and the arms are
## not spheres and swinging them would walk the drawn arms off the capsules they
## are built along. So the figure is one mesh and the helm is another.
func _rider_body(crouched: bool) -> Forge:
	var art := Forge.new()
	var hip := FigureSpec.RIDER_HIP
	# The crouch is a pitch about the hip, applied to the cuirass alone.
	var lean := Basis.IDENTITY
	if crouched:
		lean = Basis(Vector3.RIGHT, -FigureSpec.CROUCH_PITCH)
	var pitch := func(point: Vector3) -> Vector3:
		return hip + lean * (point - hip)

	# The cuirass, from the waist to the gorget.
	var shell := []
	for step: Array in [
			[1.60, 0.17, 0.145], [1.70, 0.165, 0.13], [1.90, 0.19, 0.15],
			[2.15, 0.215, 0.165], [2.33, 0.225, 0.17], [2.46, 0.225, 0.145],
			[2.52, 0.16, 0.11]]:
		var centre := Vector3(0.0, step[0] as float, 0.1)
		shell.append(ring(pitch.call(centre) as Vector3, Vector3.RIGHT, Vector3.BACK,
			step[1] as float, step[2] as float, SIDES))
	art.tube(shell, PAINT)
	# The neck, bridging the gorget to wherever the helm ended up. On a crouched
	# second this is the piece that does the work: the shoulders have come down
	# and forward and the head has not moved, so the neck is drawn extended.
	var gorget: Vector3 = pitch.call(Vector3(0.0, 2.52, 0.1))
	art.tube(along(gorget, Vector3(0.0, 2.70, 0.1),
		[[0.0, 0.085, 0.085], [1.0, 0.075, 0.075]], SIDES), PAINT, false, false)

	# The arms, built along Hitboxes.ARMS - which is what puts the drawn arm
	# inside its own hit volume by construction rather than by eye.
	for index in 2:
		var arm: Array = Hitboxes.ARMS[index]
		var shoulder := arm[0] as Vector3
		var hand := arm[1] as Vector3
		var sign_x := signf(shoulder.x)
		# A pauldron over the joint, inside the torso capsule.
		art.tube(along(pitch.call(Vector3(0.20 * sign_x, 2.42, 0.06)) as Vector3, shoulder,
			[[0.0, 0.10, 0.10], [1.0, 0.09, 0.09]], SIDES), PAINT, true, false)
		art.tube(along(shoulder, hand,
			[[0.0, 0.085, 0.085], [1.0, 0.07, 0.07]], SIDES), PAINT, false, true)
		# The hand, on the end of the capsule, where the rifle is held.
		art.box(hand, Vector3(0.055, 0.055, 0.06), FIXED)

	# The legs. The targets are the ones the fit report settled, and for the
	# second they are not the primary's - see FigureSpec.CROUCH_KNEE.
	var knee := FigureSpec.CROUCH_KNEE if crouched else Vector3(0.36, 1.40, -0.28)
	var boot := FigureSpec.CROUCH_BOOT if crouched else Vector3(0.40, 1.02, -0.18)
	for sign_x in [1.0, -1.0]:
		var at_hip := Vector3(FigureSpec.RIDER_HIP_X * sign_x, 1.74, 0.05)
		var at_knee := Vector3(knee.x * sign_x, knee.y, knee.z)
		var at_boot := Vector3(boot.x * sign_x, boot.y, boot.z)
		art.tube(along(at_hip, at_knee, [[0.0, 0.095, 0.095], [1.0, 0.08, 0.08]], SIDES),
			PAINT)
		art.tube(along(at_knee, at_boot, [[0.0, 0.08, 0.08], [1.0, 0.065, 0.065]], SIDES),
			PAINT)
		art.box(at_boot + Vector3(0.0, -0.02, -0.04), Vector3(0.062, 0.045, 0.105), FIXED)
	return art


## The helm, around [constant Hitboxes.HEAD_CENTRE], with the visor on it.
##
## [b]The visor is the meta layer's one place on the figure, and it is drawn
## quietly.[/b] docs/DESIGN.md plays the pageant straight and the kit not: the
## visor is a block of pixelated shades. At 500 m, where a rider is about 20 px
## tall, a stepped dark band is a visor and nothing else - the joke only resolves
## in a killcam, which is where the rest of the MLG layer already lives. Shades
## legible at range would make the figure the punchline and would compete with
## lane colour for the silhouette the whole art direction exists to protect.
func _helm() -> Forge:
	var art := Forge.new()
	var head := Hitboxes.HEAD_CENTRE
	var shell := []
	for step: Array in [
			[-0.17, 0.125, 0.13], [-0.08, 0.175, 0.185], [0.02, 0.185, 0.195],
			[0.12, 0.155, 0.16], [0.19, 0.075, 0.08]]:
		shell.append(ring(head + Vector3(0.0, step[0] as float, 0.0),
			Vector3.RIGHT, Vector3.BACK, step[1] as float, step[2] as float, SIDES))
	art.tube(shell, PAINT)
	# The shades: six stepped blocks across the brow, a millimetre proud of the
	# face so they cannot z-fight with it. Flat quads rather than boxes - at this
	# size the sides would never be seen and would cost four triangles each.
	var face_z := head.z - 0.196
	for i in 6:
		var x0 := -0.10 + 0.0333 * float(i)
		var x1 := x0 + 0.0313
		# Stepped heights, so the band reads as pixels rather than as a slot.
		var tall := 0.030 if i % 2 == 0 else 0.020
		var y0 := head.y - 0.012
		var y1 := y0 + tall
		art.quad(
			Vector3(x0, y0, face_z), Vector3(x1, y0, face_z),
			Vector3(x1, y1, face_z), Vector3(x0, y1, face_z), FIXED)
	return art


# --- Saving and measuring ----------------------------------------------------

## Write [param forge] out as [param part], and measure it on the way.
##
## [param volumes] is what this part has to sit inside; an empty list is a part
## authored in its own hinge's space, which cannot be measured here and is
## measured on the assembled figure by [code]tools/pageant_report.gd[/code]
## instead.
func _save(forge: Forge, part: StringName, volumes: Array) -> void:
	var tris := forge.triangles()
	_tris += tris
	var worst := 0.0
	var where := Vector3.ZERO
	if not volumes.is_empty():
		for point in forge.points():
			if point.y < Hitboxes.HORSE_BODY_A.y - Hitboxes.HORSE_BODY_RADIUS:
				# Below the line the hit model stops at: the legs, which stop
				# nothing and are reported apart. See tools/pageant_report.gd.
				continue
			var best := INF
			for volume: Array in volumes:
				best = minf(best, outside(point, volume[0] as Vector3,
					volume[1] as Vector3, volume[2] as float))
			if best > worst:
				worst = best
				where = point
	print("GEN part=%-14s tris=%4d outside_cm=%5.1f at=(%.2f,%.2f,%.2f)" % [
		part, tris, worst * 100.0, where.x, where.y, where.z])
	if worst > 0.10:
		print("GEN FAIL %s stands %.1f cm outside anything solid" % [part, worst * 100.0])
		_problems += 1

	var mesh := forge.build(String(part))
	var path := "%s/%s.tres" % [_out, part]
	var err := ResourceSaver.save(mesh, path)
	if err != OK:
		print("GEN FAIL could not write %s (%d)" % [path, err])
		_problems += 1
