class_name WorldMap
extends Control
## The interactive map: land, sea, roads between the cities and a marker per
## city. Marker positions come from cities.json (x, y in 0..1).

signal city_picked(id: String)

const MARK := 112.0

var selected := ""
## What the badges show: all | profit | rivals | invest.
var mode := "all"
## city id -> {text, color}
var _marks: Dictionary = {}
var buttons: Dictionary = {}
var _time := 0.0
var _names: Control
## City being opened: a ring grows from it.
var _opening := ""
var _opening_t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(0, 760)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	for c in Cities.all(GameManager.config):
		var id: String = c["id"]
		var b := UIFx.button("", "NavButton")
		b.icon = UIFx.art("city_" + str(c["type"]))
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for state in UITheme.STATES:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.pressed.connect(func() -> void: city_picked.emit(id))
		add_child(b)
		buttons[id] = b
	_names = Control.new()
	_names.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_names.draw.connect(_draw_names)
	add_child(_names)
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
		buttons[id].self_modulate = Color.WHITE if open or ready else Color(0.58, 0.66, 0.78)
	_find_marks(st, cfg)
	queue_redraw()


## Works out what the mode shows for every city; called by refresh().
func _find_marks(st: GameState, cfg: GameConfig) -> void:
	_marks.clear()
	for c in Cities.all(cfg):
		var id: String = c["id"]
		match mode:
			"profit":
				if Cities.objects(st, id).size() > 0:
					var p := float(Cities.flow(st, cfg, id)["profit"])
					_marks[id] = {"text": NumberFormat.money_short(p), "color": UITheme.SUCCESS if p >= 0.0 else UITheme.DANGER}
			"rivals":
				var best := {}
				for m in Companies.market(st, cfg, id):
					if m["id"] != "locals" and (best.is_empty() or m["share"] > best["share"]):
						best = m
				if not best.is_empty() and float(best["share"]) > 0.0:
					var d := Companies.get_def(cfg, best["id"])
					_marks[id] = {"text": "%d%%" % roundi(float(best["share"]) * 100.0), "color": Brand.color(st) if best["id"] == "you" else Color.html(d.get("color", "#46597C"))}
			"invest":
				var b := Investments.best_building(st, cfg, id)
				if not b.is_empty() and Player.level(st) >= int(c["level"]):
					var cost := float(b["cost"]) + (0.0 if Cities.free_plots(st, id) > 0 else Cities.land_price(st, cfg, id)) + (0.0 if Cities.is_open(st, id) else float(c["open_cost"]))
					var minutes := cost / float(b["gain"])
					_marks[id] = {"text": NumberFormat.duration(ceilf(minutes) * 60.0), "color": UITheme.SUCCESS if minutes < 60.0 else (UITheme.GOLD.darkened(0.25) if minutes < 180.0 else UITheme.DANGER)}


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
	_names.queue_redraw()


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
	# Sea: deeper towards the lower edge, with moving wave crests.
	var top := Color("#6FD3EE")
	var deep := Color("#1F86BD")
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]), PackedColorArray([top, top, deep, deep]))
	for i in 34:
		var p := Vector2(fmod(i * 0.377, 1.0) * size.x, fmod(i * 0.619, 1.0) * size.y)
		draw_arc(p + Vector2(sin(_time + i) * 5.0, 0), 10.0, PI * 1.1, PI * 1.9, 8, Color(1, 1, 1, 0.38), 3.0, true)
	for land in [HOME_LAND, FAR_LAND]:
		var home: bool = land == HOME_LAND
		_blob(land.map(func(v: Vector2) -> Vector2: return v + Vector2(0, 0.034)), Color(0.05, 0.25, 0.42, 0.35))
		_blob(land.map(func(v: Vector2) -> Vector2: return v + Vector2(0, 0.022)), Color("#B98A4C"))
		_blob(land.map(func(v: Vector2) -> Vector2: return v + Vector2(0, 0.01)), Color("#F3DD9C"))
		_blob(land, Color("#8CCB58") if home else Color("#D9C06A"))
		# A lighter meadow inside gives the land some height.
		var mid := Vector2.ZERO
		for v in land:
			mid += v / land.size()
		_blob(land.map(func(v: Vector2) -> Vector2: return mid + (v - mid) * 0.82 - Vector2(0, 0.006)), Color("#A3DB6B") if home else Color("#EBD483"))
	_scenery()
	var st: GameState = GameManager.state
	var cities := Cities.all(GameManager.config)
	var brand := Brand.color(st)
	# Roads and sea routes join the open cities with the next ones; the
	# company's trucks run between the open ones.
	for i in range(1, cities.size()):
		var a := point(cities[i - 1])
		var b := point(cities[i])
		var open := Cities.is_open(st, cities[i]["id"])
		if open:
			draw_line(a, b, Color("#33425E"), 13.0, true)
			draw_dashed_line(a, b, Color("#FFE08A"), 3.0, 12.0, true, true)
		else:
			draw_dashed_line(a, b, Color(1, 1, 1, 0.75), 6.0, 14.0, true, true)
		if open and Cities.is_open(st, cities[i - 1]["id"]):
			var t := fmod(_time * 0.12 + i * 0.2, 1.0)
			var p := a.lerp(b, t if i % 2 == 0 else 1.0 - t)
			draw_texture_rect(UIFx.icon("truck"), Rect2(p - Vector2(20, 24), Vector2(40, 40)), false)
	for c in cities:
		_city_base(c, st, brand)


