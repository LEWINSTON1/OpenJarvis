class_name ArtPanel
extends Control
## A picture of a building or machine on a lit coloured stage, with an
## optional badge below and a lock over things that are not open yet.

var picture: Texture2D
var color := UITheme.SKY
var badge := ""
var locked := false
var _bob := false


func _init(art: String, px: float = 150.0, c: Color = UITheme.SKY, fallback_icon: String = "") -> void:
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	color = c
	show_art(art, fallback_icon)


func show_art(art: String, fallback_icon: String = "") -> void:
	var t := UIFx.art(art)
	if t == null and not fallback_icon.is_empty():
		t = UIFx.icon(fallback_icon)
	if t != picture:
		picture = t
		queue_redraw()


func set_state(p_badge: String, p_locked: bool) -> void:
	if p_badge != badge or p_locked != locked:
		badge = p_badge
		locked = p_locked
		queue_redraw()


func _draw() -> void:
	var c := color if not locked else Color("#7385A3")
	draw_style_box(UISkin.box(c.lightened(0.38), c.darkened(0.1), {"radius": 22, "lip": 5, "rim": c.lightened(0.6), "rim_w": 3.0, "lip_color": c.darkened(0.42)}), Rect2(Vector2.ZERO, size))
	var mid := Vector2(size.x * 0.5, size.y * 0.52)
	# Soft light behind the model.
	for i in 3:
		draw_circle(mid, minf(size.x, size.y) * (0.46 - 0.1 * i), Color(1, 1, 1, 0.1), true, -1.0, true)
	if picture:
		var px := minf(size.x, size.y) * (0.92 if badge.is_empty() else 0.88)
		draw_texture_rect(picture, Rect2(Vector2(mid.x - px * 0.5, size.y * (0.5 if badge.is_empty() else 0.43) - px * 0.5), Vector2(px, px)), false, Color(0.45, 0.52, 0.66) if locked else Color.WHITE)
	if locked:
		var l := minf(size.x, size.y) * 0.46
		draw_texture_rect(UIFx.icon("lock"), Rect2(mid - Vector2(l, l) * 0.5, Vector2(l, l)), false)
	if not badge.is_empty():
		var font := UITheme.font(950)
		var fs := 20
		var w := font.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 24.0
		var r := Rect2((size.x - w) * 0.5, size.y - 33.0, w, 34.0)
		draw_style_box(UISkin.box(Color("#FFC94A"), Color("#FF9A1F"), {"radius": 16, "lip": 0, "rim": Color.WHITE, "rim_w": 2.5}), r)
		draw_string_outline(font, r.position + Vector2(12, 24), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color("#7A3E00"))
		draw_string(font, r.position + Vector2(12, 24), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
