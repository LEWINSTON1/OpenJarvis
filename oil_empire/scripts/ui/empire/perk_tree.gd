class_name PerkTree
extends Control
## One branch of the skill tree on a dark board: glowing round nodes joined
## by pipes to the skills they need. Oil runs through the pipes that lead
## on from a learned skill. Tapping a node selects it.

signal picked(id: String)

const ROW_H := 182.0
const NODE := 100.0
const COLORS := {"business": Color("#FFB321"), "production": Color("#FF6F3C"), "logistics": Color("#19BDB9")}

var branch := "business"
var selected := ""
var buttons: Dictionary = {}
var _names: Dictionary = {}
var _time := 0.0


func _init(p_branch: String) -> void:
	branch = p_branch
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := 0
	for p in _perks():
		rows = maxi(rows, int(p["row"]) + 1)
		var id: String = p["id"]
		var b := UIFx.button("", "GhostButton")
		b.icon = UIFx.icon(p["icon"])
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", 66)
		b.size = Vector2(NODE, NODE)
		b.pressed.connect(func() -> void: picked.emit(id))
		add_child(b)
		buttons[id] = b
		var l := UIFx.label(p["name_key"], "CaptionLabel", true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 18)
		l.add_theme_constant_override("line_spacing", -4)
		l.add_theme_constant_override("outline_size", 8)
		l.add_theme_color_override("font_outline_color", Color("#101D3C"))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(l)
		_names[id] = l
	custom_minimum_size = Vector2(0, rows * ROW_H + 10.0)
	resized.connect(_layout)


func color() -> Color:
	return COLORS.get(branch, UITheme.VIOLET)


func _is_owned(id: String) -> bool:
	return Perks.owned(GameManager.state, id)


func _is_ready(id: String) -> bool:
	return Perks.check(GameManager.state, GameManager.config, id) == Perks.R_OK


func _perks() -> Array:
	return Perks.all(GameManager.config).filter(func(p: Dictionary) -> bool: return p["branch"] == branch)


func _center(p: Dictionary) -> Vector2:
	return Vector2(size.x * (int(p["col"]) + 0.5) / 3.0, NODE * 0.5 + 14.0 + int(p["row"]) * ROW_H)


func _layout() -> void:
	for p in _perks():
		var c := _center(p)
		buttons[p["id"]].position = c - Vector2(NODE, NODE) * 0.5
		buttons[p["id"]].size = Vector2(NODE, NODE)
		var l: Label = _names[p["id"]]
		l.position = c + Vector2(-size.x / 6.0 + 4, NODE * 0.5 + 6)
		l.size = Vector2(size.x / 3.0 - 8, 0)
	refresh()


func refresh() -> void:
	for p in _perks():
		var id: String = p["id"]
		var owned := _is_owned(id)
		var ready := _is_ready(id)
		var c := color() if owned else (UITheme.SKY if ready else Color("#46597C"))
		var sb := UISkin.box(c.lightened(0.25), c.darkened(0.15), {"radius": int(NODE * 0.5), "lip": 6, "lip_color": c.darkened(0.5),
			"rim": Color.WHITE if id == selected else c.lightened(0.45), "rim_w": 6.0 if id == selected else 3.0})
		for s in UITheme.STATES:
			buttons[id].add_theme_stylebox_override(s, sb)
		buttons[id].self_modulate = Color.WHITE
		buttons[id].add_theme_color_override("icon_normal_color", Color.WHITE if owned or ready or id == selected else Color(1, 1, 1, 0.45))
		_names[id].add_theme_color_override("font_color", color().lightened(0.4) if owned else (Color.WHITE if ready or id == selected else UITheme.ON_DARK_SOFT.darkened(0.15)))
	queue_redraw()


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_time += delta
		queue_redraw()


func _draw() -> void:
	var by_id := {}
	for p in _perks():
		by_id[p["id"]] = p
	for p in _perks():
		var b := _center(p)
		for q in p["requires"]:
			if not by_id.has(q):
				continue
			var a := _center(by_id[q])
			var on := _is_owned(q)
			var mid := b.y - NODE * 0.5 - 16.0
			var way := PackedVector2Array([a, Vector2(a.x, mid), Vector2(b.x, mid), b])
			draw_polyline(way, Color("#0A1530"), 18.0, true)
			draw_polyline(way, color().darkened(0.25) if on else Color("#3A4C6E"), 11.0, true)
			if on:
				_flow(way)
		var id: String = p["id"]
		if id == selected or _is_ready(id):
			var glow := color() if _is_owned(id) else UITheme.SKY.lightened(0.2)
			for i in 3:
				draw_circle(b, NODE * 0.5 + 6.0 + i * 6.0 + sin(_time * 3.0) * 2.5, Color(glow, 0.16), true, -1.0, true)


## Bright drops running along a pipe.
func _flow(way: PackedVector2Array) -> void:
	var total := 0.0
	for i in way.size() - 1:
		total += way[i].distance_to(way[i + 1])
	var d := fmod(_time * 60.0, 46.0)
	while d < total:
		var left := d
		for i in way.size() - 1:
			var len := way[i].distance_to(way[i + 1])
			if left <= len and len > 0.0:
				draw_circle(way[i].lerp(way[i + 1], left / len), 4.0, color().lightened(0.55), true, -1.0, true)
				break
			left -= len
		d += 46.0
