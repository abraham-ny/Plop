class_name MazeValidator
extends RefCounted
## Validates a generated maze. Never assume a generated maze is playable.

## Returns {"valid": bool, "errors": Array[String]}.
static func validate(m: MazeDefinition) -> Dictionary:
	var errors: Array[String] = []
	if m == null:
		return {"valid": false, "errors": ["null maze"]}
	if m.width < 3 or m.height < 3 or m.width > 40 or m.height > 40:
		errors.append("grid size out of range")
		return {"valid": false, "errors": errors}
	if m.cells.size() != m.width * m.height:
		errors.append("cell array size mismatch")
		return {"valid": false, "errors": errors}
	# 9. unintended transitions: passages symmetric and never leave the grid
	for y in m.height:
		for x in m.width:
			for d in MazeDefinition.DIRS:
				if not m.has_passage(x, y, d):
					continue
				var nx: int = x + MazeDefinition.DX[d]
				var ny: int = y + MazeDefinition.DY[d]
				if not m.in_bounds(nx, ny):
					errors.append("passage leaves grid at %d,%d" % [x, y])
				elif not m.has_passage(nx, ny, MazeDefinition.OPPOSITE[d]):
					errors.append("asymmetric passage at %d,%d" % [x, y])
	# 1. start & finish
	if not m.in_bounds(m.start.x, m.start.y) or not m.in_bounds(m.finish.x, m.finish.y):
		errors.append("start/finish outside grid")
	elif m.start == m.finish:
		errors.append("start equals finish")
	if not errors.is_empty():
		return {"valid": false, "errors": errors}
	# 2/3. connectivity + reachability
	var dist: Dictionary = SolutionPathFinder.distances(m, m.start)
	if dist.size() != m.width * m.height:
		errors.append("maze not fully connected (%d/%d)" % [dist.size(), m.width * m.height])
	if not dist.has(m.finish):
		errors.append("finish unreachable")
	# 5. solution path
	if m.solution.is_empty() or m.solution[0] != m.start or m.solution[m.solution.size() - 1] != m.finish:
		errors.append("solution path missing/invalid endpoints")
	else:
		for i in range(1, m.solution.size()):
			var a: Vector2i = m.solution[i - 1]
			var b: Vector2i = m.solution[i]
			var ok := false
			for n in m.neighbors_open(a):
				if n == b:
					ok = true
			if not ok:
				errors.append("solution step %d not connected" % i)
				break
	# 4. holes intentional
	var on_path: Dictionary = {}
	for c in m.solution:
		on_path[c] = true
	var seen: Dictionary = {}
	for h in m.holes:
		if not m.in_bounds(h.x, h.y):
			errors.append("hole outside grid")
		elif on_path.has(h) or h == m.start or h == m.finish:
			errors.append("hole on solution path/start/finish at %s" % str(h))
		elif seen.has(h):
			errors.append("duplicate hole")
		seen[h] = true
	if m.maze_type == MazeDefinition.TYPE_CARVED and not m.holes.is_empty():
		errors.append("carved maze must not contain holes")
	if m.holes.size() > (m.width * m.height) / 3:
		errors.append("too many holes")
	# 6. corridor width accommodates marble (>= 2.2 radii)
	if MazeGeometryBuilder.corridor_width(m.params) < MazeGeometryBuilder.MARBLE_RADIUS * 2.2:
		errors.append("corridor too narrow for marble")
	# 7. boundaries
	if m.maze_type != MazeDefinition.TYPE_CARVED and m.maze_type != MazeDefinition.TYPE_RAISED:
		errors.append("unknown maze type '%s'" % m.maze_type)
	# 8. difficulty / sanity limits
	if m.solution.size() < 4:
		errors.append("solution too short")
	if m.passage_count() < m.width * m.height - 1:
		errors.append("too few passages")
	return {"valid": errors.is_empty(), "errors": errors}
