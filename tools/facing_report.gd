extends SceneTree
## Every closed part of every generated model faces out (v0.22.1).
##
##   tools/godot.sh --headless --script tools/facing_report.gd
##   FACING_DIR=/tmp/forge tools/godot.sh --headless --script tools/facing_report.gd
##
## [b]Because from M12 to v0.22.0 nearly every one faced in, and nothing here could see it.[/b]
## Godot draws the clockwise face and culls the other. Every ring stack the Forge built wound its
## faces toward its own axis, so the engine culled the near wall of the horse, the riders, the trees,
## the rocks and the mountains and drew the inside of the far wall - a rider's legs showed through
## the horse. Every check passed: they measure where vertices are, and the vertices were right.
## M17 even fixed the normals for it and proved the fix on a box, the one shape wound out.
##
## [b]How it measures.[/b] Per surface, triangles that share a corner are welded into pieces, and
## each piece's signed volume about its own centre, by the face Godot draws, is positive when it
## faces out. One below [constant INWARD] of its unsigned volume fails the run. For a closed piece
## (every edge shared an even number of times) that is exact. An open one - a roof open at its
## eaves, a rock split at its skirt across two surfaces - still reads its sign. A double-sided
## panel measures 0 (the windings cancel) and so does a flat decal (an eye, a visor slit): both
## pass, because neither has an inside. Which way a decal faces is tools/forge_shots.sh's to see.

## The share of a piece's unsigned volume its signed volume may fall below 0 by. A piece fully
## inside out measures -1, and a sliver of an open fan tolerated by rounding measures near 0.
const INWARD := -0.2
const DIR_DEFAULT := "res://resources/art/generated"

var _closed := 0
var _open := 0
var _inward := 0


func _init() -> void:
	var dir := OS.get_environment("FACING_DIR")
	if dir.is_empty():
		dir = DIR_DEFAULT
	var files := PackedStringArray()
	_collect(dir, files)
	files.sort()
	for path in files:
		_measure(path)
	print("FACING models=%d closed=%d open=%d inward=%d" % [files.size(), _closed, _open, _inward])
	if files.is_empty():
		print("FACING FAIL no models under %s" % dir)
		quit(1)
		return
	quit(1 if _inward > 0 else 0)


func _collect(dir: String, out: PackedStringArray) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".tres"):
			out.append(dir.path_join(file))


func _measure(path: String) -> void:
	var mesh := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	if mesh == null:
		print("FACING FAIL %s does not load as an ArrayMesh" % path)
		_inward += 1
		return
	for s in mesh.get_surface_count():
		var pts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for piece: Dictionary in _pieces(pts):
			var closed := _closed_piece(piece)
			if closed:
				_closed += 1
			else:
				_open += 1
			var ratio := _facing(pts, piece)
			if ratio < INWARD:
				_inward += 1
				print("FACING FAIL %s surface %s: %s piece of %d triangles faces in (%+.2f)"
					% [path.get_file(), mesh.surface_get_name(s), "a closed" if closed else "an open",
						(piece["tris"] as PackedInt32Array).size(), ratio])


## Triangles (by first vertex index) grouped into pieces that share a welded corner.
func _pieces(pts: PackedVector3Array) -> Array:
	var weld := {}
	var ids := PackedInt32Array()
	ids.resize(pts.size())
	for i in pts.size():
		var p := pts[i]
		var key := Vector3i(roundi(p.x * 1e5), roundi(p.y * 1e5), roundi(p.z * 1e5))
		if not weld.has(key):
			weld[key] = weld.size()
		ids[i] = weld[key] as int
	# An Array, not a packed one: _find compresses paths in place and must be seen doing it.
	var parent: Array[int] = []
	for i in weld.size():
		parent.append(i)
	for t in range(0, pts.size() - 2, 3):
		_union(parent, ids[t], ids[t + 1])
		_union(parent, ids[t], ids[t + 2])
	var groups := {}
	for t in range(0, pts.size() - 2, 3):
		var root := _find(parent, ids[t])
		if not groups.has(root):
			groups[root] = PackedInt32Array()
		var tris: PackedInt32Array = groups[root]
		tris.append(t)
		groups[root] = tris
	var out := []
	for root: int in groups:
		out.append({"tris": groups[root], "ids": ids})
	return out


## Every edge shared an even number of times: a surface with an inside.
func _closed_piece(piece: Dictionary) -> bool:
	var tris: PackedInt32Array = piece["tris"]
	var ids: PackedInt32Array = piece["ids"]
	var edges := {}
	for t in tris:
		for k in 3:
			var a := ids[t + k]
			var b := ids[t + (k + 1) % 3]
			var edge := Vector2i(mini(a, b), maxi(a, b))
			edges[edge] = (edges.get(edge, 0) as int) + 1
	for count: int in edges.values():
		if count % 2 != 0:
			return false
	return true


## The piece's signed volume about its own centre, by the face Godot draws, as a share of its
## unsigned volume: +1 faces out, -1 faces in. A closed piece is exact. An open one (a roof open
## at its eaves, half a rock split at its skirt) still reads its sign, and a flat one - an eye,
## a slit - reads 0, which passes, because it has no inside to face.
func _facing(pts: PackedVector3Array, piece: Dictionary) -> float:
	var tris: PackedInt32Array = piece["tris"]
	var centre := Vector3.ZERO
	for t in tris:
		centre += pts[t] + pts[t + 1] + pts[t + 2]
	centre /= float(tris.size() * 3)
	var signed := 0.0
	var unsigned := 0.0
	for t in tris:
		var a := pts[t] - centre
		var b := pts[t + 1] - centre
		var c := pts[t + 2] - centre
		# The normal Forge.tri stores: the face Godot draws.
		var v := a.dot((c - a).cross(b - a))
		signed += v
		unsigned += absf(v)
	return signed / unsigned if unsigned > 1e-12 else 0.0


func _find(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


func _union(parent: Array[int], a: int, b: int) -> void:
	var ra := _find(parent, a)
	var rb := _find(parent, b)
	if ra != rb:
		parent[ra] = rb
