extends Control
## Premium minimalist home screen: persistent left navigation over a live 3D maze background.

var viewport: SubViewport
var board: MazeBoard
var demo_marble: MeshInstance3D
var cam: Camera3D
var content: Control = null
var coin_label: Label
var notice: Control
var _t := 0.0
var _path := PackedVector3Array()
var _path_t := 0.0

func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UiKit.apply_safe_area(self)
	_build_nav()
	SaveManager.coins_changed.connect(func(c: int): coin_label.text = "%d coins" % c)
	# The 3D background (mesh generation + first-run shader compilation) can take seconds: cover the
	# screen with a dark loading overlay so it never looks frozen.
	var loader := LoadingOverlay.attach(self, "Preparing the board…")
	await get_tree().process_frame
	await get_tree().process_frame
	_build_background()
	_build_notice()
	UpdateManager.update_available.connect(_show_update)
	if not UpdateManager.latest.is_empty():
		_show_update(UpdateManager.latest)
	for i in 4:
		await get_tree().process_frame
	loader.finish()
	if "--open=free" in OS.get_cmdline_user_args():  # dev flag for screenshots
		_free_play()
	if "--open=marbles" in OS.get_cmdline_user_args():
		_marbles()
	if "--open=settings" in OS.get_cmdline_user_args():
		settings_root = SettingsPanel.open(self)
	if "--open=exit" in OS.get_cmdline_user_args():
		_confirm_exit()

func _build_background() -> void:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)
	move_child(svc, 0)  # behind the navigation panel
	viewport = SubViewport.new()
	viewport.msaa_3d = Viewport.MSAA_2X
	svc.add_child(viewport)
	var we := WorldEnvironment.new()
	we.environment = GraphicsManager.build_environment()
	viewport.add_child(we)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -30, 0)
	GraphicsManager.configure_light(light)
	viewport.add_child(light)
	var cfg := ProgressionDirector.build_level_config(int(Time.get_unix_time_from_system()) % 40 + 8, int(Time.get_unix_time_from_system() / 3600), [])
	var def := MazeGenerator.generate(cfg)
	board = MazeBoard.new()
	viewport.add_child(board)
	board.build(def, SaveManager.data["equipped"]["wood"])
	board.sync_to_physics = false
	_path = board.geo["path"]
	demo_marble = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = Marble.RADIUS
	sm.height = Marble.RADIUS * 2.0
	demo_marble.mesh = sm
	demo_marble.material_override = CosmeticsDB.marble_material(CosmeticsDB.marble_def(SaveManager.data["equipped"]["marble"], SaveManager.data["custom_marbles"]))
	viewport.add_child(demo_marble)
	cam = Camera3D.new()
	cam.fov = 38.0
	viewport.add_child(cam)
	cam.current = true

func _process(delta: float) -> void:
	if board == null:
		return
	_t += delta * (0.2 if not Prefs.get_value("accessibility/reduce_motion") else 0.0)
	var e: Vector2 = board.geo["half_extent"]
	var dist: float = maxf(e.x, e.y) * 3.2
	cam.position = Vector3(sin(_t) * dist * 0.35 + dist * 0.2, dist * 0.8, cos(_t) * dist * 0.35 + dist * 0.55)
	cam.look_at(Vector3(e.x * 0.35, 0, 0), Vector3.UP)
	# decorative demo marble follows the solution path (visual only; real play uses physics)
	if _path.size() > 1:
		_path_t += delta * 1.6
		var i := int(_path_t) % (_path.size() - 1)
		var f := _path_t - floorf(_path_t)
		var p: Vector3 = _path[i].lerp(_path[i + 1], f)
		demo_marble.position = p + Vector3(0, Marble.RADIUS, 0)
		demo_marble.rotate_x(delta * 4.0)

