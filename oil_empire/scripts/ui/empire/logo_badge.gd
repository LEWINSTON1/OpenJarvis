class_name LogoBadge
extends Control
## A company logo: white sign on a round badge in the company's colour.

var logo := "drop"
var color := UITheme.ACCENT
var _tex: Texture2D


func _init(p_logo: String = "drop", p_color: Color = UITheme.ACCENT, px: float = 60.0) -> void:
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_look(p_logo, p_color)


func set_look(p_logo: String, p_color: Color) -> void:
	logo = p_logo
	color = p_color
	_tex = UIFx.icon("logo_" + logo)
	queue_redraw()


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	draw_circle(c, r, color.darkened(0.2), true, -1.0, true)
	draw_circle(c, r * 0.9, color, true, -1.0, true)
	draw_texture_rect(_tex, Rect2(c - Vector2.ONE * r * 0.58, Vector2.ONE * r * 1.16), false)
