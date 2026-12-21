class_name MazeGeometryBuilder
extends RefCounted
## Turns a MazeDefinition into optimised procedural geometry (one ArrayMesh surface, no CSG)
## plus collision primitives (greedy-merged boxes + a concave shape for hole rims).
##
## Layout: the maze is expanded to a (2W+1)x(2H+1) tile grid. Even tile indices are walls/posts
## (width `ww`), odd indices are corridors/cells (width `cw`). Raised boards add a flat margin.
## Floor top is y = 0. Everything is centred on the origin (the board's pivot).

const MARBLE_RADIUS := 0.15
const SLAB := 0.2
const MARGIN := 0.22
const WALL_H_RAISED := 0.5
const WALL_T_RAISED := 0.12
const WALL_H_CARVED := 0.42
const WALL_T_CARVED := 0.24
const LIP_H := 0.03
const HOLE_SEGMENTS := 24

enum Kind { FLOOR, HOLE, WALL, RIM }

static func corridor_width(params: Dictionary) -> float:
	var n: float = clampf(float(params.get("corridor_width", 0.6)), 0.0, 1.0)
	var narrow: float = clampf(float(params.get("narrow_frequency", 0.0)), 0.0, 1.0)
	return MARBLE_RADIUS * (2.6 + 2.4 * n - 0.3 * narrow)

static func hole_radius(cw: float) -> float:
	return minf(MARBLE_RADIUS * 1.3, cw * 0.48)

