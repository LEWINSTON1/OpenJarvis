class_name WorldMap
extends Control
## The interactive map: land, sea, roads between the cities and a marker per
## city. Marker positions come from cities.json (x, y in 0..1).

signal city_picked(id: String)

const MARK := 74.0

var selected := ""
var buttons: Dictionary = {}
var _time := 0.0
## City being opened: a ring grows from it.
var _opening := ""
var _opening_t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(0, 620)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	for c in Cities.all(GameManager.config):
		var id: String = c["id"]
		var b := UIFx.button("", "GhostButton")
		b.icon = UIFx.icon(Cities.type_def(GameManager.config, c["type"])["icon"])
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", 40)
		b.pressed.connect(func() -> void: city_picked.emit(id))
		add_child(b)
		buttons[id] = b
	resized.connect(_layout)


func point(c: Dictionary) -> Vector2:
	return Vector2(float(c["x"]) * size.x, float(c["y"]) * size.y)


func _layout() -> void:
	for c in Cities.all(GameManager.config):
		buttons[c["id"]].size = Vector2(MARK, MARK)
		buttons[c["id"]].position = point(c) - Vector2(MARK, MARK) * 0.5
	refresh()


func refresh() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	for c in Cities.all(cfg):
		var id: String = c["id"]
		var open := Cities.is_open(st, id)
		var ready := not open and Cities.check_open(st, cfg, id) in [Cities.R_OK, Cities.R_NO_CASH]
		var sb := UITheme._flat(Brand.color(st).lightened(0.6) if open else (Color.WHITE if ready else Color("#D9DDE3")), int(MARK * 0.5))
		sb.set_border_width_all(6 if id == selected else 4)
		sb.border_color = UITheme.PRIMARY if id == selected else (Brand.color(st) if open else (UITheme.ACCENT if ready else UITheme.INK_SOFT))
		for s in ["normal", "hover", "pressed"]:
			buttons[id].add_theme_stylebox_override(s, sb)
		buttons[id].self_modulate.a = 1.0
	queue_redraw()


func play_opening(id: String) -> void:
	_opening = id
	_opening_t = 0.0
	UIFx.pop(buttons[id], 0.4)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	if not _opening.is_empty():
		_opening_t += delta
		if _opening_t > 1.6:
			_opening = ""
	queue_redraw()


func _blob(points: Array, color: Color) -> void:
	var curve := Curve2D.new()
	var n := points.size()
	for i in n + 1:
		var p: Vector2 = points[i % n] * size
		var tangent: Vector2 = (points[(i + 1) % n] - points[(i + n - 1) % n]) * size * 0.18
		curve.add_point(p, -tangent, tangent)
	draw_colored_polygon(curve.tessellate(4, 4), color)


const HOME_LAND: Array = [Vector2(0.06, 0.14), Vector2(0.3, 0.05), Vector2(0.58, 0.09), Vector2(0.9, 0.12), Vector2(0.96, 0.3), Vector2(0.84, 0.46), Vector2(0.68, 0.56), Vector2(0.62, 0.74), Vector2(0.44, 0.77), Vector2(0.3, 0.87), Vector2(0.12, 0.8), Vector2(0.05, 0.6), Vector2(0.08, 0.38)]
const FAR_LAND: Array = [Vector2(0.78, 0.53), Vector2(0.9, 0.51), Vector2(0.98, 0.6), Vector2(0.93, 0.72), Vector2(0.93, 0.86), Vector2(0.76, 0.97), Vector2(0.58, 0.985), Vector2(0.52, 0.9), Vector2(0.62, 0.82), Vector2(0.7, 0.72)]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#7CCBEA"))
	for i in 26:
		var p := Vector2(fmod(i * 0.377, 1.0) * size.x, fmod(i * 0.619, 1.0) * size.y)
		draw_arc(p + Vector2(sin(_time + i) * 5.0, 0), 9.0, PI * 1.1, PI * 1.9, 8, Color(1, 1, 1, 0.45), 3.0, true)
	for land in [HOME_LAND, FAR_LAND]:
		var out: Array = land.map(func(v: Vector2) -> Vector2: return v + Vector2(0, 0.012))
		_blob(out, Color("#E6CF98"))
		_blob(land, Color("#A9D67E") if land == HOME_LAND else Color("#C3D98A"))
	# Hills, forests and sands
	for i in 30:
		var p := Vector2(0.12 + fmod(i * 0.231, 0.5), 0.16 + fmod(i * 0.417, 0.56)) * size
		if i % 3 == 0:
			draw_colored_polygon(PackedVector2Array([p + Vector2(-20, 10), p + Vector2(0, -18), p + Vector2(20, 10)]), Color("#93B96C"))
		else:
			draw_circle(p, 9, Color("#6DB247"), true, -1.0, true)
			draw_circle(p + Vector2(9, 4), 7, Color("#5FA23D"), true, -1.0, true)
	var st: GameState = GameManager.state
	var cities := Cities.all(GameManager.config)
	# Roads and sea routes join the open cities with the next ones.
	for i in range(1, cities.size()):
		var a := point(cities[i - 1])
		var b := point(cities[i])
		var open := Cities.is_open(st, cities[i]["id"])
		draw_dashed_line(a, b, Brand.color(st) if open else Color(1, 1, 1, 0.7), 5.0, 14.0, true, true)
		if open and Cities.is_open(st, cities[i - 1]["id"]):
			var t := fmod(_time * 0.15 + i * 0.2, 1.0)
			draw_circle(a.lerp(b, t), 6, UITheme.INK, true, -1.0, true)
	var font := UITheme.font(850)
	for c in cities:
		var p := point(c)
		var text := UIKit.tr_key(c["name_key"])
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
		var at := Vector2(clampf(p.x - w * 0.5, 4, size.x - w - 4), p.y + MARK * 0.5 + 20)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, 8, Color(1, 1, 1, 0.9))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, UITheme.INK)
		if not Cities.is_open(st, c["id"]) and Player.level(st) < int(c["level"]):
			draw_circle(p + Vector2(28, -28), 16, UITheme.INK, true, -1.0, true)
			draw_string(font, p + Vector2(28 - font.get_string_size(str(int(c["level"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x * 0.5, -22), str(int(c["level"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
		elif Cities.objects(st, c["id"]).size() > 0:
			var n := str(Cities.objects(st, c["id"]).size())
			draw_circle(p + Vector2(28, -28), 16, UITheme.SUCCESS, true, -1.0, true)
			draw_string(font, p + Vector2(28 - font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x * 0.5, -22), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
		if c["id"] == _opening:
			for k in 3:
				var t := clampf(_opening_t - k * 0.25, 0.0, 1.0)
				draw_arc(p, 30.0 + t * 130.0, 0, TAU, 40, Color(Brand.color(st), 1.0 - t), 8.0, true)
