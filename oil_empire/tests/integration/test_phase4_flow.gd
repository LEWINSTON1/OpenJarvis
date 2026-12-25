extends TestCase
## Phase 4 through the real UI: stage 3 unlock, Industry tab, buying a field,
## drilling, selling crude, stage 4 and the refinery.

const DIR := "user://test_saves_p4"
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


func _ready_for_stage_3() -> void:
	var st: GameState = GameManager.state
	st.stage = 2
	st.cash = 1_000_000.0
	Stations.buy(st, GameManager.config, "roadside")
	Stations.buy(st, GameManager.config, "highway")
	st.stats["lifetime_revenue"] = 70_000.0
	GameManager.resources_changed.emit()
	GameManager.stage_unlocked.emit(2)


func test_industry_tab_appears_with_stage_3() -> void:
	_ready_for_stage_3()
	await wait_frames(1)
	assert_false(main.is_tab_open("industry"))
	var card: StageCard = main.game_screen.stage_card
	assert_false(card.unlock_button.disabled, "2 stations + $70K revenue")
	card.unlock_button.pressed.emit()
	await wait_frames(1)
	assert_eq(GameManager.state.stage, 3)
	assert_true(main.is_tab_open("industry"))
	main.nav_buttons["industry"].pressed.emit()
	await wait_frames(1)
	assert_true(main.industry_screen.visible)


func test_buy_field_drill_and_sell() -> void:
	_ready_for_stage_3()
	GameManager.unlock_next_stage()
	await wait_frames(1)
	var scr: IndustryScreen = main.industry_screen
	var buy: Button = scr._buy_field_cards["prairie"]["button"]
	assert_false(buy.disabled)
	assert_true(scr._buy_field_cards["desert"]["button"].disabled, "needs the prairie field")
	buy.pressed.emit()
	await wait_frames(1)
	assert_eq(GameManager.state.industry["fields"].size(), 1)
	assert_eq(scr._field_cards.size(), 1)
	scr._field_cards[0]["drill"].pressed.emit()
	await wait_frames(1)
	assert_eq(Industry.wells_count(GameManager.state), 1)
	assert_eq(scr._field_cards[0]["wells"].size(), 1, "well row shown")
	# Auto-sell off: crude piles up, then the Sell button sells it.
	scr.resource_rows["crude"]["auto"].toggled.emit(false)
	assert_false(GameManager.state.industry["auto_sell"]["crude"])
	GameManager.advance(60.0)
	await wait_frames(1)
	var crude := Industry.stock(GameManager.state, "crude")
	assert_ge(crude, 2.9, "3 bbl/min")
	assert_false(scr.resource_rows["crude"]["sell"].disabled)
	var cash := GameManager.state.cash
	var price := Industry.price(GameManager.config, "crude")
	scr.resource_rows["crude"]["sell"].pressed.emit()
	await wait_frames(1)
	assert_almost(GameManager.state.cash - cash, crude * price, 0.01)
	assert_true(scr.resource_rows["crude"]["sell"].disabled, "nothing left")


func test_refinery_after_stage_4() -> void:
	_ready_for_stage_3()
	GameManager.unlock_next_stage()
	GameManager.buy_field("prairie")
	for i in 4:
		GameManager.drill_well(0)
	GameManager.state.stats["crude_produced"] = 3000.0
	GameManager.resources_changed.emit()
	assert_true(GameManager.unlock_next_stage())
	await wait_frames(1)
	var scr: IndustryScreen = main.industry_screen
	assert_true(scr._refinery.has("build"))
	assert_false(scr.resource_rows["gasoline"]["row"].visible, "no products before the refinery")
	scr._refinery["build"].pressed.emit()
	await wait_frames(1)
	assert_true(Industry.refinery_built(GameManager.state))
	assert_true(scr._refinery.has("rows"))
	assert_false(scr._refinery.has("build"))
	assert_true(scr.resource_rows["gasoline"]["row"].visible)
	var before := GameManager.state.stat("gasoline_produced_l")
	GameManager.advance(120.0)
	assert_ge(GameManager.state.stat("gasoline_produced_l") - before, 1000.0, "refinery runs on our crude")
	scr._refinery["rows"]["capacity"]["button"].pressed.emit()
	assert_eq(Industry.refinery_level(GameManager.state, "capacity"), 1)


func test_industry_survives_save_and_reload() -> void:
	_ready_for_stage_3()
	GameManager.unlock_next_stage()
	GameManager.buy_field("prairie")
	GameManager.drill_well(0)
	GameManager.advance(30.0)
	GameManager.save_now()
	var saved: Dictionary = GameManager.state.industry.duplicate(true)
	var r := SaveManager.load_game()
	assert_true(r["ok"])
	var back := GameState.from_dict(r["data"]["state"], GameManager.config)
	assert_eq(back.industry["fields"], saved["fields"])
	assert_almost(back.industry["crude_bbl"], saved["crude_bbl"], 0.001)
