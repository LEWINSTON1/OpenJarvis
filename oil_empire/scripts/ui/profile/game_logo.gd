class_name GameLogo
extends Control
## The game's name as a sign: an orange plate with a drop of oil.

var _px := 120.0


func _init(px: float = 120.0) -> void:
	_px = px
	# The plate is about 2.5 times as wide as high: keep it on narrow screens.
	resized.connect(func() -> void:
		_px = minf(px, (size.x - 8.0) / 3.42)
		queue_redraw())
	custom_minimum_size = Vector2(0, px)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var font := UITheme.font(950)
	var fs := int(_px * 0.36)
	var rows := ["PETROLEUM", "EMPIRE"]
	var w := font.get_string_size(rows[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var plate := Rect2((size.x - w - _px * 1.15) * 0.5, 0, w + _px * 1.15, _px * 0.95)
	var sb := UITheme._flat(UITheme.ACCENT, int(_px * 0.24))
	sb.border_color = Color("#B85A00")
	sb.border_width_bottom = int(_px * 0.07)
	sb.shadow_color = Color(0.3, 0.15, 0.0, 0.25)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 6)
	draw_style_box(sb, plate)
	var line := UITheme._flat(Color(0, 0, 0, 0), int(_px * 0.19))
	line.border_color = Color(1, 1, 1, 0.55)
	line.set_border_width_all(3)
	draw_style_box(line, plate.grow_individual(-8, -8, -8, -8 - _px * 0.06))
	# The drop
	var c := plate.position + Vector2(_px * 0.5, plate.size.y * 0.5)
	var r := _px * 0.2
	var pts := PackedVector2Array([c + Vector2(0, -r * 1.75)])
	for i in 25:
		pts.append(c + Vector2(0, r * 0.25) + Vector2.from_angle(-PI * 0.17 + (PI * 1.34) * i / 24.0) * r)
	draw_colored_polygon(pts, UITheme.INK)
	draw_circle(c + Vector2(-r * 0.35, r * 0.35), r * 0.24, Color(1, 1, 1, 0.75), true, -1.0, true)
	for i in 2:
		var tw := font.get_string_size(rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := Vector2(plate.position.x + _px * 0.86 + (w - tw) * 0.5, plate.position.y + _px * (0.42 + 0.37 * i))
		draw_string_outline(font, at + Vector2(0, 3), rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(_px * 0.09), Color("#B85A00"))
		draw_string(font, at, rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
