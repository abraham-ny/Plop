class_name ProgressionDirector
extends RefCounted
## Picks maze type + algorithm for campaign levels from data-driven weights, with anti-streak logic.

const DEFAULT_STAGES := [
	{"max_level": 5, "name": "Introduction", "carved": 0.9, "algorithms": ["recursive_backtracker"]},
	{"max_level": 15, "name": "Early", "carved": 0.7, "algorithms": ["recursive_backtracker", "growing_tree"]},
	{"max_level": 40, "name": "Intermediate", "carved": 0.5, "algorithms": ["recursive_backtracker", "growing_tree", "randomized_prim", "kruskal"]},
	{"max_level": 80, "name": "Advanced", "carved": 0.35, "algorithms": ["growing_tree", "randomized_prim", "kruskal", "recursive_division"]},
	{"max_level": 99999999, "name": "Expert", "carved": 0.25, "algorithms": ["growing_tree", "randomized_prim", "kruskal", "recursive_division"]},
]
const MAX_STREAK := 3

static var _stages: Array = []

static func stages() -> Array:
	if _stages.is_empty():
		_stages = DEFAULT_STAGES
		var path := "res://data/generators/progression.json"
		if FileAccess.file_exists(path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary and parsed.get("stages") is Array and not (parsed["stages"] as Array).is_empty():
				_stages = parsed["stages"]
	return _stages

static func stage_for(level: int) -> Dictionary:
	for s in stages():
		if level <= int(s["max_level"]):
			return s
	return stages().back()

## `recent_types`: most recent maze types, oldest first.
static func choose_type(level: int, recent_types: Array, rng: PlopRng) -> String:
	var carved_p: float = float(stage_for(level)["carved"])
	var t: String = MazeDefinition.TYPE_CARVED if rng.chance(carved_p) else MazeDefinition.TYPE_RAISED
	# anti-streak: after MAX_STREAK identical types force the other one
	if recent_types.size() >= MAX_STREAK:
		var tail: Array = recent_types.slice(recent_types.size() - MAX_STREAK)
		var same := true
		for x in tail:
			if x != tail[0]:
				same = false
		if same and tail[0] == t:
			t = MazeDefinition.TYPE_RAISED if t == MazeDefinition.TYPE_CARVED else MazeDefinition.TYPE_CARVED
	return t

static func choose_algorithm(level: int, rng: PlopRng) -> String:
	var algos: Array = stage_for(level)["algorithms"]
	return str(algos[rng.range_i(0, algos.size() - 1)])

## Deterministic per (player_seed, level, recent history).
static func build_level_config(level: int, player_seed: int, recent_types: Array) -> Dictionary:
	var rng := PlopRng.new(PlopRng.mix(player_seed, level * 31 + 7))
	var type := choose_type(level, recent_types, rng)
	var algo := choose_algorithm(level, rng)
	var seed_value: int = PlopRng.mix(player_seed, level)
	var cfg: Dictionary = DifficultyProfile.for_level(level).make_config(seed_value, type, algo)
	cfg["level"] = level
	return cfg

## Free-play config. `s`: level, maze_type ("random"|"carved"|"raised"), algorithm ("auto"|name), seed,
## optional width/height and a `params` override dictionary (any subset of DifficultyProfile.PARAM_KEYS).
static func build_free_config(s: Dictionary) -> Dictionary:
	var level: int = maxi(1, int(s.get("level", 10)))
	var seed_value: int = int(s.get("seed", 1)) & 0xFFFFFFFF
	var rng := PlopRng.new(PlopRng.mix(seed_value, 991))
	var prof := DifficultyProfile.for_level(level)
	if s.has("width"):
		prof.width = clampi(int(s["width"]), 3, 40)
	if s.has("height"):
		prof.height = clampi(int(s["height"]), 3, 40)
	var over: Dictionary = s.get("params", {})
	for k in over:
		prof.params[k] = clampf(float(over[k]), 0.0, 1.0)
	var type: String = str(s.get("maze_type", "random"))
	if type != MazeDefinition.TYPE_CARVED and type != MazeDefinition.TYPE_RAISED:
		type = MazeDefinition.TYPE_CARVED if rng.chance(0.5) else MazeDefinition.TYPE_RAISED
	var algo: String = str(s.get("algorithm", "auto"))
	if not MazeGenerator.ALGORITHMS.has(algo):
		algo = choose_algorithm(level, rng)
	var cfg: Dictionary = prof.make_config(seed_value, type, algo)
	cfg["level"] = level
	return cfg
