class_name ResourceCounter
extends PanelContainer
## Compact HUD card: icon, caption, value and an optional fill bar.

var caption_label: Label
var value_label: Label
var bar: ProgressBar
var _last_value := NAN


func _init(icon_name: String, caption_key: String, with_bar: bool = false) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	row.add_child(UIFx.icon_rect(icon_name, 40))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)
	caption_label = UIFx.label(caption_key, "CaptionLabel")
	caption_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(caption_label)
	value_label = UIFx.label("", "ValueLabel")
	value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	value_label.clip_text = true
	col.add_child(value_label)
	if with_bar:
		bar = ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 8)
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.step = 0.0
		col.add_child(bar)


## Sets the displayed value; pops the card when `numeric` went up.
func set_value(text: String, numeric: float = NAN) -> void:
	value_label.text = text
	if not is_nan(numeric) and not is_nan(_last_value) and numeric > _last_value + 0.005:
		UIFx.pop(value_label, 0.06)
	_last_value = numeric


func set_progress(ratio: float, warn: bool = false) -> void:
	if bar == null:
		return
	bar.value = clampf(ratio, 0.0, 1.0)
	bar.modulate = UITheme.DANGER.lightened(0.2) if warn else Color.WHITE
