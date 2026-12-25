class_name ResourceCounter
extends PanelContainer
## HUD pill: icon, value, optional caption and fill bar. Money counts up and
## down smoothly, and larger changes float beside it ("-$120"), so spending
## and rewards are seen where the money is.

var caption_label: Label
var value_label: Label
var bar: ProgressBar
var icon_rect: TextureRect
var _shown := NAN
var _target := NAN


func _init(icon_name: String, caption_key: String, with_bar: bool = false, tint: Color = Color("#122647")) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	theme = UITheme.dark_labels()
	# A dark well; the icon stands out over its left edge.
	var sb := UISkin.own(UISkin.box(tint.darkened(0.2), tint.lightened(0.06), {"radius": 22, "lip": 0, "rim": Color("#5C86C9"), "rim_w": 2.0, "margin": 5}))
	sb.content_margin_left = 4
	sb.content_margin_right = 12
	add_theme_stylebox_override("panel", sb)
	var row := UIKit.hbox(self, 5)
	icon_rect = UIFx.icon_rect(icon_name, 52)
	row.add_child(icon_rect)
	var col := UIKit.vbox(row, -3)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	caption_label = UIFx.label(caption_key, "CaptionLabel")
	caption_label.add_theme_font_size_override("font_size", UITheme.FS_NAV)
	caption_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption_label.visible = not caption_key.is_empty()
	col.add_child(caption_label)
	value_label = UIFx.label("", "SectionLabel")
	value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	value_label.clip_text = true
	col.add_child(value_label)
	if with_bar:
		bar = UIKit.bar(col, 13)


func _ready() -> void:
	set_process(false)


func set_value(text: String) -> void:
	value_label.text = text


## Sets an amount of money; the shown number runs to it.
func set_money(v: float) -> void:
	if is_nan(_target):
		_shown = v
		_target = v
		value_label.text = NumberFormat.money(v)
		return
	if absf(v - _target) < 0.004:
		return
	var change := v - _target
	_target = v
	if is_visible_in_tree() and (change < -0.5 or change > maxf(20.0, absf(v) * 0.02)):
		_float(change)
	if change > 0.0 and is_visible_in_tree():
		UIFx.pop(icon_rect, 0.18)
	set_process(true)


func _process(delta: float) -> void:
	_shown = lerpf(_shown, _target, clampf(delta * 9.0, 0.0, 1.0))
	if absf(_shown - _target) < maxf(0.01, absf(_target) * 0.0005):
		_shown = _target
		set_process(false)
	value_label.text = NumberFormat.money(_shown)


func _float(change: float) -> void:
	var l := UIFx.label(("+" if change > 0.0 else "-") + NumberFormat.money_short(absf(change)), "SectionLabel")
	l.add_theme_color_override("font_color", Color("#6BF09E") if change > 0.0 else Color("#FF8A73"))
	l.add_theme_color_override("font_outline_color", UITheme.NAVY_DEEP)
	l.add_theme_constant_override("outline_size", 10)
	l.top_level = true
	l.z_index = 50
	add_child(l)
	l.global_position = global_position + Vector2(54, size.y - 4)
	var tw := l.create_tween()
	tw.tween_property(l, "global_position:y", l.global_position.y + 46.0, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.6)
	tw.tween_callback(l.queue_free)


func set_progress(ratio: float, warn: bool = false) -> void:
	if bar == null:
		return
	bar.value = clampf(ratio, 0.0, 1.0)
	bar.modulate = UITheme.DANGER.lightened(0.2) if warn else Color.WHITE
