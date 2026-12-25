extends TestCase
## Phase 5 through the real UI: fleet and contracts in the Industry tab,
## own supply on a station card, the Company tab with research and the
## prestige confirmation.

const DIR := "user://test_saves_p5"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool
var _orig_clock: Callable
var now := [2_000_000_000]
var main: Control


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_orig_state = GameManager.state
	_orig_booted = GameManager.booted
	_orig_running = GameManager.running
	_orig_clock = GameManager.clock
	SaveManager.save_dir = DIR
	_wipe()
	GameManager.clock = func() -> int: return now[0]
	GameManager.booted = false
	GameManager.running = false
	main = load("res://scenes/main.tscn").instantiate()
	host.add_child(main)
	await wait_frames(2)
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	veteran(main)
	await wait_frames(1)


func after_each() -> void:
	main.queue_free()
	await wait_frames(1)
	_wipe()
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


func _ready_for_stage_5() -> void:
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	st.stage = 4
	st.cash = 5_000_000.0
	st.stage = 2
	for t in ["roadside", "highway", "city"]:
		GameManager.buy_station(t)
	st.stage = 4
	Industry.buy_field(st, cfg, "prairie")
	Industry.drill_well(st, cfg, 0)
	Industry.build_refinery(st, cfg)
	st.stats["gasoline_produced_l"] = 150_000.0
	st.industry["gasoline_l"] = 10_000.0
	st.industry["diesel_l"] = 10_000.0
	assert_true(GameManager.unlock_next_stage(), "stage 5")
	await wait_frames(1)


func test_fleet_contracts_and_own_supply() -> void:
	await _ready_for_stage_5()
	assert_true(main.is_tab_open("company"))
	main.nav_buttons["industry"].pressed.emit()
	await wait_frames(1)
	var panel: LogisticsPanel = main.industry_screen.logistics_panel
	assert_true(panel.visible)
	panel.buy_button.pressed.emit()
	await wait_frames(1)
	assert_eq(Logistics.trucks(GameManager.state).size(), 1)
	assert_eq(panel.truck_labels.size(), 1, "truck row shown")
	assert_eq(panel.offer_rows.size(), 3, "contract offers")
	var offer_id: String = panel.offer_rows.keys()[0]
	panel.offer_rows[offer_id]["accept"].pressed.emit()
	await wait_frames(1)
	assert_eq(Logistics.active(GameManager.state).size(), 1)
	assert_eq(panel.active_rows.size(), 1)
	# Own supply from the station card.
	main.nav_buttons["stations"].pressed.emit()
	await wait_frames(1)
	var card: StationCard = main.stations_screen.station_cards[0]
	assert_true(card.supply_toggle.visible)
	card.supply_toggle.toggled.emit(true)
	assert_true(GameManager.state.stations[0]["own_supply"])
	GameManager.state.stations[0]["fuel_l"] = 0.0
	var before := GameManager.state.stat("liters_delivered")
	GameManager.advance(200.0)
	assert_ge(GameManager.state.stat("liters_delivered") - before, 500.0, "the truck delivered")


func test_research_from_company_tab() -> void:
	await _ready_for_stage_5()
	main.nav_buttons["company"].pressed.emit()
	await wait_frames(1)
	var scr: CompanyScreen = main.company_screen
	scr.show_page("lab")
	assert_false(scr.prestige_button.visible, "prestige opens at stage 6")
	var row: Dictionary = scr.research_rows["r_marketing"]
	assert_false(row["button"].disabled)
	assert_true(scr.research_rows["r_loyalty"]["button"].disabled, "needs Station marketing")
	row["button"].pressed.emit()
	await wait_frames(1)
	assert_eq(Research.current(GameManager.state), "r_marketing")
	var s: Dictionary = GameManager.state.stations[0]
	var interval := Stations.arrival_interval(GameManager.config, s)
	var demand_before := 1.0 + GameManager.config.mod("demand")
	GameManager.advance(301.0)
	assert_true(Research.is_done(GameManager.state, "r_marketing"))
	# Rivals repriced meanwhile: take the market's share of the change out.
	var demand_after := 1.0 + GameManager.config.mod("demand")
	assert_almost(Stations.arrival_interval(GameManager.config, s), interval / 1.1 * demand_before / demand_after, 0.0001, "effect applied")
	await wait_frames(1)
	assert_eq(row["button"].text, tr("RESEARCH_DONE"))


func test_prestige_asks_then_resets() -> void:
	await _ready_for_stage_5()
	GameManager.state.stats["liters_delivered"] = 200_000.0
	GameManager.state.stats["lifetime_revenue"] = 6_000_000.0
	assert_true(GameManager.unlock_next_stage(), "stage 6")
	GameManager.state.research["done"] = ["r_marketing"]
	main.nav_buttons["company"].pressed.emit()
	await wait_frames(1)
	var scr: CompanyScreen = main.company_screen
	scr.show_page("lab")
	assert_true(scr.prestige_button.visible)
	assert_false(scr.prestige_button.disabled)
	scr.prestige_button.pressed.emit()
	await wait_frames(1)
	var dialog: ConfirmDialog = scr.confirm_dialog
	assert_true(is_instance_valid(dialog) and dialog.get_parent() == main, "confirmation shown over the app")
	assert_eq(GameManager.state.stage, 6, "nothing reset before confirming")
	dialog.cancel_button.pressed.emit()
	await wait_frames(1)
	assert_eq(GameManager.state.stage, 6, "cancel keeps everything")
	scr.prestige_button.pressed.emit()
	await wait_frames(1)
	scr.confirm_dialog.confirm_button.pressed.emit()
	await wait_frames(2)
	var st: GameState = GameManager.state
	assert_eq(st.stage, 1)
	assert_almost(st.reputation, 10.0, 0.001, "10 * sqrt(6M / 5M) = 10.9 -> 10")
	assert_eq(st.stations.size(), 0)
	assert_true(Research.is_done(st, "r_marketing"), "research kept")
	assert_almost(Prestige.revenue_bonus(st, GameManager.config), 0.2, 0.0001, "+20 % prices")
	assert_eq(main.current, "home")
	assert_false(main.is_tab_open("stations"), "tabs follow the reset stage")
	assert_true(main.is_tab_open("company"), "Company stays: Reputation is shown there")
	var r := SaveManager.load_game()
	assert_eq(int(r["data"]["state"]["stage"]), 1, "reset was saved")
	var archived := false
	for f in DirAccess.get_files_at(DIR):
		archived = archived or f.contains("before-prestige")
	assert_true(archived, "the save before the sale was archived")


func test_all_tabs_fit_the_screen_in_both_languages() -> void:
	await _ready_for_stage_5()
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		await wait_frames(2)
		var visible_tabs := 0
		for key in main.nav_buttons:
			visible_tabs += 1 if main.nav_buttons[key].visible else 0
		assert_eq(visible_tabs, 6, "Home, Stations, Map, Industry, Company, Missions (Settings: the gear)")
		assert_le(main.nav_bar.get_combined_minimum_size().x, 720.0, "nav bar fits a 720 px screen (%s)" % lang)
		# Labels must fit without being cut: measure them unclipped.
		for key in main.nav_buttons:
			main.nav_buttons[key].clip_text = false
		assert_le(main.nav_bar.get_combined_minimum_size().x, 720.0, "no tab label is cut (%s)" % lang)
		for key in main.nav_buttons:
			main.nav_buttons[key].clip_text = true
	LocalizationManager.set_language("en")
