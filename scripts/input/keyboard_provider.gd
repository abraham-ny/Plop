class_name KeyboardProvider
extends InputProvider
## WASD / arrow keys nudge the target at a fixed rate. C or Home recentres.

const RATE := 1.6
var _recenter := false

func update(delta: float, target: Vector2) -> Vector2:
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1.0
	active = dir != Vector2.ZERO
	if Input.is_key_pressed(KEY_C) or Input.is_key_pressed(KEY_HOME):
		target = target.move_toward(Vector2.ZERO, RATE * 2.0 * delta)
		active = true
	if dir != Vector2.ZERO:
		target += dir.normalized() * RATE * delta
		target = Vector2(clampf(target.x, -1.0, 1.0), clampf(target.y, -1.0, 1.0))
	return target
