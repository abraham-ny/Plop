class_name Gameplay
extends Node3D
## One playable level: board + marble + camera + HUD + pause/fail/complete overlays.

enum State { READY, PLAYING, FAILED, COMPLETE }

var spec: Dictionary
var definition: MazeDefinition
var board: MazeBoard
var controller: BoardController
var marble: Marble
var rig: CameraRig
var light: DirectionalLight3D
var state: int = State.READY
var elapsed_ms: int = 0
var falls: int = 0
var _safe_pos := Vector3.ZERO
var _fail_timer := 0.0
var _fail_kind := ""

# UI
var ui: CanvasLayer
var theme_root: Control
var timer_label: Label
var level_label: Label
var hint_label: Label
var incl: Inclinometer
var overlay: Control = null
var debug_label: Label
var show_debug := false

# input recording / replay (developer tools)
var recording: Array[Vector2] = []
var replay: Array[Vector2] = []
var replay_i := 0

var _key_hold := 0.0
var ready_flag := false
var loader: LoadingOverlay
var is_free := false

func _ready() -> void:
	# Show the dark loading overlay first and let it draw: building meshes and compiling shaders on the
	# first run can take seconds, and the player must not think the game froze.
	loader = LoadingOverlay.attach(self, "Preparing the board…")
	await get_tree().process_frame
	await get_tree().process_frame
	_load_level()
	if UiKit.is_touch():
		DisplayServer.screen_set_keep_on(true)  # do not dim/lock the screen mid-maze
	for i in 4:  # first rendered frames compile the shaders
		await get_tree().process_frame
	loader.finish()
	InputManager.enabled = true
	if "--open=pause" in OS.get_cmdline_user_args():  # dev flag for screenshots
		toggle_pause()

func _load_level() -> void:
	spec = Game.pending
	if spec.is_empty():
		spec = {"mode": "campaign", "level": 1, "config": ProgressionDirector.build_level_config(1, 1, []), "label": "Level 1"}
	if spec.has("definition"):
		definition = MazeDefinition.from_dict(spec["definition"])
	else:
		definition = MazeGenerator.generate(spec["config"])
	is_free = spec.get("mode", "") == "free"
	_build_world()
	_build_ui()
	ready_flag = true
	restart(true)

func _notification(what: int) -> void:
	if not ready_flag:
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button
		toggle_pause()
	elif what == NOTIFICATION_APPLICATION_PAUSED and not get_tree().paused:  # app sent to background
		toggle_pause()

func _exit_tree() -> void:
	if UiKit.is_touch():
		DisplayServer.screen_set_keep_on(false)
	InputManager.enabled = false
	InputManager.override_target = null
	InputManager.mouse.release()
	AudioManager.silence_rolling()

