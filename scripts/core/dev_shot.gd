extends Node
## Developer helper: waits N frames, optionally injects a tilt, saves a screenshot and quits.
var path := ""
var frames := 90
var tilt: Variant = null
var inject := ""
var _i := 0

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep working while a dialog pauses the tree

func _process(_d: float) -> void:
	_i += 1
	if tilt != null and _i == 20:
		InputManager.override_target = tilt
	if inject == "stick":  # simulate: finger down, then dragged right/up (virtual stick)
		if _i == 12:
			var t := InputEventScreenTouch.new()
			t.index = 0
			t.pressed = true
			t.position = Vector2(300, 300)
			Input.parse_input_event(t)
		if _i == 14:
			var d := InputEventScreenDrag.new()
			d.index = 0
			d.position = Vector2(390, 250)
			d.relative = Vector2(90, -50)
			Input.parse_input_event(d)
	if _i >= frames:
		var img := get_tree().root.get_viewport().get_texture().get_image()
		img.save_png(path)
		print("saved ", path, " ", img.get_size(), " window ", DisplayServer.window_get_size(), " screen ", DisplayServer.screen_get_usable_rect().size)
		get_tree().quit()
