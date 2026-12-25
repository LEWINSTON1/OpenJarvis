extends TestCase
## Stage 2 stations. Fixture "small": 2 pumps x 2 L/s, overhead 2 s, demand
## 20 L -> service 12 s -> 1/6 customers/s (pump-bound; arrivals 1/4 s),
## 3.333 L/s, margin $0.70/L, operating cost (6 + 2*3)/60 = $0.20/s.

const LPS := 20.0 / 6.0
var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)
	st.stage = 2
	st.cash = 10_000.0


func _small() -> Dictionary:
	Stations.buy(st, cfg, "small")
	return st.stations[0]


func test_cannot_buy_before_stage_2() -> void:
	st.stage = 1
	assert_eq(Stations.buy(st, cfg, "small")["reason"], Stations.R_STAGE)
	assert_eq(st.stations.size(), 0)


func test_buy_requires_previous_station_and_cash() -> void:
	assert_eq(Stations.check_buy(st, cfg, "big"), Stations.R_REQUIRES)
	st.cash = 999.0
	assert_eq(Stations.check_buy(st, cfg, "small"), Stations.R_NO_CASH)
	st.cash = 1000.0
	var r := Stations.buy(st, cfg, "small")
	assert_true(r["ok"])
	assert_almost(st.cash, 0.0)
	assert_almost(st.stations[0]["fuel_l"], 300.0, 0.001, "30 % opening stock")
	assert_eq(Stations.check_buy(st, cfg, "small"), Stations.R_OWNED)
	assert_eq(Stations.check_buy(st, cfg, "unknown"), Stations.R_UNKNOWN)


func test_throughput_model() -> void:
	var s := _small()
	assert_eq(Stations.pumps(cfg, s), 2)
	assert_almost(Stations.liters_per_second(cfg, s), LPS, 0.0001)
	assert_almost(Stations.profit_per_minute(cfg, s), (LPS * 0.7 - 0.2) * 60.0, 0.001)


func test_pumps_help_until_arrivals_limit() -> void:
	var s := _small()
	var p2 := Stations.liters_per_second(cfg, s)
	s["levels"]["pumps"] = 1
	assert_almost(Stations.liters_per_second(cfg, s), 3.0 / 12.0 * 20.0, 0.0001, "3 pumps: still pump-bound")
	s["levels"]["pumps"] = 2
	assert_almost(Stations.liters_per_second(cfg, s), 0.25 * 20.0, 0.0001, "4 pumps: arrival-bound")
	assert_true(Stations.liters_per_second(cfg, s) > p2)


func test_pump_count_capped_by_max_pumps() -> void:
	var s := _small()
	s["levels"]["pumps"] = 2  # 4 pumps = max_pumps
	assert_true(Stations.is_maxed(cfg, s, "pumps"), "global pump limit")
	assert_eq(Stations.upgrade(st, cfg, 0, "pumps")["reason"], Stations.R_MAX)


func test_upgrade_cost_and_purchase() -> void:
	_small()
	assert_almost(Stations.upgrade_cost(cfg, st.stations[0], "traffic"), 200.0)
	var cash := st.cash
	var r := Stations.upgrade(st, cfg, 0, "traffic")
	assert_true(r["ok"])
	assert_almost(st.cash, cash - 200.0)
	assert_eq(Stations.level(st.stations[0], "traffic"), 1)
	assert_almost(Stations.upgrade_cost(cfg, st.stations[0], "traffic"), 260.0)
	assert_almost(st.stat("upgrades_bought"), 1.0)
	assert_eq(Stations.upgrade(st, cfg, 5, "traffic")["reason"], Stations.R_UNKNOWN)


func test_step_sells_pays_and_restocks() -> void:
	_small()
	var cash := st.cash
	Stations.step(st, cfg, 60.0)
	var s: Dictionary = st.stations[0]
	assert_almost(st.stat("liters_sold"), LPS * 60.0, 0.01)
	assert_almost(st.stat("operating_costs"), 12.0, 0.001)
	assert_eq(s["status"], Stations.STATUS_OK)
	# 300 L opening stock is below the 30 % (300 L) threshold? equal -> no restock yet
	assert_almost(st.cash, cash + LPS * 60.0 * 1.5 - 12.0, 0.01)


func test_restock_below_threshold() -> void:
	var s := _small()
	s["fuel_l"] = 100.0
	Stations.step(st, cfg, 0.1)
	assert_almost(s["fuel_l"], 1000.0 - LPS * 0.1, 0.01, "filled to capacity, then sold")
	assert_almost(st.stat("fuel_purchased_l"), 900.0)


func test_no_cash_closes_station() -> void:
	var s := _small()
	st.cash = 0.0
	Stations.step(st, cfg, 1.0)
	assert_eq(s["status"], Stations.STATUS_NO_CASH)
	assert_almost(st.stat("liters_sold"), 0.0)
	assert_almost(st.cash, 0.0)


func test_no_fuel_without_money_to_restock() -> void:
	var s := _small()
	s["fuel_l"] = 0.0
	st.cash = 0.5  # pays the running cost but cannot buy a liter
	Stations.step(st, cfg, 1.0)
	assert_eq(s["status"], Stations.STATUS_NO_FUEL)
	assert_ge(st.cash, 0.0)


func test_customers_counted_whole() -> void:
	_small()
	for i in 600:
		Stations.step(st, cfg, 0.1)
	assert_almost(st.stat("customers_served"), 10.0, 0.0001, "60 s at 1/6 per s")


func test_step_size_does_not_matter() -> void:
	var other := TestFixtures.state(cfg)
	other.stage = 2
	other.cash = 10_000.0
	Stations.buy(other, cfg, "small")
	_small()
	Stations.step(st, cfg, 30.0)
	for i in 300:
		Stations.step(other, cfg, 0.1)
	assert_almost(st.stat("liters_sold"), other.stat("liters_sold"), 0.01)
	# Restocking happens at different moments, so compare cash + fuel value.
	assert_almost(st.cash + st.stations[0]["fuel_l"] * 0.8, other.cash + other.stations[0]["fuel_l"] * 0.8, 0.01)


func test_shipped_stations_balance() -> void:
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	var last_profit := 0.0
	for t in shipped.station_types():
		var s := {"type": t["id"], "levels": {}}
		var p := Stations.profit_per_minute(shipped, s)
		assert_ge(p, 1.0, "%s is profitable" % t["id"])
		assert_ge(p, last_profit, "each station earns more than the previous")
		assert_le(float(t["price"]) / p, 120.0, "%s pays back within 2 h" % t["id"])
		last_profit = p


func test_state_roundtrip() -> void:
	_small()
	Stations.upgrade(st, cfg, 0, "pumps")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(restored.stage, 2)
	assert_eq(restored.stations.size(), 1)
	assert_eq(Stations.level(restored.stations[0], "pumps"), 1)
	assert_almost(restored.stations[0]["fuel_l"], st.stations[0]["fuel_l"])