func _build_nav() -> void:
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	pc.custom_minimum_size = Vector2(250 if UiKit.is_touch() else 300, 0)
	pc.add_theme_stylebox_override("panel", UiKit.box(Color(0.06, 0.06, 0.07, 0.78), Color(1, 1, 1, 0.08), 0, 26))
	add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	pc.add_child(v)
	var touch := UiKit.is_touch()
	v.add_child(UiKit.label("Plop", 34 if touch else 46))
	var career := ""
	if Game.has_career():
		career = "Level %d  ·  %d completed  ·  " % [Game.campaign_level(), int(SaveManager.data["progress"]["completed"])]
	if touch:  # compact header: the menu needs the vertical space on a phone
		coin_label = UiKit.label(career + "%d coins" % int(SaveManager.data["coins"]), 14, UiKit.ACCENT)
		v.add_child(coin_label)
	else:
		if career != "":
			v.add_child(UiKit.label(career.trim_suffix("  ·  "), 15, UiKit.DIM))
		coin_label = UiKit.label("%d coins" % int(SaveManager.data["coins"]), 15, UiKit.ACCENT)
		v.add_child(coin_label)
	var sp := Control.new()
	sp.custom_minimum_size.y = 6 if touch else 26
	v.add_child(sp)
	var items := []
	if Game.has_career():
		items.append(["Continue", Game.play_campaign])
	items.append_array([
		["New Game", _new_game],
		["Free play", _free_play],
		["Daily challenge", _daily],
		["Level collections", _levels],
		["Marble collection", _marbles],
		["Board collection", _boards],
		["Shop", _shop],
		["Leaderboards", _leaderboards],
		["Achievements", _achievements],
		["Settings", func(): settings_root = SettingsPanel.open(self)],
	])
	# The menu scrolls if the window is short, so the footer (Exit) can never be pushed off screen.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	for it in items:
		var fb := UiKit.flat_button(it[0], it[1])
		if touch:
			fb.custom_minimum_size.y = 46
		list.add_child(fb)
	if not touch:
		v.add_child(UiKit.label("v" + Game.VERSION, 13, UiKit.DIM))
	if not touch and (OS.has_feature("editor") or OS.is_debug_build()):
		v.add_child(UiKit.flat_button("Maze debugger", func(): get_tree().change_scene_to_file(Game.SCENE_DEBUGGER)))
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		v.add_child(UiKit.flat_button("Exit", _confirm_exit))

# --- exit confirmation ---------------------------------------------------------------------------

var settings_root: Control = null
var exit_overlay: Control = null

