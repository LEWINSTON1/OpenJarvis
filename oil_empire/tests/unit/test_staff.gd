extends TestCase
## Fuel attendant (auto-restock + wages) and the traffic upgrade.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)


func _hire() -> void:
	st.upgrade_levels["fuel_attendant"] = 1


func test_not_hired_costs_nothing_and_does_nothing() -> void:
	st.fuel_l = 0.0
	var ev := Staff.step(st, cfg, 10.0)
	assert_eq(ev.size(), 0)
	assert_almost(st.cash, 100.0)
	assert_almost(st.fuel_l, 0.0)


func test_wage_is_paid_per_second() -> void:
	_hire()
	st.fuel_l = 100.0  # above the restock threshold (45 L)
	Staff.step(st, cfg, 10.0)
	assert_almost(st.cash, 100.0 - 1.0, 0.0001, "6/min = 0.1/s")
	assert_almost(st.stat("wages_paid"), 1.0)


func test_restocks_below_threshold_up_to_capacity() -> void:
	_hire()
	st.fuel_l = 40.0
	var ev := Staff.step(st, cfg, 0.1)
	assert_eq(ev.size(), 1)
	assert_almost(st.fuel_l, 150.0, 0.001, "filled to capacity")
	assert_almost(ev[0]["cost"], 88.0, 0.001, "110 L at $0.80")
	assert_ge(st.cash, 0.0)


func test_restock_limited_by_cash_never_negative() -> void:
	_hire()
	st.fuel_l = 0.0
	st.cash = 20.0
	Staff.step(st, cfg, 0.1)
	assert_ge(st.cash, 0.0)
	assert_le(st.fuel_l, 25.0, "bought only what cash allowed")
	assert_ge(st.fuel_l, 24.0)


func test_unpaid_attendant_does_not_work() -> void:
	_hire()
	st.fuel_l = 0.0
	st.cash = 0.0
	var ev := Staff.step(st, cfg, 1.0)
	assert_eq(ev.size(), 0)
	assert_almost(st.cash, 0.0)
	assert_almost(st.fuel_l, 0.0)


func test_attendant_keeps_garage_selling() -> void:
	_hire()
	st.fuel_l = 0.0
	for i in 6000:  # 10 minutes
		Staff.step(st, cfg, 0.1)
		GarageSim.step(st, cfg, 0.1)
	assert_ge(st.stat("customers_served"), 30.0, "served throughout")
	assert_ge(st.stat("auto_restocks"), 2.0)
	assert_ge(st.cash, 0.0)


func test_traffic_upgrade_shortens_arrival_interval() -> void:
	assert_almost(Economy.arrival_interval(st, cfg), 8.0)
	st.upgrade_levels["customer_traffic"] = 2
	assert_almost(Economy.arrival_interval(st, cfg), 8.0 / 1.5)


func test_traffic_upgrade_brings_more_customers() -> void:
	var fast := TestFixtures.state(cfg)
	fast.upgrade_levels["customer_traffic"] = 4  # interval 4 s
	fast.fuel_l = 150.0
	st.fuel_l = 150.0
	cfg = TestFixtures.config({"base_pump_rate_lps": 50.0, "starting_fuel_l": 150.0})
	for i in 400:
		GarageSim.step(st, cfg, 0.1)
		GarageSim.step(fast, cfg, 0.1)
	assert_ge(fast.sim["next_customer_id"], 2 * int(st.sim["next_customer_id"]) - 1, "about twice the arrivals")


func test_shipped_balance_caps_match_bottlenecks() -> void:
	# Dispenser levels only help while service is slower than arrivals at
	# max traffic; the shipped caps must leave no useless levels.
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "shipped config: %s" % [shipped.errors])
	var s := GameState.new_game(shipped)
	s.upgrade_levels["customer_traffic"] = int(shipped.get_upgrade("customer_traffic")["max_level"])
	s.upgrade_levels["dispenser_speed"] = int(shipped.get_upgrade("dispenser_speed")["max_level"]) - 1
	var service := shipped.num("service_overhead_s") + Economy.average_demand(shipped) / Economy.pump_rate(s, shipped)
	assert_ge(service, Economy.arrival_interval(s, shipped), "last dispenser level still speeds up service")
