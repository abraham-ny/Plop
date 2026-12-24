extends Node
## Autoload. Owns all input providers and exposes ONE normalised result to gameplay:
##  - poll()          -> board target tilt (-1..1) for schemes that tilt the board
##  - marble_vector() -> push direction (length 0..1) for schemes that push the marble
## Gameplay never talks to a device directly.
##
## Control schemes (Prefs "controls/scheme"):
##   0 pointer: mouse drag / one-finger drag tilts the board
##   1 marble:  arrow keys / WASD / left stick, or a floating touch stick, push the marble
##   2 keys:    arrow keys / WASD tilt the board
##   3 device tilt -> tilts the board
##   4 device tilt -> pushes the marble

signal target_changed(target: Vector2)

const SCHEME_POINTER := 0
const SCHEME_MARBLE_KEYS := 1
const SCHEME_KEYS_BOARD := 2
const SCHEME_TILT_BOARD := 3
const SCHEME_TILT_MARBLE := 4

var providers: Array[InputProvider] = []
var mouse := MouseProvider.new()
var keyboard := KeyboardProvider.new()
var gamepad := GamepadProvider.new()
var touch := TouchProvider.new()
var accel := AccelerometerProvider.new()

var target: Vector2 = Vector2.ZERO
var active: bool = false
var enabled: bool = false          ## gameplay enables this when a level is running
var scheme: int = 0
var camera_yaw: float = 0.0        ## radians; steering is rotated so "up on screen" stays "away"
var override_target: Variant = null  ## replay / tests
var mobile := false
var _tilt_vec := Vector2.ZERO

func _ready() -> void:
	process_priority = -20
	mobile = UiKit.is_touch()
	providers.assign([touch, accel] if mobile else [mouse, keyboard, gamepad, touch, accel])
	apply_prefs()
	Prefs.changed.connect(func(_k): apply_prefs())

func apply_prefs() -> void:
	scheme = clampi(int(Prefs.get_value("controls/scheme")), 0, 4)
	mouse.sensitivity = Prefs.get_value("controls/mouse_sensitivity")
	mouse.invert_x = Prefs.get_value("controls/invert_x")
	mouse.invert_y = Prefs.get_value("controls/invert_y")
	touch.sensitivity = mouse.sensitivity
	touch.invert_x = mouse.invert_x
	touch.invert_y = mouse.invert_y
	touch.stick_mode = scheme == SCHEME_MARBLE_KEYS
	accel.sensitivity = Prefs.get_value("controls/accel_sensitivity")
	accel.smoothing = Prefs.get_value("controls/accel_smoothing")
	accel.invert_x = Prefs.get_value("controls/accel_invert_x")
	accel.invert_y = Prefs.get_value("controls/accel_invert_y")
	accel.range_deg = Prefs.get_value("controls/accel_range")
	accel.use_gyro = Prefs.get_value("controls/use_gyro")

func uses_device_tilt() -> bool:
	return scheme == SCHEME_TILT_BOARD or scheme == SCHEME_TILT_MARBLE

func pushes_marble() -> bool:
	return scheme == SCHEME_MARBLE_KEYS or scheme == SCHEME_TILT_MARBLE

# Release events are always forwarded (even when a UI control consumed the press), so a finger or
# mouse button released over a button can never leave a steering gesture "stuck".
func _input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch and not event.pressed) or (event is InputEventMouseButton and not event.pressed):
		_forward(event)

# Presses and drags only reach the providers if no UI control handled them first.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch and not event.pressed) and not (event is InputEventMouseButton and not event.pressed):
		_forward(event)

func _forward(event: InputEvent) -> void:
	if not enabled:
		return
	for p in providers:
		if p == mouse and (scheme != SCHEME_POINTER or mobile):
			continue  # keyboard/tilt schemes ignore the mouse; on phones touch is used instead
		if p == touch and (scheme == SCHEME_TILT_MARBLE):
			continue
		p.handle_event(event)

func reset() -> void:
	target = Vector2.ZERO
	_tilt_vec = Vector2.ZERO
	mouse.release()
	touch.release()
	for p in providers:
		p.recenter()  # also calibrates device tilt to however the phone is held right now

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
	match scheme:
		SCHEME_MARBLE_KEYS:
			target = Vector2.ZERO  # board stays level; gameplay pushes the marble with marble_vector()
			active = marble_vector().length() > 0.03
		SCHEME_TILT_MARBLE:
			target = Vector2.ZERO
			_tilt_vec = accel.update(delta, Vector2.ZERO)
			active = _tilt_vec.length() > 0.08
		SCHEME_TILT_BOARD:
			if touch.active:  # a finger on the screen overrides the sensors (manual override)
				target = touch.update(delta, target)
				active = true
			else:
				target = accel.update(delta, target)
				active = accel.active
		_:
			for p in providers:
				if p == mouse and mobile:
					continue
				if p == keyboard and scheme != SCHEME_KEYS_BOARD:
					continue
				if p == mouse and scheme != SCHEME_POINTER:
					continue
				if p == accel:
					continue
				if p == touch and scheme == SCHEME_KEYS_BOARD:
					continue
				target = p.update(delta, target)
				active = active or p.active
	target_changed.emit(target)
	return target

## Push direction for marble schemes (x right, y toward viewer), length 0..1.
func marble_vector() -> Vector2:
	if not enabled:
		return Vector2.ZERO
	if scheme == SCHEME_TILT_MARBLE:
		return _tilt_vec if _tilt_vec.length() > 0.08 else Vector2.ZERO
	if scheme != SCHEME_MARBLE_KEYS:
		return Vector2.ZERO
	var sv := touch.stick_vector()
	if sv != Vector2.ZERO:
		return sv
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

## Rotates device-space input into board space when the camera is yawed (world-relative steering).
func to_board_space(t: Vector2) -> Vector2:
	if is_zero_approx(camera_yaw):
		return t
	return t.rotated(-camera_yaw)
