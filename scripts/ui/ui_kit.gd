class_name UiKit
extends RefCounted
## Minimalist UI toolkit: neutral colours, translucent panels, thin borders, restrained type.

const INK := Color(0.93, 0.93, 0.92)
const DIM := Color(0.93, 0.93, 0.92, 0.55)
const PANEL := Color(0.08, 0.08, 0.09, 0.62)
const LINE := Color(1, 1, 1, 0.14)
const ACCENT := Color(0.86, 0.74, 0.55)

## True on phones/tablets. PLOP_FORCE_TOUCH=1 forces the touch UI on desktop (testing, touch-screen PCs).
static func is_touch() -> bool:
	return OS.has_feature("mobile") or OS.get_environment("PLOP_FORCE_TOUCH") == "1"

## Pads a full-screen Control by the display's safe area (notches, rounded corners, system bars).
static func apply_safe_area(c: Control) -> void:
	if not is_touch():
		return
	var safe := DisplayServer.get_display_safe_area()
	var win_pos := DisplayServer.window_get_position()
	var win := DisplayServer.window_get_size()
	if safe.size.x <= 0 or win.x <= 0 or c.get_viewport() == null:
		return
	# insets of the safe area relative to the window (never negative: a window inside the safe area needs none)
	var left := maxi(0, safe.position.x - win_pos.x)
	var top := maxi(0, safe.position.y - win_pos.y)
	var right := maxi(0, (win_pos.x + win.x) - safe.end.x)
	var bottom := maxi(0, (win_pos.y + win.y) - safe.end.y)
	var k: float = c.get_viewport().get_visible_rect().size.x / float(win.x)
	c.offset_left = float(left) * k
	c.offset_top = float(top) * k
	c.offset_right = -float(right) * k
	c.offset_bottom = -float(bottom) * k

static func box(bg: Color, border: Color = LINE, radius: int = 6, pad: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.shadow_color = Color(0, 0, 0, 0.25)
	s.shadow_size = 8
	return s

static func theme() -> Theme:
	var t := Theme.new()
	t.set_default_font_size(22 if is_touch() else 18)
	t.set_color("font_color", "Label", INK)
	for st in ["Button", "OptionButton", "CheckBox"]:
		t.set_color("font_color", st, INK)
		t.set_color("font_hover_color", st, Color.WHITE)
		t.set_color("font_pressed_color", st, ACCENT)
		t.set_color("font_focus_color", st, INK)
	t.set_stylebox("normal", "Button", box(Color(1, 1, 1, 0.04)))
	t.set_stylebox("hover", "Button", box(Color(1, 1, 1, 0.1), Color(1, 1, 1, 0.3)))
	t.set_stylebox("pressed", "Button", box(Color(1, 1, 1, 0.16), ACCENT))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), Color(1, 1, 1, 0.4)))
	t.set_stylebox("normal", "OptionButton", box(Color(1, 1, 1, 0.05)))
	t.set_stylebox("hover", "OptionButton", box(Color(1, 1, 1, 0.1)))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, LINE, 8, 18))
	t.set_stylebox("panel", "PopupPanel", box(Color(0.1, 0.1, 0.11, 0.96)))
	for sl in ["HSlider"]:  # thin, visible slider track
		var track := StyleBoxFlat.new()
		track.bg_color = Color(1, 1, 1, 0.16)
		track.set_corner_radius_all(2)
		track.content_margin_top = 2
		track.content_margin_bottom = 2
		t.set_stylebox("slider", sl, track)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(ACCENT, 0.7)
		fill.set_corner_radius_all(2)
		fill.content_margin_top = 2
		fill.content_margin_bottom = 2
		t.set_stylebox("grabber_area", sl, fill)
		t.set_stylebox("grabber_area_highlight", sl, fill)
	return t

static func label(text: String, size: int = 18, color: Color = INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

static func button(text: String, cb: Callable, min_w: float = 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 60 if is_touch() else 40)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func():
		var am = Engine.get_main_loop().root.get_node_or_null("AudioManager")
		if am:
			am.play_ui("ui_click")
		cb.call())
	return b

static func flat_button(text: String, cb: Callable) -> Button:
	var b := button(text, cb)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for st in ["normal", "focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", box(Color(1, 1, 1, 0.07), Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", box(Color(1, 1, 1, 0.12), Color(0, 0, 0, 0)))
	return b

static func slider(minv: float, maxv: float, step: float, value: float, cb: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(220, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	return s

static func center_overlay(parent: Control, content: Control, dim: float = 0.45) -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, dim)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(c)
	c.add_child(content)
	parent.add_child(root)
	return root
