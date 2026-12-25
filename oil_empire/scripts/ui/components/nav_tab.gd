class_name NavTab
extends Button
## A tab of the bottom bar. The chosen one rises on a coloured medallion and
## its icon grows; the change is animated.

var accent := UITheme.ACCENT
var active := false:
	set(v):
		if v == active:
			return
		active = v
		theme_type_variation = "NavButtonActive" if v else "NavButton"
		if _tween:
			_tween.kill()
		if not is_visible_in_tree():
			_k = 1.0 if v else 0.0
			queue_redraw()
			return
		_tween = create_tween()
		_tween.tween_method(func(x: float) -> void:
			_k = x
			queue_redraw(), _k, 1.0 if v else 0.0, 0.32 if v else 0.16).set_trans(Tween.TRANS_BACK if v else Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
var locked := false:
	set(v):
		if v != locked:
			locked = v
			queue_redraw()
var _pic: Texture2D
var _k := 0.0
var _tween: Tween


func _init(text_key: String, icon_name: String, color: Color) -> void:
	text = text_key
	accent = color
	_pic = UIFx.icon(icon_name)
	theme_type_variation = "NavButton"
	custom_minimum_size = Vector2(0, 106)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Tabs share the width equally; a long label is shortened instead of
	# pushing the bar (and every screen) wider than the display.
	clip_text = true
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var none := StyleBoxEmpty.new()
	none.content_margin_top = 76
	none.content_margin_bottom = 4
	none.content_margin_left = 1
	none.content_margin_right = 1
	for state in UITheme.STATES:
		add_theme_stylebox_override(state, none)
	UIFx.press_feedback(self)


func _draw() -> void:
	var c := Vector2(size.x * 0.5, 42.0 - 16.0 * _k)
	if _k > 0.01:
		var r := 46.0 * _k
		draw_circle(c + Vector2(0, 5), r + 5, Color(0.02, 0.05, 0.12, 0.45), true, -1.0, true)
		draw_circle(c, r + 5, Color("#F7E3B5"), true, -1.0, true)
		draw_circle(c + Vector2(0, 3), r, accent.darkened(0.4), true, -1.0, true)
		draw_circle(c, r - 1, accent, true, -1.0, true)
		draw_circle(c - Vector2(0, r * 0.3), r * 0.62, Color(1, 1, 1, 0.16), true, -1.0, true)
	var px := 58.0 + 12.0 * _k
	draw_texture_rect(_pic, Rect2(c - Vector2(px, px) * 0.5, Vector2(px, px)), false, Color(0.62, 0.7, 0.86, 0.55) if locked else Color.WHITE)
	if locked:
		draw_texture_rect(UIFx.icon("lock"), Rect2(c + Vector2(4, -2), Vector2(34, 34)), false)
