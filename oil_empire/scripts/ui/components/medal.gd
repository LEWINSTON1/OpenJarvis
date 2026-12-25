class_name Medal
extends Control
## A medal on a ribbon: gold when earned, dull steel before that.

var icon := "trophy"
var earned := false:
	set(v):
		if v != earned:
			earned = v
			queue_redraw()


func _init(icon_name: String, px: float = 104.0) -> void:
	icon = icon_name
	custom_minimum_size = Vector2(px, px * 1.12)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var w := size.x
	var ribbon := Color("#E0425F") if icon == "trophy" else Color("#19A79F")
	if not earned:
		ribbon = Color("#5F6F92")
	for side in [-1.0, 1.0]:
		draw_colored_polygon(PackedVector2Array([Vector2(w * 0.5, w * 0.42), Vector2(w * (0.5 + 0.12 * side), 0), Vector2(w * (0.5 + 0.38 * side), 0), Vector2(w * (0.5 + 0.2 * side), w * 0.5)]),
			ribbon if side < 0 else ribbon.darkened(0.18))
	var c := Vector2(w * 0.5, size.y - w * 0.43)
	var r := w * 0.4
	var metal := Color("#FFC02E") if earned else Color("#93A3C2")
	draw_circle(c + Vector2(0, 4), r, metal.darkened(0.5), true, -1.0, true)
	for i in 16:  # milled edge
		draw_circle(c + Vector2.from_angle(TAU * i / 16.0) * r * 0.93, r * 0.14, metal.darkened(0.12), true, -1.0, true)
	draw_circle(c, r * 0.93, metal, true, -1.0, true)
	draw_circle(c, r * 0.76, metal.darkened(0.25), true, -1.0, true)
	draw_circle(c, r * 0.72, metal.lightened(0.32), true, -1.0, true)
	var px := r * 1.16
	draw_texture_rect(UIFx.icon(icon), Rect2(c - Vector2(px, px) * 0.5, Vector2(px, px)), false, Color.WHITE if earned else Color(0.55, 0.6, 0.72))
	draw_arc(c, r * 0.84, PI * 1.1, PI * 1.55, 14, Color(1, 1, 1, 0.75), 4.0, true)
