class_name PerkTree
extends Control
## One branch of the skill tree: round nodes joined by lines to the skills
## they need. Tapping a node selects it.

signal picked(id: String)

const ROW_H := 176.0
const NODE := 92.0

var branch := "business"
var selected := ""
var buttons: Dictionary = {}
var _names: Dictionary = {}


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
		b.add_theme_constant_override("icon_max_width", 48)
		b.size = Vector2(NODE, NODE)
		b.pressed.connect(func() -> void: picked.emit(id))
		add_child(b)
		buttons[id] = b
		var l := UIFx.label(p["name_key"], "CaptionLabel", true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 18)
		l.add_theme_constant_override("line_spacing", -4)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var plate := UITheme._flat(UITheme.CARD, 8)
		plate.set_content_margin_all(2)
		l.add_theme_stylebox_override("normal", plate)
		add_child(l)
		_names[id] = l
	custom_minimum_size = Vector2(0, rows * ROW_H)
	resized.connect(_layout)


func _perks() -> Array:
	return Perks.all(GameManager.config).filter(func(p: Dictionary) -> bool: return p["branch"] == branch)


func _center(p: Dictionary) -> Vector2:
	return Vector2(size.x * (int(p["col"]) + 0.5) / 3.0, NODE * 0.5 + 4.0 + int(p["row"]) * ROW_H)


func _layout() -> void:
	for p in _perks():
		var c := _center(p)
		buttons[p["id"]].position = c - Vector2(NODE, NODE) * 0.5
		buttons[p["id"]].size = Vector2(NODE, NODE)
		var l: Label = _names[p["id"]]
		l.position = c + Vector2(-size.x / 6.0 + 4, NODE * 0.5 + 2)
		l.size = Vector2(size.x / 3.0 - 8, 0)
	refresh()


func refresh() -> void:
	var st: GameState = GameManager.state
	for p in _perks():
		var id: String = p["id"]
		var owned := Perks.owned(st, id)
		var ready := Perks.check(st, GameManager.config, id) == Perks.R_OK
		var sb := UITheme._flat(UITheme.SUCCESS.lightened(0.55) if owned else (Color("#FFE9C9") if ready else UITheme.CARD), int(NODE * 0.5))
		sb.set_border_width_all(6 if id == selected else 4)
		sb.border_color = UITheme.PRIMARY if id == selected else (UITheme.SUCCESS if owned else (UITheme.ACCENT if ready else UITheme.LINE))
		for s in ["normal", "hover", "pressed"]:
			buttons[id].add_theme_stylebox_override(s, sb)
		buttons[id].modulate.a = 1.0 if owned or ready or id == selected else 0.6
	queue_redraw()


func _draw() -> void:
	var by_id := {}
	for p in _perks():
		by_id[p["id"]] = p
	for p in _perks():
		for q in p["requires"]:
			if not by_id.has(q):
				continue
			var a := _center(by_id[q])
			var b := _center(p)
			var on := Perks.owned(GameManager.state, q)
			var c := UITheme.SUCCESS if on else UITheme.LINE.darkened(0.08)
			var mid := b.y - NODE * 0.5 - 12.0
			draw_polyline(PackedVector2Array([a, Vector2(a.x + (b.x - a.x) * 0.0, mid), Vector2(b.x, mid), b]), c, 6.0, true)
