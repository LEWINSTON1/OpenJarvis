extends TestCase
## Phase 2 end to end: offline credit through GameManager (with a fake
## clock), updating from a v1 save, missions and settings through the UI.

const DIR := "user://test_saves_p2"
const SETTINGS_PATH := "user://test_settings_p2.cfg"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool
var _orig_clock: Callable
var _orig_settings_path: String
var now := [2_000_000_000]
var main: Control


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_orig_state = GameManager.state
	_orig_booted = GameManager.booted
	_orig_running = GameManager.running
	_orig_clock = GameManager.clock
	_orig_settings_path = Settings.path
	Settings.path = SETTINGS_PATH
	Settings.load_from_disk()
	SaveManager.save_dir = DIR
	_wipe()
	GameManager.clock = func() -> int: return now[0]
	GameManager.booted = false
	GameManager.running = false
	main = null


func after_each() -> void:
	if main:
		main.queue_free()
		await wait_frames(1)
	_wipe()
	DirAccess.remove_absolute(SETTINGS_PATH)
	Settings.path = _orig_settings_path
	Settings.load_from_disk()
	AudioManager.apply_volumes()
	SaveManager.save_dir = _orig_dir
	GameManager.state = _orig_state
	GameManager.booted = _orig_booted
	GameManager.running = _orig_running
	GameManager.clock = _orig_clock


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func _open_main() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	host.add_child(main)
	await wait_frames(2)


func _new_saved_game() -> void:
	GameManager.start_new_game()
	GameManager.state.player["intro_done"] = true  # the business is open
	GameManager.save_now()
	GameManager.running = false


func test_offline_time_is_credited_on_continue() -> void:
	_new_saved_game()
	GameManager.state.upgrade_levels["fuel_attendant"] = 1
	GameManager.save_now()
	var cash_before: float = GameManager.state.cash
	var reports := []
	var cb := func(r: Dictionary, show: bool) -> void: reports.append([r, show])
	GameManager.offline_report.connect(cb)
	GameManager.booted = false
	now[0] += 2 * 3600
	GameManager.continue_game()
	GameManager.running = false
	GameManager.offline_report.disconnect(cb)
	assert_eq(reports.size(), 1, "one report")
	assert_true(reports[0][1], "shown to the player")
	assert_almost(reports[0][0]["seconds"], 7200.0)
	assert_ge(GameManager.state.cash, cash_before + 100.0, "earned while away")
	assert_eq(GameManager.state.last_active_unix, now[0])


func test_offline_credit_is_not_paid_twice() -> void:
	_new_saved_game()
	GameManager.booted = false
	now[0] += 3600
	GameManager.continue_game()
	var cash: float = GameManager.state.cash
	var revenue := GameManager.state.stat("offline_revenue")
	assert_ge(revenue, 1.0, "first return credited")
	# The credit is saved at once: reloading (e.g. after a crash) pays nothing more.
	GameManager.booted = false
	GameManager.state = GameState.new_game(GameManager.config)
	var reports := []
	var cb := func(_r: Dictionary, _s: bool) -> void: reports.append(1)
	GameManager.offline_report.connect(cb)
	GameManager.continue_game()
	GameManager.running = false
	GameManager.offline_report.disconnect(cb)
	assert_eq(reports.size(), 0, "no second credit for the same absence")
	assert_almost(GameManager.state.stat("offline_revenue"), revenue, 0.001)
	assert_almost(GameManager.state.cash, cash, 0.001)


func test_clock_turned_back_credits_nothing() -> void:
	_new_saved_game()
	var cash: float = GameManager.state.cash
	GameManager.booted = false
	now[0] -= 5 * 3600
	GameManager.continue_game()
	GameManager.running = false
	assert_almost(GameManager.state.cash, cash, 0.001)
	assert_almost(GameManager.state.stat("offline_seconds"), 0.0)


func test_short_live_gap_is_credited_silently() -> void:
	_new_saved_game()
	GameManager.running = true
	var shown := []
	var cb := func(_r: Dictionary, show: bool) -> void: shown.append(show)
	GameManager.offline_report.connect(cb)
	now[0] += 20  # e.g. browser tab frozen for 20 s
	await wait_frames(2)
	GameManager.running = false
	GameManager.offline_report.disconnect(cb)
	assert_eq(shown, [false], "credited without a dialog")
	assert_almost(GameManager.state.stat("offline_seconds"), 20.0)


