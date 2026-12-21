extends TestCase

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)


func test_config_fixture_is_valid() -> void:
	assert_true(cfg.is_valid(), "fixture config errors: %s" % [cfg.errors])


func test_upgrade_cost_formula() -> void:
	assert_almost(Economy.upgrade_cost(40.0, 1.18, 0), 40.0)
	assert_almost(Economy.upgrade_cost(40.0, 1.18, 1), 47.2)
	assert_almost(Economy.upgrade_cost(40.0, 1.18, 5), snappedf(40.0 * pow(1.18, 5), 0.01))
	assert_almost(Economy.upgrade_cost(10.0, 2.0, 10), 10240.0)
	assert_almost(Economy.upgrade_cost(40.0, 1.18, -3), 40.0, 0.0001, "negative level clamps to 0")


func test_profit_formula() -> void:
	assert_almost(Economy.profit(20.0, 1.5, 0.8), 14.0)
	assert_almost(Economy.profit(10.0, 1.0, 1.2), -2.0)


func test_new_game_starts_from_config() -> void:
	assert_almost(st.cash, 100.0)
	assert_almost(st.fuel_l, 60.0)
	assert_almost(Economy.tank_capacity(st, cfg), 150.0)
	assert_almost(Economy.pump_rate(st, cfg), 2.0)


func test_buy_fuel_deducts_cash_and_adds_fuel() -> void:
	var r := Economy.buy_fuel(st, cfg, 50.0)
	assert_true(r["ok"])
	assert_almost(r["liters"], 50.0)
	assert_almost(r["cost"], 40.0)
	assert_almost(st.cash, 60.0)
	assert_almost(st.fuel_l, 110.0)
	assert_almost(st.stat("fuel_purchased_l"), 50.0)


func test_buy_fuel_limited_by_tank_space() -> void:
	st.cash = 10000.0
	var r := Economy.buy_fuel(st, cfg, 500.0)
	assert_true(r["ok"])
	assert_almost(r["liters"], 90.0, 0.0001, "only 90 L of space")
	assert_almost(st.fuel_l, 150.0)
	var again := Economy.buy_fuel(st, cfg, 10.0)
	assert_false(again["ok"])
	assert_eq(again["reason"], Economy.R_TANK_FULL)


func test_buy_fuel_limited_by_cash_never_negative() -> void:
	st.cash = 10.0
	var r := Economy.buy_fuel(st, cfg, 50.0)
	assert_true(r["ok"])
	assert_almost(r["liters"], 12.0, 0.0001, "floor(10 / 0.8) = 12")
	assert_almost(st.cash, 0.4)
	st.cash = 0.5
	var none := Economy.buy_fuel(st, cfg, 50.0)
	assert_false(none["ok"])
	assert_eq(none["reason"], Economy.R_NO_CASH)
	assert_almost(st.cash, 0.5, 0.0001, "cash untouched on failure")


func test_buy_fuel_rejects_invalid_amounts() -> void:
	for bad in [0.0, -5.0, NAN, INF, 0.5]:
		var r := Economy.buy_fuel(st, cfg, bad)
		assert_false(r["ok"], "amount %s must be rejected" % bad)
	assert_almost(st.cash, 100.0)
	assert_almost(st.fuel_l, 60.0)


func test_weighted_average_fuel_cost() -> void:
	cfg = TestFixtures.config({"wholesale_price_per_l": 1.0})
	st = TestFixtures.state(cfg)
	st.fuel_avg_cost = 0.5
	st.fuel_l = 50.0
	Economy.buy_fuel(st, cfg, 50.0)
	assert_almost(st.fuel_avg_cost, 0.75)


func test_record_sale_books_revenue_and_profit() -> void:
	var sale := Economy.record_sale(st, cfg, 20.0)
	assert_almost(sale["revenue"], 30.0)
	assert_almost(sale["profit"], 14.0)
	assert_almost(st.cash, 130.0)
	assert_almost(st.stat("liters_sold"), 20.0)
	var nothing := Economy.record_sale(st, cfg, -4.0)
	assert_almost(nothing["revenue"], 0.0)
	assert_almost(st.cash, 130.0)


func test_spend_never_goes_negative() -> void:
	assert_false(Economy.spend(st, 100.01))
	assert_false(Economy.spend(st, NAN))
	assert_false(Economy.spend(st, -1.0))
	assert_true(Economy.spend(st, 100.0))
	assert_almost(st.cash, 0.0)


func test_sanitize_repairs_invalid_values() -> void:
	st.cash = NAN
	st.fuel_l = 99999.0
	st.fuel_avg_cost = -INF
	st.stats["liters_sold"] = INF
	st.upgrade_levels["dispenser_speed"] = 99
	st.upgrade_levels["tank_capacity"] = -4
	st.sim["queue"] = [{"id": 1, "demand": 5.0}, {"id": 2, "demand": 5.0}, {"id": 3, "demand": 5.0}, {"id": 4, "demand": 5.0}]
	Economy.sanitize(st, cfg)
	assert_almost(st.cash, 0.0)
	assert_almost(st.fuel_avg_cost, 0.0)
	assert_almost(st.stat("liters_sold"), 0.0)
	assert_eq(st.upgrade_levels["dispenser_speed"], 3, "clamped to max level")
	assert_eq(st.upgrade_levels["tank_capacity"], 0)
	assert_almost(st.fuel_l, 150.0, 0.0001, "clamped to capacity")
	assert_eq((st.sim["queue"] as Array).size(), 3)


func test_fill_tank_cost() -> void:
	assert_almost(Economy.fill_tank_cost(st, cfg), 72.0, 0.0001, "90 L * 0.8")