func _confirm_exit() -> void:
	if exit_overlay != null and is_instance_valid(exit_overlay):
		return
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(380, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pc.add_child(v)
	v.add_child(UiKit.label("Exit Plop?", 28))
	v.add_child(UiKit.label("Your progress is saved automatically.", 16, UiKit.DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var cancel := UiKit.button("Cancel", _close_exit, 150)
	var quit_btn := UiKit.button("Exit", func():
		SaveManager.save_now()
		get_tree().quit(), 150)
	row.add_child(cancel)
	row.add_child(quit_btn)
	v.add_child(row)
	exit_overlay = UiKit.center_overlay(self, pc, 0.6)

func _close_exit() -> void:
	if exit_overlay != null and is_instance_valid(exit_overlay):
		exit_overlay.queue_free()
	exit_overlay = null

## Esc: closes the topmost thing first (exit dialog, settings, side panel); on the bare menu it asks to exit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button behaves like Esc
		_handle_cancel()

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	_handle_cancel()

func _handle_cancel() -> void:
	if exit_overlay != null and is_instance_valid(exit_overlay):
		_close_exit()
	elif settings_root != null and is_instance_valid(settings_root):
		settings_root.queue_free()
		settings_root = null
	elif content != null and is_instance_valid(content):
		content.queue_free()
		content = null
	else:
		_confirm_exit()

# --- content panel ------------------------------------------------------------------------------

func _open_panel(title: String) -> VBoxContainer:
	if content:
		content.queue_free()
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UiKit.box(Color(0.07, 0.07, 0.08, 0.95), UiKit.LINE, 8, 18))
	pc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pc.offset_left = 280 if UiKit.is_touch() else 340
	pc.offset_right = -40
	pc.offset_top = 40
	pc.offset_bottom = -40
	add_child(pc)
	content = pc
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var head := HBoxContainer.new()
	var t := UiKit.label(title, 30)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(UiKit.button("Close", func():
		pc.queue_free()
		content = null))
	v.add_child(head)
	return v

func _scroll(v: VBoxContainer) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(s)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 8)
	s.add_child(inner)
	return inner

func _new_game() -> void:
	if not Game.has_career():
		Game.new_game()  # nothing to lose: start straight away
		return
	var prog: Dictionary = SaveManager.data["progress"]
	var v := _open_panel("Start a new game?")
	v.add_child(UiKit.label("This will overwrite your existing progress and you will lose it:", 17))
	v.add_child(UiKit.label("Level %d  ·  %d levels completed  ·  %d best times" % [int(prog["level"]), int(prog["completed"]), (prog["records"] as Dictionary).size()], 17, UiKit.ACCENT))
	v.add_child(UiKit.label("This cannot be undone. Your coins and unlocked marbles and boards are kept.", 15, UiKit.DIM))
	var row := HBoxContainer.new()
	row.add_child(UiKit.button("Cancel", func():
		content.queue_free()
		content = null))
	row.add_child(UiKit.button("Overwrite and start new game", Game.new_game))
	v.add_child(row)

func _free_play() -> void:
	var v := _open_panel("Free play")
	v.add_child(UiKit.label("No timer, no records, no rewards. Practise any maze at any difficulty.", 15, UiKit.DIM))
	var st: Dictionary = (SaveManager.data.get("free_settings", {}) as Dictionary).duplicate(true)
	if not st.has("level"):
		st = {"level": 10, "maze_type": "random", "algorithm": "auto"}
	var overrides: Dictionary = {}
	var info := UiKit.label("", 15, UiKit.ACCENT)
	var refresh := func():
		var lvl := int(st["level"])
		var prof := DifficultyProfile.for_level(lvl)
		info.text = "%s  -  %dx%d cells by default" % [ProgressionDirector.stage_for(lvl)["name"], int(st.get("width", prof.width)), int(st.get("height", prof.height))]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	grid.add_child(UiKit.label("Difficulty level", 17))
	var lvl_row := HBoxContainer.new()
	var lvl_val := UiKit.label(str(int(st["level"])), 17, UiKit.ACCENT)
	lvl_val.custom_minimum_size.x = 44
	lvl_row.add_child(UiKit.slider(1, 400, 1, float(st["level"]), func(x: float):
		st["level"] = int(x)
		lvl_val.text = str(int(x))
		refresh.call()))
	lvl_row.add_child(lvl_val)
	grid.add_child(lvl_row)
	grid.add_child(UiKit.label("Maze type", 17))
	var tb := OptionButton.new()
	var types := ["random", "carved", "raised"]
	for t in ["Random", "Carved channels", "Raised walls + holes"]:
		tb.add_item(t)
	tb.selected = maxi(0, types.find(str(st.get("maze_type", "random"))))
	tb.item_selected.connect(func(i: int): st["maze_type"] = types[i])
	grid.add_child(tb)
	grid.add_child(UiKit.label("Generator", 17))
	var ab := OptionButton.new()
	var algos: Array = ["auto"]
	algos.append_array(MazeGenerator.ALGORITHMS)
	for a in algos:
		ab.add_item(str(a).replace("_", " ").capitalize())
	ab.selected = maxi(0, algos.find(str(st.get("algorithm", "auto"))))
	ab.item_selected.connect(func(i: int): st["algorithm"] = algos[i])
	grid.add_child(ab)
	grid.add_child(UiKit.label("Seed (blank = random)", 17))
	var seed_edit := LineEdit.new()
	seed_edit.placeholder_text = "random"
	seed_edit.custom_minimum_size.x = 220
	if st.has("seed") and bool(st.get("keep_seed", false)):
		seed_edit.text = str(int(st["seed"]))
	grid.add_child(seed_edit)
	v.add_child(info)
	refresh.call()
	var adv_box := VBoxContainer.new()
	adv_box.visible = false
	var adv_toggle := CheckButton.new()
	adv_toggle.text = "Advanced: override size and generation parameters"
	adv_toggle.toggled.connect(func(on: bool): adv_box.visible = on)
	v.add_child(adv_toggle)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(adv_box)
	adv_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	var base := DifficultyProfile.for_level(int(st["level"]))
	var size_rows := [["width", "Grid width", 3, 30, base.width], ["height", "Grid height", 3, 30, base.height]]
	for r in size_rows:
		var row := HBoxContainer.new()
		var l := UiKit.label(r[1], 15)
		l.custom_minimum_size.x = 170
		row.add_child(l)
		row.add_child(UiKit.slider(r[2], r[3], 1, float(r[4]), func(x: float):
			st[r[0]] = int(x)
			refresh.call()))
		adv_box.add_child(row)
	for k in DifficultyProfile.PARAM_KEYS:
		if k == "obstacle_density":
			continue
		var row2 := HBoxContainer.new()
		var l2 := UiKit.label(str(k).replace("_", " ").capitalize(), 15)
		l2.custom_minimum_size.x = 170
		row2.add_child(l2)
		row2.add_child(UiKit.slider(0.0, 1.0, 0.01, float(base.params[k]), func(x: float): overrides[k] = x))
		adv_box.add_child(row2)
	v.add_child(UiKit.button("Play", func():
		var s := st.duplicate(true)
		if adv_toggle.button_pressed and not overrides.is_empty():
			s["params"] = overrides
		elif not adv_toggle.button_pressed:
			s.erase("width")
			s.erase("height")
		var txt := seed_edit.text.strip_edges()
		s["keep_seed"] = txt.is_valid_int()
		if txt.is_valid_int():
			s["seed"] = int(txt)
		Game.play_free(s, not txt.is_valid_int())))

func _levels() -> void:
	var v := _open_panel("Level collections")
	var list := _scroll(v)
	var recs: Dictionary = SaveManager.data["progress"]["records"]
	var cur := Game.campaign_level()
	for lvl in range(maxi(1, cur - 40), cur + 1):
		var stage: Dictionary = ProgressionDirector.stage_for(lvl)
		var rec: Dictionary = recs.get(str(lvl), {})
		var info := "—" if rec.is_empty() else "%s  ·  %s" % [TimeFormat.format_ms(int(rec["time_ms"])), "★".repeat(int(rec["stars"]))]
		var row := HBoxContainer.new()
		var l := UiKit.label("Level %d   %s" % [lvl, stage["name"]], 17)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UiKit.label(info, 16, UiKit.DIM))
		if lvl < cur:
			row.add_child(UiKit.button("Replay", func():
				var cfg := ProgressionDirector.build_level_config(lvl, int(SaveManager.data["profile"]["campaign_seed"]), [])
				if rec.has("seed"):
					cfg["seed"] = rec["seed"]
				Game.play({"mode": "replay", "level": lvl, "config": cfg, "label": "Level %d" % lvl})))
		else:
			row.add_child(UiKit.button("Play", Game.play_campaign))
		list.add_child(row)

