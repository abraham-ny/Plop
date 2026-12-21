class_name SoundSynth
extends RefCounted
## Procedural PLACEHOLDER sounds. Every sound is synthesised at startup so the project ships with no
## audio files. To replace one, drop a WAV/OGG into resources/audio/ named after the sound id
## (e.g. resources/audio/hit_wall.wav) - AudioManager prefers files over synthesis.

const RATE := 22050

static func _to_wav(buf: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, clampi(int(buf[i] * 32767.0), -32768, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w

static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b

## Damped wooden knock: a few inharmonic partials + a tiny noise click.
static func knock(freq: float, decay: float, seconds: float, noise_amt: float, seed_v: int) -> AudioStreamWAV:
	var rng := PlopRng.new(seed_v)
	var b := _buf(seconds)
	var ratios := [1.0, 2.31, 3.87, 5.2]
	var amps := [1.0, 0.55, 0.3, 0.15]
	for i in b.size():
		var t: float = float(i) / RATE
		var s := 0.0
		for k in 4:
			s += sin(TAU * freq * ratios[k] * t) * amps[k] * exp(-t * decay * (1.0 + float(k) * 0.7))
		var click: float = (rng.next_float() * 2.0 - 1.0) * noise_amt * exp(-t * 300.0)
		b[i] = (s * 0.4 + click) * minf(1.0, t * 800.0)
	return _to_wav(b)

## Seamless looping filtered noise (rolling / creaking beds).
static func noise_loop(seconds: float, lowpass: float, hp_mix: float, am_hz: float, seed_v: int) -> AudioStreamWAV:
	var rng := PlopRng.new(seed_v)
	var n: int = int(seconds * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var x: float = rng.next_float() * 2.0 - 1.0
		y += lowpass * (x - y)
		y2 += 0.01 * (y - y2)
		var v: float = y - y2 * hp_mix
		var am: float = 1.0
		if am_hz > 0.0:
			am = 0.75 + 0.25 * sin(TAU * am_hz * float(i) / RATE)
		raw[i] = v * am * 1.6
	var xf: int = 2000  # crossfade tail into head for a seamless loop
	for i in xf:
		var a: float = float(i) / float(xf)
		raw[i] = raw[i] * a + raw[n - xf + i] * (1.0 - a)
	var out := raw.slice(0, n - xf)
	return _to_wav(out, true)

static func fall_whoosh() -> AudioStreamWAV:
	var rng := PlopRng.new(3)
	var b := _buf(1.4)
	var ph := 0.0
	var y := 0.0
	for i in b.size():
		var t: float = float(i) / RATE
		var f: float = 520.0 * exp(-t * 1.6) + 70.0
		ph += TAU * f / RATE
		y += 0.08 * ((rng.next_float() * 2.0 - 1.0) - y)
		b[i] = (sin(ph) * 0.3 + y * 0.5) * exp(-t * 1.8) * minf(1.0, t * 40.0)
	return _to_wav(b)

## The signature "plop": fast falling sine with a soft bubble.
static func plop() -> AudioStreamWAV:
	var b := _buf(0.55)
	var ph := 0.0
	for i in b.size():
		var t: float = float(i) / RATE
		var f: float = 180.0 + 700.0 * exp(-t * 22.0)
		ph += TAU * f / RATE
		b[i] = sin(ph) * exp(-t * 9.0) * 0.8 * minf(1.0, t * 300.0)
	return _to_wav(b)

static func chime(notes: Array, spacing: float, seconds: float) -> AudioStreamWAV:
	var b := _buf(seconds)
	for n in notes.size():
		var f: float = notes[n]
		var t0: float = float(n) * spacing
		for i in b.size():
			var t: float = float(i) / RATE - t0
			if t < 0.0:
				continue
			b[i] += (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * exp(-t * 3.2) * 0.22 * minf(1.0, t * 400.0)
	return _to_wav(b)

static func ui_tick(freq: float) -> AudioStreamWAV:
	var rng := PlopRng.new(11)
	var b := _buf(0.07)
	for i in b.size():
		var t: float = float(i) / RATE
		b[i] = (sin(TAU * freq * t) * 0.5 + (rng.next_float() * 2.0 - 1.0) * 0.25 * exp(-t * 500.0)) * exp(-t * 70.0)
	return _to_wav(b)

static func thud() -> AudioStreamWAV:
	var b := _buf(0.5)
	var ph := 0.0
	for i in b.size():
		var t: float = float(i) / RATE
		ph += TAU * (110.0 * exp(-t * 4.0) + 45.0) / RATE
		b[i] = sin(ph) * exp(-t * 8.0) * 0.8
	return _to_wav(b)

static func build_all() -> Dictionary:
	return {
		"hit_wall": [knock(430.0, 38.0, 0.3, 0.5, 1), knock(470.0, 42.0, 0.3, 0.5, 2), knock(395.0, 36.0, 0.3, 0.5, 3)],
		"hit_floor": [knock(760.0, 70.0, 0.15, 0.3, 4), knock(820.0, 75.0, 0.15, 0.3, 5)],
		"hit_boundary": [knock(260.0, 26.0, 0.4, 0.5, 6), knock(290.0, 28.0, 0.4, 0.5, 7)],
		"roll_wood": noise_loop(1.2, 0.22, 0.6, 0.0, 21),
		"roll_channel": noise_loop(1.2, 0.09, 0.3, 11.0, 22),
		"creak": noise_loop(1.5, 0.03, 0.1, 3.0, 23),
		"fall": fall_whoosh(),
		"hole": plop(),
		"finish": chime([523.25, 659.25, 783.99], 0.12, 1.6),
		"complete": chime([392.0, 523.25, 659.25, 783.99, 1046.5], 0.14, 2.2),
		"fail": thud(),
		"ui_click": ui_tick(1400.0),
		"ui_hover": ui_tick(1900.0),
	}
