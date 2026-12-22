class_name Avatar
extends Control
## Cartoon portrait of an employee, drawn in code: the same person always
## looks the same. `look` 0 is Mark (grey hair, moustache, orange cap).

const FEMALE: Array[int] = [1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23]

var look := 0
var role := "manager"


func _init(p_look: int = 0, p_role: String = "manager", px: float = 84.0) -> void:
	look = p_look
	role = p_role
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size * 0.5
	var r := s * 0.5
	var tint: Color = [Color("#FFE3B8"), Color("#CFE4FF"), Color("#D5F2DD"), Color("#FFD9D2"), Color("#E9DCFA")][look % 5]
	draw_circle(c, r, tint, true, -1.0, true)
	var skin: Color = Color("#F2C49B") if look == 0 else Toon.SKIN[look % Toon.SKIN.size()]
	var hair: Color = Color("#B9BEC7") if look == 0 else Toon.HAIR[(look * 3 + 1) % Toon.HAIR.size()]
	var shirt := _shirt()
	var woman := look in FEMALE
	# Long hair behind the head, then shoulders clipped by the circle.
	if woman:
		_ellipse(c + Vector2(0, r * 0.08), Vector2(r * 0.52, r * 0.62), hair)
	for body in Geometry2D.intersect_polygons(_oval(c, Vector2(r, r) * 0.985), _oval(c + Vector2(0, r * 0.98), Vector2(r * 0.72, r * 0.52))):
		draw_colored_polygon(body, shirt)
	draw_rect(Rect2(c + Vector2(-r * 0.13, r * 0.28), Vector2(r * 0.26, r * 0.26)), skin.darkened(0.08))
	_ellipse(c + Vector2(0, -r * 0.06), Vector2(r * 0.40, r * 0.46), skin)
	for side in [-1.0, 1.0]:
		_ellipse(c + Vector2(side * r * 0.40, -r * 0.02), Vector2(r * 0.07, r * 0.10), skin)
	# Hair or cap.
	if _has_cap():
		var cap := UITheme.ACCENT if look == 0 else shirt
		_half(c + Vector2(0, -r * 0.20), Vector2(r * 0.44, r * 0.42), cap)
		_ellipse(c + Vector2(0, -r * 0.20), Vector2(r * 0.52, r * 0.07), cap.darkened(0.18))
		if look == 0:
			for side in [-1.0, 1.0]:
				_ellipse(c + Vector2(side * r * 0.38, -r * 0.08), Vector2(r * 0.05, r * 0.11), hair)
	else:
		_half(c + Vector2(0, -r * 0.16), Vector2(r * 0.44, r * 0.42), hair)
		if woman:
			_ellipse(c + Vector2(-r * 0.2, -r * 0.24), Vector2(r * 0.24, r * 0.14), hair)
			_ellipse(c + Vector2(r * 0.24, -r * 0.24), Vector2(r * 0.18, r * 0.12), hair)
	# Face.
	for side in [-1.0, 1.0]:
		draw_circle(c + Vector2(side * r * 0.16, -r * 0.02), r * 0.052, Color("#22314A"), true, -1.0, true)
		draw_circle(c + Vector2(side * r * 0.25, r * 0.12), r * 0.07, Color(0.95, 0.45, 0.4, 0.22), true, -1.0, true)
	draw_arc(c + Vector2(0, r * 0.10), r * 0.15, PI * 0.18, PI * 0.82, 12, Color("#8A3B2B"), r * 0.045, true)
	if look == 0:
		_ellipse(c + Vector2(-r * 0.09, r * 0.12), Vector2(r * 0.12, r * 0.05), hair)
		_ellipse(c + Vector2(r * 0.09, r * 0.12), Vector2(r * 0.12, r * 0.05), hair)
	elif not woman and look % 3 == 0:
		draw_arc(c + Vector2(0, r * 0.02), r * 0.36, PI * 0.12, PI * 0.88, 16, hair, r * 0.10, true)
	if role == "accountant":
		for side in [-1.0, 1.0]:
			draw_arc(c + Vector2(side * r * 0.16, -r * 0.02), r * 0.12, 0, TAU, 18, Color("#22314A"), r * 0.03, true)


func _has_cap() -> bool:
	return look == 0 or role in ["engineer", "logistician", "cook", "barista"]


func _shirt() -> Color:
	return {"manager": UITheme.ACCENT, "engineer": Color("#3E86D0"), "accountant": Color("#4A5563"), "region_manager": Color("#2E4A62"),
		"logistician": Color("#3FA86B"), "director": Color("#9B6BD8"), "barista": Color("#8A4B2A"), "cashier": Color("#EC4C3C"),
		"cook": Color("#E8EDF3"), "admin": Color("#2E4A62")}.get(role, UITheme.PRIMARY)


func _ellipse(at: Vector2, radii: Vector2, color: Color) -> void:
	draw_colored_polygon(_oval(at, radii), color)


static func _oval(at: Vector2, radii: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * i / 28.0
		pts.append(at + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	return pts


## Upper half of an ellipse.
func _half(at: Vector2, radii: Vector2, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 17:
		var a := PI + PI * i / 16.0
		pts.append(at + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(pts, color)