# --- cosmetics ---------------------------------------------------------------------------------

func _marbles() -> void:
	var v := _open_panel("Marble collection")
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	var preview := MarblePreview.new()
	preview.custom_minimum_size = Vector2(300, 300) if UiKit.is_touch() else Vector2(340, 340)
	preview.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	preview.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	split.add_child(preview)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	var list := _scroll(right)
	var current: Dictionary = CosmeticsDB.marble_def(SaveManager.data["equipped"]["marble"], SaveManager.data["custom_marbles"])
	preview.set_def(current)
	for m in CosmeticsDB.marbles():
		_marble_row(list, m, preview)
	for id in SaveManager.data["custom_marbles"]:
		_marble_row(list, SaveManager.data["custom_marbles"][id], preview)
	right.add_child(UiKit.button("Create custom marble", func(): _marble_editor(current.duplicate(true))))

func _marble_row(list: VBoxContainer, m: Dictionary, preview: MarblePreview) -> void:
	var id: String = m["id"]
	var row := HBoxContainer.new()
	var l := UiKit.label(m.get("name", id), 17)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	row.add_child(UiKit.button("Inspect", func(): preview.set_def(m)))
	var owned: bool = Game.owns("marbles", id) or SaveManager.data["custom_marbles"].has(id)
	if owned:
		var eq: bool = SaveManager.data["equipped"]["marble"] == id
		row.add_child(UiKit.button("Equipped" if eq else "Equip", func():
			Game.equip("marble", id)
			_marbles()))
	else:
		row.add_child(UiKit.button("%d coins" % int(m.get("price", 0)), func():
			if Game.buy("marbles", id, int(m.get("price", 0))):
				_marbles()))
	list.add_child(row)