static func _widths(n_cells: int, mg: int, ww: float, cw: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if mg > 0:
		out.append(MARGIN)
	for k in 2 * n_cells + 1:
		out.append(ww if k % 2 == 0 else cw)
	if mg > 0:
		out.append(MARGIN)
	return out

static func _kind(m: MazeDefinition, j: int, i: int, mg: int) -> int:
	var k := j - mg
	var l := i - mg
	var W := m.width
	var H := m.height
	if k < 0 or l < 0 or k > 2 * W or l > 2 * H:
		return Kind.FLOOR
	var kodd := k % 2 == 1
	var lodd := l % 2 == 1
	if kodd and lodd:
		return Kind.HOLE if m.holes.has(Vector2i((k - 1) / 2, (l - 1) / 2)) else Kind.FLOOR
	var boundary := k == 0 or l == 0 or k == 2 * W or l == 2 * H
	if boundary:
		return Kind.RIM
	if not kodd and not lodd:
		return Kind.WALL
	if kodd:  # horizontal wall tile between vertically adjacent cells
		var cx := (k - 1) / 2
		var above := l / 2 - 1
		return Kind.FLOOR if m.has_passage(cx, above, MazeDefinition.S) else Kind.WALL
	var cy := (l - 1) / 2
	var left := k / 2 - 1
	return Kind.FLOOR if m.has_passage(left, cy, MazeDefinition.E) else Kind.WALL

## Builds everything needed to instance a board.
## Returns Dictionary: mesh, boxes[{center,size}], hole_faces, holes[{center,radius}], start, finish,
## half_extent(Vector2), cell_centers(Dictionary Vector2i->Vector3), path(PackedVector3Array),
## corridor, wall_height, finish_mesh.
static func build(m: MazeDefinition) -> Dictionary:
	var cw: float = corridor_width(m.params)
	var raised: bool = m.maze_type == MazeDefinition.TYPE_RAISED
	var ww: float = WALL_T_RAISED if raised else WALL_T_CARVED
	var wall_h: float = WALL_H_RAISED if raised else WALL_H_CARVED
	var rim_h: float = wall_h if raised else LIP_H
	var mg: int = 1 if raised else 0
	var cols: int = 2 * m.width + 1 + 2 * mg
	var rows: int = 2 * m.height + 1 + 2 * mg
	var cwid := _widths(m.width, mg, ww, cw)
	var rwid := _widths(m.height, mg, ww, cw)
	var xb := PackedFloat32Array()
	var zb := PackedFloat32Array()
	var tx := 0.0
	for w in cwid:
		tx += w
	var tz := 0.0
	for w in rwid:
		tz += w
	var acc := -tx * 0.5
	for j in cols:
		xb.append(acc)
		acc += cwid[j]
	xb.append(acc)
	acc = -tz * 0.5
	for i in rows:
		zb.append(acc)
		acc += rwid[i]
	zb.append(acc)

	# kind + height grids
	var kinds: Array = []
	var heights: Array = []
	for i in rows:
		var kr := PackedInt32Array()
		var hr := PackedFloat32Array()
		for j in cols:
			var k := _kind(m, j, i, mg)
			kr.append(k)
			match k:
				Kind.WALL: hr.append(wall_h)
				Kind.RIM: hr.append(rim_h)
				_: hr.append(0.0)
		kinds.append(kr)
		heights.append(hr)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var hole_faces := PackedVector3Array()
	var holes: Array = []

	# --- mesh ---------------------------------------------------------------
	for i in rows:
		for j in cols:
			var x0: float = xb[j]
			var x1: float = xb[j + 1]
			var z0: float = zb[i]
			var z1: float = zb[i + 1]
			var h: float = heights[i][j]
			if kinds[i][j] == Kind.HOLE:
				var c := Vector3((x0 + x1) * 0.5, 0.0, (z0 + z1) * 0.5)
				var r: float = hole_radius(cw)
				holes.append({"center": c, "radius": r})
				_hole_tile(verts, norms, uvs, idx, hole_faces, c, r, (x1 - x0) * 0.5)
				continue
			# top
			_quad(verts, norms, uvs, idx,
				Vector3(x0, h, z0), Vector3(x1, h, z0), Vector3(x1, h, z1), Vector3(x0, h, z1), Vector3.UP,
				Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1))
			# sides (only where the neighbour is lower)
			var hn: float
			hn = _h(heights, i - 1, j, rows, cols)  # -z
			if h > hn:
				_side(verts, norms, uvs, idx, Vector3(x1, 0, z0), Vector3(x0, 0, z0), hn, h, Vector3(0, 0, -1))
			hn = _h(heights, i + 1, j, rows, cols)  # +z
			if h > hn:
				_side(verts, norms, uvs, idx, Vector3(x0, 0, z1), Vector3(x1, 0, z1), hn, h, Vector3(0, 0, 1))
			hn = _h(heights, i, j - 1, rows, cols)  # -x
			if h > hn:
				_side(verts, norms, uvs, idx, Vector3(x0, 0, z0), Vector3(x0, 0, z1), hn, h, Vector3(-1, 0, 0))
			hn = _h(heights, i, j + 1, rows, cols)  # +x
			if h > hn:
				_side(verts, norms, uvs, idx, Vector3(x1, 0, z1), Vector3(x1, 0, z0), hn, h, Vector3(1, 0, 0))

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	# --- collision boxes: greedy rectangle merge per kind --------------------
	var boxes: Array = []
	var used: Array = []
	for i in rows:
		var u := PackedByteArray()
		u.resize(cols)
		u.fill(0)
		used.append(u)
	for i in rows:
		for j in cols:
			var kd: int = kinds[i][j]
			if used[i][j] == 1 or kd == Kind.HOLE:
				continue
			var j2 := j
			while j2 + 1 < cols and kinds[i][j2 + 1] == kd and used[i][j2 + 1] == 0:
				j2 += 1
			var i2 := i
			var grow := true
			while grow and i2 + 1 < rows:
				for jj in range(j, j2 + 1):
					if kinds[i2 + 1][jj] != kd or used[i2 + 1][jj] == 1:
						grow = false
						break
				if grow:
					i2 += 1
			for ii in range(i, i2 + 1):
				for jj in range(j, j2 + 1):
					used[ii][jj] = 1
			var top: float = heights[i][j]
			var sx: float = xb[j2 + 1] - xb[j]
			var sz: float = zb[i2 + 1] - zb[i]
			boxes.append({
				"center": Vector3(xb[j] + sx * 0.5, (top - SLAB) * 0.5, zb[i] + sz * 0.5),
				"size": Vector3(sx, top + SLAB, sz),
			})

	# --- cell centres / key points --------------------------------------------
	var centers: Dictionary = {}
	for cy in m.height:
		for cx in m.width:
			var tj: int = 2 * cx + 1 + mg
			var ti: int = 2 * cy + 1 + mg
			centers[Vector2i(cx, cy)] = Vector3((xb[tj] + xb[tj + 1]) * 0.5, 0.0, (zb[ti] + zb[ti + 1]) * 0.5)
	var path := PackedVector3Array()
	for c in m.solution:
		path.append(centers[c])

	return {
		"mesh": mesh, "boxes": boxes, "hole_faces": hole_faces, "holes": holes,
		"start": centers[m.start], "finish": centers[m.finish],
		"half_extent": Vector2(tx * 0.5, tz * 0.5), "cell_centers": centers, "path": path,
		"corridor": cw, "wall_height": wall_h, "slab": SLAB,
		"finish_mesh": _ring_mesh(centers[m.finish], cw * 0.38, cw * 0.46),
		"triangle_count": idx.size() / 3,
	}

