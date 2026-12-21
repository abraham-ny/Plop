extends Node
## Autoload. Owns the player's persistent data (profile, progression, economy, outbox...).

signal saved
signal coins_changed(coins: int)

var store: SaveStore
var data: Dictionary:
	get: return store.data
var _dirty := false
var _timer: Timer

func _enter_tree() -> void:
	store = SaveStore.new("user://plop_save.json")
	store.load_or_default()

func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = 1.0
	_timer.timeout.connect(save_now)
	add_child(_timer)
	if store.recovered_from_backup:
		push_warning("Save file was damaged; recovered from backup.")
	get_tree().root.close_requested.connect(save_now)

func save_soon() -> void:
	_dirty = true
	if is_inside_tree() and _timer.is_stopped():
		_timer.start()

func save_now() -> void:
	if store.save():
		_dirty = false
		saved.emit()
	else:
		push_error("Save failed: " + store.last_error)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _dirty:
			save_now()

func add_coins(n: int) -> void:
	data["coins"] = maxi(0, int(data["coins"]) + n)
	coins_changed.emit(int(data["coins"]))
	save_soon()

func reset_campaign() -> void:
	data["progress"] = SaveStore.default_data()["progress"]
	data["current_level_config"] = {}
	save_soon()
