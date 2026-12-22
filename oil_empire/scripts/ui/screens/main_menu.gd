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
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 0)
	add_child(col)

	var header := VBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	header.custom_minimum_size = Vector2(0, 260)
	header.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(header)
	var title := UIFx.label("GAME_TITLE", "HeroLabel", true)  # two lines: wider than a phone
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 0)
	title.add_theme_constant_override("line_spacing", -22)
	header.add_child(title)
	var subtitle := UIFx.label("MENU_SUBTITLE", "CaptionLabel", true)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", UITheme.FS_BODY)
	header.add_child(subtitle)

	var scene := WorldWindow.new("menu", true)
	scene.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scene)

	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 70)
	margin.add_theme_constant_override("margin_bottom", 60)
	col.add_child(margin)
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	margin.add_child(buttons)
	continue_button = UIFx.button("MENU_CONTINUE", "AccentButton")
	continue_button.custom_minimum_size = Vector2(0, 92)
	continue_button.add_theme_font_size_override("font_size", UITheme.FS_VALUE)
	continue_button.pressed.connect(func() -> void: continue_requested.emit())
	buttons.add_child(continue_button)
	new_game_button = UIFx.button("MENU_NEW_GAME")
	new_game_button.custom_minimum_size = Vector2(0, 80)
	new_game_button.pressed.connect(func() -> void: new_game_requested.emit())
	buttons.add_child(new_game_button)
	settings_button = UIFx.button("MENU_SETTINGS", "GhostButton")
	settings_button.custom_minimum_size = Vector2(0, 80)
	settings_button.pressed.connect(func() -> void: settings_requested.emit())
	buttons.add_child(settings_button)

	var langs := HBoxContainer.new()
	langs.alignment = BoxContainer.ALIGNMENT_CENTER
	langs.add_theme_constant_override("separation", 10)
	buttons.add_child(langs)
	for code in LocalizationManager.SUPPORTED:
		var b := UIFx.button("LANG_" + code.to_upper(), "NavButton")
		b.custom_minimum_size = Vector2(150, 60)
		b.pressed.connect(func() -> void: LocalizationManager.set_language(code))
		langs.add_child(b)
		lang_buttons[code] = b


func _ready() -> void:
	LocalizationManager.language_changed.connect(func(_c: String) -> void: refresh())
	refresh()


## Updates which buttons are offered (Continue only with an existing save).
func refresh() -> void:
	var has_progress: bool = GameManager.booted or GameManager.has_save()
	continue_button.text = "MENU_CONTINUE" if has_progress else "MENU_PLAY"
	new_game_button.visible = has_progress
	for code in lang_buttons:
		lang_buttons[code].theme_type_variation = "NavButtonActive" if code == LocalizationManager.current() else "NavButton"
