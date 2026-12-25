class_name Toast
extends VBoxContainer
## Short notices under the top bar: an icon and one line, at most two at a
## time. A repeated notice refreshes the one on screen instead of piling up.

const VISIBLE_S := 2.4
const MAX := 2

var _last := ""
var _rows: Array[PanelContainer] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	add_theme_constant_override("separation", 8)
	visible = false


## Shows `message` (already translated). `icon` "" = plain; "player" = the
## player's portrait.
func show_message(message: String, icon: String = "") -> void:
	for r in _rows.duplicate():
		if r.get_meta("text") == message:
			_drop(r)
	while _rows.size() >= MAX:
		_drop(_rows[0])
	_last = message
	var row := PanelContainer.new()
	row.set_meta("text", message)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sb := UISkin.own(UISkin.box(Color("#2B5596"), Color("#142A52"), {"radius": 26, "lip": 5, "rim": UITheme.GOLD, "rim_w": 3.0, "margin": 7, "shadow": 1.0,
		"lip_color": Color("#A86A00")}))
	sb.content_margin_left = 12
	sb.content_margin_right = 24
	row.add_theme_stylebox_override("panel", sb)
	var h := UIKit.hbox(row, 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if icon == "player":
		h.add_child(Portrait.of_player(48))
	elif not icon.is_empty():
		h.add_child(UIFx.icon_rect(icon, 54))
	var l := UIFx.label(message)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	add_child(row)
	_rows.append(row)
	# Wrap only when the text is wider than the screen allows.
	var room := get_viewport_rect().size.x - 170.0
	if l.get_theme_font("font").get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x > room:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = room
	size.x = get_viewport_rect().size.x
	position.x = 0.0
	visible = true
	row.modulate.a = 0.0
	row.pivot_offset = Vector2(180, 30)
	row.scale = Vector2.ONE * 0.7
	row.create_tween().tween_property(row, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var tw := row.create_tween()
	tw.tween_property(row, "modulate:a", 1.0, 0.15)
	tw.tween_interval(VISIBLE_S)
	tw.tween_property(row, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func() -> void: _drop(row))


func _drop(row: PanelContainer) -> void:
	_rows.erase(row)
	row.queue_free()
	visible = not _rows.is_empty()


func current_text() -> String:
	return _last
