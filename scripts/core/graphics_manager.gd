extends Node
## Autoload. Graphics presets + individual settings. Nothing here requires Forward+:
## features the active renderer lacks (SSAO on Mobile/Compatibility) are simply ignored.

signal quality_changed

const PRESETS := {
	"low":    {"msaa": 0, "shadows": 0, "ssao": false, "reflections": 0, "render_scale": 0.75, "taa": false},
	"medium": {"msaa": 1, "shadows": 1, "ssao": false, "reflections": 1, "render_scale": 1.0, "taa": false},
	"high":   {"msaa": 2, "shadows": 2, "ssao": true, "reflections": 2, "render_scale": 1.0, "taa": false},
	"ultra":  {"msaa": 3, "shadows": 3, "ssao": true, "reflections": 3, "render_scale": 1.0, "taa": true},
}

func _ready() -> void:
	fit_window_to_screen()
	apply_ui_scale.call_deferred()  # the root window is still being set up during autoload _ready
	# First run on a phone/tablet: start from the Low preset so older devices stay smooth.
	if UiKit.is_touch() and not (SaveManager.data["settings"] as Dictionary).has("graphics/preset"):
		apply_preset("low")
	apply_all()
	Prefs.changed.connect(func(k: String):
		if k.begins_with("graphics/"):
			apply_all()
		if k == "*" or k == "interface/ui_scale" or k == "accessibility/large_ui":
			apply_ui_scale())

func apply_preset(name: String) -> void:
	var p: Dictionary = PRESETS.get(name, PRESETS["medium"])
	for k in p:
		Prefs.set_value("graphics/" + k, p[k])
	Prefs.set_value("graphics/preset", name)

func apply_all() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][clampi(int(Prefs.get_value("graphics/msaa")), 0, 3)]
	vp.scaling_3d_scale = clampf(float(Prefs.get_value("graphics/render_scale")), 0.5, 1.0)
	vp.use_taa = bool(Prefs.get_value("graphics/taa"))
	var sq: int = int(Prefs.get_value("graphics/shadows"))
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 8192][clampi(sq, 0, 3)], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([
		RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][clampi(sq, 0, 3)])
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if Prefs.get_value("graphics/vsync") else DisplayServer.VSYNC_DISABLED)
	var fs: bool = Prefs.get_value("graphics/fullscreen")
	if not OS.has_feature("mobile") and (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN) != fs:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED)
	quality_changed.emit()

## Configures a studio-grey void environment and key light according to current settings.
func build_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.17, 0.17, 0.18)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.46, 0.47, 0.5)
	sm.sky_horizon_color = Color(0.62, 0.62, 0.64)
	sm.ground_bottom_color = Color(0.1, 0.1, 0.11)
	sm.ground_horizon_color = Color(0.3, 0.3, 0.32)
	sm.sun_angle_max = 18.0
	sm.sun_curve = 0.2
	sky.sky_material = sm
	sky.radiance_size = [Sky.RADIANCE_SIZE_64, Sky.RADIANCE_SIZE_128, Sky.RADIANCE_SIZE_256, Sky.RADIANCE_SIZE_512][clampi(int(Prefs.get_value("graphics/reflections")), 0, 3)]
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = bool(Prefs.get_value("graphics/ssao")) and str(RenderingServer.get_rendering_device() != null) == "true"
	env.ssao_radius = 0.6
	env.ssao_intensity = 1.6
	env.glow_enabled = false
	return env

func configure_light(light: DirectionalLight3D) -> void:
	var sq: int = int(Prefs.get_value("graphics/shadows"))
	light.shadow_enabled = sq > 0
	light.shadow_blur = [0.5, 1.0, 1.5, 2.0][clampi(sq, 0, 3)]
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 18.0
	light.shadow_bias = 0.03
	light.shadow_normal_bias = 1.0
	light.light_energy = 1.25
	light.light_color = Color(1.0, 0.96, 0.9)

## The project's default window (1280x720) can be larger than a small or scaled display, pushing the
## window edges (and buttons) off screen. Clamp to the usable desktop area and centre it.
func fit_window_to_screen() -> void:
	if OS.has_feature("mobile") or OS.get_environment("PLOP_FORCE_DPI") != "" or DisplayServer.get_name() == "headless":
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	var screen := DisplayServer.window_get_current_screen()
	var usable: Rect2i = DisplayServer.screen_get_usable_rect(screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var margin := Vector2i(24, 72)  # window frame / title bar / taskbar slack
	var allowed := usable.size - margin
	var size := DisplayServer.window_get_size()
	var fitted := Vector2i(mini(size.x, allowed.x), mini(size.y, allowed.y))
	# keep 16:9 when we had to shrink, so the layout is not squashed
	if fitted != size:
		var w := mini(fitted.x, int(float(fitted.y) * 16.0 / 9.0))
		fitted = Vector2i(w, int(float(w) * 9.0 / 16.0))
	DisplayServer.window_set_size(fitted)
	DisplayServer.window_set_position(usable.position + (usable.size - fitted) / 2)

## UI is authored for a 1280x720 canvas. A phone has the same pixel count but a far higher density, so
## text and buttons would be physically tiny ("desktop site on a phone"). On touch devices the content scale is
## derived from the real screen density so one UI unit is about 0.9 dp (text ~18 dp, touch targets >= 48 dp).
## PLOP_FORCE_DPI=420 simulates a phone's density when testing on a PC.
func ui_scale_factor() -> float:
	var f := 1.0
	if UiKit.is_touch():
		var forced := OS.get_environment("PLOP_FORCE_DPI")
		var dpi: float = float(forced) if forced != "" else float(DisplayServer.screen_get_dpi())
		var density: float = clampf(dpi / 160.0, 1.0, 4.5)
		var s := DisplayServer.screen_get_size()
		var height_dp: float = float(mini(s.x, s.y)) / density
		var virtual_h: float = clampf(height_dp / 0.9, 380.0, 560.0)
		f = 720.0 / virtual_h
	f *= float(Prefs.get_value("interface/ui_scale"))
	if bool(Prefs.get_value("accessibility/large_ui")):
		f *= 1.2
	return clampf(f, 0.6, 3.0)

func apply_ui_scale() -> void:
	get_window().content_scale_factor = ui_scale_factor()
