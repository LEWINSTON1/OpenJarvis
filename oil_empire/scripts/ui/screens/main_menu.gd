class_name MainMenuScreen
extends Control
## Title screen: continue / new game / settings / quick language switch.

signal continue_requested
signal new_game_requested
signal settings_requested

var continue_button: Button
var new_game_button: Button
var settings_button: Button
var lang_buttons: Dictionary = {}


func _init() -> void:
	name = "MainMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(WorldWindow.full_screen("menu", true))
	add_child(SkyShade.new())
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)
	var top := Control.new()
	top.custom_minimum_size = Vector2(0, 90)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	col.add_child(GameLogo.new(214))
	var subtitle := UIFx.label("MENU_SUBTITLE", "SectionLabel", true)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color.WHITE)
	subtitle.add_theme_color_override("font_outline_color", UITheme.NAVY_DEEP)
	subtitle.add_theme_constant_override("outline_size", 10)
	col.add_child(subtitle)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)

	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 64)
	margin.add_theme_constant_override("margin_bottom", 60)
	col.add_child(margin)
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	margin.add_child(buttons)
	continue_button = UIFx.button("MENU_CONTINUE", "GoldButton")
	continue_button.custom_minimum_size = Vector2(0, 124)
	continue_button.icon = UIFx.icon("fuel")
	continue_button.expand_icon = true
	continue_button.add_theme_constant_override("icon_max_width", 78)
	continue_button.add_theme_font_size_override("font_size", 42)
	continue_button.pressed.connect(func() -> void: continue_requested.emit())
	buttons.add_child(continue_button)
	new_game_button = UIFx.button("MENU_NEW_GAME")
	new_game_button.custom_minimum_size = Vector2(0, 80)
	new_game_button.pressed.connect(func() -> void: new_game_requested.emit())
	buttons.add_child(new_game_button)
	settings_button = UIFx.button("MENU_SETTINGS", "RoundButton")
	settings_button.custom_minimum_size = Vector2(0, 80)
	settings_button.add_theme_font_size_override("font_size", UITheme.FS_BODY)
	settings_button.pressed.connect(func() -> void: settings_requested.emit())
	buttons.add_child(settings_button)

	continue_button.ready.connect(_breathe)
	var langs := HBoxContainer.new()
	langs.alignment = BoxContainer.ALIGNMENT_CENTER
	langs.add_theme_constant_override("separation", 10)
	buttons.add_child(langs)
	for code in LocalizationManager.SUPPORTED:
		var b := UIFx.button("LANG_" + code.to_upper(), "Chip")
		b.custom_minimum_size = Vector2(150, 60)
		b.pressed.connect(func() -> void: LocalizationManager.set_language(code))
		langs.add_child(b)
		lang_buttons[code] = b


## The main button breathes, so the eye finds it at once.
func _breathe() -> void:
	var tw := continue_button.create_tween().set_loops()
	tw.tween_method(func(k: float) -> void:
		continue_button.pivot_offset = continue_button.size * 0.5
		continue_button.scale = Vector2.ONE * k, 1.0, 1.035, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_method(func(k: float) -> void: continue_button.scale = Vector2.ONE * k, 1.035, 1.0, 0.9).set_trans(Tween.TRANS_SINE)


func _ready() -> void:
	LocalizationManager.language_changed.connect(func(_c: String) -> void: refresh())
	refresh()


## Updates which buttons are offered (Continue only with an existing save).
func refresh() -> void:
	var has_progress: bool = GameManager.booted or GameManager.has_save()
	continue_button.text = "MENU_CONTINUE" if has_progress else "MENU_PLAY"
	new_game_button.visible = has_progress
	for code in lang_buttons:
		lang_buttons[code].theme_type_variation = "ChipActive" if code == LocalizationManager.current() else "Chip"