func test_v1_save_loads_and_credits_since_saved_at() -> void:
	var cfg: GameConfig = GameManager.config
	var legacy_state := GameState.new_game(cfg).to_dict()
	for key in ["last_active_unix", "max_seen_unix", "claimed_missions", "player", "profile"]:
		legacy_state.erase(key)
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(SaveManager.main_path(), FileAccess.WRITE)
	f.store_string(SaveCodec.encode({"state": legacy_state}, now[0] - 3600, 1))
	f.close()
	GameManager.continue_game()
	GameManager.running = false
	assert_true(GameManager.booted)
	assert_almost(GameManager.state.stat("offline_seconds"), 3600.0, 0.001, "credited from envelope time")
	assert_eq(GameManager.state.claimed_missions.size(), 0)
	GameManager.save_now()
	assert_eq(SaveCodec.decode(FileAccess.get_file_as_string(SaveManager.main_path()))["version"], SaveCodec.CURRENT_VERSION)


func test_offline_dialog_shown_and_closed() -> void:
	_new_saved_game()
	GameManager.booted = false
	await _open_main()
	now[0] += 3 * 3600
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	await wait_frames(1)
	var dialog: InfoDialog = main.offline_dialog
	assert_true(is_instance_valid(dialog) and dialog.is_inside_tree(), "offline dialog shown")
	assert_ge(dialog.row_values.size(), 3.0)
	dialog.ok_button.pressed.emit()
	await wait_frames(1)
	assert_false(is_instance_valid(dialog), "closed")


func test_mission_claim_through_ui() -> void:
	await _open_main()
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	var gs: GameScreen = main.game_screen
	assert_true(gs.goal_card.visible)
	assert_eq(gs.goal_card.mission_id, "t_buy_fuel")
	assert_true(gs.goal_card.claim_button.disabled, "not done yet")
	gs.buy_batch_button.pressed.emit()
	await wait_frames(1)
	assert_true(main.missions_badge.visible, "badge on the Missions tab")
	assert_false(gs.goal_card.claim_button.disabled)
	var cash: float = GameManager.state.cash
	gs.goal_card.claim_button.pressed.emit()
	assert_almost(GameManager.state.cash, cash + 20.0, 0.001)
	await wait_frames(1)
	assert_eq(gs.goal_card.mission_id, "t_serve_5", "next goal")
	assert_false(GameManager.claim_mission("t_buy_fuel"), "cannot claim twice")
	main.nav_buttons["missions"].pressed.emit()
	assert_eq(main.current, "missions")
	var first: MissionCard = main.missions_screen.cards[0]
	assert_true(first.claim_button.disabled)
	assert_eq(first.claim_button.text, tr("MIS_CLAIMED"))


func test_attendant_hire_through_ui() -> void:
	await _open_main()
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	veteran(main)
	GameManager.state.cash = 10_000.0
	GameManager.state.upgrade_levels["tank_capacity"] = 1
	GameManager.resources_changed.emit()
	var card: UpgradeCard = null
	for c in main.game_screen.upgrade_cards:
		if c.upgrade_id == "fuel_attendant":
			card = c
	assert_true(card != null)
	assert_false(card.buy_button.disabled)
	card.buy_button.pressed.emit()
	await wait_frames(1)
	assert_true(Staff.is_hired(GameManager.state, GameManager.config))
	assert_eq(card.buy_button.text, tr("UPG_HIRED"))
	assert_true(main.game_screen.attendant_label.visible)
	GameManager.state.fuel_l = 0.0
	GameManager.advance(1.0)
	assert_ge(GameManager.state.fuel_l, 100.0, "attendant restocked")


func test_volume_settings_apply_and_persist() -> void:
	await _open_main()
	main.menu.settings_button.pressed.emit()
	var ss: SettingsScreen = main.settings_screen
	ss.music_slider.value = 0.0
	ss.sfx_slider.value = 0.4
	var music_bus := AudioServer.get_bus_index("Music")
	var sfx_bus := AudioServer.get_bus_index("SFX")
	assert_true(music_bus >= 0 and sfx_bus >= 0, "buses exist")
	assert_true(AudioServer.is_bus_mute(music_bus), "music muted at 0")
	assert_false(AudioServer.is_bus_mute(sfx_bus))
	assert_almost(AudioServer.get_bus_volume_db(sfx_bus), linear_to_db(0.16), 0.01)
	Settings.load_from_disk()
	assert_almost(float(Settings.get_value("sfx_volume")), 0.4, 0.001, "persisted")
	assert_almost(float(Settings.get_value("music_volume")), 0.0, 0.001)
	ss.analytics_check.button_pressed = true
	assert_true(bool(Settings.get_value("analytics_consent")))
