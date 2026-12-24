class_name SettingsScreen
extends Control
## Settings: language, sound, privacy, manual save, progress reset, back to
## the main menu. Every control writes straight to Settings.

signal reset_requested
signal main_menu_requested

var lang_buttons: Dictionary = {}
var last_saved_label: Label
var save_button: Button
var reset_button: Button
var menu_button: Button
var version_label: Label
var master_slider: HSlider
var music_slider: HSlider
var sfx_slider: HSlider
var music_check: CheckButton
var sfx_check: CheckButton
var vibration_check: CheckButton
var analytics_check: CheckButton
var graphics_check: CheckButton
var speed_buttons: Array[Button] = []
var about_button: Button


func _init() -> void:
	name = "Settings"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := TouchScroll.new()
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

	# Sound
	var sound_card := _card(col, "SETTINGS_SOUND")
	master_slider = _slider(sound_card, "SETTINGS_MASTER", "master_volume")
	music_check = _toggle(sound_card, "SETTINGS_MUSIC_ON", "music_on")
	music_slider = _slider(sound_card, "SETTINGS_MUSIC", "music_volume")
	sfx_check = _toggle(sound_card, "SETTINGS_SFX_ON", "sfx_on")
	sfx_slider = _slider(sound_card, "SETTINGS_SFX", "sfx_volume")
	vibration_check = _toggle(sound_card, "SETTINGS_VIBRATION", "vibration")

	# Privacy
	var graphics_card := _card(col, "SETTINGS_GRAPHICS")
	graphics_check = _toggle(graphics_card, "SETTINGS_GRAPHICS_HIGH", "graphics_high")
	graphics_card.add_child(UIFx.label("SETTINGS_GRAPHICS_HINT", "CaptionLabel", true))

	var time_card := _card(col, "SETTINGS_TIME")
	var speeds := UIKit.hbox(time_card)
	for i in 3:
		speed_buttons.append(UIKit.button(speeds, "SETTINGS_SPEED_%d" % i, func() -> void: GameManager.set_world_speed(i), "GhostButton"))
	UIKit.text(time_card, "SETTINGS_TIME_HINT", "CaptionLabel")

	var privacy_card := _card(col, "SETTINGS_PRIVACY")
	analytics_check = _toggle(privacy_card, "SETTINGS_ANALYTICS", "analytics_consent")
	privacy_card.add_child(UIFx.label("SETTINGS_ANALYTICS_HINT", "CaptionLabel", true))

	# Progress
	var progress_card := _card(col, "SETTINGS_PROGRESS")
	last_saved_label = UIFx.label("", "CaptionLabel", true)
	progress_card.add_child(last_saved_label)
	save_button = UIFx.button("SETTINGS_SAVE_NOW", "BuyButton")
	save_button.custom_minimum_size = Vector2(0, 76)
	save_button.pressed.connect(_on_save_pressed)
	progress_card.add_child(save_button)
	reset_button = UIFx.button("SETTINGS_RESET", "DangerButton")
	reset_button.custom_minimum_size = Vector2(0, 76)
	reset_button.pressed.connect(func() -> void: reset_requested.emit())
	progress_card.add_child(reset_button)

	menu_button = UIFx.button("SETTINGS_MAIN_MENU", "AccentButton")
	menu_button.custom_minimum_size = Vector2(0, 76)
	menu_button.pressed.connect(func() -> void: main_menu_requested.emit())
	col.add_child(menu_button)
	UIKit.button(col, "SETTINGS_GUIDE", func() -> void: GameManager.restart_guide(), "")
	UIKit.button(col, "SETTINGS_PRIVACY_POLICY", func() -> void: UINav.open(PrivacySheet.new()), "GhostButton")
	about_button = UIKit.button(col, "SETTINGS_ABOUT", func() -> void: UINav.open(about_dialog()), "GhostButton")
	version_label = UIFx.label("", "CaptionLabel")
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(version_label)


func _slider(parent: Control, key: String, setting: String) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var label := UIFx.label(key)
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(0, 56)
	slider.value = float(Settings.get_value(setting))
	slider.value_changed.connect(func(v: float) -> void: Settings.set_value(setting, v))
	slider.drag_ended.connect(func(_c: bool) -> void:
		if setting != "music_volume":
			AudioManager.play_sfx("select"))
	row.add_child(slider)
	return slider


