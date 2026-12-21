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
		if p == keyboard and not Prefs.get_value("controls/keyboard"):
			continue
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
	var touching := touch.active
	for p in providers:
		if p == accel and (touching or not Prefs.get_value("controls/accelerometer")):
			continue  # manual touch override beats sensors; sensors are opt-in
		if p == keyboard and not Prefs.get_value("controls/keyboard"):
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
	return t.rotated(camera_yaw)
