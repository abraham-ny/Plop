class_name GamepadProvider
extends InputProvider
## Left stick sets the target directly; releasing the stick recentres the board.

const DEADZONE := 0.12
var _was_active := false

func update(_delta: float, target: Vector2) -> Vector2:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		active = false
		return target
	var dev: int = pads[0]
	var s := Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
	if s.length() > DEADZONE:
		_was_active = true
		active = true
		return (s * ((s.length() - DEADZONE) / (1.0 - DEADZONE))).limit_length(1.0)
	active = false
	if _was_active:
		_was_active = false
		return Vector2.ZERO
	return target
