class_name SaveStore
extends RefCounted
## Versioned JSON persistence with atomic writes and backup recovery.
## (SQLite was evaluated: it needs a native GDExtension per platform, which conflicts with the
## "no heavy dependencies / Android-friendly" goals, so structured JSON is used instead.)

const SCHEMA_VERSION := 1

var path: String
var data: Dictionary = {}
var recovered_from_backup: bool = false
var last_error: String = ""

func _init(p: String = "user://plop_save.json") -> void:
	path = p
	data = default_data()

static func _random_id() -> String:
	return Crypto.new().generate_random_bytes(8).hex_encode()

static func default_data() -> Dictionary:
	return {
		"schema": SCHEMA_VERSION,
		"profile": {"player_id": "p_" + _random_id(), "display_name": "Player",
			"created": int(Time.get_unix_time_from_system()), "campaign_seed": int(Crypto.new().generate_random_bytes(4).decode_u32(0)), "token": ""},
		"progress": {"started": false, "level": 1, "recent_types": [], "records": {}, "completed": 0, "total_falls": 0, "total_time_ms": 0},
		"coins": 100,
		"revive_tokens": 1,
		"inventory": {"marbles": ["clear", "amber"], "woods": ["oak"]},
		"equipped": {"marble": "clear", "wood": "oak"},
		"custom_marbles": {},
		"settings": {},
		"achievements": {},
		"outbox": [],
		"sync": {"last_sync": 0, "last_update_check": 0, "offline_notice_dismissed": false},
		"daily": {"last_completed": "", "cached_config": {}},
		"current_level_config": {},
		"free_settings": {},
	}

func _read(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	var txt := FileAccess.get_file_as_string(p)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary and parsed.has("schema"):
		return parsed
	return null

## Loads the save (or backup, or defaults). Returns true if existing data was loaded.
func load_or_default() -> bool:
	recovered_from_backup = false
	var d = _read(path)
	if d == null:
		d = _read(path + ".bak")
		if d != null:
			recovered_from_backup = true
	if d == null:
		data = default_data()
		return false
	data = _merge_defaults(_migrate(d), default_data())
	return true

func _migrate(d: Dictionary) -> Dictionary:
	var v: int = int(d.get("schema", 0))
	# future: if v < 2: ... transform ...; v = 2
	d["schema"] = maxi(v, SCHEMA_VERSION)
	return d

## Adds any missing top-level/second-level keys from defaults (forward compatibility).
func _merge_defaults(d: Dictionary, def: Dictionary) -> Dictionary:
	for k in def:
		if not d.has(k):
			d[k] = def[k]
		elif d[k] is Dictionary and def[k] is Dictionary and k != "settings" and k != "records":
			for kk in (def[k] as Dictionary):
				if not (d[k] as Dictionary).has(kk):
					d[k][kk] = def[k][kk]
	return d

## Atomic write: tmp file -> verify -> rotate old to .bak -> rename tmp into place.
func save() -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_error = "cannot open %s (%d)" % [tmp, FileAccess.get_open_error()]
		return false
	f.store_string(JSON.stringify(data))
	f.flush()
	f.close()
	var check = _read(tmp)
	if check == null:
		last_error = "verification of temp file failed"
		return false
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, path + ".bak")
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		last_error = "rename failed (%d)" % err
		return false
	return true
