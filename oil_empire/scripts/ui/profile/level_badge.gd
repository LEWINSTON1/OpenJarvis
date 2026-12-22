class_name LevelBadge
extends Control
## The shield with a level number.

var number := 1:
	set(v):
		number = v
		queue_redraw()


func _init(n: int, px: float = 72.0) -> void:
	number = n
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y)
	var o := (size - Vector2(s, s)) * 0.5
	var shape := func(k: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for p in [Vector2(0.5, 0.02), Vector2(0.93, 0.17), Vector2(0.93, 0.5), Vector2(0.84, 0.72), Vector2(0.5, 0.98), Vector2(0.16, 0.72), Vector2(0.07, 0.5), Vector2(0.07, 0.17)]:
			pts.append(o + (Vector2(0.5, 0.5) + (p - Vector2(0.5, 0.5)) * k) * s)
		return pts
	draw_colored_polygon(shape.call(1.0), Color("#C96A00"))
	draw_colored_polygon(shape.call(0.88), UITheme.ACCENT)
	draw_colored_polygon(shape.call(0.7), Color("#FFB347"))
	var font := UITheme.font(950)
	var fs := int(s * (0.46 if number < 10 else 0.38))
	var w := font.get_string_size(str(number), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := o + Vector2(s * 0.5 - w * 0.5, s * 0.5 + fs * 0.34)
	draw_string_outline(font, at, str(number), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color("#B85A00"))
	draw_string(font, at, str(number), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
