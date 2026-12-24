extends TestCase
## Phase 3 through the real UI: stage unlock, Stations tab, buying and
## upgrading a station, daily missions, achievements, offline with stations.

const DIR := "user://test_saves_p3"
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


func _ready_for_stage_2() -> void:
	GameManager.state.stats["lifetime_revenue"] = 5000.0
	GameManager.state.upgrade_levels["dispenser_speed"] = 6
	GameManager.state.cash = 100_000.0
	GameManager.resources_changed.emit()


func test_stations_tab_hidden_until_stage_2() -> void:
	assert_false(main.is_tab_open("stations"))
	var card: StageCard = main.game_screen.stage_card
	assert_true(card.visible)
	assert_true(card.unlock_button.disabled, "requirements not met")


func test_unlock_stage_buy_and_upgrade_station() -> void:
	_ready_for_stage_2()
	var card: StageCard = main.game_screen.stage_card
	assert_false(card.unlock_button.disabled)
	card.unlock_button.pressed.emit()
	await wait_frames(1)
	assert_eq(GameManager.state.stage, 2)
	assert_true(card.visible, "next stage (3) is shown")
	assert_true(card.unlock_button.disabled, "stage 3 requirements not met yet")
	assert_true(main.is_tab_open("stations"), "Stations tab appears")
	# The line shows the stage by turns with what the next level opens (5 s each).
	for i in 60:
		if main.game_screen.stage_label.text.contains(tr("STAGE_2_NAME")):
			break
		await host.get_tree().create_timer(0.1).timeout
		main.game_screen.refresh()
	assert_true(main.game_screen.stage_label.text.contains(tr("STAGE_2_NAME")))
	main.nav_buttons["stations"].pressed.emit()
	assert_eq(main.current, "stations")
	var ss: StationsScreen = main.stations_screen
	assert_true(ss.buy_cards["highway"]["button"].disabled, "needs the roadside station first")
	ss.buy_cards["roadside"]["button"].pressed.emit()
	await wait_frames(2)
	assert_eq(GameManager.state.stations.size(), 1)
	assert_eq(ss.station_cards.size(), 1)
	assert_false(ss.buy_cards["highway"]["button"].disabled)
	var sc: StationCard = ss.station_cards[0]
	var before := Stations.profit_per_minute(GameManager.config, GameManager.state.stations[0])
	sc.rows["pumps"]["button"].pressed.emit()
	assert_eq(Stations.level(GameManager.state.stations[0], "pumps"), 1)
	assert_true(Stations.profit_per_minute(GameManager.config, GameManager.state.stations[0]) > before)
	GameManager.advance(10.0)
	assert_ge(GameManager.state.stat("station_revenue"), 1.0, "station sells")
	assert_ge(GameManager.income_per_minute(), 1.0)


func test_achievement_unlocked_and_claimed_in_missions() -> void:
	_ready_for_stage_2()
	GameManager.unlock_next_stage()
	await wait_frames(1)
	assert_true(main.toast.visible)
	main.nav_buttons["missions"].pressed.emit()
	var card: MissionCard = null
	for c in main.missions_screen.achievement_cards:
		if c.mission_id == "a_stage_2":
			card = c
	assert_true(card != null)
	assert_false(card.claim_button.disabled)
	var cash: float = GameManager.state.cash
	card.claim_button.pressed.emit()
	assert_almost(GameManager.state.cash, cash + 500.0, 0.001)
	assert_true(card.claim_button.disabled)


func test_daily_missions_shown_and_claimable() -> void:
	main.nav_buttons["missions"].pressed.emit()
	await wait_frames(1)
	var ms: MissionsScreen = main.missions_screen
	assert_eq(GameManager.state.daily["picks"].size(), 3)
	var card: MissionCard = ms.daily_cards[0]
	assert_true(card.visible)
	assert_true(card.claim_button.disabled)
	var t := Daily.template(GameManager.config, card.mission_id)
	GameManager.state.stats[t["stat"]] = GameManager.state.stat(t["stat"]) + Daily.target(GameManager.state, t)
	GameManager.resources_changed.emit()
	await wait_frames(1)
	assert_true(main.missions_badge.visible)
	assert_false(card.claim_button.disabled)
	card.claim_button.pressed.emit()
	assert_true(Daily.is_claimed(GameManager.state, card.mission_id))
	assert_false(GameManager.claim_daily(card.mission_id), "once per day")
	# Next day: new set, claims cleared.
	now[0] += 86400
	OfflineProgress.mark_active(GameManager.state, now[0])
	GameManager.advance(0.1)
	assert_eq(GameManager.state.daily["claimed"].size(), 0)


func test_offline_includes_stations() -> void:
	_ready_for_stage_2()
	GameManager.unlock_next_stage()
	GameManager.buy_station("roadside")
	GameManager.save_now()
	var revenue := GameManager.state.stat("station_revenue")
	GameManager.booted = false
	now[0] += 3600
	main.show_screen("menu")
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	await wait_frames(1)
	assert_ge(GameManager.state.stat("station_revenue") - revenue, 1000.0, "an hour of station sales")
	assert_true(is_instance_valid(main.offline_dialog))
	assert_eq(main.offline_dialog.body_label.text.begins_with(tr("OFFLINE_BODY_BUSINESS").split("{")[0]), true)
