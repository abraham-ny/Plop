class_name MazeBoard
extends AnimatableBody3D
## A playable wooden board built from a MazeDefinition. Its collision shapes belong to an
## AnimatableBody3D with sync_to_physics so they stay in lock-step with the tilting visual.

var definition: MazeDefinition
var geo: Dictionary = {}
var mesh_instance: MeshInstance3D
var finish_instance: MeshInstance3D

func _init() -> void:
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.6
	pm.bounce = 0.1
	physics_material_override = pm

## `material` lets tests/tools skip the wood shader (null => wood by id).
func build(def: MazeDefinition, wood_id: String = "oak", material: Material = null) -> void:
	for c in get_children():
		c.queue_free()
		remove_child(c)
	definition = def
	geo = MazeGeometryBuilder.build(def)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = geo["mesh"]
	mesh_instance.material_override = material if material else CosmeticsDB.wood_material(wood_id)
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mesh_instance)
	for b in geo["boxes"]:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b["size"]
		cs.shape = shape
		cs.position = b["center"]
		add_child(cs)
	var faces: PackedVector3Array = geo["hole_faces"]
	if faces.size() > 0:
		var cs2 := CollisionShape3D.new()
		var cp := ConcavePolygonShape3D.new()
		cp.backface_collision = true
		cp.set_faces(faces)
		cs2.shape = cp
		add_child(cs2)
	finish_instance = MeshInstance3D.new()
	finish_instance.mesh = geo["finish_mesh"]
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.05, 0.04, 0.035)
	fm.roughness = 0.9
	finish_instance.material_override = fm
	finish_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(finish_instance)

func start_local() -> Vector3:
	return geo["start"]

func is_over_hole(local: Vector3) -> bool:
	for h in geo["holes"]:
		var c: Vector3 = h["center"]
		if Vector2(local.x - c.x, local.z - c.z).length() < float(h["radius"]):
			return true
	return false

func is_outside(local: Vector3, margin: float = 0.0) -> bool:
	var e: Vector2 = geo["half_extent"]
	return absf(local.x) > e.x + margin or absf(local.z) > e.y + margin

func at_finish(local: Vector3) -> bool:
	var f: Vector3 = geo["finish"]
	return Vector2(local.x - f.x, local.z - f.z).length() < float(geo["corridor"]) * 0.42 and absf(local.y) < MazeGeometryBuilder.MARBLE_RADIUS * 1.6

func debug_collision_shapes(visible_flag: bool) -> void:
	# Toggles a translucent overlay of the collision boxes (maze debugger).
	var existing := get_node_or_null("DebugBoxes")
	if existing:
		existing.queue_free()
	if not visible_flag:
		return
	var root := Node3D.new()
	root.name = "DebugBoxes"
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.9, 0.3, 0.25)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for b in geo["boxes"]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b["size"]
		mi.mesh = bm
		mi.position = b["center"]
		mi.material_override = mat
		root.add_child(mi)
	add_child(root)