func _marble_editor(def: Dictionary) -> void:
	var v := _open_panel("Custom marble")
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	var preview := MarblePreview.new()
	preview.custom_minimum_size = Vector2(300, 300) if UiKit.is_touch() else Vector2(340, 340)
	preview.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	preview.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	split.add_child(preview)
	var form := GridContainer.new()
	form.columns = 2
	split.add_child(form)
	var p: Dictionary = def.get("params", {}).duplicate(true)
	def = {"id": "custom_" + str(Time.get_ticks_msec()), "name": "Custom marble", "params": p}
	var upd := func(): preview.set_def(def)
	var color_row := func(key: String, label: String, default: String):
		form.add_child(UiKit.label(label, 16))
		var cp := ColorPickerButton.new()
		cp.custom_minimum_size = Vector2(120, 32)
		cp.color = Color.html(str(p.get(key, default)))
		cp.color_changed.connect(func(c: Color):
			p[key] = "#" + c.to_html(false)
			upd.call())
		form.add_child(cp)
	var slider_row := func(key: String, label: String, lo: float, hi: float, d: float):
		form.add_child(UiKit.label(label, 16))
		form.add_child(UiKit.slider(lo, hi, 0.01, float(p.get(key, d)), func(x: float):
			p[key] = x
			upd.call()))
	form.add_child(UiKit.label("Pattern", 16))
	var ob := OptionButton.new()
	for n in ["Clear", "Swirl", "Galaxy", "Iridescent", "Chrome", "Crystal"]:
		ob.add_item(n)
	ob.selected = int(p.get("pattern_mode", 0))
	ob.item_selected.connect(func(i: int):
		p["pattern_mode"] = i
		upd.call())
	form.add_child(ob)
	color_row.call("base_color", "Base colour", "#e8f4ff")
	color_row.call("secondary_color", "Secondary colour", "#2060d0")
	slider_row.call("pattern_scale", "Pattern scale", 0.3, 3.0, 1.0)
	slider_row.call("pattern_rotation", "Pattern rotation", 0.0, 6.28, 0.0)
	slider_row.call("transparency", "Transparency", 0.0, 1.0, 0.9)
	slider_row.call("roughness", "Roughness", 0.0, 0.6, 0.03)
	slider_row.call("glow", "Glow", 0.0, 1.0, 0.0)
	upd.call()
	v.add_child(UiKit.button("Save and equip", func():
		SaveManager.data["custom_marbles"][def["id"]] = def
		Game.equip("marble", def["id"])
		_marbles()))

func _boards() -> void:
	var v := _open_panel("Board collection")
	var list := _scroll(v)
	for w in CosmeticsDB.woods():
		var id: String = w["id"]
		var row := HBoxContainer.new()
		var l := UiKit.label(w["name"], 17)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		if Game.owns("woods", id):
			var eq: bool = SaveManager.data["equipped"]["wood"] == id
			row.add_child(UiKit.button("Equipped" if eq else "Equip", func():
				Game.equip("wood", id)
				board.mesh_instance.material_override = CosmeticsDB.wood_material(id)
				_boards()))
		else:
			row.add_child(UiKit.button("%d coins" % int(w["price"]), func():
				if Game.buy("woods", id, int(w["price"])):
					_boards()))
		list.add_child(row)

func _shop() -> void:
	var v := _open_panel("Shop")
	v.add_child(UiKit.label("%d coins  ·  %d revive tokens" % [int(SaveManager.data["coins"]), int(SaveManager.data["revive_tokens"])], 17, UiKit.ACCENT))
	v.add_child(UiKit.button("Revive token  (150 coins)", func():
		if int(SaveManager.data["coins"]) >= 150:
			SaveManager.add_coins(-150)
			SaveManager.data["revive_tokens"] = int(SaveManager.data["revive_tokens"]) + 1
			_shop()))
	v.add_child(UiKit.label("Marbles and boards are unlocked in their collections. Cosmetics never change physics.\nReal-money purchases are not available yet: no store integration is installed.", 15, UiKit.DIM))

func _achievements() -> void:
	var v := _open_panel("Achievements")
	var list := _scroll(v)
	for id in Game.ACHIEVEMENTS:
		var done: bool = SaveManager.data["achievements"].has(id)
		list.add_child(UiKit.label(("●  " if done else "○  ") + Game.ACHIEVEMENTS[id], 17, UiKit.INK if done else UiKit.DIM))

# --- online -------------------------------------------------------------------------------------

func _daily() -> void:
	var v := _open_panel("Daily challenge")
	var status := UiKit.label("Contacting server…", 16, UiKit.DIM)
	v.add_child(status)
	if not ApiClient.is_configured():
		status.text = "Daily challenges need an online connection and a configured server.\nThe campaign is fully playable offline."
		return
	var res: Dictionary = await ApiClient.get_challenge("daily")
	if not res.get("ok", false):
		status.text = "Could not reach the server. Try again later."
		return
	var ch: Dictionary = res["challenge"]
	var cfg: Dictionary = ch["configuration"]
	cfg["challenge_id"] = ch["challenge_id"]
	var remain := int(ch.get("expires_at_unix", 0)) - int(Time.get_unix_time_from_system())
	status.text = "%s  ·  %s maze  ·  %dx%d  ·  resets in %dh %02dm" % [ch["challenge_date"], cfg["maze_type"], cfg["width"], cfg["height"], remain / 3600, (remain % 3600) / 60]
	v.add_child(UiKit.button("Play today's maze", func():
		var token := await ApiClient.start_attempt(ch["challenge_id"])
		Game.play({"mode": "daily", "config": cfg, "challenge_id": ch["challenge_id"], "attempt_token": token, "label": "Daily " + str(ch["challenge_date"])})))
	_leaderboard_into(v, ch["challenge_id"])

