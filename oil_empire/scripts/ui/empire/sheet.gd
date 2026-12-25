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
var accent: Color
var _panel: PanelContainer


func _init(title: String, icon: String = "", color: Color = Color.TRANSPARENT) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group(TouchScroll.MODAL_GROUP)
	var dim := PanelContainer.new()
	dim.theme_type_variation = "Overlay"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	accent = color if color.a > 0.0 else Color(IconTile.TINTS.get(icon, "#2F6FD1"))
	_panel = PanelContainer.new()
	_panel.theme = UITheme.dark_labels()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_top = 70 + UINav.safe_top()
	var ground := accent.lerp(UITheme.NAVY, 0.62)
	var sb := UISkin.own(UISkin.box(ground.lightened(0.08), ground.darkened(0.42), {"radius": 34, "lip": 0, "rim": accent.lightened(0.35), "rim_w": 4.0,
		"square_bottom": true, "margin": 18, "shadow": 1.0}))
	sb.content_margin_top = 14
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var col := UIKit.vbox(_panel, 12)
	# Header plate in the colour of the topic.
	var plate := GameCard.new("tint", accent, 8.0)
	col.add_child(plate)
	var head := UIKit.hbox(plate, 12)
	if not icon.is_empty():
		var pic := UIFx.icon_rect(icon, 78)
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(pic)
	title_label = UIKit.text(head, title, "TitleLabel")
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_label.add_theme_color_override("font_outline_color", accent.darkened(0.55))
	title_label.add_theme_constant_override("outline_size", 10)
	title_label.add_theme_font_size_override("font_size", 33)
	close_button = UIFx.button("", "DangerButton")
	close_button.icon = UIFx.icon("close")
	close_button.expand_icon = true
	close_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close_button.custom_minimum_size = Vector2(72, 72)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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
