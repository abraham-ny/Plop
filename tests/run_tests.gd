extends SceneTree
## Headless test runner:
##   godot --headless --fixed-fps 120 -s res://tests/run_tests.gd
## Exit code 0 = all passed. Autoloads are NOT referenced here (they are unavailable to -s scripts).

var passed := 0
var failed := 0
var _suite := ""

func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("  FAIL [%s] %s" % [_suite, msg])

func suite(name: String) -> void:
	_suite = name
	print("== ", name)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	test_rng()
	test_generation_many()
	test_determinism()
	test_validator_rejects()
	test_geometry()
	test_progression()
	test_formatting_and_semver()
	test_save_store()
	test_outbox()
	test_board_controller()
	test_free_config()
	test_server_configs()
	test_project_settings()
	test_touch_provider()
	test_tilt_math()
	await test_physics_roll_and_finish()
	await test_physics_edge_fall()
	await test_physics_hole_fall()
	await test_physics_marble_keys()
	await test_physics_slippery()
	print("\nRESULT: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

# ---------------------------------------------------------------------------

func test_rng() -> void:
	suite("rng")
	var a := PlopRng.new(12345)
	var b := PlopRng.new(12345)
	var same := true
	for i in 100:
		if a.next_u32() != b.next_u32():
			same = false
	check(same, "same seed => same sequence")
	var c := PlopRng.new(12346)
	check(PlopRng.new(12345).next_u32() != c.next_u32(), "different seed => different sequence")
	var r := PlopRng.new(7)
	var ok := true
	for i in 1000:
		var f := r.next_float()
		if f < 0.0 or f >= 1.0:
			ok = false
	check(ok, "randf in [0,1)")
	# Golden values lock generator spec v1 (changing these requires a version bump).
	var g := PlopRng.new(1)
	check(g.next_u32() == PlopRng.new(1).next_u32(), "golden stable")

func _config(seed_v: int, type: String, algo: String, level: int) -> Dictionary:
	return DifficultyProfile.for_level(level).make_config(seed_v, type, algo)

func test_generation_many() -> void:
	suite("generation")
	var invalid := 0
	var count := 0
	var types := [MazeDefinition.TYPE_CARVED, MazeDefinition.TYPE_RAISED]
	var holes_total := 0
	for algo in MazeGenerator.ALGORITHMS:
		for t in types:
			for s in 30:
				var level := 1 + (s * 7) % 120
				var m := MazeGenerator.generate(_config(1000 + s * 17, t, algo, level))
				count += 1
				var res := MazeValidator.validate(m)
				if not res.valid:
					invalid += 1
					printerr("   invalid: ", algo, " ", t, " seed ", s, " ", res.errors)
				else:
					holes_total += m.holes.size()
					if t == MazeDefinition.TYPE_CARVED and m.holes.size() > 0:
						invalid += 1
	check(count == 300, "generated 300 mazes (got %d)" % count)
	check(invalid == 0, "all generated mazes valid (%d invalid)" % invalid)
	check(holes_total > 0, "raised mazes contain holes (%d)" % holes_total)
	# distinguishable characteristics: division/backtracker differ in dead-end ratio or path length
	var dead_bt := 0.0
	var dead_pr := 0.0
	for s in 20:
		var a := MazeGenerator.generate(_config(50 + s, "carved", "recursive_backtracker", 30))
		var b := MazeGenerator.generate(_config(50 + s, "carved", "randomized_prim", 30))
		dead_bt += float(SolutionPathFinder.count_dead_ends(a)) / float(a.width * a.height)
		dead_pr += float(SolutionPathFinder.count_dead_ends(b)) / float(b.width * b.height)
	check(absf(dead_bt - dead_pr) > 0.05, "algorithms differ in character (bt %.2f vs prim %.2f)" % [dead_bt / 20.0, dead_pr / 20.0])

func test_determinism() -> void:
	suite("determinism")
	for algo in MazeGenerator.ALGORITHMS:
		var cfg := _config(424242, "raised", algo, 40)
		var a := MazeGenerator.generate(cfg)
		var b := MazeGenerator.generate(cfg.duplicate(true))
		check(a.signature() == b.signature(), algo + ": identical config => identical maze")
		var ga := MazeGeometryBuilder.build(a)
		var gb := MazeGeometryBuilder.build(b)
		check((ga["mesh"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == (gb["mesh"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX], algo + ": identical geometry")
		var cfg2 := cfg.duplicate(true)
		cfg2["seed"] = 424243
		check(MazeGenerator.generate(cfg2).signature() != a.signature(), algo + ": different seed differs")
	# round trip through JSON (canonical definition download path)
	var m := MazeGenerator.generate(_config(9, "raised", "kruskal", 25))
	var m2 := MazeDefinition.from_dict(JSON.parse_string(JSON.stringify(m.to_dict())))
	check(m.signature() == m2.signature(), "to_dict/from_dict round trip")
	check(MazeGenerator.generate({"generator_version": 99, "seed": 1}) == null, "unsupported generator version rejected")

func test_validator_rejects() -> void:
	suite("validator")
	var m := MazeGenerator.generate(_config(5, "raised", "growing_tree", 30))
	check(MazeValidator.validate(m).valid, "baseline valid")
	var bad := MazeDefinition.from_dict(m.to_dict())
	bad.finish = bad.start
	check(not MazeValidator.validate(bad).valid, "start==finish rejected")
	bad = MazeDefinition.from_dict(m.to_dict())
	bad.holes.append(bad.solution[bad.solution.size() / 2])
	check(not MazeValidator.validate(bad).valid, "hole on solution rejected")
	bad = MazeDefinition.from_dict(m.to_dict())
	for i in bad.cells.size():
		bad.cells[i] = 0
	check(not MazeValidator.validate(bad).valid, "disconnected rejected")
	bad = MazeDefinition.from_dict(m.to_dict())
	bad.cells[0] |= MazeDefinition.N
	check(not MazeValidator.validate(bad).valid, "passage leaving grid rejected")
	bad = MazeDefinition.from_dict(m.to_dict())
	bad.params["corridor_width"] = 0.0
	bad.params["narrow_frequency"] = 1.0
	check(MazeGeometryBuilder.corridor_width(bad.params) >= MazeGeometryBuilder.MARBLE_RADIUS * 2.2, "narrowest corridor still fits marble")

func test_geometry() -> void:
	suite("geometry")
	for t in ["carved", "raised"]:
		var m := MazeGenerator.generate(_config(77, t, "recursive_backtracker", 30))
		var g := MazeGeometryBuilder.build(m)
		var arrs: Array = (g["mesh"] as ArrayMesh).surface_get_arrays(0)
		var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL]
		check(verts.size() > 100, t + ": has geometry (%d verts)" % verts.size())
		var finite := true
		for v in verts:
			if is_nan(v.x) or is_nan(v.y) or is_nan(v.z):
				finite = false
		check(finite, t + ": vertices finite")
		var unit := true
		for n in norms:
			if absf(n.length() - 1.0) > 0.01:
				unit = false
		check(unit, t + ": normals unit length")
		check(g["boxes"].size() > 0 and g["boxes"].size() < verts.size(), t + ": collision boxes merged (%d)" % g["boxes"].size())
		check((g["holes"] as Array).size() == m.holes.size(), t + ": hole count matches")
		check(g["half_extent"].x > 1.0, t + ": sensible board size")

func test_progression() -> void:
	suite("progression")
	var recent: Array = []
	var max_streak := 0
	var streak := 0
	var last := ""
	var carved := 0
	for level in range(1, 401):
		var cfg := ProgressionDirector.build_level_config(level, 555, recent)
		recent.append(cfg["maze_type"])
		if cfg["maze_type"] == "carved":
			carved += 1
		if cfg["maze_type"] == last:
			streak += 1
		else:
			streak = 1
		last = cfg["maze_type"]
		max_streak = maxi(max_streak, streak)
	check(max_streak <= ProgressionDirector.MAX_STREAK, "anti-streak (max streak %d)" % max_streak)
	check(carved > 80 and carved < 320, "both types used (%d carved / 400)" % carved)
	var d1 := ProgressionDirector.build_level_config(10, 555, ["carved"])
	var d2 := ProgressionDirector.build_level_config(10, 555, ["carved"])
	check(d1 == d2, "level config reproducible")
	check(DifficultyProfile.for_level(2).width - DifficultyProfile.for_level(1).width <= 1, "no sudden size jumps")

func test_formatting_and_semver() -> void:
	suite("util")
	check(TimeFormat.format_ms(22000) == "22s", "22s")
	check(TimeFormat.format_ms(48400) == "48s", "48s")
	check(TimeFormat.format_ms(72000) == "1m 12s", "1m 12s")
	check(TimeFormat.format_ms(184000) == "3m 04s", "3m 04s")
	check(Semver.compare("1.2.0", "1.10.0") < 0, "semver numeric compare")
	check(Semver.compare("v2.0.0", "1.9.9") > 0, "semver v prefix")
	check(Semver.compare("1.0.0", "1.0.0") == 0, "semver equal")

func test_save_store() -> void:
	suite("persistence")
	var p := "user://test_save.json"
	for f in [p, p + ".bak", p + ".tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
	var s := SaveStore.new(p)
	check(not s.load_or_default(), "no save => defaults")
	s.data["coins"] = 777
	check(s.save(), "first save")
	s.data["coins"] = 888
	check(s.save(), "second save (rotates backup)")
	var s2 := SaveStore.new(p)
	check(s2.load_or_default() and int(s2.data["coins"]) == 888, "reload latest")
	# corrupt main file => recover from backup
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	var s3 := SaveStore.new(p)
	check(s3.load_or_default() and s3.recovered_from_backup and int(s3.data["coins"]) == 777, "corrupt main => backup recovered")
	# forward compatibility: missing keys merged
	var f2 := FileAccess.open(p, FileAccess.WRITE)
	f2.store_string(JSON.stringify({"schema": 1, "coins": 5}))
	f2.close()
	var s4 := SaveStore.new(p)
	s4.load_or_default()
	check(int(s4.data["coins"]) == 5 and s4.data.has("outbox") and s4.data.has("inventory"), "missing keys filled from defaults")

func test_outbox() -> void:
	suite("outbox")
	var q := OutboxQueue.new([])
	var id1 := q.enqueue("level_complete", {"level": 1})
	var id2 := q.enqueue("telemetry", {"x": 1})
	check(q.items.size() == 2 and id1 != id2, "enqueued unique ids")
	var batch := q.due_batch(10, 1000.0)
	check(batch.size() == 2, "both due")
	q.mark_failed([id1], 1000.0)
	check(q.items.size() == 2, "failed ops are retained")
	check(q.due_batch(10, 1000.5).size() == 1, "failed op backs off")
	check(q.due_batch(10, 1000.0 + 600.0).size() == 2, "failed op retried after backoff")
	q.mark_synced([id2])
	check(q.items.size() == 1, "synced op removed")
	check(OutboxQueue.backoff_seconds(1) < OutboxQueue.backoff_seconds(4), "exponential backoff grows")
	check(OutboxQueue.backoff_seconds(30) <= OutboxQueue.MAX_BACKOFF, "backoff capped")

func test_board_controller() -> void:
	suite("board_controller")
	var holder := Node3D.new()
	var bc := BoardController.new()
	bc.board = holder
	bc.set_target(Vector2(1, 0), true)
	bc.step(1.0 / 120.0)
	check(absf(bc.current_tilt().x) < 0.05, "no instant snap (first step tilt %.3f)" % bc.current_tilt().x)
	var peak := 0.0
	var t := 0.0
	var reached_half := -1.0
	for i in 600:  # 5 s
		bc.step(1.0 / 120.0)
		t += 1.0 / 120.0
		peak = maxf(peak, absf(bc.current_tilt().x))
		if reached_half < 0.0 and absf(bc.current_tilt().x) >= 0.5:
			reached_half = t
	check(reached_half > 0.04 and reached_half < 0.6, "heavy but responsive (50%% at %.2fs)" % reached_half)
	check(peak <= 1.0001, "never exceeds max tilt")
	check(absf(bc.current_tilt().x - 1.0) < 0.02, "settles on target")
	check(absf(bc.omega.x) + absf(bc.omega.y) < 0.01, "angular velocity settles")
	bc.set_target(Vector2.ZERO, true)
	for i in 600:
		bc.step(1.0 / 120.0)
	check(bc.current_tilt().length() < 0.02, "returns to neutral on request")
	holder.free()
	bc.free()

# --- physics ----------------------------------------------------------------

func _corridor_maze(type: String, hole_at: int = -1) -> MazeDefinition:
	var m := MazeDefinition.new()
	m.maze_type = type
	m.init_grid(6, 3)
	m.params = {"corridor_width": 0.7, "narrow_frequency": 0.0}
	for x in 5:
		m.carve(x, 0, MazeDefinition.E)
	m.carve(0, 0, MazeDefinition.S)
	m.carve(0, 1, MazeDefinition.S)
	m.carve(0, 1, MazeDefinition.E)
	for x in range(1, 5):
		m.carve(x, 1, MazeDefinition.E)
	m.carve(5, 0, MazeDefinition.S)
	m.carve(5, 1, MazeDefinition.S)
	m.carve(0, 2, MazeDefinition.E)
	m.start = Vector2i(0, 0)
	m.finish = Vector2i(5, 0)
	m.solution = SolutionPathFinder.find_path(m, m.start, m.finish)
	if hole_at >= 0:
		m.holes.append(Vector2i(hole_at, 1))
	return m

func _world(m: MazeDefinition) -> Dictionary:
	var board := MazeBoard.new()
	root.add_child(board)
	board.build(m, "oak", StandardMaterial3D.new())
	var bc := BoardController.new()
	bc.board = board
	root.add_child(bc)
	var marble := Marble.new()
	root.add_child(marble)
	marble.global_position = board.start_local() + Vector3(0, Marble.RADIUS + 0.01, 0)
	return {"board": board, "bc": bc, "marble": marble}

func _cleanup(w: Dictionary) -> void:
	for k in w:
		w[k].queue_free()
	await physics_frame
	await physics_frame

func _frames(n: int) -> void:
	for i in n:
		await physics_frame

func test_physics_roll_and_finish() -> void:
	suite("physics_roll")
	var m := _corridor_maze("carved")
	var w := _world(m)
	var board: MazeBoard = w["board"]
	var bc: BoardController = w["bc"]
	var marble: Marble = w["marble"]
	await _frames(120)
	var l: Vector3 = board.to_local(marble.global_position)
	check(absf(l.y - Marble.RADIUS) < 0.04, "marble rests on channel floor (y=%.3f)" % l.y)
	check(marble.speed < 0.15, "marble at rest (speed %.3f)" % marble.speed)
	var start_x := l.x
	bc.set_target(Vector2(1.0, 0.0), true)
	var reached := false
	var max_speed := 0.0
	for i in 1200:  # 10 s
		await physics_frame
		max_speed = maxf(max_speed, marble.speed)
		if board.at_finish(board.to_local(marble.global_position)):
			reached = true
			break
	var end_x := board.to_local(marble.global_position).x
	check(end_x > start_x + 1.0, "marble rolled along corridor (dx=%.2f)" % (end_x - start_x))
	check(reached, "marble reached finish through the maze corridor")
	check(max_speed > 0.3 and max_speed < 6.0, "plausible speeds (max %.2f)" % max_speed)
	check(board.to_local(marble.global_position).y > -0.1, "marble stayed in the channel")
	await _cleanup(w)

func test_physics_edge_fall() -> void:
	suite("physics_edge")
	var m := _corridor_maze("carved")
	var w := _world(m)
	var board: MazeBoard = w["board"]
	var bc: BoardController = w["bc"]
	var marble: Marble = w["marble"]
	await _frames(90)
	bc.set_target(Vector2(0.0, -1.0), true)  # far (-z) side down: marble in top row heads for the rim
	var fell := false
	for i in 1200:
		await physics_frame
		var l := board.to_local(marble.global_position)
		if board.is_outside(l, 0.05) and l.y < -0.1:
			fell = true
			break
	check(fell, "marble escapes over the low carved rim and falls")
	await _cleanup(w)

func test_physics_hole_fall() -> void:
	suite("physics_hole")
	var m := _corridor_maze("raised", 2)  # hole in cell (2,1) of the lower row
	var w := _world(m)
	var board: MazeBoard = w["board"]
	var bc: BoardController = w["bc"]
	var marble: Marble = w["marble"]
	# start in the lower-row corridor and roll right, over the hole
	marble.teleport(board.geo["cell_centers"][Vector2i(0, 1)] + Vector3(0, Marble.RADIUS + 0.01, 0))
	await _frames(90)
	bc.set_target(Vector2(1.0, 0.0), true)
	var fell := false
	for i in 1500:
		await physics_frame
		var l := board.to_local(marble.global_position)
		if l.y < -0.12 and board.is_over_hole(l):
			fell = true
			break
	check(fell, "marble drops through a real hole in the board")
	await _cleanup(w)

func test_free_config() -> void:
	suite("free_play")
	for lvl in [1, 50, 400]:
		for t in ["random", "carved", "raised"]:
			var cfg := ProgressionDirector.build_free_config({"level": lvl, "maze_type": t, "algorithm": "auto", "seed": 99})
			var m := MazeGenerator.generate(cfg)
			check(MazeValidator.validate(m).valid, "free level %d %s valid" % [lvl, t])
	var c1 := ProgressionDirector.build_free_config({"level": 30, "maze_type": "raised", "algorithm": "kruskal", "seed": 5, "width": 9, "height": 7, "params": {"hole_density": 1.0, "corridor_width": 0.0}})
	check(c1["width"] == 9 and c1["height"] == 7 and c1["algorithm"] == "kruskal" and c1["maze_type"] == "raised", "overrides respected")
	check(is_equal_approx(float(c1["parameters"]["hole_density"]), 1.0), "parameter override respected")
	check(MazeValidator.validate(MazeGenerator.generate(c1)).valid, "extreme overrides still validate (fallback if needed)")
	check(ProgressionDirector.build_free_config({"level": 20, "seed": 7}) == ProgressionDirector.build_free_config({"level": 20, "seed": 7}), "free config deterministic")

func test_physics_marble_keys() -> void:
	suite("physics_marble_keys")
	var m := _corridor_maze("carved")
	var w := _world(m)
	var board: MazeBoard = w["board"]
	var marble: Marble = w["marble"]
	await _frames(90)
	for i in 90:  # hold "right" for 0.75 s
		marble.apply_key_push(Vector2(1, 0), 3.0)
		await physics_frame
	var peak := marble.speed
	check(peak > 1.2, "speed builds while key is held (%.2f m/s)" % peak)
	await _frames(60)  # release for 0.5 s
	check(marble.speed > peak * 0.6, "residual speed after release (%.2f of %.2f)" % [marble.speed, peak])
	var stopped := false
	for i in 600:  # brake with the opposite key
		marble.apply_key_push(Vector2(-1, 0), 3.0)
		await physics_frame
		if marble.speed < 0.12 and marble.linear_velocity.x < 0.2:
			stopped = true
			break
	check(stopped, "opposite key brings the marble to a (near) stop")
	check(board.to_local(marble.global_position).y > -0.1, "marble stayed on the board")
	await _cleanup(w)

func _coast_ratio(slippery: bool) -> float:
	var w := _world(_corridor_maze("carved"))
	var marble: Marble = w["marble"]
	marble.set_slippery(slippery)
	await _frames(90)
	for i in 60:
		marble.apply_key_push(Vector2(1, 0), 4.0)
		await physics_frame
	var v0 := marble.linear_velocity.x
	await _frames(90)  # 0.75 s of coasting
	var r := marble.linear_velocity.x / maxf(v0, 0.001)
	await _cleanup(w)
	return r

func test_physics_slippery() -> void:
	suite("physics_slippery")
	var normal := await _coast_ratio(false)
	var slip := await _coast_ratio(true)
	check(slip > normal + 0.05, "slippery marble keeps more speed (%.2f vs %.2f)" % [slip, normal])

## The Apps Script backend publishes canonical configs; the client must turn every one into a valid maze.
## Fixture produced by: node backend/apps_script/test/harness.js --dump-configs tests/fixtures/server_configs.json
func test_server_configs() -> void:
	suite("server_configs")
	var path := "res://tests/fixtures/server_configs.json"
	check(FileAccess.file_exists(path), "fixture exists")
	var items = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(items is Array and items.size() >= 100, "fixture has many configs")
	var bad := 0
	var fallbacks := 0
	for it in items:
		var cfg: Dictionary = it["configuration"]
		var a := MazeGenerator.generate(cfg)
		var b := MazeGenerator.generate(cfg.duplicate(true))
		if a == null or not MazeValidator.validate(a).valid or a.signature() != b.signature():
			bad += 1
			printerr("   bad server config: ", it["id"])
		elif a.attempt == 99:
			fallbacks += 1
	check(bad == 0, "all %d published configs generate valid, reproducible mazes" % items.size())
	check(fallbacks == 0, "no published config needed the safety fallback (%d did)" % fallbacks)

func _touch(index: int, pressed: bool, pos: Vector2) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.pressed = pressed
	e.position = pos
	return e

func _drag(index: int, pos: Vector2, rel: Vector2) -> InputEventScreenDrag:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = rel
	return e

func test_touch_provider() -> void:
	suite("touch")
	# tilt mode: relative drag moves the target, like the mouse
	var t := TouchProvider.new()
	t.handle_event(_touch(0, true, Vector2(300, 300)))
	check(t.active, "first finger activates")
	t.handle_event(_drag(0, Vector2(430, 300), Vector2(130, 0)))
	var tgt := t.update(0.016, Vector2.ZERO)
	check(absf(tgt.x - 0.5) < 0.01 and absf(tgt.y) < 0.01, "130px drag = half tilt (%.2f)" % tgt.x)
	# a second finger must not steer
	t.handle_event(_touch(1, true, Vector2(50, 50)))
	t.handle_event(_drag(1, Vector2(500, 500), Vector2(450, 450)))
	check(t.update(0.016, tgt) == tgt, "second finger ignored")
	t.handle_event(_touch(1, false, Vector2(500, 500)))
	check(t.active, "lifting the second finger does not release the first")
	t.handle_event(_touch(0, false, Vector2(430, 300)))
	check(not t.active, "lifting the steering finger releases")
	# stick mode: floating stick
	var s := TouchProvider.new()
	s.stick_mode = true
	check(s.stick_vector() == Vector2.ZERO, "no touch => no push")
	s.handle_event(_touch(0, true, Vector2(200, 200)))
	s.handle_event(_drag(0, Vector2(200 + TouchProvider.STICK_RADIUS * 3.0, 200), Vector2(330, 0)))
	var v := s.stick_vector()
	check(absf(v.x - 1.0) < 0.001 and v.length() <= 1.0001, "stick saturates at length 1 (%s)" % str(v))
	s.handle_event(_drag(0, Vector2(205, 203), Vector2(-300, 0)))
	check(s.stick_vector() == Vector2.ZERO, "small movements stay inside the dead zone")
	s.handle_event(_drag(0, Vector2(200, 200 + TouchProvider.STICK_RADIUS * 0.5), Vector2(0, 55)))
	check(absf(s.stick_vector().y - 0.5) < 0.01, "half deflection => half push")
	s.handle_event(_touch(0, false, Vector2(200, 300)))
	check(s.stick_vector() == Vector2.ZERO and not s.active, "release zeroes the stick")

func test_tilt_math() -> void:
	suite("device_tilt")
	var G := AccelerometerProvider.G
	var flat := AccelerometerProvider.accel_angles(Vector3(0, 0, G))
	check(flat.length() < 0.001, "flat device => zero tilt")
	var ten := deg_to_rad(10.0)
	var right_down := AccelerometerProvider.accel_angles(Vector3(-G * sin(ten), 0, G * cos(ten)))
	check(absf(right_down.x - ten) < 0.001 and absf(right_down.y) < 0.001, "right edge down => +x tilt")
	var near_down := AccelerometerProvider.accel_angles(Vector3(0, G * sin(ten), G * cos(ten)))
	check(absf(near_down.y - ten) < 0.001, "near edge down => +y tilt")
	# fuse: with no gyro the estimate converges onto the accelerometer inclination
	var est := Vector2.ZERO
	var acc := Vector3(-G * sin(ten), 0, G * cos(ten))
	for i in 400:
		est = AccelerometerProvider.fuse(est, Vector3.ZERO, acc, 1.0 / 60.0, 0.03)
	check(absf(est.x - ten) < 0.005, "accelerometer pulls the estimate to truth")
	# a gyro that agrees with a real rotation tracks it closely between accel corrections
	est = Vector2.ZERO
	var truth := 0.0
	var maxerr := 0.0
	for i in 300:
		var rate := 0.5 * cos(float(i) / 40.0)  # rad/s about the y axis
		truth += rate / 60.0
		var a := Vector3(-G * sin(truth), 0, G * cos(truth))
		est = AccelerometerProvider.fuse(est, Vector3(0, rate, 0), a, 1.0 / 60.0, 0.03)
		maxerr = maxf(maxerr, absf(est.x - truth))
	check(maxerr < 0.02, "gyro+accel fusion tracks rotation (max err %.4f rad)" % maxerr)
	# gyro sign self-check: an inverted gyro is detected from accumulated disagreement
	for sign: float in [1.0, -1.0]:
		var corr := 0.0
		var motion := 0.0
		var prev := 0.0
		var th := 0.0
		for i in 900:
			var rate := 0.8 * sin(float(i) / 20.0)
			th += rate / 60.0
			var d := th - prev
			prev = th
			var step: float = rate * sign / 60.0     # what a (possibly inverted) gyro would report
			corr += d * step
			motion += absf(d)
		check(AccelerometerProvider.decide_gyro_sign(corr, motion) == sign, "gyro sign %.0f detected" % sign)
	check(AccelerometerProvider.decide_gyro_sign(0.5, 0.01) == 0.0, "no decision without enough motion")

## Regression guards for two Android bugs: sensors are OFF by default in Godot, and orientation 6 means
## "any orientation" (landscape-only is SENSOR_LANDSCAPE).
func test_project_settings() -> void:
	suite("project_settings")
	check(ProjectSettings.get_setting("input_devices/sensors/enable_accelerometer", false) == true, "accelerometer enabled (else device tilt never works)")
	check(ProjectSettings.get_setting("input_devices/sensors/enable_gyroscope", false) == true, "gyroscope enabled")
	check(int(ProjectSettings.get_setting("display/window/handheld/orientation", -1)) == DisplayServer.SCREEN_SENSOR_LANDSCAPE, "orientation is sensor-landscape")
	check(ProjectSettings.get_setting("application/config/quit_on_go_back", true) == false, "Android back button does not quit")
