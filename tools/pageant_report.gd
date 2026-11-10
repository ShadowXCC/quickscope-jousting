extends Node
## Measures the drawn art against the volumes a shot is resolved against (M11).
##
## [b]This is the instrument M11's art pass is answerable to.[/b]
## [Hitboxes] says the model and its constants move together "or the game lies",
## and an art pass is exactly where that goes wrong: a model is scaled by eye, it
## looks right, and from then on there is a horse's head you can see and shoot
## through. So every vertex of every drawn mesh is skinned on the CPU into the
## pose the game puts it in, and measured against the capsules and spheres the
## rewind already believes in. What comes out is a number in centimetres, not an
## opinion.
##
## It runs headless - [member ArtLibrary.allow_headless] is set here and nowhere
## else - because measuring a mesh needs no window. The pictures are
## tools/screenshot.sh's job.
##
##   tools/godot.sh --headless tools/pageant_report.tscn
##
## Prints ART lines, in the same shape as [FrameProfiler]'s PERF lines, so
## tools/pageant_check.sh can read them.

const MOUNT_SCENE := preload("res://scenes/rider/mount.tscn")
const LAYOUT: ArenaLayout = preload("res://resources/tuning/arena_layout.tres")

## A capsule or a sphere a shot can stop on, in the space the art is measured in.
class Volume extends RefCounted:
	var name := ""
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var radius := 0.0

	static func of(p_name: String, p_a: Vector3, p_b: Vector3, p_radius: float) -> Volume:
		var volume := Volume.new()
		volume.name = p_name
		volume.a = p_a
		volume.b = p_b
		volume.radius = p_radius
		return volume

	## How far [param point] lies outside this volume, in metres. Negative
	## inside.
	func outside(point: Vector3) -> float:
		var along := b - a
		var t := 0.0
		if along.length_squared() > 0.000001:
			t = clampf((point - a).dot(along) / along.length_squared(), 0.0, 1.0)
		return (point - (a + along * t)).length() - radius


var _problems := 0


func _ready() -> void:
	ArtLibrary.allow_headless = true
	RiderArt.debug = OS.get_environment("ART_DEBUG") != ""
	var mount := MOUNT_SCENE.instantiate() as Mount
	mount.configure(RailsPath.LANE_A, RailsPath.with_layout(LAYOUT),
		RiderTuning.new(), RifleTuning.new())
	add_child(mount)
	# Both chairs occupied, so both riders draw: an empty seat draws nothing at
	# all, which is the one case this tool must not measure.
	for seat: int in Hitboxes.SEATS:
		(mount.seat_at(seat) as Rider).peer_id = 1
	mount.place_for_pass(LAYOUT.separation_for_pass(0))
	# One frame, so every _ready has run and the bones are posed.
	await get_tree().process_frame
	await get_tree().process_frame

	print("")
	print("ART scale_horse=%.4f scale_knight=%.4f" % [
		ArtLibrary.HORSE_SCALE, ArtLibrary.KNIGHT_SCALE])
	_report_horse(mount)
	_report_rider(mount.seat_at(Hitboxes.SEAT_PRIMARY) as Rider)
	_report_counts(mount)
	print("ART problems=%d" % _problems)
	print("ART done")
	get_tree().quit(1 if _problems > 0 else 0)


