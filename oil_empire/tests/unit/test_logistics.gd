extends TestCase
## Stage 5 logistics (fixture numbers, see TestFixtures.logistics()):
## trucks $1,000 x2^n, 1,000 L, 10 s loading + 50 s each way to a station,
## $6/min; region "far" is twice as far and pays +50 %.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)
	st.stage = 5
	st.cash = 100_000.0
	for r in Industry.RESOURCES:
		Industry.set_auto_sell(st, r, false)


func _run(seconds: float, dt: float = 0.1) -> float:
	var revenue := 0.0
	var left := seconds
	while left > 1e-6:
		var d := minf(dt, left)
		revenue += Logistics.step(st, cfg, d)
		left -= d
	return revenue


func _own_station(fuel: float) -> Dictionary:
	Stations.buy(st, cfg, "small")
	Stations.set_own_supply(st, cfg, 0, true)
	st.stations[0]["fuel_l"] = fuel
	return st.stations[0]


func _contract(product: String, region: String, volume: float, time_left: float) -> Dictionary:
	var c := {"id": "x", "product": product, "region": region, "volume": volume, "duration": time_left,
		"price": 1.2 * 1.5 if region == "far" else 1.0, "delivered": 0.0, "loaded": 0.0, "time_left": time_left}
	Logistics.active(st).append(c)
	return c


func test_config_valid() -> void:
	assert_true(cfg.is_valid(), "%s" % [cfg.errors])
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	assert_eq(shipped.regions().size(), 3)


func test_invalid_logistics_data_reported() -> void:
	var e := TestFixtures.extra()
	e["logistics"]["truck"]["capacity_l"] = 0
	e["logistics"]["contracts"]["volume_l"] = [500, 100]
	e["logistics"]["contracts"]["regions"] = []
	var bad := GameConfig.from_data(TestFixtures.garage(), TestFixtures.upgrades(), [], e)
	assert_false(bad.is_valid())
	assert_ge(bad.errors.size(), 3, "%s" % [bad.errors])


func test_trucks_need_stage_5_cash_and_depot_space() -> void:
	st.stage = 4
	assert_eq(Logistics.buy_truck(st, cfg)["reason"], Logistics.R_STAGE)
	st.stage = 5
	var cash := st.cash
	assert_true(Logistics.buy_truck(st, cfg)["ok"])
	assert_true(Logistics.buy_truck(st, cfg)["ok"])
	assert_almost(cash - st.cash, 3000.0, 0.001, "$1,000 + $2,000")
	assert_eq(Logistics.buy_truck(st, cfg)["reason"], Logistics.R_FLEET_FULL)
	assert_true(Logistics.upgrade_depot(st, cfg)["ok"])
	assert_eq(Logistics.max_trucks(st, cfg), 3)
	st.cash = 10.0
	assert_eq(Logistics.check_buy_truck(st, cfg), Logistics.R_NO_CASH)


func test_fleet_upgrades() -> void:
	assert_true(Logistics.upgrade(st, cfg, "capacity")["ok"])
	assert_almost(Logistics.truck_capacity(st, cfg), 1500.0)
	assert_true(Logistics.upgrade(st, cfg, "speed")["ok"])
	assert_almost(Logistics.trip_time(st, cfg, 1.0), 40.0)
	assert_true(Logistics.upgrade(st, cfg, "speed")["ok"])
	assert_eq(Logistics.upgrade(st, cfg, "speed")["reason"], Logistics.R_MAX)
	assert_eq(Logistics.upgrade(st, cfg, "nope")["reason"], Logistics.R_UNKNOWN)


func test_truck_supplies_own_station_after_the_trip() -> void:
	var s := _own_station(100.0)
	st.industry["gasoline_l"] = 2000.0
	Logistics.buy_truck(st, cfg)
	_run(59.9)
	assert_almost(s["fuel_l"], 100.0, 0.001, "still on the road")
	assert_almost(st.industry["gasoline_l"], 1100.0, 0.001, "900 L loaded")
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.OUT)
	_run(0.2)
	assert_almost(s["fuel_l"], 1000.0, 0.001, "tank filled")
	assert_almost(st.stat("liters_delivered"), 900.0, 0.001)
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.BACK)
	_run(50.0)
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.IDLE)
	assert_eq(st.logistics["queue"].size(), 0, "station is full: no job")


