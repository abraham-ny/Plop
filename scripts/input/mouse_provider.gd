class_name MouseProvider
extends InputProvider
## Hold left mouse button and move to tilt. Release to stop changing the target.

const PIXELS_FOR_FULL_TILT := 320.0

var sensitivity: float = 1.0
var invert_x: bool = false
var invert_y: bool = false
var _held := false
var _pending := Vector2.ZERO

func handle_event(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_held = event.pressed
		active = _held
		if _held:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and _held:
		_pending += event.relative

func update(_delta: float, target: Vector2) -> Vector2:
	if _pending != Vector2.ZERO:
		var d := _pending / PIXELS_FOR_FULL_TILT * sensitivity
		if invert_x:
			d.x = -d.x
		if invert_y:
			d.y = -d.y
		target += d
		_pending = Vector2.ZERO
		target = Vector2(clampf(target.x, -1.0, 1.0), clampf(target.y, -1.0, 1.0))
	return target

func release() -> void:
	_held = false
	active = false
	_pending = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
