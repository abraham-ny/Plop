class_name SettingsPanel
extends PanelContainer
## Data-driven settings dialog. Every control writes straight into Prefs (persisted).

# [key, label, type, a, b, step]   types: bool | range | choice(a = options)
const TABS := {
	"Graphics": [
		["interface/ui_scale", "Interface scale", "range", 0.7, 1.6, 0.05],
		["graphics/preset", "Preset", "choice", ["low", "medium", "high", "ultra"]],
		["graphics/msaa", "Anti-aliasing (MSAA)", "choice_idx", ["Off", "2x", "4x", "8x"]],
		["graphics/shadows", "Shadow quality", "choice_idx", ["Off", "Low", "Medium", "High"]],
		["graphics/reflections", "Reflection quality", "choice_idx", ["Low", "Medium", "High", "Ultra"]],
		["graphics/ssao", "Ambient occlusion", "bool"],
		["graphics/render_scale", "Render scale", "range", 0.5, 1.0, 0.05],
		["graphics/taa", "Temporal AA", "bool"],
		["graphics/vsync", "V-Sync", "bool"],
		["graphics/fullscreen", "Fullscreen", "bool"],
	],
	"Camera": [
		["camera/mode", "Mode", "choice_idx", ["Fixed", "Follow", "Spring follow", "Dynamic", "Overhead", "Cinematic", "Board view (first person)"]],
		["camera/distance_scale", "Distance", "range", 0.5, 1.8, 0.05],
		["camera/height", "Height offset", "range", -1.0, 2.0, 0.1],
		["camera/pitch", "Pitch", "range", 25.0, 85.0, 1.0],
		["camera/yaw", "Yaw", "range", -180.0, 180.0, 1.0],
		["camera/roll", "Roll", "range", -30.0, 30.0, 1.0],
		["camera/smoothing", "Follow smoothing", "range", 1.0, 12.0, 0.5],
		["camera/follow_strength", "Follow strength", "range", 0.0, 1.0, 0.05],
		["camera/auto_zoom", "Automatic zoom", "bool"],
		["camera/tilt_follow", "Follow board tilt", "range", 0.0, 1.0, 0.05],
		["camera/orientation_board", "Rotate with board", "bool"],
	],
	"Controls": [
		["controls/scheme", "Control scheme", "choice_idx", ["Mouse / touch drag: tilt board", "Keys / touch stick: move marble", "Keys: tilt board", "Device tilt: tilt board", "Device tilt: move marble"]],
		["controls/mouse_sensitivity", "Mouse sensitivity", "range", 0.3, 3.0, 0.05],
		["controls/invert_x", "Invert horizontal", "bool"],
		["controls/invert_y", "Invert vertical", "bool"],
		["controls/gamepad", "Gamepad", "bool"],
		["controls/accel_range", "Device tilt for full effect (°)", "range", 8.0, 45.0, 1.0],
		["controls/accel_sensitivity", "Device tilt sensitivity", "range", 0.3, 3.0, 0.05],
		["controls/accel_smoothing", "Device tilt smoothing", "range", 0.0, 1.0, 0.05],
		["controls/use_gyro", "Use gyroscope for smoothing", "bool"],
		["controls/accel_invert_x", "Invert device tilt left/right", "bool"],
		["controls/accel_invert_y", "Invert device tilt forward/back", "bool"],
	],
	"Audio": [
		["audio/master", "Master", "range", 0.0, 1.0, 0.05],
		["audio/effects", "Gameplay effects", "range", 0.0, 1.0, 0.05],
		["audio/ui", "Interface", "range", 0.0, 1.0, 0.05],
		["audio/ambient", "Ambient", "range", 0.0, 1.0, 0.05],
	],
	"Gameplay": [
		["gameplay/marble_key_accel", "Marble key acceleration", "range", 1.0, 10.0, 0.1],
		["gameplay/board_weight", "Board weight", "range", 0.8, 3.0, 0.05],
		["gameplay/tilt_acceleration", "Tilt response", "range", 30.0, 160.0, 1.0],
		["gameplay/angular_damping", "Angular damping", "range", 0.4, 1.3, 0.05],
		["gameplay/max_tilt", "Maximum tilt (°)", "range", 8.0, 22.0, 0.5],
		["gameplay/max_angular_velocity", "Max angular velocity (°/s)", "range", 20.0, 120.0, 1.0],
		["gameplay/return_to_neutral", "Return to neutral", "range", 0.0, 2.0, 0.05],
		["gameplay/show_timer", "Show timer", "bool"],
	],
	"Accessibility": [
		["accessibility/high_contrast", "High contrast HUD", "bool"],
		["accessibility/reduce_motion", "Reduce motion", "bool"],
		["accessibility/large_ui", "Large interface", "bool"],
	],
	"Privacy": [
		["privacy/telemetry", "Share anonymous gameplay telemetry", "bool"],
	],
	"Online": [
		["online/enabled", "Online features", "bool"],
		["online/updates", "Check for updates", "bool"],
	],
}

static func open(parent: Control) -> Control:
	var panel := SettingsPanel.new()
	var vs := parent.get_viewport().get_visible_rect().size  # never taller/wider than the (scaled) screen
	panel.custom_minimum_size = Vector2(minf(620.0, vs.x * 0.92), minf(460.0, vs.y * 0.92))
	var root := UiKit.center_overlay(parent, panel, 0.55)
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	panel.root = root
	return root

var root: Control

func _init() -> void:
	custom_minimum_size = Vector2(620, 460)
	var v := VBoxContainer.new()
	add_child(v)
	var head := HBoxContainer.new()
	head.add_child(UiKit.label("Settings", 28))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(UiKit.button("Close", func(): root.queue_free()))
	v.add_child(head)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	for tab_name in TABS:
		var scroll := ScrollContainer.new()
		scroll.name = tab_name
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 24)
		grid.add_theme_constant_override("v_separation", 10)
		scroll.add_child(grid)
		for row in TABS[tab_name]:
			_add_row(grid, row)
		tabs.add_child(scroll)
	v.add_child(UiKit.button("Reset to defaults", func():
		Prefs.reset_to_defaults()
		root.queue_free()))

func _add_row(grid: GridContainer, row: Array) -> void:
	var key: String = row[0]
	var l := UiKit.label(row[1], 17)
	l.custom_minimum_size.x = 240
	grid.add_child(l)
	var cur = Prefs.get_value(key)
	match row[2]:
		"bool":
			var c := CheckBox.new()
			c.button_pressed = bool(cur)
			c.toggled.connect(func(v: bool): Prefs.set_value(key, v))
			grid.add_child(c)
		"range":
			var s := UiKit.slider(row[3], row[4], row[5], float(cur), func(v: float): Prefs.set_value(key, v))
			grid.add_child(s)
		"choice":
			var o := OptionButton.new()
			for opt in row[3]:
				o.add_item(opt)
			o.selected = (row[3] as Array).find(str(cur))
			o.item_selected.connect(func(i: int):
				if key == "graphics/preset":
					GraphicsManager.apply_preset(row[3][i])
				else:
					Prefs.set_value(key, row[3][i]))
			grid.add_child(o)
		"choice_idx":
			var o2 := OptionButton.new()
			for opt in row[3]:
				o2.add_item(opt)
			o2.selected = clampi(int(cur), 0, (row[3] as Array).size() - 1)
			o2.item_selected.connect(func(i: int): Prefs.set_value(key, i))
			grid.add_child(o2)