## The horse, against its own two capsules.
##
## [b]The legs are the known exception and are reported apart.[/b]
## docs/DESIGN.md's hit model has one capsule for the body and one for the neck,
## both starting 0.5 m off the ground; the drawn animal has four legs under
## that, and they stop nothing. They are drawn anyway, because a horse without
## legs is not a horse, and a round that passes through a leg carries on into the
## ground behind it and resolves as the world either way. What would be a real
## lie is anything above that line - a head, a rump or a back standing outside
## the volumes at the height people aim.
func _report_horse(mount: Mount) -> void:
	var art := mount.get_node_or_null("Visual/HorseArt") as MountArt
	if art == null:
		print("ART FAIL no horse was drawn")
		_problems += 1
		return
	# [b]Everything a round could stop on, not just the horse's own two
	# capsules.[/b] A bullet is stopped by whatever it meets first, and what it
	# meets over the saddle is a seated rider's torso - so measuring the drawn
	# animal against the horse alone would report the saddle as a hole when it is
	# covered by the person sitting in it. The riders' volumes are included for
	# the seats that are occupied, which is what the simulation resolves against
	# too.
	var volumes: Array[Volume] = [
		Volume.of("body", Hitboxes.HORSE_BODY_A, Hitboxes.HORSE_BODY_B,
			Hitboxes.HORSE_BODY_RADIUS),
		Volume.of("neck", Hitboxes.HORSE_NECK_A, Hitboxes.HORSE_NECK_B,
			Hitboxes.HORSE_NECK_RADIUS),
	]
	for seat: int in Hitboxes.SEATS:
		var rider := mount.seat_at(seat) as Rider
		if rider == null or not rider.is_occupied():
			continue
		var at: Vector3 = Hitboxes.SEAT_OFFSETS[seat]
		volumes.append(Volume.of("seat%d" % seat, Hitboxes.TORSO_A + at,
			Hitboxes.TORSO_B + at, Hitboxes.TORSO_RADIUS))
		volumes.append(Volume.of("head%d" % seat, Hitboxes.HEAD_CENTRE + at,
			Hitboxes.HEAD_CENTRE + at, Hitboxes.HEAD_RADIUS))
	var floor_y: float = Hitboxes.HORSE_BODY_A.y - Hitboxes.HORSE_BODY_RADIUS
	var points := _points_of(art, mount)
	var measured := _measure(points, volumes, floor_y)
	print("ART horse_verts=%d horse_lo=(%.2f,%.2f,%.2f) horse_hi=(%.2f,%.2f,%.2f)" % [
		points.size(), measured.lo.x, measured.lo.y, measured.lo.z,
		measured.hi.x, measured.hi.y, measured.hi.z])
	print("ART horse_above_%.2fm_outside_cm=%.1f horse_above_outside_pct=%.1f at=(%.2f,%.2f,%.2f)" % [
		floor_y, measured.worst * 100.0, measured.share * 100.0,
		measured.at.x, measured.at.y, measured.at.z])
	print("ART horse_legs_outside_cm=%.1f" % (measured.below_worst * 100.0))
	# 10 cm of tolerance: an ear, a tail hair or a hoof edge standing a little
	# proud of a capsule is not a shot passing through a horse. Anything larger
	# is, and is a failure rather than a note.
	if measured.worst > 0.10:
		print("ART FAIL the drawn horse stands %.1f cm outside its hit volumes" % (
			measured.worst * 100.0))
		_problems += 1


