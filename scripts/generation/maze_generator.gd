class_name MazeGenerator
extends RefCounted
## Deterministic procedural maze generator (generator specification v1).
## Same config (incl. seed + generator_version) => identical MazeDefinition on every platform.
## All randomness comes from PlopRng; no engine RNG, no dictionary-order dependence.

const GENERATOR_VERSION := 1
const MAX_RETRIES := 8
const ALGORITHMS: Array[String] = ["recursive_backtracker", "randomized_prim", "kruskal",
	"recursive_division", "growing_tree"]

## Entry point. Returns null only if the generator version is unsupported.
static func generate(config: Dictionary) -> MazeDefinition:
	var version: int = int(config.get("generator_version", GENERATOR_VERSION))
	if version != GENERATOR_VERSION:
		push_error("Unsupported generator_version %d (this build supports %d). Fetch the canonical maze definition instead." % [version, GENERATOR_VERSION])
		return null
	for attempt in MAX_RETRIES:
		var m: MazeDefinition = _build(config, attempt)
		if MazeValidator.validate(m).valid:
			return m
	return _fallback(config)

static func _fallback(config: Dictionary) -> MazeDefinition:
	var c: Dictionary = config.duplicate(true)
	c["algorithm"] = "recursive_backtracker"
	c["width"] = clampi(int(c.get("width", 6)), 4, 10)
	c["height"] = clampi(int(c.get("height", 6)), 4, 10)
	c["parameters"] = {"branching_factor": 0.3, "dead_end_density": 0.5, "turn_frequency": 0.5,
		"corridor_width": 0.7, "narrow_frequency": 0.0, "hole_density": 0.0, "route_length": 0.7,
		"edge_proximity": 0.0, "alternate_routes": 0.0}
	var m: MazeDefinition = _build(c, 99)
	m.attempt = 99
	return m

static func _p(params: Dictionary, key: String, def: float) -> float:
	return clampf(float(params.get(key, def)), 0.0, 1.0)

static func _build(config: Dictionary, attempt: int) -> MazeDefinition:
	var params: Dictionary = config.get("parameters", {})
	var m := MazeDefinition.new()
	m.generator_version = GENERATOR_VERSION
	m.seed_value = int(config.get("seed", 1))
	m.attempt = attempt
	m.algorithm = str(config.get("algorithm", "recursive_backtracker"))
	m.maze_type = str(config.get("maze_type", MazeDefinition.TYPE_CARVED))
	m.difficulty = int(config.get("difficulty", 1))
	m.params = params.duplicate(true)
	m.challenge_id = str(config.get("challenge_id", ""))
	m.init_grid(clampi(int(config.get("width", 8)), 3, 40), clampi(int(config.get("height", 8)), 3, 40))
	var rng := PlopRng.new(PlopRng.mix(m.seed_value, attempt))

	match m.algorithm:
		"randomized_prim": _prim(m, rng)
		"kruskal": _kruskal(m, rng)
		"recursive_division": _division(m, rng)
		"growing_tree": _growing_tree(m, rng, _p(params, "branching_factor", 0.5), _p(params, "turn_frequency", 0.5))
		_: _growing_tree(m, rng, 0.0, _p(params, "turn_frequency", 0.5))

	_braid(m, rng, _p(params, "dead_end_density", 0.5), _p(params, "alternate_routes", 0.0))
	_place_start_finish(m, rng, _p(params, "route_length", 0.7))
	m.solution = SolutionPathFinder.find_path(m, m.start, m.finish)
	if m.maze_type == MazeDefinition.TYPE_RAISED:
		_place_holes(m, rng, _p(params, "hole_density", 0.2), _p(params, "edge_proximity", 0.3))
	return m

# --- algorithms -----------------------------------------------------------

static func _unvisited_neighbors(m: MazeDefinition, visited: PackedByteArray, c: Vector2i) -> Array[int]:
	var out: Array[int] = []
	for d in MazeDefinition.DIRS:
		var nx: int = c.x + MazeDefinition.DX[d]
		var ny: int = c.y + MazeDefinition.DY[d]
		if m.in_bounds(nx, ny) and visited[m.idx(nx, ny)] == 0:
			out.append(d)
	return out

