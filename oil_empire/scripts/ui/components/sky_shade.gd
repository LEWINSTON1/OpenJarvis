class_name SkyShade
extends Control
## Navy light falling over the world from above and below, so that the logo
## and the buttons stand out while the middle stays clear. `veil` darkens
## the whole picture (screens with text all over).

var veil := 0.0


func _init(p_veil: float = 0.0) -> void:
	veil = p_veil
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var dark := UITheme.NAVY_DEEP
	if veil > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(dark, veil))
	_fade(0.0, size.y * 0.36, Color(dark, 0.78), Color(dark, 0.0))
	_fade(size.y * 0.6, size.y, Color(dark, 0.0), Color(dark, 0.9))


func _fade(y0: float, y1: float, a: Color, b: Color) -> void:
	draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(size.x, y0), Vector2(size.x, y1), Vector2(0, y1)]), PackedColorArray([a, a, b, b]))
