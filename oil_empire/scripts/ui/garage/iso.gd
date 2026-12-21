class_name Iso
extends RefCounted
## Isometric projection and primitive drawing helpers (2:1 dimetric).
## World units: x/y on the ground plane in tiles, z up in tile heights.

const TILE_W := 64.0
const TILE_H := 32.0
const SHADE_LEFT := 0.0
const SHADE_RIGHT := 0.16
const LIGHT_TOP := 0.12

var origin := Vector2.ZERO
var zoom := 1.0


func project(p: Vector3) -> Vector2:
	return origin + Vector2((p.x - p.y) * TILE_W * 0.5, (p.x + p.y) * TILE_H * 0.5 - p.z * TILE_H) * zoom


func pt(x: float, y: float, z: float = 0.0) -> Vector2:
	return project(Vector3(x, y, z))


## Flat quad on the ground (or at height z).
func draw_tile(ci: CanvasItem, x: float, y: float, w: float, d: float, color: Color, z: float = 0.0) -> void:
	ci.draw_colored_polygon(PackedVector2Array([pt(x, y, z), pt(x + w, y, z), pt(x + w, y + d, z), pt(x, y + d, z)]), color)


## Soft drop shadow cast towards +x (light from the back-left).
func draw_shadow(ci: CanvasItem, x: float, y: float, w: float, d: float, h: float, alpha: float = 0.13) -> void:
	var s := h * 0.55
	var poly := PackedVector2Array([
		pt(x, y), pt(x + w + s, y), pt(x + w + s, y + d), pt(x + s * 0.4, y + d + 0.05), pt(x, y + d),
	])
	ci.draw_colored_polygon(poly, Color(0.1, 0.12, 0.16, alpha))


## Axis-aligned box with three shaded visible faces.
func draw_box(ci: CanvasItem, x: float, y: float, z: float, w: float, d: float, h: float, color: Color) -> void:
	var top := PackedVector2Array([pt(x, y, z + h), pt(x + w, y, z + h), pt(x + w, y + d, z + h), pt(x, y + d, z + h)])
	var left := PackedVector2Array([pt(x, y + d, z), pt(x + w, y + d, z), pt(x + w, y + d, z + h), pt(x, y + d, z + h)])
	var right := PackedVector2Array([pt(x + w, y, z), pt(x + w, y + d, z), pt(x + w, y + d, z + h), pt(x + w, y, z + h)])
	ci.draw_colored_polygon(left, color.darkened(SHADE_LEFT))
	ci.draw_colored_polygon(right, color.darkened(SHADE_RIGHT))
	ci.draw_colored_polygon(top, color.lightened(LIGHT_TOP))


## Rectangle lying on the box face that faces +y (the "left" face).
func draw_left_face_rect(ci: CanvasItem, y_face: float, x0: float, x1: float, z0: float, z1: float, color: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array([pt(x0, y_face, z0), pt(x1, y_face, z0), pt(x1, y_face, z1), pt(x0, y_face, z1)]), color)


## Rectangle lying on the box face that faces +x (the "right" face).
func draw_right_face_rect(ci: CanvasItem, x_face: float, y0: float, y1: float, z0: float, z1: float, color: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array([pt(x_face, y0, z0), pt(x_face, y1, z0), pt(x_face, y1, z1), pt(x_face, y0, z1)]), color)


## Vertical cylinder (e.g. storage tank). Returns nothing; draws body + lid.
func draw_cylinder(ci: CanvasItem, cx: float, cy: float, r: float, h: float, color: Color, segments: int = 28) -> void:
	var bottom := PackedVector2Array()
	var top := PackedVector2Array()
	for i in segments + 1:
		var a := TAU * float(i) / float(segments)
		bottom.append(pt(cx + cos(a) * r, cy + sin(a) * r, 0.0))
		top.append(pt(cx + cos(a) * r, cy + sin(a) * r, h))
	# Body: front half of the bottom ellipse + back half of the top outline.
	var body := PackedVector2Array()
	var left_edge := pt(cx - r * 0.7071, cy + r * 0.7071, 0.0)
	var right_edge := pt(cx + r * 0.7071, cy - r * 0.7071, 0.0)
	body.append(left_edge)
	body.append(pt(cx - r * 0.7071, cy + r * 0.7071, h))
	body.append(pt(cx + r * 0.7071, cy - r * 0.7071, h))
	body.append(right_edge)
	ci.draw_colored_polygon(body, color.darkened(0.06))
	var half := int(segments * 0.5)
	var quarter := int(segments * 0.25)
	# Front lower ellipse arc fills the bottom curve.
	var arc := PackedVector2Array()
	for i in range(0, half + 1):
		var a := -PI * 0.25 + PI * float(i) / float(half)
		arc.append(pt(cx + cos(a) * r, cy + sin(a) * r, 0.0))
	for i in range(half, -1, -1):
		var a := -PI * 0.25 + PI * float(i) / float(half)
		arc.append(pt(cx + cos(a) * r, cy + sin(a) * r, h))
	ci.draw_colored_polygon(arc, color.darkened(0.04))
	# Right-side shading band.
	var band := PackedVector2Array()
	for i in range(0, quarter + 1):
		var a := -PI * 0.25 + (PI * 0.5) * float(i) / float(quarter)
		band.append(pt(cx + cos(a) * r, cy + sin(a) * r, 0.0))
	for i in range(quarter, -1, -1):
		var a := -PI * 0.25 + (PI * 0.5) * float(i) / float(quarter)
		band.append(pt(cx + cos(a) * r, cy + sin(a) * r, h))
	ci.draw_colored_polygon(band, color.darkened(0.14))
	top.remove_at(top.size() - 1)
	ci.draw_colored_polygon(top, color.lightened(0.14))
