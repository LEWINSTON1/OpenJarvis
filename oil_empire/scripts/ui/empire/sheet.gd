class_name Sheet
extends Control
## A panel that slides up over the current screen, with a title, a close
## button and a scrolling body. Buttons that must stay in reach go into
## `footer`. Used for the cafe, deals, roadmap and similar pages.

signal closed

var title_label: Label
var close_button: Button
var body: VBoxContainer
var footer: VBoxContainer
var scroll: TouchScroll
var _panel: PanelContainer


func _init(title: String, icon: String = "") -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_top = 70 + UINav.safe_top()
	var sb := UITheme._flat(UITheme.BG, 30)
	sb.corner_radius_bottom_left = 0
	sb.corner_radius_bottom_right = 0
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var col := UIKit.vbox(_panel, 12)
	var head := UIKit.hbox(col)
	if not icon.is_empty():
		head.add_child(UIFx.icon_tile(icon, 64))
	title_label = UIKit.text(head, title, "TitleLabel")
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_button = UIFx.button("", "RoundButton")
	close_button.icon = UIFx.icon("close")
	close_button.expand_icon = true
	close_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close_button.custom_minimum_size = Vector2(68, 68)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_button.pressed.connect(close)
	head.add_child(close_button)
	scroll = TouchScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	body = UIKit.vbox(scroll, 14)
	footer = UIKit.vbox(col, 10)


func _ready() -> void:
	UIFx.fade_in(self, 0.15)
	_panel.position.y += 60
	create_tween().tween_property(_panel, "position:y", 70.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func close() -> void:
	closed.emit()
	queue_free()
