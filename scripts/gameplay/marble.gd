class_name Marble
extends RigidBody3D
## The player's marble: a genuine RigidBody3D. Physics constants are fixed in code so cosmetic
## marbles can never confer a competitive advantage.

signal impact(strength: float, kind: String)  ## kind: "wall" | "floor"

const RADIUS := MazeGeometryBuilder.MARBLE_RADIUS
const IMPACT_THRESHOLD := 0.45

var mesh_instance: MeshInstance3D
var speed: float = 0.0
var floor_contact: bool = false
var wall_contact: bool = false
var _prev_vel := Vector3.ZERO
var _teleport := false
var _teleport_pos := Vector3.ZERO

func _init() -> void:
	mass = 0.08
	var pm := PhysicsMaterial.new()
	pm.friction = 0.55
	pm.bounce = 0.12
	physics_material_override = pm
	linear_damp = 0.05
	angular_damp = 0.55
	continuous_cd = true
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 8
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = RADIUS
	cs.shape = sh
	add_child(cs)
	mesh_instance = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = RADIUS
	sm.height = RADIUS * 2.0
	sm.radial_segments = 64
	sm.rings = 32
	mesh_instance.mesh = sm
	add_child(mesh_instance)

func set_marble_material(mat: Material) -> void:
	mesh_instance.material_override = mat

const MAX_KEY_SPEED := 6.5

## "Move marble" control scheme: a constant acceleration while a direction is held. The marble keeps
## its momentum afterwards, so stopping means pushing the opposite way.
func apply_key_push(dir: Vector2, accel: float) -> void:
	if dir == Vector2.ZERO:
		return
	var d := Vector3(dir.x, 0.0, dir.y)
	if linear_velocity.dot(d) > MAX_KEY_SPEED:
		return
	apply_central_force(d * mass * accel)

## "Move marble" scheme: almost no rolling resistance, so the marble coasts a long way and stopping
## takes deliberate counter-steering. (Normal damping is restored for the tilt schemes.)
func set_slippery(on: bool) -> void:
	linear_damp = 0.01 if on else 0.05
	angular_damp = 0.1 if on else 0.55

## Places the marble and clears velocity (safe to call at any time).
func teleport(pos: Vector3) -> void:
	_teleport = true
	_teleport_pos = pos
	global_position = pos
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_vel = Vector3.ZERO
	reset_physics_interpolation()

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _teleport:
		_teleport = false
		state.transform = Transform3D(Basis.IDENTITY, _teleport_pos)
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		_prev_vel = Vector3.ZERO
		return
	var vel: Vector3 = state.linear_velocity
	speed = vel.length()
	floor_contact = false
	wall_contact = false
	var best := 0.0
	var best_kind := ""
	for i in state.get_contact_count():
		var n: Vector3 = state.get_contact_local_normal(i)
		var kind := "floor" if n.y > 0.6 else "wall"
		if kind == "floor":
			floor_contact = true
		else:
			wall_contact = true
		var dv: float = (vel - _prev_vel).dot(n)
		if dv > best:
			best = dv
			best_kind = kind
	if best > IMPACT_THRESHOLD:
		impact.emit(best, best_kind)
	_prev_vel = vel
