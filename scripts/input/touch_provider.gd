class_name TouchProvider
extends InputProvider
## One-finger drag behaves like the mouse (relative). Also acts as the manual override over sensors.

const PIXELS_FOR_FULL_TILT := 260.0
var sensitivity: float = 1.0
var invert_x := false
var invert_y := false
var _pending := Vector2.ZERO
var _touching := false

func handle_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_touching = event.pressed
		active = _touching
	elif event is InputEventScreenDrag and _touching:
		_pending += event.relative

func update(_delta: float, target: Vector2) -> Vector2:
	if _pending != Vector2.ZERO:
		var d := _pending / PIXELS_FOR_FULL_TILT * sensitivity
		if invert_x:
			d.x = -d.x
		if invert_y:
			d.y = -d.y
		target = (target + d).clamp(Vector2(-1, -1), Vector2(1, 1))
		_pending = Vector2.ZERO
	return target
