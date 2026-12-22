class_name CameraRig
extends Node3D
## Configurable camera manager. Purely visual: reads the marble/board transforms, never affects
## physics or input. Runs in _process using interpolated transforms.

enum Mode { FIXED, FOLLOW, SPRING, DYNAMIC, OVERHEAD, CINEMATIC, BOARD_VIEW }

var camera: Camera3D
var mode: int = Mode.FOLLOW
var board: Node3D
var marble: Node3D
var board_half := Vector2(3, 3)

var distance_scale := 1.0
var height := 0.0
var pitch_deg := 62.0
var yaw_deg := 0.0
var roll_deg := 0.0
var smoothing := 4.0
var follow_strength := 0.6
var auto_zoom := true
var tilt_follow := 0.25
var rotation_sensitivity := 1.0

var _focus := Vector3.ZERO
var _focus_vel := Vector3.ZERO
var _dist := 8.0
var _t := 0.0
var _manual_yaw := 0.0

func _init() -> void:
	camera = Camera3D.new()
	camera.fov = 40.0
	camera.near = 0.05
	camera.far = 200.0
	add_child(camera)

func apply_prefs() -> void:
	mode = int(Prefs.get_value("camera/mode"))
	distance_scale = Prefs.get_value("camera/distance_scale")
	height = Prefs.get_value("camera/height")
	pitch_deg = Prefs.get_value("camera/pitch")
	yaw_deg = Prefs.get_value("camera/yaw")
	roll_deg = Prefs.get_value("camera/roll")
	smoothing = Prefs.get_value("camera/smoothing")
	follow_strength = Prefs.get_value("camera/follow_strength")
	auto_zoom = Prefs.get_value("camera/auto_zoom")
	tilt_follow = Prefs.get_value("camera/tilt_follow") if not Prefs.get_value("camera/orientation_board") else 1.0
	rotation_sensitivity = Prefs.get_value("camera/rotation_sensitivity")

func fit_distance(aspect: float, pitch_rad: float) -> float:
	var tan_half := tan(deg_to_rad(camera.fov) * 0.5)
	var vfov_half_extent := maxf(board_half.y * sin(pitch_rad) + 0.3, board_half.x / maxf(aspect, 0.5))
	return (vfov_half_extent * 1.25) / tan_half

func snap() -> void:
	_focus = _desired_focus()
	_focus_vel = Vector3.ZERO
	_update(0.0, true)

func _marble_pos() -> Vector3:
	if marble == null:
		return Vector3.ZERO
	return marble.global_position

func _desired_focus() -> Vector3:
	var center := Vector3(0, height, -board_half.y * 0.08 if mode == Mode.BOARD_VIEW else 0.0)
	match mode:
		Mode.FOLLOW, Mode.SPRING:
			return center.lerp(_marble_pos(), minf(1.0, follow_strength + 0.4))
		Mode.DYNAMIC:
			var mp := _marble_pos()
			var edge := clampf(1.0 - mp.length() / maxf(board_half.length(), 0.1), 0.0, 1.0)
			return center.lerp(mp, 0.35 + 0.4 * (1.0 - edge))
		_:
			return center

func _process(delta: float) -> void:
	_update(delta, false)

func _update(delta: float, instant: bool) -> void:
	_t += delta
	var vp := get_viewport()
	var aspect := 1.78
	if vp:
		var s := vp.get_visible_rect().size
		aspect = s.x / maxf(s.y, 1.0)
	var pitch := deg_to_rad(pitch_deg)
	var yaw := deg_to_rad(yaw_deg) + _manual_yaw
	var fit := 0.0
	var want_dist := 0.0
	match mode:
		Mode.OVERHEAD:
			pitch = deg_to_rad(89.0)
			yaw = 0.0
			want_dist = fit_distance(aspect, pitch) * distance_scale
		Mode.CINEMATIC:
			pitch = deg_to_rad(48.0 + 6.0 * sin(_t * 0.17))
			yaw = _t * 0.06
			want_dist = fit_distance(aspect, pitch) * (0.95 + 0.08 * sin(_t * 0.23)) * distance_scale
		Mode.BOARD_VIEW:
			# Chase-cam style: the player "stands" at the near edge and sees the whole board at a low angle.
			pitch = deg_to_rad(33.0)
			var th := tan(deg_to_rad(camera.fov) * 0.5)
			want_dist = maxf(fit_distance(aspect, pitch), board_half.x * 1.3 / (aspect * th)) * 1.5 * distance_scale
		Mode.FIXED:
			want_dist = fit_distance(aspect, pitch) * distance_scale
		_:
			fit = fit_distance(aspect, pitch)
			var zoom := 0.5 if mode != Mode.DYNAMIC else 0.6
			want_dist = fit * zoom * distance_scale
			if auto_zoom and marble:
				var spd: float = (marble as RigidBody3D).linear_velocity.length() if marble is RigidBody3D else 0.0
				want_dist *= 1.0 + clampf(spd * 0.06, 0.0, 0.25)
	var goal := _desired_focus()
	if instant:
		_focus = goal
		_dist = want_dist
	elif mode == Mode.SPRING:
		# under-damped spring: follows with a soft lag and a hint of overshoot
		var k := 18.0 * follow_strength + 4.0
		var c := 2.0 * 0.8 * sqrt(k)
		_focus_vel += ((goal - _focus) * k - _focus_vel * c) * delta
		_focus += _focus_vel * delta
		_dist = lerpf(_dist, want_dist, 1.0 - exp(-smoothing * delta))
	else:
		var a := 1.0 - exp(-smoothing * delta)
		_focus = _focus.lerp(goal, a)
		_dist = lerpf(_dist, want_dist, a)
	var tilt_basis := Basis.IDENTITY
	if board and tilt_follow > 0.0 and mode != Mode.OVERHEAD:
		var e := board.basis.get_euler()
		tilt_basis = Basis.from_euler(e * tilt_follow)
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var offset := tilt_basis * dir * _dist
	camera.global_position = _focus + offset
	var up := Vector3.UP if mode != Mode.OVERHEAD else Vector3(0, 0, -1)
	camera.look_at(_focus, tilt_basis * up)
	if roll_deg != 0.0:
		camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(roll_deg))
	var im := get_node_or_null("/root/InputManager")
	if im:
		im.camera_yaw = yaw

func cycle_mode() -> void:
	mode = (mode + 1) % 7
