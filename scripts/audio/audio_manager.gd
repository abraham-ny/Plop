extends Node
## Autoload. Physical, velocity-driven sound: rolling beds, impact one-shots, UI and events.
## Buses: Master > SFX, UI, Ambient (created at runtime).

var _sounds: Dictionary = {}
var _roll_wood: AudioStreamPlayer
var _roll_channel: AudioStreamPlayer
var _creak: AudioStreamPlayer
var _pool: Array[AudioStreamPlayer] = []
var _ui: AudioStreamPlayer
var _pool_i := 0
var _last_impact: Dictionary = {}
var _roll_target := 0.0
var _roll_vol := 0.0
var _carved := true
var _creak_target := 0.0
var _creak_vol := 0.0
var _rng := RandomNumberGenerator.new()

const MIN_IMPACT_GAP := 0.06

func _ready() -> void:
	for n in ["SFX", "UI", "Ambient"]:
		if AudioServer.get_bus_index(n) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, "Master")
	_sounds = SoundSynth.build_all()
	for id in _sounds.keys():  # prefer replacement files if provided
		var p := "res://resources/audio/%s.wav" % id
		if ResourceLoader.exists(p):
			_sounds[id] = load(p)
	_roll_wood = _loop_player("roll_wood", "SFX")
	_roll_channel = _loop_player("roll_channel", "SFX")
	_creak = _loop_player("creak", "Ambient")
	for i in 8:
		var pl := AudioStreamPlayer.new()
		pl.bus = "SFX"
		add_child(pl)
		_pool.append(pl)
	_ui = AudioStreamPlayer.new()
	_ui.bus = "UI"
	add_child(_ui)
	apply_prefs()
	Prefs.changed.connect(func(_k): apply_prefs())

func _loop_player(id: String, bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = _sounds[id]
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p

func apply_prefs() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, float(Prefs.get_value("audio/master")))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(0.0001, float(Prefs.get_value("audio/effects")))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("UI"), linear_to_db(maxf(0.0001, float(Prefs.get_value("audio/ui")))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Ambient"), linear_to_db(maxf(0.0001, float(Prefs.get_value("audio/ambient")))))

func _pick(id: String) -> AudioStream:
	var v = _sounds[id]
	return v[_rng.randi() % v.size()] if v is Array else v

func _play(id: String, vol_db: float, pitch: float = 1.0) -> void:
	var p := _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = _pick(id)
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.play()

## Collision intensity (m/s of velocity change along the contact normal) shapes volume and pitch.
func play_impact(strength: float, kind: String, carved: bool = true) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last_impact.get(kind, -1.0)) < MIN_IMPACT_GAP:
		return  # no sound stacking on rapid repeated contacts
	_last_impact[kind] = now
	var s: float = clampf(strength / 4.0, 0.0, 1.0)
	var vol := lerpf(-26.0, -3.0, pow(s, 0.7))
	var pitch := lerpf(0.92, 1.12, 1.0 - s) * _rng.randf_range(0.97, 1.03)
	_play("hit_boundary" if kind == "boundary" else ("hit_wall" if kind == "wall" else "hit_floor"), vol, pitch)

## Called every frame while playing. speed in m/s; `grounded` = marble touching the floor.
func update_rolling(speed: float, grounded: bool, wall_near: bool, carved: bool) -> void:
	_carved = carved
	var s: float = clampf(speed / 2.2, 0.0, 1.0)
	_roll_target = pow(s, 1.2) * (1.0 if grounded else 0.0) * (1.0 + (0.25 if wall_near else 0.0))
	_roll_wood.pitch_scale = 0.7 + s * 0.9
	_roll_channel.pitch_scale = 0.7 + s * 0.8

func update_board_motion(angular_speed: float) -> void:
	_creak_target = clampf(angular_speed / 0.5, 0.0, 1.0) * 0.5

func silence_rolling() -> void:
	_roll_target = 0.0
	_creak_target = 0.0

func _process(delta: float) -> void:
	_roll_vol = lerpf(_roll_vol, _roll_target, 1.0 - exp(-12.0 * delta))
	_creak_vol = lerpf(_creak_vol, _creak_target, 1.0 - exp(-8.0 * delta))
	var db := linear_to_db(maxf(0.0001, _roll_vol)) - 8.0
	_roll_wood.volume_db = -80.0 if _carved else maxf(-80.0, db)
	_roll_channel.volume_db = maxf(-80.0, db) if _carved else -80.0
	_creak.volume_db = maxf(-80.0, linear_to_db(maxf(0.0001, _creak_vol)) - 14.0)

func play_event(id: String) -> void:
	match id:
		"fall": _play("fall", -8.0)
		"hole": _play("hole", -4.0)
		"finish": _play("finish", -6.0)
		"complete": _play("complete", -6.0)
		"fail": _play("fail", -8.0)

func play_ui(id: String = "ui_click") -> void:
	_ui.stream = _pick(id)
	_ui.volume_db = -6.0
	_ui.play()
