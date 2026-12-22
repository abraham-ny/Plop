class_name LoadingOverlay
extends CanvasLayer
## Darkened "please wait" overlay so the game never looks frozen while a 3D scene is prepared
## (first run compiles shaders and builds meshes, which can take a few seconds).

var _rect: ColorRect
var _spinner: Control
var _label: Label
var _t := 0.0
var _closing := false

static func attach(parent: Node, text: String = "Preparing…") -> LoadingOverlay:
	var o := LoadingOverlay.new()
	o.layer = 100
	o.process_mode = Node.PROCESS_MODE_ALWAYS
	o._build(text)
	parent.add_child(o)
	return o

func _build(text: String) -> void:
	_rect = ColorRect.new()
	_rect.color = Color(0.03, 0.03, 0.035, 0.92)
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_rect)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	c.add_child(v)
	_spinner = Control.new()
	_spinner.custom_minimum_size = Vector2(48, 48)
	_spinner.draw.connect(_draw_spinner)
	v.add_child(_spinner)
	_label = UiKit.label(text, 18, UiKit.DIM)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_label)

func _draw_spinner() -> void:
	var c := Vector2(24, 24)
	_spinner.draw_arc(c, 18.0, 0.0, TAU, 48, Color(1, 1, 1, 0.12), 2.0, true)
	_spinner.draw_arc(c, 18.0, _t * 4.0, _t * 4.0 + 1.6, 24, Color(0.93, 0.93, 0.92, 0.9), 2.5, true)

func set_text(t: String) -> void:
	_label.text = t

func _process(delta: float) -> void:
	_t += delta
	_spinner.queue_redraw()

## Fades out and frees itself.
func finish() -> void:
	if _closing:
		return
	_closing = true
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_property(_rect, "modulate:a", 0.0, 0.35)
	tw.finished.connect(queue_free)