## Growing tree family. branching=0 => recursive backtracker (long corridors),
## branching=1 => Prim-like (many short branches).
static func _growing_tree(m: MazeDefinition, rng: PlopRng, branching: float, turn_freq: float) -> void:
	var visited := PackedByteArray()
	visited.resize(m.width * m.height)
	visited.fill(0)
	var list: Array[Vector2i] = []
	var arrive_dir: Array[int] = []
	var s := Vector2i(rng.range_i(0, m.width - 1), rng.range_i(0, m.height - 1))
	visited[m.idx(s.x, s.y)] = 1
	list.append(s)
	arrive_dir.append(0)
	while not list.is_empty():
		var i: int = list.size() - 1
		if rng.chance(branching):
			i = rng.range_i(0, list.size() - 1)
		var c: Vector2i = list[i]
		var opts: Array[int] = _unvisited_neighbors(m, visited, c)
		if opts.is_empty():
			list.remove_at(i)
			arrive_dir.remove_at(i)
			continue
		var d: int = opts[rng.range_i(0, opts.size() - 1)]
		var straight: int = arrive_dir[i]
		if straight != 0 and opts.has(straight) and not rng.chance(turn_freq):
			d = straight
		m.carve(c.x, c.y, d)
		var n := Vector2i(c.x + MazeDefinition.DX[d], c.y + MazeDefinition.DY[d])
		visited[m.idx(n.x, n.y)] = 1
		list.append(n)
		arrive_dir.append(d)

static func _prim(m: MazeDefinition, rng: PlopRng) -> void:
	var visited := PackedByteArray()
	visited.resize(m.width * m.height)
	visited.fill(0)
	var frontier: Array = []  # [x, y, dir]
	var s := Vector2i(rng.range_i(0, m.width - 1), rng.range_i(0, m.height - 1))
	visited[m.idx(s.x, s.y)] = 1
	for d in MazeDefinition.DIRS:
		frontier.append([s.x, s.y, d])
	while not frontier.is_empty():
		var i: int = rng.range_i(0, frontier.size() - 1)
		var e: Array = frontier[i]
		frontier[i] = frontier[frontier.size() - 1]
		frontier.pop_back()
		var nx: int = e[0] + MazeDefinition.DX[e[2]]
		var ny: int = e[1] + MazeDefinition.DY[e[2]]
		if not m.in_bounds(nx, ny) or visited[m.idx(nx, ny)] == 1:
			continue
		m.carve(e[0], e[1], e[2])
		visited[m.idx(nx, ny)] = 1
		for d in MazeDefinition.DIRS:
			frontier.append([nx, ny, d])

static func _kruskal(m: MazeDefinition, rng: PlopRng) -> void:
	var parent := PackedInt32Array()
	parent.resize(m.width * m.height)
	for i in parent.size():
		parent[i] = i
	var edges: Array = []
	for y in m.height:
		for x in m.width:
			if x + 1 < m.width:
				edges.append([x, y, MazeDefinition.E])
			if y + 1 < m.height:
				edges.append([x, y, MazeDefinition.S])
	rng.shuffle(edges)
	for e in edges:
		var a: int = m.idx(e[0], e[1])
		var b: int = m.idx(e[0] + MazeDefinition.DX[e[2]], e[1] + MazeDefinition.DY[e[2]])
		var ra := _find(parent, a)
		var rb := _find(parent, b)
		if ra != rb:
			parent[ra] = rb
			m.carve(e[0], e[1], e[2])

