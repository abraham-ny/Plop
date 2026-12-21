class_name BoardController
extends Node
## Gives the board the feel of a heavy wooden tray. A damped second-order system drives the
## board angles towards the player's target inclination: it accelerates, builds momentum,
## overshoots very slightly and settles. Runs in the physics step so the AnimatableBody3D's
## collision geometry moves exactly with the visual.

signal tilt_changed(tilt: Vector2)  ## actual normalised inclination (-1..1 per axis)

@export var max_tilt_deg: float = 14.0
@export var mass_feel: float = 1.6              ## heavier => slower to accelerate
@export var tilt_acceleration: float = 75.0     ## spring stiffness towards target
@export_range(0.2, 1.5) var angular_damping: float = 0.85  ## damping ratio (1 = critical)
@export var max_angular_velocity_deg: float = 55.0
@export var return_to_neutral: float = 0.0      ## target decay/s once input is released
@export var input_sensitivity: float = 1.0

var board: Node3D
var target: Vector2 = Vector2.ZERO               ## requested inclination, -1..1
var angle: Vector2 = Vector2.ZERO                ## radians: x = rotation about X, y = rotation about Z
var omega: Vector2 = Vector2.ZERO
var input_active: bool = false
var enabled: bool = true

func _ready() -> void:
	process_physics_priority = -10
	apply_prefs()

func apply_prefs() -> void:
	var prefs := get_node_or_null("/root/Prefs")
	if prefs == null:
		return  # unit tests / tools without autoloads keep exported defaults
	max_tilt_deg = prefs.get_value("gameplay/max_tilt", max_tilt_deg)
	mass_feel = prefs.get_value("gameplay/board_weight", mass_feel)
	tilt_acceleration = prefs.get_value("gameplay/tilt_acceleration", tilt_acceleration)
	angular_damping = prefs.get_value("gameplay/angular_damping", angular_damping)
	max_angular_velocity_deg = prefs.get_value("gameplay/max_angular_velocity", max_angular_velocity_deg)
	return_to_neutral = prefs.get_value("gameplay/return_to_neutral", return_to_neutral)
	input_sensitivity = prefs.get_value("controls/mouse_sensitivity", input_sensitivity)

func set_target(t: Vector2, active: bool) -> void:
	target = t.limit_length(1.0) if t.length() > 1.0 else t
	input_active = active

func reset() -> void:
	target = Vector2.ZERO
	angle = Vector2.ZERO
	omega = Vector2.ZERO
	_apply()

func current_tilt() -> Vector2:
	var m: float = deg_to_rad(max_tilt_deg)
	return Vector2(-angle.y / m, angle.x / m)  # (x: right-down positive, z: toward-viewer-down positive)

func _physics_process(delta: float) -> void:
	step(delta)

## Public so unit tests can drive the dynamics deterministically.
func step(delta: float) -> void:
	var m: float = deg_to_rad(max_tilt_deg)
	var tgt: Vector2 = target if enabled else Vector2.ZERO
	if enabled and not input_active and return_to_neutral > 0.0:
		target = target.move_toward(Vector2.ZERO, return_to_neutral * delta)
		tgt = target
	# target angles: rot_z = -tx * max, rot_x = +tz * max
	var goal := Vector2(tgt.y * m, -tgt.x * m)
	var k: float = tilt_acceleration
	var c: float = 2.0 * angular_damping * sqrt(k * mass_feel)
	var max_w: float = deg_to_rad(max_angular_velocity_deg)
	for i in 2:
		var acc: float = (k * (goal[i] - angle[i]) - c * omega[i]) / mass_feel
		omega[i] = clampf(omega[i] + acc * delta, -max_w, max_w)
		angle[i] += omega[i] * delta
		if absf(angle[i]) > m:
			angle[i] = signf(angle[i]) * m
			if signf(omega[i]) == signf(angle[i]):
				omega[i] = 0.0
	_apply()
	tilt_changed.emit(current_tilt())

func _apply() -> void:
	if board:
		board.basis = Basis.from_euler(Vector3(angle.x, 0.0, angle.y))
