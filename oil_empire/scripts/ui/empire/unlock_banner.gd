class_name UnlockBanner
extends Control
## "New enterprise!": slides in from below with rays and confetti, says what
## it is for and offers to go there. It does not stop the game and leaves by
## itself.

const STAY_S := 6.0

const ART := {"cafe": "cafe_2", "shop": "site_shop", "wash": "site_wash", "service": "site_service", "ev": "site_ev", "truckpark": "site_truckpark",
	"hotel": "site_hotel", "station": "station_2", "pumpjack": "pumpjack", "refinery": "refinery", "truck": "truck", "warehouse": "depot", "city": "city_metro", "map": "city_suburb"}

static var current: UnlockBanner

var go_button: Button
var _time := 0.0
var _left := STAY_S
var _panel: PanelContainer
var _slide := 0.0
var _holder: VBoxContainer


func _init(icon: String, title: String, text: String, target: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 55
	_panel = GameCard.new("glass", Color("#2A4C9A"), 16.0)
	_panel.add_theme_stylebox_override("panel", UISkin.box(Color("#3B6BC4"), Color("#172E5E"), {"radius": 28, "lip": 8, "rim": UITheme.GOLD, "rim_w": 5.0, "margin": 18, "shadow": 1.0, "lip_color": Color("#A86A00")}))
	# In a box, so the wrapped text cannot leave the card too tall.
	_holder = VBoxContainer.new()
	_holder.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)  # placed just above the bottom bar in _process
	_holder.offset_left = 18
	_holder.offset_right = -18
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_holder)
	_holder.add_child(_panel)
	var col := UIKit.vbox(_panel, 10)
	var h := UIKit.hbox(col, 16)
	h.add_child(ArtPanel.new(ART.get(icon, ""), 150, UITheme.ACCENT, icon))
	var texts := UIKit.vbox(h, 2)
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var top := UIKit.text(texts, "UNLOCK_TITLE", "CaptionLabel")
	top.add_theme_color_override("font_color", UITheme.GOLD)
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
	create_tween().tween_property(self, "_slide", 1.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	# Waits behind windows and lets short messages pass above it.
	var main := UINav.main
	visible = main == null or main.top_dialog() == null
	if not visible:
		return
	_holder.position.x = 18.0
	var floor_y: float = main.nav_bar.global_position.y if main != null and main.nav_bar.visible else size.y
	_holder.position.y = lerpf(size.y + 20.0, floor_y - _holder.size.y - 26.0, _slide)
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
		var p := Vector2(size.x * 0.5, _holder.position.y + 60.0) + Vector2.from_angle(a) * d + Vector2(0, 260.0 * _time * _time)
		var c: Color = Toon.CAR[i % Toon.CAR.size()]
		c.a = clampf(1.8 - _time, 0.0, 1.0)
		draw_rect(Rect2(p, Vector2(12, 16)), c)


func close() -> void:
	set_process(false)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.2)
	tw.tween_callback(queue_free)
