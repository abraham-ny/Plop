class_name SolutionPathFinder
extends RefCounted
## BFS utilities over a maze definition.

## Returns distance map (Dictionary Vector2i -> int) from `from`.
static func distances(m: MazeDefinition, from: Vector2i) -> Dictionary:
	var dist: Dictionary = {from: 0}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		for n in m.neighbors_open(c):
			if not dist.has(n):
				dist[n] = dist[c] + 1
				queue.append(n)
	return dist

## Shortest path including both endpoints. Empty if unreachable.
static func find_path(m: MazeDefinition, from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var prev: Dictionary = {from: from}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		if c == to:
			break
		for n in m.neighbors_open(c):
			if not prev.has(n):
				prev[n] = c
				queue.append(n)
	var path: Array[Vector2i] = []
	if not prev.has(to):
		return path
	var cur := to
	while cur != from:
		path.append(cur)
		cur = prev[cur]
	path.append(from)
	path.reverse()
	return path

static func count_dead_ends(m: MazeDefinition) -> int:
	var n := 0
	for y in m.height:
		for x in m.width:
			var c := Vector2i(x, y)
			if c != m.start and c != m.finish and m.neighbors_open(c).size() == 1:
				n += 1
	return n
