extends Node
## Autoload. Game state, campaign progression, rewards and scene flow.

signal level_finished(result: Dictionary)
signal achievement_unlocked(id: String)

const SCENE_HOME := "res://scenes/home/home.tscn"
const SCENE_GAMEPLAY := "res://scenes/gameplay/gameplay.tscn"
const SCENE_DEBUGGER := "res://scenes/menus/maze_debugger.tscn"
const VERSION := "0.1.0"

const ACHIEVEMENTS := {
	"first_roll": "Finish your first maze",
	"ten_levels": "Finish ten campaign levels",
	"flawless": "Finish a maze without falling",
	"plop": "Drop into a hole",
	"daily": "Complete a daily challenge",
	"collector": "Own five marbles",
}

## Describes what gameplay should load: {mode, config, label, [challenge_id], [debug]}
var pending: Dictionary = {}
var last_result: Dictionary = {}
var outbox: OutboxQueue

func _ready() -> void:
	free_settings = (SaveManager.data.get("free_settings", {}) as Dictionary).duplicate(true)
	outbox = OutboxQueue.new(SaveManager.data["outbox"])

# --- scene flow -----------------------------------------------------------------

func go_home() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(SCENE_HOME)

## True once the player has a campaign career worth continuing.
func has_career() -> bool:
	var prog: Dictionary = SaveManager.data["progress"]
	return bool(prog.get("started", false)) or int(prog["level"]) > 1 or not (prog["records"] as Dictionary).is_empty()

var free_settings: Dictionary = {}

## Free play: no timer, no records, no rewards. `s` is described in ProgressionDirector.build_free_config.
func play_free(s: Dictionary, new_seed: bool = false) -> void:
	var st: Dictionary = s.duplicate(true)
	if new_seed or not st.has("seed"):
		st["seed"] = int(Crypto.new().generate_random_bytes(4).decode_u32(0))
	free_settings = st
	SaveManager.data["free_settings"] = st
	SaveManager.save_soon()
	var cfg := ProgressionDirector.build_free_config(st)
	play({"mode": "free", "level": int(cfg["level"]), "config": cfg, "label": "Free play  -  level %d" % int(cfg["level"])})

func play(spec: Dictionary) -> void:
	if spec.get("mode", "") == "campaign" and not bool(SaveManager.data["progress"].get("started", false)):
		SaveManager.data["progress"]["started"] = true
		SaveManager.save_soon()
	pending = spec
	get_tree().paused = false
	get_tree().change_scene_to_file(SCENE_GAMEPLAY)

# --- campaign ---------------------------------------------------------------------

func campaign_level() -> int:
	return int(SaveManager.data["progress"]["level"])

func campaign_config(level: int) -> Dictionary:
	var prog: Dictionary = SaveManager.data["progress"]
	var cur: Dictionary = SaveManager.data["current_level_config"]
	if not cur.is_empty() and int(cur.get("level", -1)) == level:
		return cur  # stored so the exact level is reproducible after restart
	var cfg := ProgressionDirector.build_level_config(level, int(SaveManager.data["profile"]["campaign_seed"]), prog["recent_types"])
	SaveManager.data["current_level_config"] = cfg
	SaveManager.save_soon()
	return cfg

func play_campaign() -> void:
	var lvl := campaign_level()
	play({"mode": "campaign", "level": lvl, "config": campaign_config(lvl), "label": "Level %d" % lvl})

## Overwrites campaign progress (coins and cosmetics are kept). Callers must warn the player first.
func new_game() -> void:
	SaveManager.reset_campaign()
	SaveManager.data["profile"]["campaign_seed"] = int(Crypto.new().generate_random_bytes(4).decode_u32(0))
	play_campaign()

func par_time_ms(def: MazeDefinition) -> int:
	return int((float(def.solution.size()) * 0.9 + 6.0) * 1000.0)

func stars_for(time_ms: int, falls: int, par_ms: int) -> int:
	if falls == 0 and time_ms <= par_ms:
		return 3
	if falls <= 1 or time_ms <= par_ms * 2:
		return 2
	return 1

func complete_level(spec: Dictionary, time_ms: int, falls: int, def: MazeDefinition) -> Dictionary:
	var stars := stars_for(time_ms, falls, par_time_ms(def))
	var level: int = int(spec.get("level", 0))
	var coins := 0
	var prog: Dictionary = SaveManager.data["progress"]
	var mode: String = spec.get("mode", "campaign")
	if mode == "campaign":
		coins = 10 + stars * 5 + level / 5
		var key := str(level)
		var rec: Dictionary = prog["records"].get(key, {})
		if rec.is_empty() or time_ms < int(rec.get("time_ms", 1 << 40)):
			prog["records"][key] = {"time_ms": time_ms, "falls": falls, "stars": stars, "seed": spec["config"]["seed"]}
		if level == int(prog["level"]):
			prog["level"] = level + 1
			prog["completed"] = int(prog["completed"]) + 1
			var recent: Array = prog["recent_types"]
			recent.append(spec["config"]["maze_type"])
			if recent.size() > 8:
				recent.pop_front()
			SaveManager.data["current_level_config"] = {}
		outbox.enqueue("level_complete", {"level": level, "time_ms": time_ms, "falls": falls, "seed": spec["config"]["seed"],
			"generator_version": spec["config"]["generator_version"], "maze_type": spec["config"]["maze_type"]})
	elif mode == "daily":
		coins = 25 + stars * 10
		outbox.enqueue("challenge_complete", {"challenge_id": spec.get("challenge_id", ""), "time_ms": time_ms, "falls": falls,
			"submission_id": OutboxQueue.new_id(), "attested": bool(spec.get("attempt_token", "") != ""),
			"attempt_token": spec.get("attempt_token", "")})
		SaveManager.data["daily"]["last_completed"] = spec.get("challenge_id", "")
		unlock("daily")
	prog["total_falls"] = int(prog["total_falls"]) + falls
	prog["total_time_ms"] = int(prog["total_time_ms"]) + time_ms
	SaveManager.add_coins(coins)
	unlock("first_roll")
	if falls == 0:
		unlock("flawless")
	if int(prog["completed"]) >= 10:
		unlock("ten_levels")
	SaveManager.save_soon()
	last_result = {"time_ms": time_ms, "falls": falls, "stars": stars, "coins": coins, "mode": mode, "level": level}
	level_finished.emit(last_result)
	return last_result

func unlock(id: String) -> void:
	var a: Dictionary = SaveManager.data["achievements"]
	if not a.has(id):
		a[id] = int(Time.get_unix_time_from_system())
		achievement_unlocked.emit(id)
		SaveManager.save_soon()

# --- economy ------------------------------------------------------------------------

func owns(kind: String, id: String) -> bool:
	return (SaveManager.data["inventory"][kind] as Array).has(id)

## Spends earned coins. Real-money purchases are NOT handled here (no store integration yet).
func buy(kind: String, id: String, price: int) -> bool:
	if owns(kind, id):
		return true
	if int(SaveManager.data["coins"]) < price:
		return false
	SaveManager.add_coins(-price)
	SaveManager.data["inventory"][kind].append(id)
	if (SaveManager.data["inventory"]["marbles"] as Array).size() >= 5:
		unlock("collector")
	SaveManager.save_soon()
	return true

func equip(slot: String, id: String) -> void:
	SaveManager.data["equipped"][slot] = id
	SaveManager.save_soon()

func use_revive_token() -> bool:
	if int(SaveManager.data["revive_tokens"]) > 0:
		SaveManager.data["revive_tokens"] = int(SaveManager.data["revive_tokens"]) - 1
		SaveManager.save_soon()
		return true
	return false