func _leaderboards() -> void:
	var v := _open_panel("Leaderboards")
	if not ApiClient.is_configured():
		v.add_child(UiKit.label("Connect to see rankings.", 17, UiKit.DIM))
		return
	var res: Dictionary = await ApiClient.get_challenge("daily")
	if res.get("ok", false):
		_leaderboard_into(v, res["challenge"]["challenge_id"])
	else:
		v.add_child(UiKit.label("Could not reach the server.", 17, UiKit.DIM))

func _leaderboard_into(v: VBoxContainer, challenge_id: String, offset: int = 0) -> void:
	var board_list := _scroll(v)
	var lb: Dictionary = await ApiClient.get_leaderboard(challenge_id, offset, 25)
	if not lb.get("ok", false):
		board_list.add_child(UiKit.label("Leaderboard unavailable.", 16, UiKit.DIM))
		return
	for e in lb["entries"]:
		var row := HBoxContainer.new()
		var r := UiKit.label("%d" % int(e["rank"]), 17, UiKit.DIM)
		r.custom_minimum_size.x = 48
		row.add_child(r)
		var n := UiKit.label(str(e["display_name"]), 17)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(n)
		row.add_child(UiKit.label("%d falls" % int(e["falls"]), 15, UiKit.DIM))
		var t := UiKit.label(TimeFormat.format_ms(int(e["time_ms"])), 17, UiKit.ACCENT)
		t.custom_minimum_size.x = 90
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(t)
		board_list.add_child(row)
	if lb.has("player_rank") and lb["player_rank"] != null:
		v.add_child(UiKit.label("Your rank: %d  ·  %s" % [int(lb["player_rank"]["rank"]), TimeFormat.format_ms(int(lb["player_rank"]["time_ms"]))], 16, UiKit.ACCENT))
	if int(lb.get("total", 0)) > offset + 25:
		v.add_child(UiKit.button("Load more", func(): _leaderboard_into(v, challenge_id, offset + 25)))

# --- notices ------------------------------------------------------------------------------------

func _build_notice() -> void:
	if SaveManager.data["sync"]["offline_notice_dismissed"] or ApiClient.online:
		return
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	add_child(pc)
	pc.custom_minimum_size = Vector2(420, 0)
	pc.offset_left = -460
	pc.offset_right = -24
	pc.offset_top = -130
	pc.offset_bottom = -24
	notice = pc
	var v := VBoxContainer.new()
	pc.add_child(v)
	v.add_child(UiKit.label("Playing offline", 17))
	var blurb := UiKit.label("Connecting adds leaderboards, daily challenges, maze packs, sync and events.", 14, UiKit.DIM)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.custom_minimum_size.x = 380
	v.add_child(blurb)
	v.add_child(UiKit.button("Dismiss", func():
		SaveManager.data["sync"]["offline_notice_dismissed"] = true
		SaveManager.save_soon()
		pc.queue_free()))

func _show_update(info: Dictionary) -> void:
	var v := _open_panel("Something new is waiting.")
	v.add_child(UiKit.label("Version %s" % info.get("latest_version", "?"), 20, UiKit.ACCENT))
	var notes := RichTextLabel.new()
	notes.fit_content = true
	notes.bbcode_enabled = false
	notes.text = "\n".join((info.get("changelog", []) as Array).map(func(x): return "•  " + str(x)))
	v.add_child(notes)
	var status := UiKit.label("", 15, UiKit.DIM)
	v.add_child(status)
	var row := HBoxContainer.new()
	row.add_child(UiKit.button("Later", func():
		content.queue_free()
		content = null))
	row.add_child(UiKit.button("View changes", func(): OS.shell_open(str(info.get("release_url", "")))))
	row.add_child(UiKit.button("Update", func():
		status.text = "Downloading…"
		UpdateManager.download_progress.connect(func(f: float): status.text = "Downloading… %d%%" % int(f * 100.0))
		UpdateManager.download_finished.connect(func(ok: bool, msg: String):
			if ok:
				UpdateManager.install(msg)
			else:
				status.text = msg, CONNECT_ONE_SHOT)
		UpdateManager.download_update()))
	v.add_child(row)
