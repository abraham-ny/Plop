class_name TimeFormat
extends RefCounted

## 22s, 48s, 1m 12s, 3m 04s
static func format_ms(ms: int) -> String:
	var total: int = int(round(float(ms) / 1000.0))
	if total < 60:
		return "%ds" % total
	return "%dm %02ds" % [total / 60, total % 60]

## Precise form for HUD timer: 0:07.4
static func format_clock(ms: int) -> String:
	var s: float = float(ms) / 1000.0
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]
