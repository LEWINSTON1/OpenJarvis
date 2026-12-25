class_name PriceChart
extends Control
## A small line chart of recent prices (oldest left), with a soft fill, the
## last point marked, and the price range written in the corners.

var values := PackedFloat32Array()
var line_color := UITheme.PRIMARY


func _init() -> void:
	custom_minimum_size = Vector2(0, 150)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_values(v: PackedFloat32Array) -> void:
	values = v
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_style_box(_bg(), r)
	if values.size() < 2:
		return
	var lo := values[0]
	var hi := values[0]
	for v in values:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var span := maxf(hi - lo, absf(hi) * 0.02 + 0.0001)
	var pad := Vector2(16, 34)
	var area := Rect2(pad.x, 14, size.x - pad.x * 2, size.y - 14 - pad.y)
	var pts := PackedVector2Array()
	for i in values.size():
		var x := area.position.x + area.size.x * i / (values.size() - 1)
		var y := area.position.y + area.size.y * (1.0 - (values[i] - lo) / span)
		pts.append(Vector2(x, y))
	var fill := PackedVector2Array(pts)
	fill.append(Vector2(area.end.x, area.end.y))
	fill.append(Vector2(area.position.x, area.end.y))
	var up := values[values.size() - 1] >= values[values.size() - 2]
	var c := UITheme.SUCCESS if up else UITheme.DANGER
	draw_colored_polygon(fill, Color(c, 0.12))
	draw_polyline(pts, c, 4.0, true)
	var last := pts[pts.size() - 1]
	draw_circle(last, 9.0, Color.WHITE)
	draw_circle(last, 6.0, c)
	var font := get_theme_default_font()
	var fs := UITheme.FS_CAPTION - 2
	draw_string(font, Vector2(16, size.y - 10), NumberFormat.money(lo), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UITheme.INK_SOFT)
	draw_string(font, Vector2(size.x - 216, size.y - 10), NumberFormat.money(hi), HORIZONTAL_ALIGNMENT_RIGHT, 200, fs, UITheme.INK_SOFT)


static func _bg() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITheme.CARD_ALT
	sb.set_corner_radius_all(14)
	return sb
