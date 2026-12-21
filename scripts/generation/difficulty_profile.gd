class_name DifficultyProfile
extends RefCounted
## Multi-parameter complexity profile. All parameters are normalised 0..1.
## `corridor_width`: 1 = widest/easiest, 0 = narrowest.

const PARAM_KEYS: Array[String] = ["branching_factor", "dead_end_density", "turn_frequency",
	"corridor_width", "narrow_frequency", "hole_density", "route_length", "edge_proximity",
	"alternate_routes", "obstacle_density"]

var difficulty: int = 1
var width: int = 5
var height: int = 5
var params: Dictionary = {}

static func for_level(level: int) -> DifficultyProfile:
	var p := DifficultyProfile.new()
	p.difficulty = maxi(1, level)
	# Smooth saturating curve: no sudden jumps, keeps growing slowly forever.
	var t: float = 1.0 - exp(-float(level - 1) / 45.0)
	var t2: float = clampf(float(level - 1) / 400.0, 0.0, 1.0)
	p.width = 5 + int(round(t * 9.0 + t2 * 3.0))
	p.height = 5 + int(round(t * 8.0 + t2 * 3.0))
	p.params = {
		"branching_factor": lerpf(0.15, 0.85, t),
		"dead_end_density": lerpf(0.25, 0.75, t),
		"turn_frequency": lerpf(0.45, 0.9, t),
		"corridor_width": lerpf(0.9, 0.15, t),
		"narrow_frequency": lerpf(0.0, 0.7, t),
		"hole_density": lerpf(0.05, 0.55, t),
		"route_length": lerpf(0.4, 0.95, t),
		"edge_proximity": lerpf(0.1, 0.7, t),
		"alternate_routes": lerpf(0.0, 0.25, t),
		"obstacle_density": 0.0,
	}
	return p

static func from_dict(d: Dictionary) -> DifficultyProfile:
	var p := DifficultyProfile.new()
	p.difficulty = int(d.get("difficulty", 1))
	p.width = int(d.get("width", 8))
	p.height = int(d.get("height", 8))
	p.params = (d.get("parameters", {}) as Dictionary).duplicate(true)
	return p

## Canonical generator configuration (this is what the server publishes for daily mazes).
func make_config(seed_value: int, maze_type: String, algorithm: String, version: int = 1) -> Dictionary:
	return {
		"generator_version": version, "seed": seed_value, "algorithm": algorithm,
		"maze_type": maze_type, "difficulty": difficulty, "width": width, "height": height,
		"parameters": params.duplicate(true),
	}
