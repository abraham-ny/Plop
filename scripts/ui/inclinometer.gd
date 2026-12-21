class_name Inclinometer
extends Control
## Refined two-axis board inclinometer (bottom-centre of the HUD): neutral cross, max-tilt ring,
## moving dot for actual board inclination. A separate thin arc on the right shows marble danger.

var tilt := Vector2.ZERO   ## -1..1, x = right down, y = near side down
var danger := 0.0          ## 0..1 marble proximity to an edge / hole (not board inclination)

func _init() -> void:
	custom_minimum_size = Vector2(150, 150)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_state(t: Vector2, d: float) -> void:
	if t != tilt or d != danger:
		tilt = t
		danger = d
		queue_redraw()

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 14.0
	var ink := Color(0.93, 0.93, 0.92)
	draw_circle(c, r, Color(0.05, 0.05, 0.06, 0.45))
	draw_arc(c, r, 0, TAU, 64, Color(ink, 0.35), 1.2, true)
	draw_arc(c, r * 0.5, 0, TAU, 48, Color(ink, 0.14), 1.0, true)
	draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), Color(ink, 0.18), 1.0)
	draw_line(c + Vector2(0, -r), c + Vector2(0, r), Color(ink, 0.18), 1.0)
	for i in 24:  # tick marks on the max-tilt ring
		var a := TAU * float(i) / 24.0
		var l := 6.0 if i % 6 == 0 else 3.0
		draw_line(c + Vector2(cos(a), sin(a)) * (r - l), c + Vector2(cos(a), sin(a)) * r, Color(ink, 0.4), 1.0)
	var p := c + tilt.limit_length(1.0) * r
	var warn := clampf((tilt.length() - 0.85) / 0.15, 0.0, 1.0)
	var col := ink.lerp(Color(0.86, 0.6, 0.45), warn)
	if tilt.length() > 0.02:
		draw_line(c, p, Color(col, 0.35), 1.5, true)
	draw_circle(p, 5.0, col)
	draw_arc(p, 8.0, 0, TAU, 24, Color(col, 0.4), 1.0, true)
	draw_circle(c, 1.8, Color(ink, 0.6))
	# marble danger: thin arc on the right side, hidden when safe
	if danger > 0.02:
		var cd := Color(0.86, 0.6, 0.45, 0.25 + 0.6 * danger)
		draw_arc(c, r + 8.0, -0.7, -0.7 + 1.4 * danger, 24, cd, 2.5, true)
