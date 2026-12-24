extends Node
## Entry scene: opens the home screen (or a CLI-selected scene).
## Dev flags (after `--`): --level  --debugger  --shot=/path.png  --frames=N  --tilt=x,z  --type=raised

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var shot := ""
	var frames := 90
	var tilt: Variant = null
	var inject := ""
	var force_type := ""
	for a in args:
		if a.begins_with("--shot="): shot = a.substr(7)
		elif a.begins_with("--frames="): frames = int(a.substr(9))
		elif a.begins_with("--tilt="):
			var p := a.substr(7).split(",")
			tilt = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("--type="): force_type = a.substr(7)
		elif a.begins_with("--inject="): inject = a.substr(9)
		elif a.begins_with("--cam="): Prefs.set_value("camera/mode", int(a.substr(6)))
		elif a.begins_with("--scheme="): Prefs.set_value("controls/scheme", int(a.substr(9)))
	if "--debugger" in args:
		get_tree().change_scene_to_file.call_deferred(Game.SCENE_DEBUGGER)
	elif "--level" in args:
		var lvl := 12
		var cfg := ProgressionDirector.build_level_config(lvl, 4242, [])
		if force_type != "":
			cfg["maze_type"] = force_type
		Game.play.call_deferred({"mode": "campaign", "level": lvl, "config": cfg, "label": "Level %d" % lvl})
	else:
		Game.go_home.call_deferred()
	if shot != "":
		_shoot(shot, frames, tilt, inject)

func _shoot(path: String, frames: int, tilt: Variant, inject: String = "") -> void:
	var h := Node.new()
	h.set_script(load("res://scripts/core/dev_shot.gd"))
	h.path = path
	h.frames = frames
	h.tilt = tilt
	h.inject = inject
	get_tree().root.add_child.call_deferred(h)
