class_name AccelerometerProvider
extends InputProvider
## Phone-tilt steering.
## - The ACCELEROMETER measures the gravity direction => absolute inclination, but noisy and shaken by the hand.
## - The GYROSCOPE measures angular *velocity* => smooth, but drifts when integrated.
## A complementary filter integrates the gyro and slowly pulls the result towards the accelerometer
## inclination, so each sensor is used for what it is good at.
##
## Sensor sign conventions differ between platforms/engine versions, and this could not be verified on
## hardware yet, so the provider self-checks instead of assuming:
##  * accelerometer: when the screen faces up its z reading should be positive; if it is negative the
##    whole vector is flipped (`accel_sign`).
##  * gyroscope: the integrated gyro and the accelerometer must agree on the direction of motion;
##    if they persistently disagree the gyro sign is flipped (`gyro_sign`).
## Invert toggles in Settings remain as a manual override.

const G := 9.81
var sensitivity: float = 1.0
var smoothing: float = 0.6            ## 0..1, higher = smoother (slower)
var invert_x := false
var invert_y := false
var range_deg: float = 22.0           ## device tilt that maps to full board tilt / full marble push
var correction: float = 0.03          ## accel weight per tick in the complementary filter
var use_gyro := true

var accel_sign: float = 1.0
var gyro_sign: float = 1.0
var _est := Vector2.ZERO              ## estimated device tilt (rad): x right-edge-down, y near-edge-down
var _offset := Vector2.ZERO           ## calibration baseline
var _out := Vector2.ZERO
var _init_done := false
var _prev_acc := Vector2.ZERO
var _corr := 0.0
var _motion := 0.0

static func accel_angles(a: Vector3) -> Vector2:
	# at rest accel = +up in device frame. right edge down => a.x < 0 ; near (bottom) edge down => a.y > 0
	return Vector2(asin(clampf(-a.x / G, -1.0, 1.0)), asin(clampf(a.y / G, -1.0, 1.0)))

## Pure filter step (unit-testable): returns the new estimate.
static func fuse(est: Vector2, gyro: Vector3, accel: Vector3, dt: float, alpha: float) -> Vector2:
	var gyro_est := est + Vector2(gyro.y, gyro.x) * dt
	return gyro_est.lerp(accel_angles(accel), alpha)

## Pure: decides the gyro sign from accumulated agreement between gyro motion and accelerometer motion.
## `corr` = sum(accel_delta . gyro_step), `motion` = sum(|accel_delta|). Returns 0 while undecided.
static func decide_gyro_sign(corr: float, motion: float) -> float:
	if motion < 0.5 or absf(corr) < 0.03:
		return 0.0
	return signf(corr)

func recenter() -> void:
	_offset = _est

func _read_accel() -> Vector3:
	var a := Input.get_accelerometer()
	if a == Vector3.ZERO:
		return a
	if absf(a.z) > 4.0:               # held roughly screen-up: z must be positive in our convention
		accel_sign = 1.0 if a.z > 0.0 else -1.0
	return a * accel_sign

## Estimated, calibrated device tilt in -1..1 (right-down, near-down). Zero if no sensor.
func update(delta: float, target: Vector2) -> Vector2:
	var a := _read_accel()
	if a == Vector3.ZERO:
		active = false
		return target
	var acc := accel_angles(a)
	if not _init_done:
		_est = acc
		_offset = acc
		_prev_acc = acc
		_init_done = true
	var gyro := Input.get_gyroscope() if use_gyro else Vector3.ZERO
	if gyro != Vector3.ZERO:
		var step := Vector2(gyro.y, gyro.x) * delta
		_corr += (acc - _prev_acc).dot(step)
		_motion += (acc - _prev_acc).length()
		var s := decide_gyro_sign(_corr, _motion)
		if s != 0.0:
			gyro_sign = s
			_corr = 0.0
			_motion = 0.0
		_est = fuse(_est, gyro * gyro_sign, a, delta, correction)
	else:
		_est = _est.lerp(acc, 0.35)   # no gyro: just low-pass the accelerometer
	_prev_acc = acc
	var rel := (_est - _offset) / deg_to_rad(range_deg) * sensitivity
	if invert_x:
		rel.x = -rel.x
	if invert_y:
		rel.y = -rel.y
	rel = rel.limit_length(1.0)
	_out = _out.lerp(rel, 1.0 - smoothing * 0.9)
	active = true
	return _out

func has_sensor() -> bool:
	return Input.get_accelerometer() != Vector3.ZERO
