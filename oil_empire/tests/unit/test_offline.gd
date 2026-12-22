extends TestCase
## Closed-form offline progress and clock-tamper handling.
## Fixture: demand avg 25 L, pump 2 L/s, overhead 2 s -> service 14.5 s
## (slower than the 8 s arrivals): 25/14.5 L/s.

const LPS := 25.0 / 14.5
var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)
	st.last_active_unix = 1_000_000
	st.max_seen_unix = 1_000_000


func test_elapsed_normal() -> void:
	var e := OfflineProgress.elapsed(st, cfg, 1_000_000 + 3600)
	assert_almost(e["seconds"], 3600.0)
	assert_false(e["capped"])


func test_elapsed_capped_at_max_hours() -> void:
	var e := OfflineProgress.elapsed(st, cfg, 1_000_000 + 30 * 3600)
	assert_almost(e["seconds"], 8.0 * 3600.0)
	assert_true(e["capped"])


func test_elapsed_ignores_short_gaps() -> void:
	assert_almost(OfflineProgress.elapsed(st, cfg, 1_000_000 + 30)["seconds"], 0.0)
	assert_almost(OfflineProgress.elapsed(st, cfg, 1_000_000 + 30, 5.0)["seconds"], 30.0, 0.0001, "live gap threshold")


func test_clock_turned_back_gives_nothing() -> void:
	var e := OfflineProgress.elapsed(st, cfg, 1_000_000 - 7200)
	assert_almost(e["seconds"], 0.0)
	assert_eq(e["reason"], OfflineProgress.R_CLOCK_BACK)


func test_clock_back_then_forward_earns_nothing_extra() -> void:
	# Player sets the clock back 5 h, plays, then restores it: the time
	# already credited up to max_seen must not be paid again.
	st.max_seen_unix = 1_000_000 + 5 * 3600
	var e := OfflineProgress.elapsed(st, cfg, 1_000_000 + 5 * 3600 + 120)
	assert_almost(e["seconds"], 120.0)


func test_without_fuel_nothing_is_sold() -> void:
	st.fuel_l = 0.0
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_almost(r["liters_sold"], 0.0)
	assert_almost(r["revenue"], 0.0)


func test_without_attendant_sales_limited_by_tank() -> void:
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_almost(r["liters_sold"], 60.0)
	assert_almost(r["revenue"], 90.0)
	assert_almost(r["profit"], 60.0 * 0.7, 0.001)
	OfflineProgress.apply(st, cfg, r)
	assert_almost(st.fuel_l, 0.0)
	assert_almost(st.cash, 190.0)


func test_short_absence_limited_by_throughput() -> void:
	var r := OfflineProgress.compute(st, cfg, 14.5)
	assert_almost(r["liters_sold"], 25.0, 0.001)


func test_attendant_restocks_and_pays_wages() -> void:
	st.upgrade_levels["fuel_attendant"] = 1
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_almost(r["liters_sold"], LPS * 3600.0, 0.01)
	assert_almost(r["wages"], 360.0, 0.001)
	assert_almost(r["fuel_bought_l"], ceilf(LPS * 3600.0 - 60.0))
	var expected_net: float = r["revenue"] - r["fuel_bought_l"] * 0.8 - 360.0
	assert_almost(r["net_cash"], expected_net, 0.001)
	OfflineProgress.apply(st, cfg, r)
	assert_almost(st.cash, 100.0 + expected_net, 0.001)
	assert_ge(st.fuel_l, 0.0)
	assert_le(st.fuel_l, Economy.tank_capacity(st, cfg))


func test_attendant_cannot_start_without_cash_or_fuel() -> void:
	st.upgrade_levels["fuel_attendant"] = 1
	st.fuel_l = 0.0
	st.cash = 5.0
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_almost(r["liters_sold"], 0.0)
	OfflineProgress.apply(st, cfg, r)
	assert_ge(st.cash, 0.0)


func test_unaffordable_wages_stop_and_never_go_negative() -> void:
	cfg = TestFixtures.config({"employee": {"wage_per_min": 600.0, "restock_below_ratio": 0.3}})
	st.upgrade_levels["fuel_attendant"] = 1
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_le(r["wages"], 100.0 + 60.0 * 1.5 + 0.01, "wages bounded by what could be paid")
	OfflineProgress.apply(st, cfg, r)
	assert_ge(st.cash, 0.0)


func test_invalid_seconds_are_safe() -> void:
	for t in [-5.0, 0.0, NAN, INF]:
		var r := OfflineProgress.compute(st, cfg, t)
		assert_true(is_finite(r["revenue"]), "finite for %s" % t)
		assert_le(r["seconds"], 8.0 * 3600.0)


func test_offline_matches_live_simulation() -> void:
	# The closed form must agree with step-by-step simulation (within 5 %).
	st.upgrade_levels["fuel_attendant"] = 1
	st.cash = 500.0
	var live := TestFixtures.state(cfg)
	live.upgrade_levels["fuel_attendant"] = 1
	live.cash = 500.0
	for i in 36000:  # 1 hour at 0.1 s
		Staff.step(live, cfg, 0.1)
		GarageSim.step(live, cfg, 0.1)
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	var live_rev := live.stat("lifetime_revenue")
	assert_le(absf(r["revenue"] - live_rev) / live_rev, 0.05, "offline %.0f vs live %.0f" % [r["revenue"], live_rev])
	OfflineProgress.apply(st, cfg, r)
	assert_le(absf(st.cash - live.cash) / live.cash, 0.05, "cash offline %.0f vs live %.0f" % [st.cash, live.cash])


