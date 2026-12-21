extends Node
## Autoload. Checks a hosted version manifest about once per 24h, downloads the platform build,
## verifies SHA-256 and hands over to the platform installer. Never overwrites a running binary.

signal update_available(info: Dictionary)
signal download_progress(fraction: float)
signal download_finished(ok: bool, message: String)

const CONFIG_PATH := "res://data/online.json"
const CHECK_INTERVAL := 24 * 3600
const UPDATE_DIR := "user://updates"

var manifest_url: String = ""
var latest: Dictionary = {}

func _ready() -> void:
	if FileAccess.file_exists(CONFIG_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if d is Dictionary:
			manifest_url = str(d.get("manifest_url", ""))
	await get_tree().create_timer(3.0).timeout
	check_if_due()

static func platform_key() -> String:
	if OS.has_feature("windows"):
		return "windows"
	if OS.has_feature("android"):
		return "android"
	if OS.has_feature("macos"):
		return "macos"
	return "linux"

func check_if_due(force: bool = false) -> void:
	if manifest_url == "" or not bool(Prefs.get_value("online/updates")):
		return
	var sync: Dictionary = SaveManager.data["sync"]
	var now := int(Time.get_unix_time_from_system())
	if not force and now - int(sync["last_update_check"]) < CHECK_INTERVAL:
		return
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)
	if req.request(manifest_url) != OK:
		req.queue_free()
		return
	var r: Array = await req.request_completed
	req.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200:
		return  # try again next launch; do not update the timestamp
	var m = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8())
	if not (m is Dictionary):
		return
	sync["last_update_check"] = now
	SaveManager.save_soon()
	evaluate_manifest(m)

## Public for tests: decides whether `m` describes a newer version than the running one.
func evaluate_manifest(m: Dictionary) -> bool:
	var ver: String = str(m.get("latest_version", "0.0.0"))
	if Semver.compare(ver, Game.VERSION) > 0:
		latest = m
		update_available.emit(m)
		return true
	return false

func is_mandatory() -> bool:
	return not latest.is_empty() and Semver.compare(Game.VERSION, str(latest.get("minimum_supported_version", "0.0.0"))) < 0

func download_update() -> void:
	var dl: Dictionary = latest.get("downloads", {}).get(platform_key(), {})
	if dl.is_empty():
		download_finished.emit(false, "No download for this platform.")
		return
	DirAccess.make_dir_recursive_absolute(UPDATE_DIR)
	var file_name: String = str(dl["url"]).get_file()
	var path := "%s/%s" % [UPDATE_DIR, file_name]
	var req := HTTPRequest.new()
	req.download_file = path
	req.use_threads = true
	add_child(req)
	if req.request(str(dl["url"])) != OK:
		req.queue_free()
		download_finished.emit(false, "Could not start download.")
		return
	var t := Timer.new()
	t.wait_time = 0.25
	add_child(t)
	t.timeout.connect(func():
		var total := req.get_body_size()
		if total > 0:
			download_progress.emit(float(req.get_downloaded_bytes()) / float(total)))
	t.start()
	var r: Array = await req.request_completed
	t.queue_free()
	req.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200:
		download_finished.emit(false, "Download failed.")
		return
	var actual := FileAccess.get_sha256(path)
	if actual.to_lower() != str(dl.get("sha256", "")).to_lower():
		DirAccess.remove_absolute(path)
		download_finished.emit(false, "Integrity check failed (SHA-256 mismatch). The file was discarded.")
		return
	download_finished.emit(true, ProjectSettings.globalize_path(path))

## Hands the verified download to the platform's installer path. Save data lives in user:// and is untouched.
func install(downloaded_path: String) -> void:
	SaveManager.save_now()
	match platform_key():
		"windows":
			# A separate helper waits for this process to exit, then expands the archive over the install dir.
			var dir := OS.get_executable_path().get_base_dir()
			var script := ProjectSettings.globalize_path(UPDATE_DIR) + "/apply_update.cmd"
			var f := FileAccess.open(script, FileAccess.WRITE)
			f.store_string("@echo off\r\ntimeout /t 3 /nobreak >nul\r\npowershell -NoProfile -Command \"Expand-Archive -LiteralPath '%s' -DestinationPath '%s' -Force\"\r\nstart \"\" \"%s\"\r\n" % [downloaded_path, dir, OS.get_executable_path()])
			f.close()
			OS.create_process("cmd.exe", ["/c", script])
			get_tree().quit()
		"android":
			OS.shell_open(str(latest.get("release_url", "")))  # user confirms in the system package installer
		_:
			OS.shell_open(str(latest.get("release_url", "")))