func test_no_dispatch_without_enough_fuel() -> void:
	_own_station(100.0)
	st.industry["gasoline_l"] = 50.0
	Logistics.buy_truck(st, cfg)
	_run(5.0)
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.IDLE, "less than a minimum load")
	assert_eq(st.logistics["queue"].size(), 1, "job waits in the queue")
	st.industry["gasoline_l"] = 150.0
	_run(1.0)
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.OUT)
	assert_almost(Logistics.trucks(st)[0]["cargo"], 150.0, 0.001)


func test_own_supply_station_does_not_buy_wholesale() -> void:
	var s := _own_station(0.0)
	var cash := st.cash
	Stations.step(st, cfg, 1.0)
	assert_almost(s["fuel_l"], 0.0, 0.001, "no market purchase")
	assert_almost(st.stat("fuel_purchased_l"), 0.0)
	assert_almost(cash - st.cash, 0.2, 0.0001, "only the running cost")
	assert_almost(Stations.margin_per_liter(cfg, s), 1.5, 0.0001, "no wholesale price")
	st.stage = 4
	assert_eq(Stations.set_own_supply(st, cfg, 0, true), Stations.R_STAGE)
	assert_eq(Stations.set_own_supply(st, cfg, 5, false), Stations.R_UNKNOWN)


func test_contract_board_is_deterministic_and_refills() -> void:
	Logistics.ensure_board(st, cfg)
	assert_eq(Logistics.board(st).size(), 2)
	assert_eq(Logistics.generate_offer(cfg, 7), Logistics.generate_offer(cfg, 7))
	for o in Logistics.board(st):
		assert_true(o["volume"] >= 1000.0 and o["volume"] <= 3000.0)
		assert_almost(fmod(o["volume"], 500.0), 0.0)
		assert_true(o["product"] in Logistics.PRODUCTS)
	var first: String = Logistics.board(st)[0]["id"]
	assert_true(Logistics.accept(st, cfg, first)["ok"])
	assert_eq(Logistics.active(st).size(), 1)
	assert_eq(Logistics.board(st).size(), 2, "refilled")
	assert_eq(Logistics.accept(st, cfg, Logistics.board(st)[0]["id"])["reason"], Logistics.R_CONTRACTS_FULL)
	assert_eq(Logistics.accept(st, cfg, "missing")["reason"], Logistics.R_UNKNOWN)
	var skipped: String = Logistics.board(st)[0]["id"]
	assert_true(Logistics.decline(st, cfg, skipped))
	assert_eq(Logistics.board(st).size(), 2)
	for o in Logistics.board(st):
		assert_true(o["id"] != skipped)


func test_contract_delivered_in_trips_with_bonus() -> void:
	_contract("diesel", "far", 1500.0, 1000.0)
	st.industry["diesel_l"] = 5000.0
	Logistics.buy_truck(st, cfg)
	var cash := st.cash
	var revenue := _run(110.1)
	assert_almost(revenue, 1000.0 * 1.8, 0.01, "first 1,000 L at $1.80")
	revenue += _run(300.0)
	assert_almost(revenue, 1500.0 * 1.8 + 1500.0 * 1.8 * 0.1, 0.01, "rest + 10 % bonus")
	assert_eq(Logistics.active(st).size(), 0)
	assert_almost(st.stat("contracts_completed"), 1.0)
	assert_almost(st.industry["diesel_l"], 3500.0, 0.001)
	assert_almost(st.cash - cash, revenue - 410.1 * 0.1, 0.01, "minus running costs")
	var ev := Logistics.drain_events(st)
	assert_eq(ev.size(), 1)
	assert_eq(ev[0]["type"], "contract_done")
	assert_eq(Logistics.drain_events(st).size(), 0, "events are taken once")


func test_expired_contract_cargo_comes_back() -> void:
	_contract("diesel", "far", 1500.0, 50.0)
	st.industry["diesel_l"] = 900.0  # tank holds 1,000 L
	Logistics.buy_truck(st, cfg)
	var revenue := _run(300.0)
	assert_almost(revenue, 0.0, 0.001, "nothing paid after the deadline")
	assert_almost(st.stat("contracts_expired"), 1.0)
	assert_almost(st.industry["diesel_l"], 900.0, 0.001, "cargo returned to the tank")
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.IDLE)


func test_returned_cargo_sold_when_tank_is_full() -> void:
	_contract("diesel", "far", 1500.0, 50.0)
	st.industry["diesel_l"] = 900.0
	Logistics.buy_truck(st, cfg)
	_run(100.0)
	st.industry["diesel_l"] = 600.0  # the refinery filled the tank meanwhile
	var revenue := _run(200.0)
	assert_almost(st.industry["diesel_l"], 1000.0, 0.001, "tank full")
	assert_almost(revenue, 500.0 * 0.8, 0.001, "the other 500 L sold at the market price")


