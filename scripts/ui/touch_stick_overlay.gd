class_name TouchStickOverlay
extends Control
## Draws the floating virtual stick while a finger steers in the "move marble" scheme.

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	var t := InputManager.touch
	if not t.active:
		return
	var k: float = get_viewport().get_visible_rect().size.x / float(DisplayServer.window_get_size().x)
	var o: Vector2 = t.stick_origin() * k
	var c: Vector2 = o + (t.stick_current() - t.stick_origin()).limit_length(TouchProvider.STICK_RADIUS) * k
	draw_circle(o, TouchProvider.STICK_RADIUS * k, Color(1, 1, 1, 0.05))
	draw_arc(o, TouchProvider.STICK_RADIUS * k, 0, TAU, 48, Color(1, 1, 1, 0.3), 1.5, true)
	draw_circle(c, 22.0 * k, Color(0.93, 0.93, 0.92, 0.75))
