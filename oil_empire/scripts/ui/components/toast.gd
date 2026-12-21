class_name Toast
extends PanelContainer
## Short non-blocking notification pill near the top of the screen.

const VISIBLE_S := 2.2

var _label: Label
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITheme.INK
	sb.set_corner_radius_all(24)
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	add_theme_stylebox_override("panel", sb)
	_label = UIFx.label("")
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_label)
	modulate.a = 0.0
	visible = false


## Shows `message` (already translated) for a couple of seconds. The pill
## fits its text and wraps only when wider than the screen allows.
func show_message(message: String) -> void:
	_label.text = message
	var max_width := maxf(200.0, get_viewport_rect().size.x - 80.0)
	var font := _label.get_theme_font("font")
	var font_size := _label.get_theme_font_size("font_size")
	var text_width := font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if text_width + 60.0 > max_width:
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_label.custom_minimum_size.x = max_width - 60.0
	else:
		_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_label.custom_minimum_size.x = 0.0
	reset_size()
	position.x = (get_viewport_rect().size.x - size.x) * 0.5
	visible = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.15)
	_tween.tween_interval(VISIBLE_S)
	_tween.tween_property(self, "modulate:a", 0.0, 0.3)
	_tween.tween_callback(func() -> void: visible = false)


func current_text() -> String:
	return _label.text
