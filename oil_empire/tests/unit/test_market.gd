extends TestCase
## Fuel pricing, rivals, commodity prices and the crude exchange (Market),
## on the shipped market data.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)
	_refresh()


func _refresh() -> void:
	cfg.set_modifiers(Market.modifiers(st, cfg))


func _go_to_period(k: int) -> void:
	st.market["t"] = k * cfg.mk("period_s") + 1.0
	_refresh()


func test_shipped_data() -> void:
	assert_true(cfg.is_valid(), "%s" % [cfg.errors])
	assert_eq(Market.rivals(cfg).size(), 3)
	assert_eq(Market.traders(cfg).size(), 3)
	assert_almost(Market.rival_average(cfg, 0), 1.0, 0.0001, "rivals average the standard price")


func test_game_starts_on_the_standard_market() -> void:
	assert_almost(Market.demand(st, cfg), 1.0, 0.0001)
	for res in Market.RESOURCES:
		assert_almost(Market.commodity_mult(cfg, res, 0), 1.0, 0.0001, res)
	assert_almost(Economy.retail_price(cfg), cfg.num("retail_price_per_l"), 0.0001)
	assert_almost(Economy.arrival_interval(st, cfg), cfg.num("customer_interval_s"), 0.0001)


func test_noise_is_deterministic_and_bounded() -> void:
	for k in range(1, 300):
		var n := Market.noise(7, k)
		assert_true(n >= -1.0 and n <= 1.0)
		assert_eq(n, Market.noise(7, k))
	assert_true(Market.noise(7, 5) != Market.noise(8, 5), "seeds differ")


func test_cheaper_brings_more_customers_dearer_fewer() -> void:
	Market.set_price_ratio(st, cfg, 0.9)
	assert_gt(Market.demand(st, cfg), 1.2, "10% cheaper: about 30% more cars")
	_refresh()
	assert_lt_interval(cfg.num("customer_interval_s"))
	assert_almost(Economy.retail_price(cfg), cfg.num("retail_price_per_l") * 0.9, 0.0001)
	Market.set_price_ratio(st, cfg, 1.2)
	assert_lt(Market.demand(st, cfg), 0.7, "20% dearer: far fewer cars")
	Market.set_price_ratio(st, cfg, 0.7)
	assert_le(Market.demand(st, cfg), cfg.mk("demand_max"), "clamped")


func assert_lt_interval(standard: float) -> void:
	assert_true(Economy.arrival_interval(st, cfg) < standard, "cars come more often")


func assert_lt(a: float, b: float, msg: String = "") -> void:
	assert_true(a < b, "%s: %s < %s" % [msg, a, b])


func test_price_ratio_is_clamped_and_snapped() -> void:
	assert_almost(Market.set_price_ratio(st, cfg, 0.1), cfg.mk("price_ratio_min"), 0.0001)
	assert_almost(Market.set_price_ratio(st, cfg, 9.0), cfg.mk("price_ratio_max"), 0.0001)
	assert_almost(Market.set_price_ratio(st, cfg, 1.013), 1.02, 0.0001, "snapped to 2% steps")
	assert_almost(Market.set_price_ratio(st, cfg, NAN), 1.0, 0.0001, "invalid input -> standard")


func test_price_applies_to_stations() -> void:
	var station := {"type": "roadside", "levels": {}, "fuel_l": 500.0, "cust_acc": 0.0, "status": "ok", "own_supply": false}
	var p := Stations.retail_price(cfg, station)
	var interval := Stations.arrival_interval(cfg, station)
	Market.set_price_ratio(st, cfg, 0.9)
	_refresh()
	assert_almost(Stations.retail_price(cfg, station), p * 0.9, 0.0001)
	assert_true(Stations.arrival_interval(cfg, station) < interval, "more cars at the station")


func test_rivals_reprice_each_period() -> void:
	var changed := false
	var t := 0.0
	while t < cfg.mk("period_s") - 1.0:
		assert_false(Market.advance(st, cfg, 1.0) and Market.period(st, cfg) > 0, "no change within the period")
		t += 1.0
	for i in 5:
		if Market.advance(st, cfg, 1.0):
			changed = true
	assert_true(changed, "crossing the period boundary reports a change")
	assert_eq(Market.period(st, cfg), 1)
	var p0 := Market.rival_index(cfg, 0, 0)
	assert_true(absf(Market.rival_index(cfg, 0, 1) - p0) > 0.0001, "new price")
	for k in range(0, 200):
		for i in 3:
			var idx := Market.rival_index(cfg, i, k)
			assert_true(idx > 0.75 and idx < 1.25, "rival prices stay plausible: %s" % idx)


func test_history_ends_with_the_current_price() -> void:
	st.market["t"] = 50 * cfg.mk("commodity_period_s") + 3.0
	var h := Market.history(st, cfg, "crude")
	assert_eq(h.size(), int(cfg.mk("history_points")))
	assert_almost(h[h.size() - 1], Market.crude_market(st, cfg), 0.001)
	_refresh()
	assert_almost(Industry.price(cfg, "crude"), Market.crude_market(st, cfg), 0.001, "bulk sales use the moving price")


func test_average_modifiers() -> void:
	_go_to_period(4)
	st.market["t"] = 4 * cfg.mk("period_s")
	var one := Market.average_modifiers(st, cfg, cfg.mk("period_s"))
	var d4 := Market.demand_for(cfg, 1.0, Market.rival_average(cfg, 4))
	assert_almost(float(one["demand"]), d4 - 1.0, 0.0001, "a whole period = that period")
	var two := Market.average_modifiers(st, cfg, cfg.mk("period_s") * 2.0)
	var d5 := Market.demand_for(cfg, 1.0, Market.rival_average(cfg, 5))
	assert_almost(float(two["demand"]), (d4 + d5) / 2.0 - 1.0, 0.0001, "two periods = their mean")


