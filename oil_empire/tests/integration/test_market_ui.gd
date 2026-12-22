extends TestCase
## The new 0.7 interface on real screens: the fuel price card, the crude
## exchange, and the refuelling bubble over the car at the pump.

const DIR := "user://test_saves_market_ui"
var _orig_dir: String
var _orig_state: GameState
var _orig_booted: bool
var _orig_running: bool
var _orig_clock: Callable
var now := [2_000_000_000]
var main: Control
## The game runs in a phone-sized viewport so the layout matches a phone.
var phone: SubViewport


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
	phone = SubViewport.new()
	phone.size = Vector2i(720, 1280)
	phone.gui_disable_input = false
	host.add_child(phone)
	main = load("res://scenes/main.tscn").instantiate()
	phone.add_child(main)
	await wait_frames(2)
	main.menu.continue_button.pressed.emit()
	GameManager.running = false
	veteran(main)
	await wait_frames(1)


func after_each() -> void:
	phone.queue_free()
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


func test_price_buttons_change_the_price_everywhere() -> void:
	var card: PricingCard = main.game_screen.pricing_card
	main.game_screen.open_tab("fuel")
	assert_true(card.is_visible_in_tree(), "the price card is on Home from stage 1")
	var price := Economy.retail_price(GameManager.config)
	card.down_button.pressed.emit()
	await wait_frames(1)
	assert_almost(Market.price_ratio(GameManager.state), 0.98, 0.0001)
	assert_almost(Economy.retail_price(GameManager.config), price * 0.98, 0.0001, "the garage sells cheaper")
	assert_true(card.price_label.text.contains(NumberFormat.money(price * 0.98)), card.price_label.text)
	assert_true(card.effect_label.text.contains("+"), "more customers: " + card.effect_label.text)
	for i in 30:
		card.up_button.pressed.emit()
	await wait_frames(1)
	assert_true(card.up_button.disabled, "stops at the maximum")
	card.match_button.pressed.emit()
	await wait_frames(1)
	var cfg: GameConfig = GameManager.config
	assert_almost(Market.price_ratio(GameManager.state), snappedf(Market.rival_average(cfg, Market.period(GameManager.state, cfg)), cfg.mk("price_step")), 0.011)


func test_exchange_buy_and_sell_buttons() -> void:
	var st: GameState = GameManager.state
	st.stage = 3
	st.cash = 50_000.0
	GameManager.stage_unlocked.emit(3)
	main.show_screen(main.SCREEN_INDUSTRY)
	await wait_frames(2)
	var card: ExchangeCard = main.industry_screen.exchange_card
	assert_true(card.is_visible_in_tree(), "the exchange opens with oil")
	var ask := float(Market.quote(st, GameManager.config, 0)["ask"])
	card.rows[0]["buy"].pressed.emit()
	await wait_frames(1)
	assert_almost(float(st.industry["crude_bbl"]), 50.0, 0.0001, "bought one lot")
	assert_almost(st.cash, 50_000.0 - 50.0 * ask, 0.01)
	assert_false(card.rows[0]["sell"].disabled, "now there is crude to sell")
	card.rows[0]["sell"].pressed.emit()
	await wait_frames(1)
	assert_almost(float(st.industry["crude_bbl"]), 0.0, 0.0001, "sold it")
	assert_true(card.rows[0]["sell"].disabled, "nothing left to sell")


func test_exchange_hidden_before_oil() -> void:
	main.show_screen(main.SCREEN_INDUSTRY)
	await wait_frames(2)
	assert_false(main.industry_screen.exchange_card.visible)


func test_refuelling_bubble_follows_the_fuel() -> void:
	var hub: WorldHub = main.world
	var lot: GarageLot = hub.garage
	main.show_screen(main.SCREEN_HOME)
	# A customer at the pump, partly filled.
	for i in 200:
		GameManager.advance(0.2)
		hub._process(0.2)
		var serving: Dictionary = GameManager.state.sim["serving"]
		if lot._pump_car != null and lot._pump_car.is_stopped() and not serving.is_empty() \
				and float(serving["dispensed"]) > 1.0:
			break
	var serving: Dictionary = GameManager.state.sim["serving"]
	assert_false(serving.is_empty(), "someone is being served")
	hub._process(0.0001)
	assert_eq(hub.gauges.size(), 1, "one bubble, over the car at the pump")
	assert_eq(hub.gauges[0]["node"], lot._pump_car.node)
	assert_almost(hub.gauges[0]["progress"], float(serving["dispensed"]) / float(serving["demand"]), 0.0001,
		"the ring shows how much of the fuel is in")


func test_faster_dispenser_fills_the_bubble_faster() -> void:
	var a := _fill_rate(0)
	var b := _fill_rate(4)
	assert_true(b > a * 1.5, "upgraded dispenser: the ring closes faster (%s vs %s)" % [b, a])


## Ring progress per second while pumping, at a dispenser level.
func _fill_rate(level: int) -> float:
	var st: GameState = GameManager.state
	st.upgrade_levels["dispenser_speed"] = level
	st.sim["serving"] = {"id": 999, "demand": 30.0, "dispensed": 0.0, "overhead_left": 0.0}
	st.sim["queue"] = []
	st.fuel_l = 100.0
	GarageSim.step(st, GameManager.config, 1.0)
	return float(st.sim["serving"].get("dispensed", 30.0)) / 30.0