func _toggle(parent: Control, key: String, setting: String) -> CheckButton:
	var check := CheckButton.new()
	check.text = key
	check.custom_minimum_size = Vector2(0, 64)
	check.button_pressed = bool(Settings.get_value(setting))
	check.toggled.connect(func(on: bool) -> void:
		Settings.set_value(setting, on)
		UIFx.tap_feedback()
		refresh())
	parent.add_child(check)
	return check


const LOOK := {"SETTINGS_LANGUAGE": ["globe", Color("#19BDB9")], "SETTINGS_SOUND": ["speaker", Color("#8B5CF6")], "SETTINGS_GRAPHICS": ["w_sunny", Color("#FFB321")],
	"SETTINGS_TIME": ["w_evening", Color("#EE7A3C")], "SETTINGS_PRIVACY": ["lock", Color("#2F8DFF")], "SETTINGS_PROGRESS": ["history", Color("#22B463")]}


func _card(parent: Control, title_key: String) -> VBoxContainer:
	var card := GameCard.new("paper", LOOK[title_key][1], 16.0)
	parent.add_child(card)
	var col := UIKit.vbox(card, 12)
	UIKit.head(col, LOOK[title_key][0], title_key, "", 48)
	return col


static func about_dialog() -> InfoDialog:
	var st: GameState = GameManager.state
	return InfoDialog.new(UIKit.tr_key("ABOUT_TITLE"), UIKit.tr_key("ABOUT_VERSION").format({"v": ProjectSettings.get_setting("application/config/version", "")})
		+ "\n\n" + UIKit.tr_key("ABOUT_BODY"), [
		[UIKit.tr_key("ABOUT_PLAYED"), NumberFormat.duration(st.play_time_s)], [UIKit.tr_key("ABOUT_LEVEL"), str(Player.level(st))],
		[UIKit.tr_key("ABOUT_WORTH"), NumberFormat.money_short(Business.capitalization(st, GameManager.config))]])


func _ready() -> void:
	GameManager.empire_changed.connect(func(what: String) -> void:
		if what == "speed":
			refresh())
	LocalizationManager.language_changed.connect(func(_c: String) -> void: refresh())
	SaveManager.saved.connect(func(_t: int) -> void: refresh())
	visibility_changed.connect(refresh)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh()


func refresh() -> void:
	master_slider.set_value_no_signal(float(Settings.get_value("master_volume")))
	music_slider.set_value_no_signal(float(Settings.get_value("music_volume")))
	sfx_slider.set_value_no_signal(float(Settings.get_value("sfx_volume")))
	music_check.set_pressed_no_signal(bool(Settings.get_value("music_on")))
	sfx_check.set_pressed_no_signal(bool(Settings.get_value("sfx_on")))
	# A slider of something switched off is dimmed.
	music_slider.modulate.a = 1.0 if music_check.button_pressed else 0.4
	music_slider.editable = music_check.button_pressed
	sfx_slider.modulate.a = 1.0 if sfx_check.button_pressed else 0.4
	sfx_slider.editable = sfx_check.button_pressed
	vibration_check.set_pressed_no_signal(bool(Settings.get_value("vibration")))
	analytics_check.set_pressed_no_signal(bool(Settings.get_value("analytics_consent")))
	graphics_check.set_pressed_no_signal(bool(Settings.get_value("graphics_high")))
	for code in lang_buttons:
		lang_buttons[code].theme_type_variation = "TealButton" if code == LocalizationManager.current() else "GhostButton"
	if SaveManager.last_save_unix > 0:
		var local := SaveManager.last_save_unix + int(Time.get_time_zone_from_system().get("bias", 0)) * 60
		var time_text := Time.get_datetime_string_from_unix_time(local, true)
		last_saved_label.text = tr("SETTINGS_LAST_SAVED").format({"time": time_text})
	else:
		last_saved_label.text = tr("SETTINGS_NEVER_SAVED")
	save_button.disabled = not GameManager.booted
	reset_button.disabled = not GameManager.booted
	for i in speed_buttons.size():
		speed_buttons[i].theme_type_variation = "AccentButton" if i == int(GameManager.state.world["speed"]) else "GhostButton"
		speed_buttons[i].disabled = not GameManager.booted
	version_label.text = tr("ABOUT_TITLE") + "\n" + tr("ABOUT_VERSION").format({"v": ProjectSettings.get_setting("application/config/version", "")})


func _on_save_pressed() -> void:
	GameManager.save_now()