func test_offline_uses_the_average_market_and_moves_the_clock() -> void:
	var before := cfg.mods.duplicate()
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_eq(cfg.mods, before, "compute leaves the live modifiers alone")
	var t0 := Market.clock(st)
	OfflineProgress.apply(st, cfg, r)
	assert_almost(Market.clock(st), t0 + 3600.0, 0.001, "the market moved on")


func _oil_stage() -> void:
	st.stage = 3
	st.cash = 100_000.0


func test_trading_needs_the_oil_stage() -> void:
	assert_eq(Market.check_trade(st, cfg, 0, Market.SIDE_BUY), Market.R_STAGE)
	_oil_stage()
	assert_eq(Market.check_trade(st, cfg, 0, Market.SIDE_BUY), Market.R_OK)
	assert_eq(Market.check_trade(st, cfg, 0, Market.SIDE_SELL), Market.R_NO_STOCK)
	assert_eq(Market.check_trade(st, cfg, 9, Market.SIDE_BUY), Market.R_UNKNOWN)


func test_buy_crude_from_a_company() -> void:
	_oil_stage()
	var q := Market.quote(st, cfg, 0)
	var r := Market.trade(st, cfg, 0, Market.SIDE_BUY, 50.0)
	assert_true(r["ok"])
	assert_eq(r["bbl"], 50.0)
	assert_almost(st.cash, 100_000.0 - 50.0 * float(q["ask"]), 0.01)
	assert_almost(float(st.industry["crude_bbl"]), 50.0, 0.0001)
	assert_almost(float(Market.quote(st, cfg, 0)["buy_left"]), float(q["buy_left"]) - 50.0, 0.0001)


func test_buying_respects_limit_storage_and_cash() -> void:
	_oil_stage()
	var limit := float(Market.quote(st, cfg, 0)["buy_left"])
	var r := Market.trade(st, cfg, 0, Market.SIDE_BUY, 100000.0)
	assert_eq(r["bbl"], limit, "no more than the company sells this period")
	assert_eq(Market.check_trade(st, cfg, 0, Market.SIDE_BUY), Market.R_SOLD_OUT)
	# A new period brings a fresh offer.
	st.market["t"] = Market.clock(st) + cfg.mk("commodity_period_s")
	assert_eq(Market.check_trade(st, cfg, 0, Market.SIDE_BUY), Market.R_OK)
	# Storage
	st.industry["crude_bbl"] = Industry.crude_capacity(st, cfg) - 10.0
	r = Market.trade(st, cfg, 1, Market.SIDE_BUY, 50.0)
	assert_eq(r["bbl"], 10.0, "only what fits")
	assert_eq(Market.check_trade(st, cfg, 1, Market.SIDE_BUY), Market.R_NO_SPACE)
	# Cash
	st.industry["crude_bbl"] = 0.0
	st.cash = 120.0
	r = Market.trade(st, cfg, 2, Market.SIDE_BUY, 50.0)
	assert_true(r["ok"])
	assert_ge(st.cash, 0.0, "never negative")
	assert_le(r["bbl"], 3.0, "only what the cash pays for")


func test_sell_crude_to_a_company() -> void:
	_oil_stage()
	st.industry["crude_bbl"] = 80.0
	var q := Market.quote(st, cfg, 1)
	var r := Market.trade(st, cfg, 1, Market.SIDE_SELL, 50.0)
	assert_true(r["ok"])
	assert_almost(st.cash, 100_000.0 + 50.0 * float(q["bid"]), 0.01)
	assert_almost(float(st.industry["crude_bbl"]), 30.0, 0.0001)
	r = Market.trade(st, cfg, 1, Market.SIDE_SELL, 50.0)
	assert_eq(r["bbl"], 30.0, "only what is in stock")


func test_reselling_bought_crude_is_not_revenue() -> void:
	_oil_stage()
	Market.trade(st, cfg, 0, Market.SIDE_BUY, 50.0)
	var spent := float(st.stat("crude_purchase_spent"))
	Market.trade(st, cfg, 1, Market.SIDE_SELL, 50.0)
	var got := st.cash - (100_000.0 - spent)
	assert_almost(st.stat("lifetime_revenue"), maxf(0.0, got - spent), 0.01,
		"only the gain counts toward revenue goals and Reputation")


func test_market_survives_save_and_load() -> void:
	_oil_stage()
	Market.set_price_ratio(st, cfg, 0.86)
	st.market["t"] = 1234.5
	Market.trade(st, cfg, 0, Market.SIDE_BUY, 20.0)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_almost(Market.price_ratio(back), 0.86, 0.0001)
	assert_almost(Market.clock(back), 1234.5, 0.0001)
	assert_almost(float(Market.quote(back, cfg, 0)["buy_left"]), float(Market.quote(st, cfg, 0)["buy_left"]), 0.0001)
	var old := GameState.from_dict({"cash": 5.0}, cfg)
	assert_almost(Market.price_ratio(old), 1.0, 0.0001, "saves from before 0.7 get the standard price")
	var bad := GameState.from_dict({"market": {"t": "x", "price_ratio": -3, "deals": 5}}, cfg)
	assert_almost(Market.price_ratio(bad), 1.0, 0.0001)
	assert_almost(Market.clock(bad), 0.0, 0.0001)
