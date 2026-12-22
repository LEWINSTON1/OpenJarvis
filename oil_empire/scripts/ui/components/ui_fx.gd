class_name UIFx
extends RefCounted
## Small reusable motion helpers (button feedback, pops, fades).

const ICONS_DIR := "res://assets/icons/"


## Scales a button down slightly while pressed.
static func press_feedback(button: Control) -> void:
	button.resized.connect(func() -> void: button.pivot_offset = button.size * 0.5)
	button.button_down.connect(func() -> void: _scale_to(button, 0.96, 0.06))
	button.button_up.connect(func() -> void: _scale_to(button, 1.0, 0.12))
	if button is BaseButton:
		(button as BaseButton).pressed.connect(tap_feedback)


## Click sound and a short vibration (when enabled) for a tap.
static func tap_feedback() -> void:
	AudioManager.play_sfx("click")
	if bool(Settings.get_value("vibration")) and OS.has_feature("mobile"):
		Input.vibrate_handheld(12)


## Quick "pop" used when a value increases or an upgrade lands.
static func pop(node: Control, strength: float = 0.08) -> void:
	node.pivot_offset = node.size * 0.5
	var tw := node.create_tween()
	tw.tween_property(node, "scale", Vector2.ONE * (1.0 + strength), 0.08)
	tw.tween_property(node, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func fade_in(node: CanvasItem, duration: float = 0.2) -> void:
	node.modulate.a = 0.0
	node.create_tween().tween_property(node, "modulate:a", 1.0, duration)


static var _icons: Dictionary = {}


## Icons stay loaded: many are drawn by hand every frame.
static func icon(name: String) -> Texture2D:
	if not _icons.has(name):
		_icons[name] = load(ICONS_DIR + name + ".svg") as Texture2D
	return _icons[name]


static func icon_rect(name: String, px: int) -> TextureRect:
	var r := TextureRect.new()
	r.texture = icon(name)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## An icon on a coloured, slightly raised tile: the look of every card.
static func icon_tile(name: String, px: int) -> IconTile:
	return IconTile.new(name, px)


static func label(text: String, variation: String = "", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	if not variation.is_empty():
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, variation: String = "") -> Button:
	var b := Button.new()
	b.text = text
	if not variation.is_empty():
		b.theme_type_variation = variation
	press_feedback(b)
	return b


static func _scale_to(node: Control, s: float, duration: float) -> void:
	node.pivot_offset = node.size * 0.5
	node.create_tween().tween_property(node, "scale", Vector2.ONE * s, duration)