func test_no_cash_stops_trucks_but_deadlines_run() -> void:
	_contract("gasoline", "near", 1000.0, 30.0)
	st.industry["gasoline_l"] = 5000.0
	Logistics.buy_truck(st, cfg)
	st.cash = 0.0
	_run(40.0)
	assert_eq(Logistics.trucks(st)[0]["phase"], Logistics.IDLE)
	assert_eq(st.logistics["status"], Logistics.STATUS_NO_CASH)
	assert_almost(st.cash, 0.0)
	assert_eq(Logistics.active(st).size(), 0, "expired anyway")


func test_auto_sell_keeps_a_load_per_truck() -> void:
	st.stage = 5
	st.industry["refinery"]["built"] = true
	Industry.set_auto_sell(st, "gasoline", true)
	st.industry["gasoline_l"] = 1500.0
	Industry.step(st, cfg, 0.01)
	assert_almost(st.industry["gasoline_l"], 0.0, 0.001, "no trucks: everything sold")
	Logistics.buy_truck(st, cfg)
	st.industry["gasoline_l"] = 1500.0
	Industry.step(st, cfg, 0.01)
	assert_almost(st.industry["gasoline_l"], 1000.0, 0.001, "one truckload kept")


func test_fuel_is_conserved() -> void:
	var s := _own_station(0.0)
	_contract("gasoline", "far", 3000.0, 100_000.0)
	Logistics.buy_truck(st, cfg)
	Logistics.buy_truck(st, cfg)
	st.industry["gasoline_l"] = 4000.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var sold_at_station := 0.0
	for i in 3000:
		var dt := rng.randf_range(0.01, 4.0)
		var before: float = s["fuel_l"]
		Stations.step(st, cfg, dt)
		sold_at_station += before - float(s["fuel_l"])
		Logistics.step(st, cfg, dt)
		var on_road := 0.0
		for t in Logistics.trucks(st):
			on_road += float(t["cargo"])
		var c := Logistics.get_active(st, "x")
		var to_client := 3000.0 if c.is_empty() else float(c["delivered"])
		assert_almost(st.industry["gasoline_l"] + on_road + float(s["fuel_l"]) + sold_at_station + to_client, 4000.0, 0.01)
		assert_ge(st.cash, 0.0)


func test_step_size_independent() -> void:
	_own_station(0.0)
	Logistics.buy_truck(st, cfg)
	st.industry["gasoline_l"] = 50_000.0
	var coarse := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	for i in 36000:
		Stations.step(st, cfg, 0.1)
		Logistics.step(st, cfg, 0.1)
	for i in 360:
		Stations.step(coarse, cfg, 10.0)
		Logistics.step(coarse, cfg, 10.0)
	assert_almost(coarse.stat("liters_sold"), st.stat("liters_sold"), st.stat("liters_sold") * 0.03)
	assert_almost(coarse.cash, st.cash, st.cash * 0.01)


func test_parse_and_round_trip() -> void:
	var s := _own_station(100.0)
	_contract("diesel", "far", 1500.0, 900.0)
	st.industry["diesel_l"] = 5000.0
	st.industry["gasoline_l"] = 5000.0
	Logistics.buy_truck(st, cfg)
	Logistics.buy_truck(st, cfg)
	Logistics.ensure_board(st, cfg)
	_run(30.0)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(Logistics.trucks(back).size(), 2)
	assert_eq(Logistics.trucks(back)[1]["job"].get("region"), "far", "contract region kept on the job")
	assert_eq(back.logistics["contracts"]["board"], st.logistics["contracts"]["board"])
	assert_almost(Logistics.active(back)[0]["loaded"], 1000.0, 0.001)
	assert_true(back.stations[0]["own_supply"])
	assert_almost(s["fuel_l"], back.stations[0]["fuel_l"], 0.001)
	var junk := Logistics.parse({"trucks": [{"phase": "out", "product": "gasoline", "cargo": 5, "job": {"kind": "station", "index": 9}},
		"x"], "queue": [{"kind": "station", "index": -1}], "contracts": {"active": [{"id": "a"}]}}, 1)
	assert_eq(junk["trucks"].size(), 1)
	assert_eq(junk["trucks"][0]["phase"], Logistics.BACK, "unknown target: drives home with the cargo")
	assert_eq(junk["queue"], [])
	assert_eq(junk["contracts"]["active"], [])
	assert_eq(Logistics.parse(7, 0), Logistics.empty())
