extends Node
## Autoload. Thin client for the Google Apps Script backend (see backend/apps_script).
## Everything here is optional: the game is fully playable offline. No secrets are embedded:
## the player token is issued by the server at registration and stored in the save file.

signal connectivity_changed(online: bool)
signal sync_finished(ok: bool)

const CONFIG_PATH := "res://data/online.json"
const TIMEOUT := 12.0

var api_url: String = ""
var online: bool = false
var _syncing := false
var _failed_streak := 0
var _sync_timer: Timer

func _ready() -> void:
	if FileAccess.file_exists(CONFIG_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if d is Dictionary:
			api_url = str(d.get("api_url", ""))
	_sync_timer = Timer.new()
	_sync_timer.wait_time = 60.0
	_sync_timer.autostart = true
	_sync_timer.timeout.connect(func(): sync_outbox())
	add_child(_sync_timer)

func is_configured() -> bool:
	return api_url != "" and bool(Prefs.get_value("online/enabled"))

## Low-level request. Follows Apps Script's 302 redirect manually (POST -> GET on the echo URL).
## Returns {"ok": bool, "code": int, "data": Variant}.
func _request(method: int, url: String, body: String = "") -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = TIMEOUT
	req.max_redirects = 0
	add_child(req)
	var headers := PackedStringArray(["Content-Type: text/plain;charset=utf-8"])
	var cur_url := url
	var cur_method := method
	var cur_body := body
	for hop in 4:
		var err := req.request(cur_url, headers, cur_method, cur_body)
		if err != OK:
			req.queue_free()
			return {"ok": false, "code": 0, "data": null}
		var r: Array = await req.request_completed
		var result: int = r[0]
		var code: int = r[1]
		var hdrs: PackedStringArray = r[2]
		var bytes: PackedByteArray = r[3]
		if result != HTTPRequest.RESULT_SUCCESS:
			req.queue_free()
			return {"ok": false, "code": 0, "data": null}
		if code in [301, 302, 303, 307, 308]:
			var loc := ""
			for h in hdrs:
				if h.to_lower().begins_with("location:"):
					loc = h.substr(9).strip_edges()
			if loc == "":
				break
			cur_url = loc
			cur_method = HTTPClient.METHOD_GET
			cur_body = ""
			continue
		req.queue_free()
		var parsed = JSON.parse_string(bytes.get_string_from_utf8())
		return {"ok": code >= 200 and code < 300 and parsed != null, "code": code, "data": parsed}
	req.queue_free()
	return {"ok": false, "code": 0, "data": null}

func _set_online(v: bool) -> void:
	if v != online:
		online = v
		connectivity_changed.emit(v)

func call_api(action: String, payload: Dictionary = {}) -> Dictionary:
	if not is_configured():
		return {"ok": false, "error": "offline"}
	var prof: Dictionary = SaveManager.data["profile"]
	var msg := {"v": 1, "action": action, "player_id": prof["player_id"], "token": prof.get("token", ""),
		"payload": payload, "client_version": Game.VERSION}
	var r: Dictionary = await _request(HTTPClient.METHOD_POST, api_url, JSON.stringify(msg))
	_set_online(r["ok"])  # connectivity is judged by a real API round trip, not by a network interface
	if not r["ok"] or not (r["data"] is Dictionary):
		return {"ok": false, "error": "network"}
	return r["data"]

func ensure_registered() -> bool:
	var prof: Dictionary = SaveManager.data["profile"]
	if prof.get("token", "") != "":
		return true
	var res: Dictionary = await call_api("register", {"display_name": prof["display_name"]})
	if res.get("ok", false) and res.has("token"):
		prof["token"] = res["token"]
		SaveManager.save_soon()
		return true
	return false

func get_challenge(period: String = "daily") -> Dictionary:
	var res: Dictionary = await call_api("get_challenge", {"period": period})
	if res.get("ok", false):
		SaveManager.data["daily"]["cached_config"] = res["challenge"]
		SaveManager.save_soon()
	return res

func start_attempt(challenge_id: String) -> String:
	if not await ensure_registered():
		return ""
	var res: Dictionary = await call_api("start_attempt", {"challenge_id": challenge_id})
	return str(res.get("attempt_token", "")) if res.get("ok", false) else ""

func get_leaderboard(challenge_id: String, offset: int = 0, limit: int = 25) -> Dictionary:
	return await call_api("leaderboard", {"challenge_id": challenge_id, "offset": offset, "limit": limit})

## Uploads due outbox operations in batches. Failed operations are kept and retried with backoff.
func sync_outbox() -> void:
	if _syncing or not is_configured() or Game.outbox.items.is_empty():
		return
	_syncing = true
	if not await ensure_registered():
		_syncing = false
		sync_finished.emit(false)
		return
	var ok_all := true
	while true:
		var now := Time.get_unix_time_from_system()
		var batch: Array = Game.outbox.due_batch(20, now)
		if batch.is_empty():
			break
		var ids: Array = batch.map(func(o): return o["id"])
		var res: Dictionary = await call_api("sync", {"ops": batch})
		if res.get("ok", false):
			# server de-duplicates by id; it returns ids it processed (or already had)
			Game.outbox.mark_synced(res.get("done", ids))
			var failed_ids: Array = res.get("rejected", [])
			if not failed_ids.is_empty():
				Game.outbox.mark_failed(failed_ids, now)
			SaveManager.data["sync"]["last_sync"] = int(now)
		else:
			Game.outbox.mark_failed(ids, now)
			ok_all = false
			break
	SaveManager.save_soon()
	_syncing = false
	sync_finished.emit(ok_all)