func test_apply_clears_waiting_cars_and_records_stats() -> void:
	st.sim["queue"] = [{"id": 1, "demand": 20.0}]
	var r := OfflineProgress.compute(st, cfg, 600.0)
	OfflineProgress.apply(st, cfg, r)
	assert_eq(st.sim["queue"].size(), 0)
	assert_almost(st.stat("offline_seconds"), 600.0)
	assert_almost(st.stat("offline_revenue"), r["revenue"])


func test_stations_earn_offline_and_match_live() -> void:
	st.stage = 2
	st.cash = 5000.0
	Stations.buy(st, cfg, "small")
	var live := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	live.fuel_l = 0.0  # compare stations only
	st.fuel_l = 0.0
	for i in 36000:
		Stations.step(live, cfg, 0.1)
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_eq(r["stations"].size(), 1)
	OfflineProgress.apply(st, cfg, r)
	# Live play keeps the tank topped up, offline buys what is sold: compare
	# cash plus the value of the fuel in the tank.
	var worth_off: float = st.cash + st.stations[0]["fuel_l"] * 0.8
	var worth_live: float = live.cash + live.stations[0]["fuel_l"] * 0.8
	assert_le(absf(worth_off - worth_live) / worth_live, 0.02, "offline %.0f vs live %.0f" % [worth_off, worth_live])
	assert_almost(st.stat("liters_sold"), live.stat("liters_sold"), live.stat("liters_sold") * 0.01)
	assert_almost(st.stat("operating_costs"), live.stat("operating_costs"), 1.0)
	assert_ge(st.stations[0]["fuel_l"], 0.0)


func test_stations_without_cash_stop_safely() -> void:
	st.stage = 2
	st.cash = 1000.0
	Stations.buy(st, cfg, "small")
	st.stations[0]["fuel_l"] = 0.0
	st.fuel_l = 0.0
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	assert_almost(r["liters_sold"], 0.0)
	OfflineProgress.apply(st, cfg, r)
	assert_ge(st.cash, 0.0)


func test_industry_earns_offline_and_matches_live() -> void:
	st.stage = 4
	st.cash = 20_000.0
	st.fuel_l = 0.0
	Industry.buy_field(st, cfg, "f1")
	Industry.drill_well(st, cfg, 0)
	Industry.drill_well(st, cfg, 0)
	Industry.build_refinery(st, cfg)
	var live := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	for i in 36000:
		Industry.step(live, cfg, 0.1)
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	OfflineProgress.apply(st, cfg, r)
	assert_almost(st.cash, live.cash, live.cash * 0.001, "offline %.0f vs live %.0f" % [st.cash, live.cash])
	assert_almost(st.stat("crude_produced"), live.stat("crude_produced"), 0.5)
	assert_almost(st.stat("gasoline_produced_l"), live.stat("gasoline_produced_l"), 50.0)
	assert_almost(st.stat("operating_costs"), live.stat("operating_costs"), 1.0)
	assert_almost(st.industry["crude_bbl"], live.industry["crude_bbl"], 0.5)
	assert_ge(st.stat("industry_revenue"), 1.0)


func test_industry_offline_without_cash_produces_nothing() -> void:
	st.stage = 3
	st.cash = 1500.0
	st.fuel_l = 0.0
	Industry.buy_field(st, cfg, "f1")
	Industry.drill_well(st, cfg, 0)
	st.cash = 0.0
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	OfflineProgress.apply(st, cfg, r)
	assert_almost(st.cash, 0.0)
	assert_almost(st.industry["crude_bbl"], 0.0)
	assert_almost(st.stat("crude_produced"), 0.0)


func test_fleet_offline_matches_live() -> void:
	st.stage = 5
	st.cash = 50_000.0
	st.fuel_l = 0.0
	Industry.buy_field(st, cfg, "f1")
	Industry.drill_well(st, cfg, 0)
	Industry.drill_well(st, cfg, 0)
	Industry.build_refinery(st, cfg)
	Stations.buy(st, cfg, "small")
	Stations.set_own_supply(st, cfg, 0, true)
	Logistics.buy_truck(st, cfg)
	Logistics.ensure_board(st, cfg)
	Logistics.accept(st, cfg, Logistics.board(st)[0]["id"])
	var live := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	for i in 36000:
		Stations.step(live, cfg, 0.1)
		Industry.step(live, cfg, 0.1)
		Logistics.step(live, cfg, 0.1)
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	OfflineProgress.apply(st, cfg, r)
	assert_almost(st.cash, live.cash, live.cash * 0.02, "offline %.0f vs live %.0f" % [st.cash, live.cash])
	assert_almost(st.stat("liters_delivered"), live.stat("liters_delivered"), live.stat("liters_delivered") * 0.05 + 1.0)
	assert_almost(st.stat("liters_sold"), live.stat("liters_sold"), live.stat("liters_sold") * 0.03)
	assert_ge(st.stat("liters_delivered"), 1000.0, "trucks drove while away")
	assert_eq(st.stat("fuel_purchased_l"), 0.0, "own-supply station bought nothing")
	assert_eq(st.logistics["events"], [], "no toast flood after an absence")
