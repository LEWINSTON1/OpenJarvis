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


## A screen comes in from the left (-1), the right (1) or just appears (0).
static func slide_in(node: Control, side: int) -> void:
	node.modulate.a = 0.0
	var tw := node.create_tween().set_parallel()
	tw.tween_property(node, "modulate:a", 1.0, 0.18)
	node.position.x = 90.0 * side
	if side != 0:
		tw.tween_property(node, "position:x", 0.0, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Cards of a page arrive one after another.
static func cascade(parent: Node, limit: int = 8) -> void:
	var i := 0
	for c in parent.get_children():
		if c is Control and c.visible and i < limit:
			c.modulate.a = 0.0
			var tw: Tween = c.create_tween()
			tw.tween_property(c, "modulate:a", 1.0, 0.18).set_delay(0.035 * i)
			i += 1


## A window fades in and its card springs up.
static func modal_in(node: Control) -> void:
	fade_in(node, 0.15)
	var card: Control = node.get_child(1).get_child(0) if node.get_child_count() > 1 and node.get_child(1) is CenterContainer else null
	if card:
		card.pivot_offset = Vector2(card.custom_minimum_size.x, card.get_combined_minimum_size().y) * 0.5
		card.scale = Vector2.ONE * 0.8
		node.create_tween().tween_property(card, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static var _icons: Dictionary = {}


## Icons stay loaded: many are drawn by hand every frame.
static func icon(name: String) -> Texture2D:
	if not _icons.has(name):
		var solid := ICONS_DIR + "3d/" + name + ".png"
		_icons[name] = load(solid if ResourceLoader.exists(solid) else ICONS_DIR + name + ".svg") as Texture2D
	return _icons[name]


const ART_DIR := "res://assets/art/"


## A rendered picture of a building or machine ("" when there is none).
static func art(name: String) -> Texture2D:
	if name == "city_megacity":
		name = "city_metro"
	var key := "art/" + name
	if not _icons.has(key):
		var path := ART_DIR + name + ".png"
		_icons[key] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _icons[key]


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


const ART_FOR := {"garage": "garage", "station": "station_2", "cafe": "cafe_3", "shop": "site_shop", "wash": "site_wash", "service": "site_service", "ev": "site_ev",
	"truckpark": "site_truckpark", "hotel": "site_hotel", "pumpjack": "pumpjack", "refinery": "refinery", "truck": "truck", "warehouse": "site_warehouse", "company": "office", "rest": "site_rest", "office": "site_office", "restaurant": "site_restaurant",
	"dispatch": "site_dispatch", "tankfarm": "site_tankfarm", "terminal": "site_terminal",
	"city": "city_metro", "house": "city_suburb", "factory": "city_industrial", "port": "city_port", "bank": "city_finance", "barrel": "crude_tanks", "tank": "tank", "gasoline": "barrels"}


## The picture that goes with an icon ("" when there is none).
static func art_for(icon_name: String) -> String:
	return ART_FOR.get(icon_name, "")
