extends Node3D
## Internal maze debugger: pick algorithm/seed/difficulty/type/parameters, preview the 3D board,
## show the solution path, collision boxes and holes, validate, export, and play-test.
## Launch from the home screen (debug builds) or:  godot -- --debugger

var board: MazeBoard
var cam: Camera3D
var def: MazeDefinition
var cfg: Dictionary = {}
var params: Dictionary = {}
var info: Label
var path_node: Node3D
var show_path := true
var show_coll := false
var yaw := 0.6
var pitch := 55.0
var dist := 12.0
var level := 20
var seed_v := 1234
var algo := "recursive_backtracker"
var mtype := "carved"

func _ready() -> void:
	var we := WorldEnvironment.new()
	we.environment = GraphicsManager.build_environment()
	add_child(we)
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-55, -30, 0)
	GraphicsManager.configure_light(l)
	add_child(l)
	cam = Camera3D.new()
	add_child(cam)
	_build_ui()
	params = DifficultyProfile.for_level(level).params.duplicate()
	generate()

func _build_ui() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	var root := Control.new()
	root.theme = UiKit.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cl.add_child(root)
	var pc := PanelContainer.new()
	pc.position = Vector2(12, 12)
	root.add_child(pc)
	var v := VBoxContainer.new()
	pc.add_child(v)
	v.add_child(UiKit.label("Maze debugger", 22))
	var ob := OptionButton.new()
	for a in MazeGenerator.ALGORITHMS:
		ob.add_item(a)
	ob.item_selected.connect(func(i: int): algo = MazeGenerator.ALGORITHMS[i])
	v.add_child(ob)
	var tb := OptionButton.new()
	tb.add_item("carved")
	tb.add_item("raised")
	tb.item_selected.connect(func(i: int): mtype = ["carved", "raised"][i])
	v.add_child(tb)
	var row := HBoxContainer.new()
	row.add_child(UiKit.label("Seed", 15))
	var sb := SpinBox.new()
	sb.min_value = 0
	sb.max_value = 4294967295
	sb.value = seed_v
	sb.value_changed.connect(func(x: float): seed_v = int(x))
	row.add_child(sb)
	v.add_child(row)
	var row2 := HBoxContainer.new()
	row2.add_child(UiKit.label("Difficulty", 15))
	var db := SpinBox.new()
	db.min_value = 1
	db.max_value = 2000
	db.value = level
	db.value_changed.connect(func(x: float):
		level = int(x)
		params = DifficultyProfile.for_level(level).params.duplicate()
		generate())
	row2.add_child(db)
	v.add_child(row2)
	for k in DifficultyProfile.PARAM_KEYS:
		var r := HBoxContainer.new()
		var lb := UiKit.label(k, 13)
		lb.custom_minimum_size.x = 140
		r.add_child(lb)
		r.add_child(UiKit.slider(0.0, 1.0, 0.01, float(params.get(k, 0.5)), func(x: float): params[k] = x))
		v.add_child(r)
	v.add_child(UiKit.button("Generate", generate))
	v.add_child(UiKit.button("Next seed", func():
		seed_v += 1
		sb.value = seed_v
		generate()))
	v.add_child(UiKit.button("Toggle solution path", func():
		show_path = not show_path
		_draw_path()))
	v.add_child(UiKit.button("Toggle collision boxes", func():
		show_coll = not show_coll
		board.debug_collision_shapes(show_coll)))
	v.add_child(UiKit.button("Export JSON", _export))
	v.add_child(UiKit.button("Play-test", func():
		Game.play({"mode": "debug", "config": cfg, "definition": def.to_dict(), "label": "Debug maze"})))
	v.add_child(UiKit.button("Back", Game.go_home))
	info = UiKit.label("", 13, Color(0.6, 1.0, 0.7))
	info.position = Vector2(12, 640)
	info.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	info.position = Vector2(340, -90)
	root.add_child(info)

func generate() -> void:
	var p := DifficultyProfile.for_level(level)
	p.params = params.duplicate()
	cfg = p.make_config(seed_v, mtype, algo)
	def = MazeGenerator.generate(cfg)
	if board:
		board.queue_free()
	board = MazeBoard.new()
	add_child(board)
	board.build(def, "oak")
	board.sync_to_physics = false
	board.debug_collision_shapes(show_coll)
	dist = maxf(board.geo["half_extent"].x, board.geo["half_extent"].y) * 3.0
	_draw_path()
	var res := MazeValidator.validate(def)
	info.text = "%s  %s  %dx%d  seed %d  attempt %d\nvalid: %s %s\nsolution %d cells · dead ends %d · holes %d · boxes %d · tris %d\nsig %s" % [
		def.algorithm, def.maze_type, def.width, def.height, def.seed_value, def.attempt,
		str(res.valid), str(res.errors), def.solution.size(), SolutionPathFinder.count_dead_ends(def), def.holes.size(),
		board.geo["boxes"].size(), board.geo["triangle_count"], def.signature().substr(0, 16)]

func _draw_path() -> void:
	if path_node:
		path_node.queue_free()
	path_node = Node3D.new()
	add_child(path_node)
	if not show_path:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.9, 0.4)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, mat)
	for p in board.geo["path"]:
		im.surface_add_vertex(p + Vector3(0, 0.05, 0))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	path_node.add_child(mi)

func _export() -> void:
	var d := def.to_dict()
	d["configuration"] = cfg
	var path := "user://maze_export_%d.json" % seed_v
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "  "))
	f.close()
	info.text += "\nexported -> " + ProjectSettings.globalize_path(path)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= e.relative.x * 0.01
		pitch = clampf(pitch + e.relative.y * 0.3, 10.0, 89.0)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist *= 0.92
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist *= 1.08

func _process(_d: float) -> void:
	var p := deg_to_rad(pitch)
	cam.position = Vector3(sin(yaw) * cos(p), sin(p), cos(yaw) * cos(p)) * dist
	cam.look_at(Vector3.ZERO, Vector3.UP)
