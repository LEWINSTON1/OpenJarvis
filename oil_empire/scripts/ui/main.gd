extends Control
## Root of the application: applies the theme, owns the screens and the
## bottom navigation, routes notifications to the toast, handles Android
## "back" and safe-area insets.

const SCREEN_MENU := "menu"
const SCREEN_HOME := "home"
const SCREEN_SETTINGS := "settings"

var menu: MainMenuScreen
var game_screen: GameScreen
var settings_screen: SettingsScreen
var nav_bar: PanelContainer
var nav_buttons: Dictionary = {}
var toast: Toast
var current := ""
## Screen to return to from settings opened via the main menu.
var _settings_return := SCREEN_HOME

var _safe_area: MarginContainer
var _stack: Control


func _ready() -> void:
	theme = UITheme.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_safe_area = MarginContainer.new()
	_safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_area)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	_safe_area.add_child(col)
	_stack = Control.new()
	_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_stack)

	menu = MainMenuScreen.new()
	menu.continue_requested.connect(_on_continue)
	menu.new_game_requested.connect(_on_new_game)
	menu.settings_requested.connect(func() -> void: _open_settings(SCREEN_MENU))
	_stack.add_child(menu)
	game_screen = GameScreen.new()
	_stack.add_child(game_screen)
	settings_screen = SettingsScreen.new()
	settings_screen.reset_requested.connect(_on_reset)
	settings_screen.main_menu_requested.connect(func() -> void: show_screen(SCREEN_MENU))
	_stack.add_child(settings_screen)

	nav_bar = _build_nav()
	col.add_child(nav_bar)

	toast = Toast.new()
	toast.position.y = 40
	add_child(toast)

	GameManager.action_failed.connect(_on_action_failed)
	GameManager.load_notice.connect(_on_load_notice)
	GameManager.upgrade_purchased.connect(_on_upgrade_purchased)
	SaveManager.save_failed.connect(func(_e: String) -> void: notify("NOTIFY_SAVE_FAILED"))
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	show_screen(SCREEN_MENU)


func _build_nav() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "NavBar"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)
	for entry in [[SCREEN_HOME, "home", "NAV_HOME"], [SCREEN_SETTINGS, "settings", "NAV_SETTINGS"]]:
		var b := UIFx.button(entry[2], "NavButton")
		b.icon = UIFx.icon(entry[1])
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 40)
		b.custom_minimum_size = Vector2(0, 96)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var target: String = entry[0]
		b.pressed.connect(func() -> void:
			if target == SCREEN_SETTINGS:
				_open_settings(SCREEN_HOME)
			else:
				show_screen(target))
		row.add_child(b)
		nav_buttons[target] = b
	return bar


func show_screen(screen_id: String) -> void:
	if screen_id == current:
		return
	current = screen_id
	menu.visible = screen_id == SCREEN_MENU
	game_screen.visible = screen_id == SCREEN_HOME
	settings_screen.visible = screen_id == SCREEN_SETTINGS
	nav_bar.visible = screen_id != SCREEN_MENU and GameManager.booted
	for key in nav_buttons:
		nav_buttons[key].theme_type_variation = "NavButtonActive" if key == screen_id else "NavButton"
	if screen_id == SCREEN_MENU:
		menu.refresh()
	var shown: Control = {SCREEN_MENU: menu, SCREEN_HOME: game_screen, SCREEN_SETTINGS: settings_screen}[screen_id]
	UIFx.fade_in(shown, 0.18)


func notify(key: String, params: Dictionary = {}) -> void:
	toast.show_message(tr(key).format(params))


func _open_settings(return_to: String) -> void:
	_settings_return = return_to
	show_screen(SCREEN_SETTINGS)


func _on_continue() -> void:
	if not GameManager.booted:
		GameManager.continue_game()
	show_screen(SCREEN_HOME)


func _on_new_game() -> void:
	var dialog := ConfirmDialog.new("MENU_NEW_GAME_CONFIRM_TITLE", "MENU_NEW_GAME_CONFIRM_BODY", "MENU_NEW_GAME")
	dialog.confirmed.connect(func() -> void:
		GameManager.start_new_game()
		show_screen(SCREEN_HOME))
	add_child(dialog)


func _on_reset() -> void:
	var dialog := ConfirmDialog.new("SETTINGS_RESET_CONFIRM_TITLE", "SETTINGS_RESET_CONFIRM_BODY", "SETTINGS_RESET_CONFIRM")
	dialog.confirmed.connect(func() -> void:
		GameManager.start_new_game()
		show_screen(SCREEN_HOME))
	add_child(dialog)


func _on_action_failed(reason: String) -> void:
	var keys := {
		Economy.R_NO_CASH: "NOTIFY_NO_CASH", Economy.R_TANK_FULL: "NOTIFY_TANK_FULL",
		Upgrades.R_LOCKED: "NOTIFY_LOCKED", Upgrades.R_MAX_LEVEL: "NOTIFY_MAX_LEVEL",
	}
	notify(keys.get(reason, "NOTIFY_INVALID"))


func _on_load_notice(code: String) -> void:
	var keys := {"recovered_from_backup": "NOTIFY_RECOVERED", "load_failed": "NOTIFY_LOAD_FAILED", "newer_version": "NOTIFY_NEWER_VERSION"}
	notify(keys.get(code, "NOTIFY_LOAD_FAILED"))


func _on_upgrade_purchased(id: String, level: int) -> void:
	notify("NOTIFY_UPGRADED", {"name": tr(GameManager.config.get_upgrade(id)["name_key"]), "level": level})


## Android back button / desktop Escape: go up one level, quit from menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_go_back()


func _go_back() -> void:
	for child in get_children():
		if child is ConfirmDialog:
			child.cancel_button.pressed.emit()
			return
	match current:
		SCREEN_SETTINGS:
			show_screen(_settings_return if (_settings_return != SCREEN_HOME or GameManager.booted) else SCREEN_MENU)
		SCREEN_HOME:
			show_screen(SCREEN_MENU)
		SCREEN_MENU:
			GameManager.save_now()
			get_tree().quit()


## Keeps content clear of notches / system bars on Android.
func _apply_safe_area() -> void:
	var window_size := Vector2(DisplayServer.window_get_size())
	if window_size.x <= 0.0 or not OS.has_feature("mobile"):
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var scale := size.x / window_size.x
	_safe_area.add_theme_constant_override("margin_top", int(safe.position.y * scale))
	_safe_area.add_theme_constant_override("margin_bottom", int((window_size.y - safe.end.y) * scale))