## The rider, against the head, the torso, the arms, and - for its legs - the
## horse's body capsule, which is what covers them.
func _report_rider(rider: Rider) -> void:
	var art := rider.get_node_or_null("Visual/KnightArt") as RiderArt
	if art == null:
		print("ART FAIL no rider was drawn")
		_problems += 1
		return
	var volumes: Array[Volume] = [
		Volume.of("head", Hitboxes.HEAD_CENTRE, Hitboxes.HEAD_CENTRE, Hitboxes.HEAD_RADIUS),
		Volume.of("torso", Hitboxes.TORSO_A, Hitboxes.TORSO_B, Hitboxes.TORSO_RADIUS),
		Volume.of("arm+", Hitboxes.ARMS[0][0], Hitboxes.ARMS[0][1], Hitboxes.ARM_RADIUS),
		Volume.of("arm-", Hitboxes.ARMS[1][0], Hitboxes.ARMS[1][1], Hitboxes.ARM_RADIUS),
		Volume.of("horse", Hitboxes.HORSE_BODY_A, Hitboxes.HORSE_BODY_B,
			Hitboxes.HORSE_BODY_RADIUS),
	]
	var points := _points_of(art, rider)
	var measured := _measure(points, volumes, -INF)
	print("ART rider_verts=%d rider_lo=(%.2f,%.2f,%.2f) rider_hi=(%.2f,%.2f,%.2f)" % [
		points.size(), measured.lo.x, measured.lo.y, measured.lo.z,
		measured.hi.x, measured.hi.y, measured.hi.z])
	print("ART rider_outside_cm=%.1f rider_outside_pct=%.1f at=(%.2f,%.2f,%.2f)" % [
		measured.worst * 100.0, measured.share * 100.0,
		measured.at.x, measured.at.y, measured.at.z])
	# The same 10 cm the horse is held to. What stands proudest is the crown of
	# the helmet, which is a stylised model's large head over a 0.17 m sphere;
	# the share is high because most of a knight's vertices are in its legs,
	# which live in the gap between the torso capsule and the horse's.
	if measured.worst > 0.10:
		print("ART FAIL the drawn rider stands %.1f cm outside anything solid" % (
			measured.worst * 100.0))
		_problems += 1

	# The skull, which is the volume the game turns on.
	var skull := _skull_of(art, rider)
	var drift := skull.distance_to(Hitboxes.HEAD_CENTRE)
	print("ART skull=(%.3f,%.3f,%.3f) head_centre=(%.3f,%.3f,%.3f) skull_drift_cm=%.1f" % [
		skull.x, skull.y, skull.z, Hitboxes.HEAD_CENTRE.x, Hitboxes.HEAD_CENTRE.y,
		Hitboxes.HEAD_CENTRE.z, drift * 100.0])
	if drift > 0.08:
		print("ART FAIL the drawn skull is %.1f cm off the head volume" % (drift * 100.0))
		_problems += 1

	# The hands, which is where the arm capsules end.
	for index in 2:
		var suffix := art.plus_x() if index == 0 else ("L" if art.plus_x() == "R" else "R")
		var palm := art.joint("Palm.%s" % suffix)
		var want: Vector3 = Hitboxes.ARMS[index][1]
		print("ART hand%d=(%.3f,%.3f,%.3f) want=(%.3f,%.3f,%.3f) off_cm=%.1f" % [
			index, palm.x, palm.y, palm.z, want.x, want.y, want.z,
			palm.distance_to(want) * 100.0])

	# The rifle, whose muzzle is where a tracer starts.
	var muzzle := rider.get_node_or_null("Visual/RifleMount/Muzzle") as Node3D
	var rifle_art := rider.get_node_or_null("Visual/RifleMount/RifleArt") as Node3D
	if muzzle != null and rifle_art != null:
		var barrel := rifle_art.get_node_or_null("Barrel") as MeshInstance3D
		var tip := barrel.position.z - barrel.mesh.get_aabb().size.y * 0.5 if barrel != null else 0.0
		print("ART muzzle_z=%.3f barrel_tip_z=%.3f" % [muzzle.position.z, tip])
		if absf(muzzle.position.z - tip) > 0.02:
			print("ART FAIL the barrel ends %.1f cm from the muzzle a tracer leaves" % (
				absf(muzzle.position.z - tip) * 100.0))
			_problems += 1

	# The plate, which must not stand outside the slab that stops a round.
	var plate := rider.get_node_or_null("Visual/ShieldMount/PlateArt") as Node3D
	if plate != null:
		var box := AABB()
		var first := true
		for mesh: MeshInstance3D in ArtLibrary.meshes_under(plate):
			var one := Transform3D(mesh.basis, mesh.position) * mesh.mesh.get_aabb()
			box = one if first else box.merge(one)
			first = false
		var over := Vector3(
			maxf(absf(box.position.x), absf(box.end.x)) - Hitboxes.SHIELD_HALF.x,
			maxf(absf(box.position.y), absf(box.end.y)) - Hitboxes.SHIELD_HALF.y,
			maxf(absf(box.position.z), absf(box.end.z)) - Hitboxes.SHIELD_HALF.z)
		print("ART plate_half=(%.3f,%.3f,%.3f) want=(%.3f,%.3f,%.3f) over_cm=(%.1f,%.1f,%.1f)" % [
			box.size.x * 0.5, box.size.y * 0.5, box.size.z * 0.5,
			Hitboxes.SHIELD_HALF.x, Hitboxes.SHIELD_HALF.y, Hitboxes.SHIELD_HALF.z,
			over.x * 100.0, over.y * 100.0, over.z * 100.0])
		if over.x > 0.005 or over.y > 0.005 or over.z > 0.005:
			print("ART FAIL the drawn plate is bigger than the one that stops a round")
			_problems += 1


## What the whole thing costs to draw.
func _report_counts(mount: Mount) -> void:
	var tris := 0
	var surfaces := 0
	var instances := 0
	for mesh: MeshInstance3D in ArtLibrary.meshes_under(mount):
		if not mesh.visible:
			continue
		instances += 1
		surfaces += mesh.mesh.get_surface_count()
		for s in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			@warning_ignore("integer_division")
			tris += (idx.size() if idx.size() > 0 else verts.size()) / 3
	print("ART mount_tris=%d mount_surfaces=%d mount_meshes=%d" % [tris, surfaces, instances])
	print("ART gallop_rate_at_base=%.2f" % (
		RiderTuning.new().base_speed / ArtLibrary.HORSE_STRIDE_SPEED))


