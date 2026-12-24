class_name LogoBadge
extends Control
## A company logo: an emblem on a badge of a chosen shape and colour.

var logo := "drop"
var color := UITheme.ACCENT
var shape := "circle"
var sign_color := Color.WHITE
var _tex: Texture2D


func _init(p_logo: String = "drop", p_color: Color = UITheme.ACCENT, px: float = 60.0, p_shape: String = "circle", p_sign: Color = Color.WHITE) -> void:
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	shape = p_shape
	sign_color = p_sign
	set_look(p_logo, p_color)


## The player's own logo.
static func own(px: float) -> LogoBadge:
	var b: Dictionary = GameManager.state.brand
	return LogoBadge.new(b["logo"], Brand.color(GameManager.state), px, b["shape"], Color.html(b["color2"]))


func set_look(p_logo: String, p_color: Color) -> void:
	logo = p_logo
	color = p_color
	_tex = UIFx.icon("logo_" + logo)
	queue_redraw()


## Outline of a badge shape with radius 1 around the origin.
static func outline(kind: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	match kind:
		"shield":
			out = PackedVector2Array([Vector2(-0.86, -0.82), Vector2(0, -0.98), Vector2(0.86, -0.82), Vector2(0.86, 0.1), Vector2(0.62, 0.58), Vector2(0, 1.0), Vector2(-0.62, 0.58), Vector2(-0.86, 0.1)])
		"hexagon":
			for i in 6:
				out.append(Vector2.from_angle(PI / 6.0 + i * PI / 3.0))
		"square":
			for c in [Vector2(0.62, 0.62), Vector2(-0.62, 0.62), Vector2(-0.62, -0.62), Vector2(0.62, -0.62)]:
				var a0: float = Vector2(c).angle() - PI / 4.0
				for i in 5:
					out.append(Vector2(c) + Vector2.from_angle(a0 + i * PI / 8.0) * 0.28)
		"diamond":
			out = PackedVector2Array([Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)])
		"ribbon":
			out = PackedVector2Array([Vector2(-0.78, -0.95), Vector2(0.78, -0.95), Vector2(0.78, 0.95), Vector2(0, 0.6), Vector2(-0.78, 0.95)])
		_:
			for i in 40:
				out.append(Vector2.from_angle(TAU * i / 40.0))
	return out


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	var line := outline(shape)
	for layer in [[1.0, color.darkened(0.35)], [0.9, color]]:
		var pts := PackedVector2Array()
		for p in line:
			pts.append(c + p * r * float(layer[0]))
		draw_colored_polygon(pts, layer[1])
		pts.append(pts[0])
		draw_polyline(pts, layer[1], 1.5, true)
	var k := 0.46 if shape in ["diamond", "ribbon"] else 0.56
	draw_texture_rect(_tex, Rect2(c + Vector2(0, -0.08 * r if shape == "ribbon" else 0.0) - Vector2.ONE * r * k, Vector2.ONE * r * k * 2.0), false, sign_color)
