extends Node
## Autoload. Typed settings store layered over SaveManager (persists between sessions).

signal changed(key: String)

const DEFAULTS := {
	"graphics/preset": "medium", "graphics/msaa": 2, "graphics/shadows": 2, "graphics/ssao": true,
	"graphics/reflections": 2, "graphics/render_scale": 1.0, "graphics/taa": false, "graphics/vsync": true,
	"graphics/fullscreen": false,
	"camera/mode": 2, "camera/distance_scale": 1.0, "camera/height": 0.0, "camera/pitch": 62.0,
	"camera/yaw": 0.0, "camera/roll": 0.0, "camera/smoothing": 4.0, "camera/follow_strength": 0.6,
	"camera/auto_zoom": true, "camera/tilt_follow": 0.25, "camera/orientation_board": false,
	"camera/rotation_sensitivity": 1.0,
	"controls/mouse_sensitivity": 1.0, "controls/invert_x": false, "controls/invert_y": false,
	"controls/scheme": 0, "controls/keyboard": true, "controls/gamepad": true, "controls/touch": true,
	"controls/accel_range": 22.0, "controls/use_gyro": true, "controls/accel_sensitivity": 1.0, "controls/accel_smoothing": 0.6,
	"controls/accel_invert_x": false, "controls/accel_invert_y": false,
	"audio/master": 0.8, "audio/effects": 1.0, "audio/ui": 0.7, "audio/ambient": 0.6, "audio/music": 0.0,
	"gameplay/max_tilt": 14.0, "gameplay/board_weight": 1.6, "gameplay/tilt_acceleration": 75.0,
	"gameplay/angular_damping": 0.85, "gameplay/max_angular_velocity": 55.0, "gameplay/return_to_neutral": 0.0,
	"gameplay/marble_key_accel": 4.0, "gameplay/show_timer": true, "gameplay/assist_hint": false,
	"interface/ui_scale": 1.0, "accessibility/high_contrast": false, "accessibility/reduce_motion": false, "accessibility/large_ui": false,
	"privacy/telemetry": false,
	"online/enabled": true, "online/updates": true,
}

func get_value(key: String, fallback: Variant = null) -> Variant:
	var s: Dictionary = SaveManager.data["settings"]
	if s.has(key):
		return s[key]
	if DEFAULTS.has(key):
		return DEFAULTS[key]
	return fallback

func set_value(key: String, value: Variant) -> void:
	SaveManager.data["settings"][key] = value
	changed.emit(key)
	SaveManager.save_soon()

func reset_to_defaults() -> void:
	SaveManager.data["settings"] = {}
	changed.emit("*")
	SaveManager.save_soon()
