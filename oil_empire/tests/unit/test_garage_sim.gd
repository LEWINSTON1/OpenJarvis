extends TestCase
## Fixture: customers every 8 s, demand alternates 20 L / 30 L,
## pump 2 L/s, 2 s pull-in overhead, queue max 3.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)


func _run(seconds: float, dt: float = 0.1) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	var t := 0.0
	while t < seconds - 0.00001:
		all.append_array(GarageSim.step(st, cfg, dt))
		t += dt
	return all


func _count(events: Array[Dictionary], type: String) -> int:
	return events.filter(func(e: Dictionary) -> bool: return e["type"] == type).size()


func test_first_customer_arrives_after_interval() -> void:
	var ev := _run(7.9)
	assert_eq(_count(ev, GarageSim.EV_ARRIVED), 0)
	ev = _run(0.2)
	assert_eq(_count(ev, GarageSim.EV_ARRIVED), 1)
	assert_eq(_count(ev, GarageSim.EV_SERVICE_STARTED), 1)


func test_service_time_matches_demand_and_pump_rate() -> void:
	# Arrives at 8 s; 2 s overhead + 20 L / 2 L/s = 10 s -> served at 20 s.
	var ev := _run(19.9)
	assert_eq(_count(ev, GarageSim.EV_SERVED), 0, "not yet served at 19.9 s")
	ev = _run(0.3)
	assert_eq(_count(ev, GarageSim.EV_SERVED), 1, "served at ~20 s")
	var served: Dictionary = ev.filter(func(e: Dictionary) -> bool: return e["type"] == GarageSim.EV_SERVED)[0]
	assert_almost(served["liters"], 20.0, 0.001)
	assert_almost(served["revenue"], 30.0, 0.001)
	assert_almost(st.cash, 130.0, 0.001)
	assert_almost(st.fuel_l, 40.0, 0.001)


func test_queue_is_bounded_and_overflow_is_lost() -> void:
	# Very slow pump: nobody finishes, queue fills, extra customers are lost.
	cfg = TestFixtures.config({"base_pump_rate_lps": 0.01, "starting_fuel_l": 150.0})
	st = TestFixtures.state(cfg)
	var ev := _run(8.0 * 10 + 0.05)
	assert_eq(_count(ev, GarageSim.EV_ARRIVED), 4, "1 at the pump + 3 queued")
	assert_eq(_count(ev, GarageSim.EV_LOST), 6)
	assert_eq((st.sim["queue"] as Array).size(), 3)
	assert_almost(st.stat("customers_lost"), 6.0)


func test_fuel_never_negative_and_partial_sale_when_tank_runs_dry() -> void:
	cfg = TestFixtures.config({"starting_fuel_l": 5.0})
	st = TestFixtures.state(cfg)
	var ev := _run(30.0)
	var served := ev.filter(func(e: Dictionary) -> bool: return e["type"] == GarageSim.EV_SERVED)
	assert_eq(served.size(), 1)
	assert_true(served[0]["partial"], "sale is partial")
	assert_almost(served[0]["liters"], 5.0, 0.001)
	assert_almost(st.fuel_l, 0.0)
	assert_almost(st.cash, 107.5, 0.001)


func test_customers_leave_when_tank_is_empty() -> void:
	cfg = TestFixtures.config({"starting_fuel_l": 0.0})
	st = TestFixtures.state(cfg)
	var ev := _run(40.05)
	assert_eq(_count(ev, GarageSim.EV_SERVED), 0)
	assert_eq(_count(ev, GarageSim.EV_LOST), 5)
	assert_almost(st.cash, 100.0)


func test_conservation_of_fuel_and_money() -> void:
	st.cash = 5000.0
	var start_cash := st.cash
	var start_fuel := st.fuel_l
	var t := 0.0
	while t < 600.0:
		GarageSim.step(st, cfg, 0.1)
		if int(t * 10) % 300 == 0:
			Economy.buy_fuel(st, cfg, 50.0)
		t += 0.1
	var bought := st.stat("fuel_purchased_l")
	var sold := st.stat("liters_sold")
	assert_true(sold > 0.0, "some fuel sold")
	var serving: Dictionary = st.sim["serving"]
	var in_hose := float(serving.get("dispensed", 0.0))
	assert_almost(start_fuel + bought - sold - in_hose, st.fuel_l, 0.001, "fuel balance")
	var expected_cash := start_cash - st.stat("fuel_purchase_spent") + st.stat("lifetime_revenue")
	assert_almost(st.cash, expected_cash, 0.01, "cash balance")
	assert_almost(st.stat("lifetime_revenue"), sold * 1.5, 0.01, "revenue = liters * price")


func test_step_size_does_not_change_outcome() -> void:
	var a := TestFixtures.state(cfg)
	var b := TestFixtures.state(cfg)
	for i in 1200:
		GarageSim.step(a, cfg, 0.1)
	for i in 240:
		GarageSim.step(b, cfg, 0.5)
	assert_almost(a.cash, b.cash, 0.01, "cash")
	assert_almost(a.fuel_l, b.fuel_l, 0.01, "fuel")
	assert_almost(a.stat("customers_served"), b.stat("customers_served"))


func test_invalid_or_huge_delta_is_safe() -> void:
	assert_eq(GarageSim.step(st, cfg, NAN).size(), 0)
	assert_eq(GarageSim.step(st, cfg, -1.0).size(), 0)
	var ev := GarageSim.step(st, cfg, 1.0e9)
	assert_true(ev.size() <= GarageSim.MAX_ITERATIONS * 3, "bounded event count")
	assert_true(is_finite(st.cash) and st.cash >= 0.0)
	assert_true(st.fuel_l >= 0.0)


func test_deterministic_demand_pattern() -> void:
	var ev := _run(60.0)
	var demands: Array = []
	for e in ev:
		if e["type"] == GarageSim.EV_SERVED:
			demands.append(e["liters"])
	assert_true(demands.size() >= 2)
	assert_almost(demands[0], 20.0, 0.001)
	assert_almost(demands[1], 30.0, 0.001)
