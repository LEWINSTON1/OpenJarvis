class_name SettingsScreen
extends Control
## Settings: language, manual save, progress reset, back to main menu.
## (Audio settings arrive together with audio in Phase 2.)

signal reset_requested
signal main_menu_requested

var lang_buttons: Dictionary = {}
var last_saved_label: Label
var save_button: Button
var reset_button: Button
var menu_button: Button
var version_label: Label


func _init() -> void:
	name = "Settings"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 22)
	pad.add_theme_constant_override("margin_top", 24)
	pad.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(pad)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 16)
	pad.add_child(col)
	col.add_child(UIFx.label("SETTINGS_TITLE", "TitleLabel"))

	# Language
	var lang_card := _card(col, "SETTINGS_LANGUAGE")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	lang_card.add_child(row)
	for code in LocalizationManager.SUPPORTED:
		var b := UIFx.button("LANG_" + code.to_upper(), "GhostButton")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 76)
		b.pressed.connect(func() -> void: LocalizationManager.set_language(code))
		row.add_child(b)
		lang_buttons[code] = b

	# Progress
	var progress_card := _card(col, "SETTINGS_PROGRESS")
	last_saved_label = UIFx.label("", "CaptionLabel", true)
	progress_card.add_child(last_saved_label)
	save_button = UIFx.button("SETTINGS_SAVE_NOW")
	save_button.custom_minimum_size = Vector2(0, 76)
	save_button.pressed.connect(_on_save_pressed)
	progress_card.add_child(save_button)
	reset_button = UIFx.button("SETTINGS_RESET", "DangerButton")
	reset_button.custom_minimum_size = Vector2(0, 76)
	reset_button.pressed.connect(func() -> void: reset_requested.emit())
	progress_card.add_child(reset_button)

	menu_button = UIFx.button("SETTINGS_MAIN_MENU", "GhostButton")
	menu_button.custom_minimum_size = Vector2(0, 76)
	menu_button.pressed.connect(func() -> void: main_menu_requested.emit())
	col.add_child(menu_button)
	version_label = UIFx.label("", "CaptionLabel")
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(version_label)


func _card(parent: Control, title_key: String) -> VBoxContainer:
	var card := PanelContainer.new()
	parent.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)
	col.add_child(UIFx.label(title_key, "SectionLabel"))
	return col


func _ready() -> void:
	LocalizationManager.language_changed.connect(func(_c: String) -> void: refresh())
	SaveManager.saved.connect(func(_t: int) -> void: refresh())
	visibility_changed.connect(refresh)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	for code in lang_buttons:
		lang_buttons[code].theme_type_variation = "AccentButton" if code == LocalizationManager.current() else "GhostButton"
	if SaveManager.last_save_unix > 0:
		var local := SaveManager.last_save_unix + int(Time.get_time_zone_from_system().get("bias", 0)) * 60
		var time_text := Time.get_datetime_string_from_unix_time(local, true)
		last_saved_label.text = tr("SETTINGS_LAST_SAVED").format({"time": time_text})
	else:
		last_saved_label.text = tr("SETTINGS_NEVER_SAVED")
	save_button.disabled = not GameManager.booted
	reset_button.disabled = not GameManager.booted
	version_label.text = tr("SETTINGS_VERSION").format({"v": ProjectSettings.get_setting("application/config/version", "")})


func _on_save_pressed() -> void:
	GameManager.save_now()
