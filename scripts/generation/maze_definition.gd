class_name MazeDefinition
extends RefCounted
## Structured, serialisable description of a maze. Pure data, no nodes.

const N := 1
const E := 2
const S := 4
const W := 8
const DIRS: Array[int] = [N, E, S, W]
const DX := {1: 0, 2: 1, 4: 0, 8: -1}
const DY := {1: -1, 2: 0, 4: 1, 8: 0}
const OPPOSITE := {1: 4, 2: 8, 4: 1, 8: 2}

const TYPE_CARVED := "carved"
const TYPE_RAISED := "raised"

var generator_version: int = 1
var seed_value: int = 0
var attempt: int = 0
var algorithm: String = "recursive_backtracker"
var maze_type: String = TYPE_CARVED
var difficulty: int = 1
var width: int = 5
var height: int = 5
var params: Dictionary = {}
var cells: PackedInt32Array = PackedInt32Array()  ## passage bitmask per cell
var start: Vector2i = Vector2i.ZERO
var finish: Vector2i = Vector2i.ZERO
var holes: Array[Vector2i] = []
var solution: Array[Vector2i] = []
var challenge_id: String = ""

func init_grid(w: int, h: int) -> void:
	width = w
	height = h
	cells = PackedInt32Array()
	cells.resize(w * h)
	cells.fill(0)  # resize() does not guarantee zeroed memory

func idx(x: int, y: int) -> int:
	return y * width + x

func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height

func has_passage(x: int, y: int, dir: int) -> bool:
	return (cells[idx(x, y)] & dir) != 0

func carve(x: int, y: int, dir: int) -> void:
	var nx: int = x + DX[dir]
	var ny: int = y + DY[dir]
	cells[idx(x, y)] |= dir
	cells[idx(nx, ny)] |= OPPOSITE[dir]

func neighbors_open(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in DIRS:
		if has_passage(c.x, c.y, d):
			out.append(Vector2i(c.x + DX[d], c.y + DY[d]))
	return out

func is_hole(c: Vector2i) -> bool:
	return holes.has(c)

func passage_count() -> int:
	var n := 0
	for v in cells:
		for d in DIRS:
			if v & d:
				n += 1
	return n / 2

## Stable content signature used to prove determinism across machines.
func signature() -> String:
	var s := "%d|%s|%s|%d|%d|%s|%s|%s|%s" % [generator_version, algorithm, maze_type, width, height,
		str(cells), str(start) + str(finish), str(holes), str(params.get("corridor_width", 0.0))]
	return s.sha256_text()

func to_dict() -> Dictionary:
	var h: Array = []
	for c in holes:
		h.append([c.x, c.y])
	var sol: Array = []
	for c in solution:
		sol.append([c.x, c.y])
	var cl: Array = []
	for v in cells:
		cl.append(v)
	return {
		"generator_version": generator_version, "seed": seed_value, "attempt": attempt,
		"algorithm": algorithm, "maze_type": maze_type, "difficulty": difficulty,
		"width": width, "height": height, "parameters": params.duplicate(true),
		"cells": cl, "start": [start.x, start.y], "finish": [finish.x, finish.y],
		"holes": h, "solution": sol, "challenge_id": challenge_id,
	}

static func from_dict(d: Dictionary) -> MazeDefinition:
	var m := MazeDefinition.new()
	m.generator_version = int(d.get("generator_version", 1))
	m.seed_value = int(d.get("seed", 0))
	m.attempt = int(d.get("attempt", 0))
	m.algorithm = str(d.get("algorithm", "recursive_backtracker"))
	m.maze_type = str(d.get("maze_type", TYPE_CARVED))
	m.difficulty = int(d.get("difficulty", 1))
	m.params = (d.get("parameters", {}) as Dictionary).duplicate(true)
	m.challenge_id = str(d.get("challenge_id", ""))
	m.init_grid(int(d.get("width", 5)), int(d.get("height", 5)))
	var cl: Array = d.get("cells", [])
	for i in mini(cl.size(), m.cells.size()):
		m.cells[i] = int(cl[i])
	var s: Array = d.get("start", [0, 0])
	m.start = Vector2i(int(s[0]), int(s[1]))
	var f: Array = d.get("finish", [0, 0])
	m.finish = Vector2i(int(f[0]), int(f[1]))
	for c in d.get("holes", []):
		m.holes.append(Vector2i(int(c[0]), int(c[1])))
	for c in d.get("solution", []):
		m.solution.append(Vector2i(int(c[0]), int(c[1])))
	return m
