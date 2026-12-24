extends TestCase
## Drives the real main scene through its buttons.

const DIR := "user://test_saves_ui"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool
var _orig_locale: String
var main: Control


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_orig_state = GameManager.state
	_orig_booted = GameManager.booted
	_orig_running = GameManager.running
	_orig_locale = TranslationServer.get_locale()
	SaveManager.save_dir = DIR
	_wipe()
	GameManager.booted = false
	GameManager.running = false
	main = load("res://scenes/main.tscn").instantiate()
	host.add_child(main)
	await wait_frames(2)


func after_each() -> void:
	main.queue_free()
	await wait_frames(1)
	_wipe()
	SaveManager.save_dir = _orig_dir
	GameManager.state = _orig_state
	GameManager.booted = _orig_booted
	GameManager.running = _orig_running
	TranslationServer.set_locale(_orig_locale)


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func _press(b: Button) -> void:
	assert_true(b.is_visible_in_tree(), "button visible: " + b.text)
	assert_false(b.disabled, "button enabled: " + b.text)
	b.pressed.emit()


func test_menu_play_opens_game() -> void:
	assert_eq(main.current, "menu")
	assert_false(main.menu.new_game_button.visible, "no 'new game' without a save")
	_press(main.menu.continue_button)
	await wait_frames(1)
	assert_eq(main.current, "home")
	assert_true(GameManager.booted)
	assert_true(main.nav_bar.visible)


func test_buy_fuel_and_upgrade_buttons_change_state() -> void:
	_press(main.menu.continue_button)
	GameManager.running = false
	var gs: GameScreen = main.game_screen
	var fuel_before: float = GameManager.state.fuel_l
	var expected := minf(GameManager.config.num("buy_batch_l"), GameManager.tank_capacity() - fuel_before)
	assert_true(expected >= 1.0, "test needs free tank space")
	gs.dock_buttons["fuel"].pressed.emit()
	_press(gs.buy_batch_button)
	assert_almost(GameManager.state.fuel_l, fuel_before + expected, 0.001, "bought up to free space")
	var card: UpgradeCard = gs.upgrade_cards[0]
	assert_eq(card.upgrade_id, "dispenser_speed")
	gs.dock_buttons["upgrades"].pressed.emit()
	_press(card.buy_button)
	assert_eq(Upgrades.level(GameManager.state, "dispenser_speed"), 1)
	assert_true(SaveManager.has_save(), "upgrade triggers a save")
	await wait_frames(1)
	assert_true(card.level_label.text.contains("1"), "card shows new level")


func test_disabled_when_unaffordable() -> void:
	_press(main.menu.continue_button)
	GameManager.running = false
	GameManager.state.cash = 0.0
	GameManager.resources_changed.emit()
	var gs: GameScreen = main.game_screen
	assert_true(gs.buy_batch_button.disabled)
	assert_true(gs.upgrade_cards[0].buy_button.disabled)
	assert_true(gs.upgrade_cards[1].req_label.visible, "tank shows its prerequisite")


func test_language_switch_updates_ui_live() -> void:
	TranslationServer.set_locale("en")
	_press(main.menu.continue_button)
	GameManager.running = false
	var gs: GameScreen = main.game_screen
	await wait_frames(1)
	var en_text: String = gs.upgrade_cards[0].name_label.text
	main.game_screen.settings_button.pressed.emit()
	assert_eq(main.current, "settings")
	_press(main.settings_screen.lang_buttons["ru"])
	await wait_frames(2)
	assert_eq(LocalizationManager.current(), "ru")
	assert_eq(gs.upgrade_cards[0].name_label.text, "Топливная колонка")
	assert_true(en_text != gs.upgrade_cards[0].name_label.text)
	# The line shows the stage and, by turns, what the next level opens.
	assert_true(gs.stage_label.text.begins_with("Этап") or gs.stage_label.text.begins_with("Уровень"), gs.stage_label.text)
	LocalizationManager.set_language("en")


func test_reset_requires_confirmation() -> void:
	_press(main.menu.continue_button)
	GameManager.running = false
	GameManager.state.cash = 5000.0
	main.game_screen.settings_button.pressed.emit()
	_press(main.settings_screen.reset_button)
	var dialog: ConfirmDialog = null
	for c in main.get_children():
		if c is ConfirmDialog:
			dialog = c
	assert_true(dialog != null, "confirmation shown")
	dialog.cancel_button.pressed.emit()
	assert_almost(GameManager.state.cash, 5000.0, 0.001, "cancel keeps progress")
	await wait_frames(1)
	_press(main.settings_screen.reset_button)
	for c in main.get_children():
		if c is ConfirmDialog and not c.is_queued_for_deletion():
			dialog = c
	dialog.confirm_button.pressed.emit()
	assert_almost(GameManager.state.cash, GameManager.config.num("starting_cash"), 0.001, "reset after confirm")
	assert_eq(main.current, "home")


func test_toast_on_failed_action() -> void:
	_press(main.menu.continue_button)
	GameManager.running = false
	GameManager.state.cash = 0.0
	GameManager.purchase_upgrade("dispenser_speed")
	assert_true(main.toast.visible)
	assert_eq(main.toast.current_text(), tr("NOTIFY_NO_CASH"))


func test_garage_view_tracks_customers() -> void:
	_press(main.menu.continue_button)
	GameManager.running = false
	var view: GarageLot = main.world.garage
	assert_eq(view.car_count(), 0)
	GameManager.advance(GameManager.config.num("customer_interval_s") + 0.05)
	assert_eq(view.car_count(), 1, "arriving customer gets a car")