## Trees, hills and pumps that stand still.
func _scenery() -> void:
	for i in 34:
		var p := Vector2(0.12 + fmod(i * 0.231, 0.5), 0.14 + fmod(i * 0.417, 0.58)) * size
		if i % 4 == 0:
			draw_colored_polygon(PackedVector2Array([p + Vector2(-26, 12), p + Vector2(0, -26), p + Vector2(26, 12)]), Color("#7E9F6A"))
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -26), p + Vector2(26, 12), p + Vector2(4, 12)]), Color("#66875A"))
			draw_colored_polygon(PackedVector2Array([p + Vector2(-8, -14), p + Vector2(0, -26), p + Vector2(8, -14), p + Vector2(0, -10)]), Color("#F4F8FB"))
		else:
			draw_circle(p + Vector2(3, 7), 10, Color(0.1, 0.3, 0.1, 0.18), true, -1.0, true)
			draw_circle(p, 10, Color("#4FA23B"), true, -1.0, true)
			draw_circle(p + Vector2(-3, -4), 5, Color("#7CC857"), true, -1.0, true)


## The lit plate under a city, its ring, name plate and badge.
func _city_base(c: Dictionary, st: GameState, brand: Color) -> void:
	var p := point(c)
	var id: String = c["id"]
	var open := Cities.is_open(st, id)
	var ready := not open and Cities.check_open(st, GameManager.config, id) in [Cities.R_OK, Cities.R_NO_CASH]
	var ring := brand if open else (UITheme.GOLD if ready else Color("#8295B4"))
	draw_set_transform(p + Vector2(0, 26), 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2(0, 8), 62, Color(0.05, 0.12, 0.2, 0.3), true, -1.0, true)
	draw_circle(Vector2.ZERO, 60, ring, true, -1.0, true)
	draw_circle(Vector2.ZERO, 50, ring.lightened(0.55), true, -1.0, true)
	if id == selected:
		draw_arc(Vector2.ZERO, 68.0 + sin(_time * 4.0) * 4.0, 0, TAU, 48, Color.WHITE, 7.0, true)
	elif ready:
		var k := fmod(_time * 0.7, 1.0)
		draw_arc(Vector2.ZERO, 60.0 + 26.0 * k, 0, TAU, 48, Color(UITheme.GOLD, 1.0 - k), 6.0, true)
	draw_set_transform(Vector2.ZERO)
	if id == _opening:
		for k in 3:
			var t := clampf(_opening_t - k * 0.25, 0.0, 1.0)
			draw_arc(p, 30.0 + t * 130.0, 0, TAU, 40, Color(brand, 1.0 - t), 8.0, true)


## Name plates and badges lie over the pictures.
func _draw_names() -> void:
	var st: GameState = GameManager.state
	var font := UITheme.font(900)
	for c in Cities.all(GameManager.config):
		var p := point(c)
		var open := Cities.is_open(st, c["id"])
		var text := UIKit.tr_key(c["name_key"])
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 22.0
		var plate := Rect2(clampf(p.x - w * 0.5, 3, size.x - w - 3), p.y + 48, w, 31)
		var col := UITheme.NAVY if open else Color("#4A5E82")
		_names.draw_style_box(UISkin.box(col.lightened(0.15), col.darkened(0.2), {"radius": 14, "lip": 0, "rim": Color.WHITE, "rim_w": 2.0}), plate)
		_names.draw_string(font, plate.position + Vector2(11, 22), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)
		if mode != "all":
			if _marks.has(c["id"]):
				var m: Dictionary = _marks[c["id"]]
				var mw := font.get_string_size(m["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 24.0
				var box := Rect2(clampf(p.x - mw * 0.5, 3, size.x - mw - 3), p.y - 72, mw, 34)
				_names.draw_style_box(UISkin.box((m["color"] as Color).lightened(0.12), (m["color"] as Color).darkened(0.15), {"radius": 15, "lip": 0, "rim": Color.WHITE, "rim_w": 3.0}), box)
				_names.draw_string(font, box.position + Vector2(12, 24), m["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
			continue
		var badge := ""
		var badge_color := UITheme.INK
		if not open and Player.level(st) < int(c["level"]):
			badge = str(int(c["level"]))
			_names.draw_texture_rect(UIFx.icon("lock"), Rect2(p - Vector2(24, 30), Vector2(48, 48)), false)
		elif Cities.objects(st, c["id"]).size() > 0:
			badge = str(Cities.objects(st, c["id"]).size())
			badge_color = UITheme.SUCCESS
		if badge != "":
			var at := p + Vector2(44, -36)
			_names.draw_circle(at, 20, Color.WHITE, true, -1.0, true)
			_names.draw_circle(at, 17, badge_color, true, -1.0, true)
			_names.draw_string(font, at + Vector2(-font.get_string_size(badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x * 0.5, 7), badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)
	# Slow clouds.
	for i in 3:
		var at := Vector2(fmod(_time * (9.0 + 3.0 * i) + i * 290.0, size.x + 260.0) - 130.0, size.y * (0.12 + 0.36 * i))
		_names.draw_colored_polygon(_cloud(at + Vector2(10, 26), 1.0), Color(0.05, 0.2, 0.3, 0.14))
		_names.draw_colored_polygon(_cloud(at, 1.0), Color(1, 1, 1, 0.82))


## Outline of a cloud with a flat bottom: one shape, so it can be see-through.
static func _cloud(at: Vector2, k: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for b in [[-34.0, 0.0, 17.0, PI * 0.5, PI * 1.36], [-12.0, -12.0, 23.0, PI * 1.08, PI * 1.72], [18.0, -6.0, 18.0, PI * 1.4, PI * 1.95], [38.0, 4.0, 13.0, PI * 1.5, PI * 2.5]]:
		for i in 9:
			pts.append(at + (Vector2(b[0], b[1]) + Vector2.from_angle(lerpf(b[3], b[4], i / 8.0)) * float(b[2])) * k)
	return pts
