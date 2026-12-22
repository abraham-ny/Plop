extends Node
## Autoload. Owns all input providers and exposes ONE normalised target tilt to gameplay.
## Gameplay never talks to a device directly.

signal target_changed(target: Vector2)

var providers: Array[InputProvider] = []
var mouse := MouseProvider.new()
var keyboard := KeyboardProvider.new()
var gamepad := GamepadProvider.new()
var touch := TouchProvider.new()
var accel := AccelerometerProvider.new()

var target: Vector2 = Vector2.ZERO
var active: bool = false
var enabled: bool = false          ## gameplay enables this when a level is running
var scheme: int = 0                # 0 mouse/touch tilt, 1 keyboard moves marble, 2 keyboard tilts board
var camera_yaw: float = 0.0        ## radians; steering is rotated so "up on screen" stays "away"
var override_target: Variant = null  ## replay / tests

func _ready() -> void:
	process_priority = -20
	var mobile := OS.has_feature("mobile")
	if not mobile:
		providers = [mouse, keyboard, gamepad]
	else:
		providers = [touch, accel]
	apply_prefs()
	Prefs.changed.connect(func(_k): apply_prefs())

func apply_prefs() -> void:
	scheme = int(Prefs.get_value("controls/scheme"))
	mouse.sensitivity = Prefs.get_value("controls/mouse_sensitivity")
	mouse.invert_x = Prefs.get_value("controls/invert_x")
	mouse.invert_y = Prefs.get_value("controls/invert_y")
	touch.sensitivity = mouse.sensitivity
	touch.invert_x = mouse.invert_x
	touch.invert_y = mouse.invert_y
	accel.sensitivity = Prefs.get_value("controls/accel_sensitivity")
	accel.smoothing = Prefs.get_value("controls/accel_smoothing")
	accel.invert_x = Prefs.get_value("controls/accel_invert_x")
	accel.invert_y = Prefs.get_value("controls/accel_invert_y")

func _input(event: InputEvent) -> void:
	if not enabled:
		return
	for p in providers:
		if p == mouse and scheme != 0:
			continue  # keyboard schemes ignore the mouse entirely
		p.handle_event(event)

func reset() -> void:
	target = Vector2.ZERO
	mouse.release()
	for p in providers:
		p.recenter()

func recenter() -> void:
	target = Vector2.ZERO
	accel.recenter()

## Called from gameplay's physics tick. Returns the steering target in board space.
func poll(delta: float) -> Vector2:
	if override_target != null:
		target = override_target
		active = true
		return target
	if not enabled:
		return target
	active = false
	if scheme == 1:
		# marble-key scheme: the board stays level; gameplay pushes the marble with marble_vector()
		target = Vector2.ZERO
		active = marble_vector().length() > 0.03
		return target
	var touching := touch.active
	for p in providers:
		if p == accel and (touching or not Prefs.get_value("controls/accelerometer")):
			continue  # manual touch override beats sensors; sensors are opt-in
		if p == mouse and scheme != 0:
			continue
		if p == keyboard and scheme != 2:
			continue
		if p == gamepad and not Prefs.get_value("controls/gamepad"):
			continue
		target = p.update(delta, target)
		active = active or p.active
	target_changed.emit(target)
	return target

## Rotates device-space input into board space when the camera is yawed (world-relative steering).
func to_board_space(t: Vector2) -> Vector2:
	if is_zero_approx(camera_yaw):
		return t
	return t.rotated(-camera_yaw)

## Direction keys / left stick as a push direction for the "move marble" scheme (x right, y toward viewer).
func marble_vector() -> Vector2:
	if scheme != 1 or not enabled:
		return Vector2.ZERO
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1.0
	if v == Vector2.ZERO and Prefs.get_value("controls/gamepad"):
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			var s := Vector2(Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_X), Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_Y))
			if s.length() > 0.15:
				return s.limit_length(1.0)
	return v.normalized() if v != Vector2.ZERO else v