static func _find(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i

static func _division(m: MazeDefinition, rng: PlopRng) -> void:
	for y in m.height:
		for x in m.width:
			if x + 1 < m.width:
				m.carve(x, y, MazeDefinition.E)
			if y + 1 < m.height:
				m.carve(x, y, MazeDefinition.S)
	_divide(m, rng, 0, 0, m.width, m.height)

static func _wall(m: MazeDefinition, x: int, y: int, d: int) -> void:
	var nx: int = x + MazeDefinition.DX[d]
	var ny: int = y + MazeDefinition.DY[d]
	m.cells[m.idx(x, y)] &= ~d
	m.cells[m.idx(nx, ny)] &= ~MazeDefinition.OPPOSITE[d]

static func _divide(m: MazeDefinition, rng: PlopRng, x: int, y: int, w: int, h: int) -> void:
	if w < 2 or h < 2:
		return
	var horizontal: bool = h > w if w != h else rng.chance(0.5)
	if horizontal:
		var wy: int = y + rng.range_i(0, h - 2)   # wall lies below row wy
		var gap: int = x + rng.range_i(0, w - 1)
		for cx in range(x, x + w):
			if cx != gap:
				_wall(m, cx, wy, MazeDefinition.S)
		_divide(m, rng, x, y, w, wy - y + 1)
		_divide(m, rng, x, wy + 1, w, y + h - wy - 1)
	else:
		var wx: int = x + rng.range_i(0, w - 2)
		var gap2: int = y + rng.range_i(0, h - 1)
		for cy in range(y, y + h):
			if cy != gap2:
				_wall(m, wx, cy, MazeDefinition.E)
		_divide(m, rng, x, y, wx - x + 1, h)
		_divide(m, rng, wx + 1, y, x + w - wx - 1, h)

# --- post processing -------------------------------------------------------

static func _braid(m: MazeDefinition, rng: PlopRng, dead_end_density: float, alternate_routes: float) -> void:
	var braid_p: float = (1.0 - dead_end_density) * 0.35
	if braid_p > 0.0:
		var dead: Array[Vector2i] = []
		for y in m.height:
			for x in m.width:
				if m.neighbors_open(Vector2i(x, y)).size() == 1:
					dead.append(Vector2i(x, y))
		rng.shuffle(dead)
		for c in dead:
			if m.neighbors_open(c).size() != 1 or not rng.chance(braid_p):
				continue
			var closed: Array[int] = []
			for d in MazeDefinition.DIRS:
				if not m.has_passage(c.x, c.y, d) and m.in_bounds(c.x + MazeDefinition.DX[d], c.y + MazeDefinition.DY[d]):
					closed.append(d)
			if not closed.is_empty():
				m.carve(c.x, c.y, closed[rng.range_i(0, closed.size() - 1)])
	var extra: int = int(round(alternate_routes * float(m.width * m.height) * 0.2))
	for i in extra:
		var x: int = rng.range_i(0, m.width - 1)
		var y: int = rng.range_i(0, m.height - 1)
		var d: int = MazeDefinition.DIRS[rng.range_i(0, 3)]
		if m.in_bounds(x + MazeDefinition.DX[d], y + MazeDefinition.DY[d]) and not m.has_passage(x, y, d):
			m.carve(x, y, d)

static func _place_start_finish(m: MazeDefinition, rng: PlopRng, route_length: float) -> void:
	var corners: Array[Vector2i] = [Vector2i(0, 0), Vector2i(m.width - 1, 0),
		Vector2i(0, m.height - 1), Vector2i(m.width - 1, m.height - 1)]
	m.start = corners[rng.range_i(0, 3)]
	var dist: Dictionary = SolutionPathFinder.distances(m, m.start)
	var order: Array = []
	for y in m.height:
		for x in m.width:
			var c := Vector2i(x, y)
			if c != m.start and dist.has(c):
				order.append([dist[c], m.idx(x, y)])
	order.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var pct: float = lerpf(0.55, 1.0, route_length)
	var pick: int = clampi(int(pct * float(order.size() - 1)), 0, order.size() - 1)
	var cell_index: int = order[pick][1]
	m.finish = Vector2i(cell_index % m.width, cell_index / m.width)

static func _place_holes(m: MazeDefinition, rng: PlopRng, density: float, edge_prox: float) -> void:
	var on_path: Dictionary = {}
	for c in m.solution:
		on_path[c] = true
	var dist: Dictionary = SolutionPathFinder.distances(m, m.start)
	var cand: Array[Vector2i] = []
	var weights: Array[float] = []
	for y in m.height:
		for x in m.width:
			var c := Vector2i(x, y)
			if on_path.has(c) or c == m.start or c == m.finish:
				continue
			if int(dist.get(c, 0)) < 3:
				continue  # never right beside the start
			var w: float = 1.0
			if m.neighbors_open(c).size() == 1:
				w += 2.0
			var edge: float = float(mini(mini(x, m.width - 1 - x), mini(y, m.height - 1 - y)))
			if edge == 0.0:
				w += edge_prox * 3.0
			cand.append(c)
			weights.append(w)
	var target: int = int(round(density * 0.22 * float(m.width * m.height)))
	if density > 0.02:
		target = maxi(target, 1)
	target = mini(target, cand.size())
	for i in target:
		var total := 0.0
		for w in weights:
			total += w
		var r: float = rng.next_float() * total
		var chosen := cand.size() - 1
		var acc := 0.0
		for j in cand.size():
			acc += weights[j]
			if r < acc:
				chosen = j
				break
		m.holes.append(cand[chosen])
		cand.remove_at(chosen)
		weights.remove_at(chosen)
