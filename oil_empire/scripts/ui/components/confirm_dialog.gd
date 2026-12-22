class_name ConfirmDialog
extends Control
## Modal confirmation overlay. Emits `confirmed` or `cancelled`, then frees
## itself. Used for every destructive action.

signal confirmed
signal cancelled

var title_label: Label
var body_label: Label
var confirm_button: Button
var cancel_button: Button


func _init(title_key: String, body_key: String, confirm_key: String, danger: bool = true) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(600, 0)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	card.add_child(col)
	title_label = UIFx.label(title_key, "TitleLabel", true)
	col.add_child(title_label)
	body_label = UIFx.label(body_key, "", true)
	body_label.add_theme_color_override("font_color", UITheme.INK_SOFT)
	col.add_child(body_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	cancel_button = UIFx.button("COMMON_CANCEL", "GhostButton")
	cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_button.pressed.connect(_on_cancel)
	row.add_child(cancel_button)
	confirm_button = UIFx.button(confirm_key, "DangerButton" if danger else "")
	confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_button.pressed.connect(_on_confirm)
	row.add_child(confirm_button)


func _ready() -> void:
	UIFx.fade_in(self, 0.15)


func _on_confirm() -> void:
	confirmed.emit()
	queue_free()


func _on_cancel() -> void:
	cancelled.emit()
	queue_free()