func _build_world() -> void:
	var we := WorldEnvironment.new()
	we.environment = GraphicsManager.build_environment()
	add_child(we)
	light = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-58, -35, 0)
	GraphicsManager.configure_light(light)
	add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 140, 0)
	fill.light_energy = 0.25
	fill.shadow_enabled = false
	add_child(fill)

	board = MazeBoard.new()
	add_child(board)
	var wood: String = SaveManager.data["equipped"]["wood"]
	board.build(definition, wood)
	controller = BoardController.new()
	controller.board = board
	add_child(controller)

	marble = Marble.new()
	add_child(marble)
	var def := CosmeticsDB.marble_def(SaveManager.data["equipped"]["marble"], SaveManager.data["custom_marbles"])
	marble.set_marble_material(CosmeticsDB.marble_material(def))
	marble.set_slippery(InputManager.pushes_marble())
	marble.impact.connect(func(s: float, k: String): AudioManager.play_impact(s, k, definition.maze_type == "carved"))

	rig = CameraRig.new()
	rig.board = board
	rig.marble = marble
	rig.board_half = board.geo["half_extent"]
	add_child(rig)
	rig.apply_prefs()
	rig.camera.current = true

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	theme_root = Control.new()
	theme_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	theme_root.theme = UiKit.theme()
	theme_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(theme_root)
	UiKit.apply_safe_area(theme_root)

	level_label = UiKit.label(spec.get("label", ""), 18, UiKit.DIM)
	level_label.position = Vector2(28, 22)
	theme_root.add_child(level_label)
	timer_label = UiKit.label("0:00.0", 30)
	timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	timer_label.position = Vector2(-45, 18)
	theme_root.add_child(timer_label)
	var big := UiKit.is_touch()
	var pause := UiKit.button("II", toggle_pause, 72 if big else 44)
	pause.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause.position = Vector2(-100 if big else -72, 20)
	pause.modulate.a = 0.75
	theme_root.add_child(pause)
	if InputManager.uses_device_tilt():
		var rc := UiKit.button("Recenter", func(): InputManager.recenter(), 130)
		rc.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		rc.position = Vector2(28, -90)
		rc.modulate.a = 0.8
		theme_root.add_child(rc)
	if InputManager.scheme == InputManager.SCHEME_MARBLE_KEYS and UiKit.is_touch():
		var ov := TouchStickOverlay.new()
		ov.set_anchors_preset(Control.PRESET_FULL_RECT)
		theme_root.add_child(ov)
	incl = Inclinometer.new()
	incl.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	if big:
		incl.custom_minimum_size = Vector2(112, 112)
		incl.position = Vector2(-56, -122)
	else:
		incl.position = Vector2(-75, -170)
	theme_root.add_child(incl)
	hint_label = UiKit.label(_hint_text(), 16, UiKit.DIM)
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.position = Vector2(-260, -150 if big else -200)
	theme_root.add_child(hint_label)
	debug_label = UiKit.label("", 14, Color(0.6, 1.0, 0.7))
	debug_label.position = Vector2(28, 60)
	debug_label.visible = false
	theme_root.add_child(debug_label)
	if is_free or not bool(Prefs.get_value("gameplay/show_timer")):
		timer_label.visible = false
	if not SaveManager.data["sync"]["offline_notice_dismissed"] and not ApiClient.online and spec.get("mode") == "campaign" and int(spec.get("level", 1)) == 3:
		pass  # offline notice lives on the home screen so it never interrupts play

func _hint_text() -> String:
	var touch := UiKit.is_touch()
	match InputManager.scheme:
		InputManager.SCHEME_MARBLE_KEYS:
			return "Touch and drag anywhere to push the marble - it keeps its momentum" if touch else "Arrow keys / WASD roll the marble - it keeps its momentum, brake by pushing the other way"
		InputManager.SCHEME_KEYS_BOARD:
			return "Arrow keys / WASD tilt the board"
		InputManager.SCHEME_TILT_BOARD:
			return "Tilt your device to tilt the board (touch to override)"
		InputManager.SCHEME_TILT_MARBLE:
			return "Tilt your device to roll the marble"
	return "Touch and drag to tilt the board" if touch else "Hold left mouse and move to tilt"

func restart(initial: bool = false) -> void:
	_close_overlay()
	state = State.READY
	elapsed_ms = 0
	if initial:
		falls = 0
	controller.reset()
	controller.enabled = true
	InputManager.enabled = true
	InputManager.reset()
	var start: Vector3 = board.start_local()
	marble.teleport(board.global_transform * (start + Vector3(0, Marble.RADIUS + 0.012, 0)))
	_safe_pos = start
	rig.snap()
	hint_label.visible = true
	get_tree().paused = false

