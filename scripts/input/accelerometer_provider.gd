class_name AccelerometerProvider
extends InputProvider
## Phone-tilt steering.
## - The ACCELEROMETER measures gravity direction => absolute, but noisy and disturbed by hand shake.
## - The GYROSCOPE measures angular *velocity* => smooth but drifts when integrated.
## A complementary filter integrates the gyro and slowly corrects it towards the accelerometer
## inclination, so the two sensors are used for what each is good at (not interchangeably).

const G := 9.81
var sensitivity: float = 1.0
var smoothing: float = 0.6            ## 0..1, higher = smoother (slower)
var invert_x := false
var invert_y := false
var range_deg: float = 22.0           ## device tilt that maps to full board tilt
var correction: float = 0.03          ## accel weight per tick in the complementary filter

var _est := Vector2.ZERO              ## estimated device tilt (rad): x right-down, y near-edge-down
var _offset := Vector2.ZERO           ## calibration baseline
var _out := Vector2.ZERO
var _init_done := false

static func accel_angles(a: Vector3) -> Vector2:
	# at rest accel = +up in device frame. right edge down => a.x < 0 ; near (bottom) edge down => a.y > 0
	return Vector2(asin(clampf(-a.x / G, -1.0, 1.0)), asin(clampf(a.y / G, -1.0, 1.0)))

## Pure filter step (unit-testable): returns the new estimate.
static func fuse(est: Vector2, gyro: Vector3, accel: Vector3, dt: float, alpha: float) -> Vector2:
	var gyro_est := est + Vector2(gyro.y, gyro.x) * dt
	return gyro_est.lerp(accel_angles(accel), alpha)

func recenter() -> void:
	_offset = _est

func update(delta: float, target: Vector2) -> Vector2:
	var a := Input.get_accelerometer()
	if a == Vector3.ZERO:
		active = false
		return target
	var gyro := Input.get_gyroscope()
	if not _init_done:
		_est = accel_angles(a)
		_offset = _est
		_init_done = true
	var alpha: float = 1.0 if gyro == Vector3.ZERO and false else correction
	_est = fuse(_est, gyro, a, delta, alpha)
	var rel := (_est - _offset) / deg_to_rad(range_deg) * sensitivity
	if invert_x:
		rel.x = -rel.x
	if invert_y:
		rel.y = -rel.y
	rel = rel.limit_length(1.0)
	_out = _out.lerp(rel, 1.0 - smoothing * 0.9)
	active = true
	return _out
