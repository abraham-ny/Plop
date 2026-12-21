class_name MarblePreview
extends SubViewportContainer
## 3D inspector: drag to rotate the marble. Updates live from a marble definition.

var _vp: SubViewport
var _marble: MeshInstance3D
var _drag := false

func _init() -> void:
	stretch = true
	_vp = SubViewport.new()
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.14, 0.14, 0.15)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.5, 0.5, 0.54)
	sm.sky_horizon_color = Color(0.7, 0.7, 0.72)
	sm.ground_horizon_color = Color(0.3, 0.3, 0.32)
	sm.ground_bottom_color = Color(0.1, 0.1, 0.11)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-45, -30, 0)
	_vp.add_child(l)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 0.7)
	cam.fov = 30.0
	_vp.add_child(cam)
	_marble = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = Marble.RADIUS
	s.height = Marble.RADIUS * 2.0
	s.radial_segments = 64
	s.rings = 32
	_marble.mesh = s
	_vp.add_child(_marble)

func set_def(def: Dictionary) -> void:
	_marble.material_override = CosmeticsDB.marble_material(def)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
	elif event is InputEventMouseMotion and _drag:
		_marble.rotate_y(event.relative.x * 0.01)
		_marble.rotate_x(event.relative.y * 0.01)

func _process(delta: float) -> void:
	if not _drag:
		_marble.rotate_y(delta * 0.4)