static func _h(heights: Array, i: int, j: int, rows: int, cols: int) -> float:
	if i < 0 or j < 0 or i >= rows or j >= cols:
		return -SLAB
	return heights[i][j]

static func _quad(verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array,
		idx: PackedInt32Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	var base: int = verts.size()
	verts.append_array([a, b, c, d])
	norms.append_array([n, n, n, n])
	uvs.append_array([ua, ub, uc, ud])
	# Godot front faces are clockwise.
	if (b - a).cross(c - a).dot(n) > 0.0:
		idx.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
	else:
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

## Vertical quad along p0->p1 (xz points, y ignored) from y0 up to y1.
static func _side(verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array,
		idx: PackedInt32Array, p0: Vector3, p1: Vector3, y0: float, y1: float, n: Vector3) -> void:
	var along0: float = p0.x + p0.z
	var along1: float = p1.x + p1.z
	_quad(verts, norms, uvs, idx,
		Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z), n,
		Vector2(along0, y0), Vector2(along1, y0), Vector2(along1, y1), Vector2(along0, y1))

static func _hole_tile(verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array,
		idx: PackedInt32Array, faces: PackedVector3Array, c: Vector3, r: float, half: float) -> void:
	var n: int = HOLE_SEGMENTS
	var inner: Array[Vector3] = []
	var outer: Array[Vector3] = []
	for s in n + 1:
		var a: float = TAU * float(s) / float(n)
		var dx: float = cos(a)
		var dz: float = sin(a)
		inner.append(c + Vector3(dx, 0, dz) * r)
		var m: float = half / maxf(absf(dx), absf(dz))
		outer.append(c + Vector3(dx, 0, dz) * m)
	for s in n:
		var p0: Vector3 = inner[s]
		var p1: Vector3 = inner[s + 1]
		var q0: Vector3 = outer[s]
		var q1: Vector3 = outer[s + 1]
		_quad(verts, norms, uvs, idx, p0, p1, q1, q0, Vector3.UP,
			Vector2(p0.x, p0.z), Vector2(p1.x, p1.z), Vector2(q1.x, q1.z), Vector2(q0.x, q0.z))
		faces.append_array([p0, q1, q0, p0, p1, q1])  # top ring (collision)
		# inner shaft wall, normal pointing toward the axis
		var mid: Vector3 = (p0 + p1) * 0.5
		var inward: Vector3 = (c - mid).normalized()
		var d0 := Vector3(p0.x, -SLAB, p0.z)
		var d1 := Vector3(p1.x, -SLAB, p1.z)
		_quad(verts, norms, uvs, idx, p0, p1, d1, d0, inward,
			Vector2(float(s), 0.0), Vector2(float(s + 1), 0.0), Vector2(float(s + 1), -SLAB), Vector2(float(s), -SLAB))
		faces.append_array([p0, d1, p1, p0, d0, d1])

static func _ring_mesh(center: Vector3, r_in: float, r_out: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var n := 40
	for s in n:
		var a0: float = TAU * float(s) / float(n)
		var a1: float = TAU * float(s + 1) / float(n)
		var y: float = 0.003
		var p0 := center + Vector3(cos(a0) * r_in, y, sin(a0) * r_in)
		var p1 := center + Vector3(cos(a1) * r_in, y, sin(a1) * r_in)
		var q0 := center + Vector3(cos(a0) * r_out, y, sin(a0) * r_out)
		var q1 := center + Vector3(cos(a1) * r_out, y, sin(a1) * r_out)
		_quad(verts, norms, uvs, idx, p0, p1, q1, q0, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
