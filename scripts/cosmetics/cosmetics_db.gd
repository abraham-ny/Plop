class_name CosmeticsDB
extends RefCounted
## Loads data-driven wood and marble definitions and builds ShaderMaterials from parameter dictionaries.
## Cosmetics are purely visual: nothing here touches physics.

const WOOD_SHADER := "res://resources/shaders/wood.gdshader"
const MARBLE_SHADER := "res://resources/shaders/marble.gdshader"

static var _woods: Array = []
static var _marbles: Array = []

static func _load(path: String, key: String) -> Array:
	if FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if d is Dictionary and d.get(key) is Array:
			return d[key]
	return []

static func woods() -> Array:
	if _woods.is_empty():
		_woods = _load("res://data/cosmetics/woods.json", "woods")
	return _woods

static func marbles() -> Array:
	if _marbles.is_empty():
		_marbles = _load("res://data/cosmetics/marbles.json", "marbles")
	return _marbles

static func find(list: Array, id: String) -> Dictionary:
	for e in list:
		if e["id"] == id:
			return e
	return list[0] if not list.is_empty() else {}

static func _apply(mat: ShaderMaterial, params: Dictionary) -> void:
	for k in params:
		var v = params[k]
		if v is String and (v as String).begins_with("#"):
			v = Color.html(v)
		mat.set_shader_parameter(k, v)

static func wood_material(wood_id: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(WOOD_SHADER)
	_apply(mat, find(woods(), wood_id).get("params", {}))
	return mat

## `def` is a marble definition: {"params": {...}} (preset or user-made custom marble).
static func marble_material(def: Dictionary) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(MARBLE_SHADER)
	_apply(mat, def.get("params", {}))
	return mat

static func marble_def(id: String, custom: Dictionary) -> Dictionary:
	if custom.has(id):
		return custom[id]
	return find(marbles(), id)
