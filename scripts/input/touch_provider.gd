class_name TouchProvider
extends InputProvider
## One finger (the first one down) steers; extra fingers are ignored so a thumb on a HUD button or a
## resting palm never tilts the board.
##  - tilt mode: relative drag tilts the board (like the desktop mouse)
##  - stick mode: a floating virtual stick; stick_vector() is a push direction for the marble

const PIXELS_FOR_FULL_TILT := 260.0
const STICK_RADIUS := 110.0  ## pixels for a full-strength push

var sensitivity: float = 1.0
var invert_x := false
var invert_y := false
var stick_mode := false       ## true while the "move marble" scheme is active
var _pending := Vector2.ZERO
var _finger := -1
var _origin := Vector2.ZERO
var _current := Vector2.ZERO

func handle_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _finger == -1:
			_finger = event.index
			_origin = event.position
			_current = event.position
			active = true
		elif not event.pressed and event.index == _finger:
			release()
	elif event is InputEventScreenDrag and event.index == _finger:
		_current = event.position
		if not stick_mode:
			_pending += event.relative

func release() -> void:
	_finger = -1
	active = false
	_pending = Vector2.ZERO
	_current = _origin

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

## Virtual stick deflection, length 0..1 (x right, y toward the viewer). Zero when not touching.
func stick_vector() -> Vector2:
	if _finger == -1:
		return Vector2.ZERO
	var v := (_current - _origin) / STICK_RADIUS
	if invert_x:
		v.x = -v.x
	if invert_y:
		v.y = -v.y
	return v.limit_length(1.0) if v.length() > 0.12 else Vector2.ZERO  # small dead zone

func stick_origin() -> Vector2:
	return _origin

func stick_current() -> Vector2:
	return _current