func _physics_process(delta: float) -> void:
	if not ready_flag:
		return
	var t := Vector2.ZERO
	if state == State.READY or state == State.PLAYING:
		if not replay.is_empty() and replay_i < replay.size():
			InputManager.override_target = replay[replay_i]
			replay_i += 1
		elif InputManager.override_target != null:
			InputManager.override_target = null
		t = InputManager.poll(delta)
		controller.set_target(InputManager.to_board_space(t), InputManager.active)
		var mv := InputManager.marble_vector()  # "move marble" scheme: constant push, momentum is kept
		if mv != Vector2.ZERO:
			# the longer a key is held the harder it pushes (0.7x -> 1.7x over 1.2 s): it is easy to overshoot
			_key_hold = minf(_key_hold + delta, 1.2)
			var ramp := lerpf(0.7, 1.7, _key_hold / 1.2) if InputManager.scheme == InputManager.SCHEME_MARBLE_KEYS else 1.0
			marble.apply_key_push(InputManager.to_board_space(mv), float(Prefs.get_value("gameplay/marble_key_accel")) * ramp)
		else:
			_key_hold = 0.0
		if replay.is_empty():
			recording.append(t)
		if state == State.READY and (t.length() > 0.03 or mv.length() > 0.03):
			state = State.PLAYING
			hint_label.visible = false
		if state == State.PLAYING:
			elapsed_ms += int(delta * 1000.0)
		_check_progress()
	elif state == State.FAILED:
		controller.set_target(Vector2.ZERO, false)
		_fail_timer -= delta
		if _fail_timer <= 0.0 and overlay == null:
			_show_fail()
	else:
		controller.set_target(Vector2.ZERO, false)

func _check_progress() -> void:
	var local := board.to_local(marble.global_position)
	if board.at_finish(local):
		_complete()
		return
	var kind := ""
	if local.y < -0.14 and board.is_over_hole(local):
		kind = "hole"
	elif local.y < -0.14 and board.is_outside(local, 0.05):
		kind = "edge"
	elif local.y < -2.5:
		kind = "edge"
	if kind != "":
		_fail(kind)
		return
	if marble.floor_contact and local.y < Marble.RADIUS + 0.05 and local.y > 0.0:
		_safe_pos = Vector3(local.x, 0.0, local.z)

func _fail(kind: String) -> void:
	state = State.FAILED
	falls += 1
	_fail_kind = kind
	_fail_timer = 0.9
	controller.enabled = false
	_release_input()
	AudioManager.silence_rolling()
	AudioManager.play_event("hole" if kind == "hole" else "fall")
	if kind == "hole":
		Game.unlock("plop")

func _complete() -> void:
	state = State.COMPLETE
	controller.enabled = false
	_release_input()  # a held mouse button would otherwise keep the cursor captured and break the dialog
	AudioManager.silence_rolling()
	AudioManager.play_event("finish")
	var res: Dictionary
	if is_free:  # free play: no timer, no records, no rewards
		res = {"time_ms": elapsed_ms, "falls": falls, "stars": 0, "coins": 0, "mode": "free", "level": int(spec.get("level", 0))}
	else:
		res = Game.complete_level(spec, elapsed_ms, falls, definition)
	get_tree().create_timer(0.8).timeout.connect(func():
		AudioManager.play_event("complete")
		_show_complete(res))

var _sensor_wait := 0.0

func _process(delta: float) -> void:
	if not ready_flag:
		return
	# Sensors deliver their first sample some time after start-up, so only complain after a grace period.
	if InputManager.uses_device_tilt() and hint_label.visible and _sensor_wait >= 0.0:
		_sensor_wait += delta
		if InputManager.accel.has_sensor():
			_sensor_wait = -1.0
		elif _sensor_wait > 2.0:
			hint_label.text += "  -  no motion sensor data (check Settings > Controls)"
			_sensor_wait = -1.0
	timer_label.text = TimeFormat.format_clock(elapsed_ms)
	var tilt := controller.current_tilt()
	incl.set_state(tilt, _danger())
	if state == State.READY or state == State.PLAYING:
		AudioManager.update_rolling(marble.speed, marble.floor_contact, marble.wall_contact, definition.maze_type == "carved")
		AudioManager.update_board_motion(controller.omega.length())
	if show_debug:
		debug_label.text = "tilt %.2f %.2f  board w %.2f  marble v %.2f  %s  seed %d  %s" % [tilt.x, tilt.y, controller.omega.length(), marble.speed, definition.maze_type, definition.seed_value, definition.algorithm]

func _danger() -> float:
	if state != State.PLAYING:
		return 0.0
	var l := board.to_local(marble.global_position)
	var d := 99.0
	var e: Vector2 = board.geo["half_extent"]
	if definition.maze_type == "carved":
		d = minf(e.x - absf(l.x), e.y - absf(l.z))
	for h in board.geo["holes"]:
		var c: Vector3 = h["center"]
		d = minf(d, Vector2(l.x - c.x, l.z - c.z).length() - float(h["radius"]))
	return clampf(1.0 - d / 0.6, 0.0, 1.0)

