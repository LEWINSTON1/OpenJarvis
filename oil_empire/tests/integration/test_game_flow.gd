extends TestCase
## GameManager end-to-end: boot, buy, simulate, upgrade, save, reload.

const DIR := "user://test_saves_flow"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_orig_state = GameManager.state
	_orig_booted = GameManager.booted
	_orig_running = GameManager.running
	SaveManager.save_dir = DIR
	_wipe()


func after_each() -> void:
	_wipe()
	SaveManager.save_dir = _orig_dir
	GameManager.state = _orig_state
	GameManager.booted = _orig_booted
	GameManager.running = _orig_running


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func test_nothing_saved_before_boot() -> void:
	GameManager.booted = false
	assert_false(GameManager.save_now())
	assert_false(SaveManager.has_save())
	assert_false(GameManager.buy_fuel_batch(), "actions refused before boot")


func test_new_game_plays_and_earns() -> void:
	GameManager.continue_game()  # no save -> new game
	GameManager.running = false  # drive time manually
	assert_true(GameManager.booted, "booted")
	var cfg: GameConfig = GameManager.config
	assert_almost(GameManager.state.cash, cfg.num("starting_cash"))
	var served := [0]
	GameManager.customer_served.connect(func(_id: int, _l: float, _r: float) -> void: served[0] += 1)
	GameManager.advance(60.0)
	assert_true(served[0] > 0, "customers served in the first minute")
	assert_true(GameManager.state.cash > cfg.num("starting_cash"), "earned money")
	assert_true(GameManager.income_per_minute() > 0.0, "income %s, cash %s, served %s" % [GameManager.income_per_minute(), GameManager.state.cash, served[0]])


func test_buy_upgrade_save_and_reload() -> void:
	# Saving and loading may fall into different seconds: hold the clock.
	var was: Callable = GameManager.clock
	var frozen: int = was.call()
	GameManager.clock = func() -> int: return frozen
	GameManager.start_new_game()
	GameManager.running = false
	var purchased := []
	GameManager.upgrade_purchased.connect(func(id: String, lvl: int) -> void: purchased.append([id, lvl]))
	assert_true(GameManager.buy_fuel_batch())
	assert_true(GameManager.purchase_upgrade("dispenser_speed"))
	assert_eq(purchased, [["dispenser_speed", 1]])
	GameManager.advance(45.0)
	assert_true(GameManager.save_now())
	GameManager.state.stats.erase("best_capitalization")  # recorded again on loading
	assert_true(GameManager.save_now())
	var snapshot := JSON.stringify(GameManager.state.to_dict())
	# Mutate the live state, then load from disk.
	GameManager.state.cash = 0.0
	GameManager.booted = false
	GameManager.continue_game()
	GameManager.running = false
	GameManager.state.stats["best_capitalization"] = 0.0
	assert_eq(JSON.stringify(GameManager.state.to_dict()), snapshot.replace('"stats":{"auto_restocks":0.0,', '"stats":{"auto_restocks":0.0,"best_capitalization":0.0,'), "state restored exactly")
	GameManager.clock = was


func test_failed_action_emits_reason() -> void:
	GameManager.start_new_game()
	GameManager.running = false
	GameManager.state.cash = 0.0
	var reasons := []
	GameManager.action_failed.connect(func(r: String) -> void: reasons.append(r))
	assert_false(GameManager.buy_fuel_batch())
	assert_false(GameManager.purchase_upgrade("dispenser_speed"))
	assert_false(GameManager.purchase_upgrade("tank_capacity"))
	assert_eq(reasons, [Economy.R_NO_CASH, Upgrades.R_NO_CASH, Upgrades.R_LEVEL])


func test_new_game_archives_previous_save() -> void:
	GameManager.start_new_game()
	GameManager.state.cash = 9999.0
	GameManager.save_now()
	GameManager.start_new_game()
	assert_almost(GameManager.state.cash, GameManager.config.num("starting_cash"))
	var d := DirAccess.open(DIR)
	var archived := Array(d.get_files()).filter(func(n: String) -> bool: return n.contains("before-new-game"))
	assert_true(archived.size() >= 1, "previous progress archived")


func test_real_time_processing_advances_simulation() -> void:
	GameManager.start_new_game()
	GameManager.state.player["intro_done"] = true
	var before: float = GameManager.state.play_time_s
	await wait_frames(20)
	GameManager.running = false
	assert_true(GameManager.state.play_time_s > before, "simulation runs from _process")
