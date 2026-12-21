class_name PlopRng
extends RefCounted
## Deterministic, platform-independent PRNG (xorshift32 with integer-only state).
## Part of generator specification v1: DO NOT change behaviour without bumping
## MazeGenerator.GENERATOR_VERSION.

var _s: int = 1

func _init(seed_value: int = 1) -> void:
	reseed(seed_value)

func reseed(v: int) -> void:
	_s = ((v & 0xFFFFFFFF) ^ 0x9E3779B9) & 0xFFFFFFFF
	if _s == 0:
		_s = 0x6D2B79F5
	for i in 6:
		next_u32()

func next_u32() -> int:
	var x: int = _s
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	_s = x & 0xFFFFFFFF
	return _s

func next_float() -> float:
	return float(next_u32()) / 4294967296.0

## Inclusive integer range.
func range_i(lo: int, hi: int) -> int:
	if hi <= lo:
		return lo
	return lo + int(next_float() * float(hi - lo + 1))

func chance(p: float) -> bool:
	return next_float() < p

func pick(arr: Array):
	return arr[range_i(0, arr.size() - 1)]

func shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := range_i(0, i)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t

## Mixes two integers into a 32-bit seed (used for per-level seeds).
static func mix(a: int, b: int) -> int:
	var h: int = (a & 0xFFFFFFFF) ^ ((b * 2654435761) & 0xFFFFFFFF)
	h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	return (h ^ (h >> 16)) & 0xFFFFFFFF
