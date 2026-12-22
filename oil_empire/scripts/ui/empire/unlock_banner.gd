class_name UnlockBanner
extends Control
## "New enterprise!": slides in from above with rays and confetti, says what
## it is for and offers to go there. It does not stop the game and leaves by
## itself.

const STAY_S := 6.0

static var current: UnlockBanner

var go_button: Button
var _time := 0.0
var _left := STAY_S
var _panel: PanelContainer
var _holder: VBoxContainer


func _init(icon: String, title: String, text: String, target: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 55
	_panel = PanelContainer.new()
	var sb := UITheme._card(UITheme.CARD, 18)
	sb.border_color = UITheme.ACCENT
	sb.set_border_width_all(4)
	sb.border_width_bottom = 9
	_panel.add_theme_stylebox_override("panel", sb)
	# In a box, so the wrapped text cannot leave the card too tall.
	_holder = VBoxContainer.new()
	_holder.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_holder.offset_left = 18
	_holder.offset_right = -18
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_holder.add_child(_panel)
	var col := UIKit.vbox(_panel, 10)
	var h := UIKit.hbox(col, 16)
	h.add_child(UIFx.icon_tile(icon, 108))
	var texts := UIKit.vbox(h, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var top := UIKit.text(texts, "UNLOCK_TITLE", "CaptionLabel")
	top.add_theme_color_override("font_color", UITheme.ACCENT_DARK)
	UIKit.text(texts, title, "TitleLabel")
	UIKit.text(texts, text, "CaptionLabel")
	var row := UIKit.hbox(col, 10)
	UIKit.button(row, "UNLOCK_LATER", close, "GhostButton", 70)
	go_button = UIKit.button(row, "UNLOCK_GO", func() -> void:
		close()
		UINav.go(target), "AccentButton", 70)


func _ready() -> void:
	if is_instance_valid(current) and current != self:
		current.queue_free()
	current = self
	AudioManager.play_sfx("unlock")
	_holder.position.y = -340.0
	create_tween().tween_property(_holder, "position:y", 232.0 + UINav.safe_top(), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_time += delta
	_left -= delta
	queue_redraw()
	if _left <= 0.0:
		close()


func _draw() -> void:
	if _time > 1.8:
		return
	for i in 28:
		var a := TAU * i / 28.0
		var d := 90.0 + 420.0 * (1.0 - pow(1.0 - minf(1.0, _time / 1.2), 3.0)) * (0.6 + 0.4 * ((i * 37) % 10) / 10.0)
		var p := Vector2(size.x * 0.5, 380) + Vector2.from_angle(a) * d + Vector2(0, 260.0 * _time * _time)
		var c: Color = Toon.CAR[i % Toon.CAR.size()]
		c.a = clampf(1.8 - _time, 0.0, 1.0)
		draw_rect(Rect2(p, Vector2(12, 16)), c)


func close() -> void:
	set_process(false)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2)
	tw.tween_callback(queue_free)