func _unhandled_input(event: InputEvent) -> void:
	if not ready_flag:
		return
	if event.is_action_pressed("ui_cancel"):
		toggle_pause()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R: restart()
			KEY_V: rig.cycle_mode()
			KEY_F3: 
				show_debug = not show_debug
				debug_label.visible = show_debug
			KEY_F4: board.debug_collision_shapes(board.get_node_or_null("DebugBoxes") == null)

## Stops gameplay input and gives the mouse back to the UI (captured/hidden cursor breaks dialogs).
func _release_input() -> void:
	InputManager.enabled = false
	InputManager.mouse.release()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# --- overlays ---------------------------------------------------------------------------------

func _close_overlay() -> void:
	if overlay:
		overlay.queue_free()
		overlay = null

func _panel(title: String, sub: String = "") -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(380, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	v.add_child(UiKit.label(title, 30))
	if sub != "":
		v.add_child(UiKit.label(sub, 16, UiKit.DIM))
	overlay = UiKit.center_overlay(theme_root, pc)
	return v

func toggle_pause() -> void:
	if state == State.FAILED or state == State.COMPLETE:
		return
	if get_tree().paused:
		_close_overlay()
		get_tree().paused = false
		InputManager.enabled = true
		return
	get_tree().paused = true
	_release_input()
	var v := _panel("Paused", spec.get("label", ""))
	v.add_child(UiKit.button("Resume", toggle_pause))
	v.add_child(UiKit.button("Restart", func(): restart()))
	if InputManager.uses_device_tilt():
		v.add_child(UiKit.button("Recalibrate tilt", func():
			InputManager.recenter()
			toggle_pause()))
	v.add_child(UiKit.button("Settings", func(): SettingsPanel.open(theme_root)))
	v.add_child(UiKit.button("Main menu", Game.go_home))

func _show_fail() -> void:
	var title := "Plop." if _fail_kind == "hole" else "Over the edge."
	var v := _panel(title, "Falls this run: %d" % falls)
	v.add_child(UiKit.button("Try again", func(): restart()))
	if is_free:
		v.add_child(UiKit.button("Continue from last safe spot", _revive))
	elif int(SaveManager.data["revive_tokens"]) > 0:
		v.add_child(UiKit.button("Revive  (%d token)" % int(SaveManager.data["revive_tokens"]), _revive))
	v.add_child(UiKit.button("Exit", Game.go_home))
	AudioManager.play_event("fail")

func _revive() -> void:
	if not is_free and not Game.use_revive_token():
		return
	_close_overlay()
	state = State.PLAYING
	controller.enabled = true
	InputManager.enabled = true
	controller.reset()
	InputManager.reset()
	marble.teleport(board.global_transform * (_safe_pos + Vector3(0, Marble.RADIUS + 0.012, 0)))

func _show_complete(res: Dictionary) -> void:
	if is_free:
		var fv := _panel("Reached the finish", "Free play  -  %d fall%s" % [falls, "" if falls == 1 else "s"])
		fv.add_child(UiKit.button("New maze, same settings", func(): Game.play_free(Game.free_settings, true)))
		fv.add_child(UiKit.button("Replay this maze", func():
			falls = 0
			restart(true)))
		fv.add_child(UiKit.button("Main menu", Game.go_home))
		return
	var v := _panel("Complete", "")
	v.add_child(UiKit.label(TimeFormat.format_ms(res["time_ms"]), 44))
	v.add_child(UiKit.label("%s   ·   %d fall%s   ·   +%d coins" % ["★".repeat(res["stars"]) + "☆".repeat(3 - res["stars"]), res["falls"], "" if res["falls"] == 1 else "s", res["coins"]], 17, UiKit.DIM))
	if res["mode"] == "campaign":
		v.add_child(UiKit.button("Next level", func(): Game.play_campaign()))
	v.add_child(UiKit.button("Replay", func():
		falls = 0
		restart(true)))
	v.add_child(UiKit.button("Main menu", Game.go_home))