## Every drawn vertex under [param art], in [param frame]'s local metres, in the
## pose the game puts it in.
func _points_of(art: Node3D, frame: Node3D) -> PackedVector3Array:
	var out: PackedVector3Array = []
	for mesh: MeshInstance3D in ArtLibrary.meshes_under(art):
		if not mesh.visible:
			continue
		var skeleton := _skeleton_for(mesh)
		for s in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if skeleton == null or mesh.skin == null:
				for v in verts:
					out.append(frame.to_local(mesh.global_transform * v))
				continue
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			@warning_ignore("integer_division")
			var per := bones.size() / maxi(1, verts.size())
			for i in verts.size():
				out.append(frame.to_local(skeleton.global_transform
					* _skin(verts[i], bones, weights, i, per, skeleton, mesh.skin)))
	return out


## One vertex, skinned on the CPU.
##
## [b]Done by hand because the GPU does not hand it back.[/b] Skinning happens in
## a vertex shader and there is no read-back, so the only way to measure where a
## posed rider's elbow actually is is to do the same sum here: each bone's
## current pose times the bind pose that maps the mesh into it, weighted. It is
## the same arithmetic the shader does, which is what makes the answer the thing
## on screen rather than an approximation of it.
func _skin(vertex: Vector3, bones: PackedInt32Array, weights: PackedFloat32Array,
		index: int, per: int, skeleton: Skeleton3D, skin: Skin) -> Vector3:
	var total := Vector3.ZERO
	var sum := 0.0
	for k in per:
		var at := index * per + k
		if at >= bones.size() or at >= weights.size():
			break
		var weight := weights[at]
		if weight <= 0.0:
			continue
		var bind := bones[at]
		if bind < 0 or bind >= skin.get_bind_count():
			continue
		var bone := skin.get_bind_bone(bind)
		if bone < 0:
			bone = skeleton.find_bone(skin.get_bind_name(bind))
		if bone < 0:
			continue
		total += weight * (skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(bind) * vertex)
		sum += weight
	if sum <= 0.0:
		return vertex
	return total / sum


## Where the drawn skull's centre is, from the vertices the head bone actually
## carries - rather than from the joint, which is at the base of the neck.
func _skull_of(art: RiderArt, frame: Node3D) -> Vector3:
	for mesh: MeshInstance3D in ArtLibrary.meshes_under(art):
		var skeleton := _skeleton_for(mesh)
		if skeleton == null or mesh.skin == null:
			continue
		var head := skeleton.find_bone("Head")
		if head < 0:
			continue
		var box := AABB()
		var first := true
		for s in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			@warning_ignore("integer_division")
			var per := bones.size() / maxi(1, verts.size())
			for i in verts.size():
				var mine := 0.0
				for k in per:
					var at := i * per + k
					if at < bones.size() and bones[at] >= 0 \
							and bones[at] < mesh.skin.get_bind_count():
						var bone := mesh.skin.get_bind_bone(bones[at])
						if bone < 0:
							bone = skeleton.find_bone(mesh.skin.get_bind_name(bones[at]))
						if bone == head:
							mine += weights[at]
				# Mostly the head's: a vertex half on the neck is on the join
				# and says nothing about where the skull is.
				if mine < 0.6:
					continue
				var point := frame.to_local(skeleton.global_transform
					* _skin(verts[i], bones, weights, i, per, skeleton, mesh.skin))
				box = AABB(point, Vector3.ZERO) if first else box.expand(point)
				first = false
		if not first:
			return box.get_center()
	return Vector3.ZERO


func _skeleton_for(mesh: MeshInstance3D) -> Skeleton3D:
	var node := mesh.get_node_or_null(mesh.skeleton)
	return node as Skeleton3D


## The worst and the typical excursion outside [param volumes].
class Measured extends RefCounted:
	var worst := 0.0
	var share := 0.0
	var at := Vector3.ZERO
	var below_worst := 0.0
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO


func _measure(points: PackedVector3Array, volumes: Array[Volume], floor_y: float) -> Measured:
	var out := Measured.new()
	if points.is_empty():
		return out
	out.lo = points[0]
	out.hi = points[0]
	var counted := 0
	var over := 0
	for point in points:
		out.lo = Vector3(minf(out.lo.x, point.x), minf(out.lo.y, point.y), minf(out.lo.z, point.z))
		out.hi = Vector3(maxf(out.hi.x, point.x), maxf(out.hi.y, point.y), maxf(out.hi.z, point.z))
		var best := INF
		for volume in volumes:
			best = minf(best, volume.outside(point))
		if point.y < floor_y:
			out.below_worst = maxf(out.below_worst, best)
			continue
		counted += 1
		if best > 0.0:
			over += 1
		if best > out.worst:
			out.worst = best
			out.at = point
	out.share = float(over) / maxi(1, counted)
	return out
