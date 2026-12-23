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
	var m := UIKit.modal(self, title_key, "event" if danger else "check", UITheme.DANGER if danger else Color.TRANSPARENT, 600.0)
	var col: VBoxContainer = m["col"]
	title_label = m["title"]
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
	confirm_button = UIFx.button(confirm_key, "DangerButton" if danger else "BuyButton")
	for b in [cancel_button, confirm_button]:
		b.custom_minimum_size.y = 84
	confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_button.pressed.connect(_on_confirm)
	row.add_child(confirm_button)


func _ready() -> void:
	UIFx.modal_in(self)


func _on_confirm() -> void:
	confirmed.emit()
	queue_free()


func _on_cancel() -> void:
	cancelled.emit()
	queue_free()
