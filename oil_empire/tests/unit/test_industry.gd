extends TestCase
## Stages 3-4 (fixture numbers, see TestFixtures.industry()):
## field f1 $1,000, wells $500 x2^n, a level-0 well pumps 0.1 bbl/s and costs
## $6/min ($0.10/s); crude storage 100 bbl (+100/level); refinery $2,000,
## 0.2 bbl/s, 50 % gasoline + 30 % diesel, $12/min ($0.20/s), 1,000 L tanks.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)
	st.stage = 3
	st.cash = 100_000.0
	for r in Industry.RESOURCES:
		Industry.set_auto_sell(st, r, false)


func _field_with_wells(n: int) -> void:
	Industry.buy_field(st, cfg, "f1")
	for i in n:
		Industry.drill_well(st, cfg, 0)


func test_config_is_valid() -> void:
	assert_true(cfg.is_valid(), "%s" % [cfg.errors])
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	assert_eq(shipped.field_types().size(), 3)


func test_invalid_industry_data_is_reported() -> void:
	var e := TestFixtures.extra()
	e["industry"]["refinery"]["gasoline_yield"] = 0.8  # 0.8 + 0.3 > 0.9
	e["industry"]["fields"][1]["requires"] = "missing"
	e["industry"]["pumpjack"]["growth"] = 0.5
	var bad := GameConfig.from_data(TestFixtures.garage(), TestFixtures.upgrades(), [], e)
	assert_false(bad.is_valid())
	assert_ge(bad.errors.size(), 3, "%s" % [bad.errors])


func test_fields_need_stage_3_previous_field_and_cash() -> void:
	st.stage = 2
	assert_eq(Industry.buy_field(st, cfg, "f1")["reason"], Industry.R_STAGE)
	st.stage = 3
	assert_eq(Industry.check_buy_field(st, cfg, "f2"), Industry.R_REQUIRES)
	st.cash = 999.0
	assert_eq(Industry.check_buy_field(st, cfg, "f1"), Industry.R_NO_CASH)
	st.cash = 1000.0
	assert_true(Industry.buy_field(st, cfg, "f1")["ok"])
	assert_almost(st.cash, 0.0)
	assert_eq(Industry.check_buy_field(st, cfg, "f1"), Industry.R_OWNED)
	assert_eq(Industry.check_buy_field(st, cfg, "nope"), Industry.R_UNKNOWN)


func test_drilling_costs_grow_and_stop_at_max_wells() -> void:
	Industry.buy_field(st, cfg, "f1")
	var before := st.cash
	assert_true(Industry.drill_well(st, cfg, 0)["ok"])
	assert_almost(before - st.cash, 500.0)
	assert_almost(Industry.next_well_cost(cfg, st.industry["fields"][0]), 1000.0)
	assert_true(Industry.drill_well(st, cfg, 0)["ok"])
	assert_eq(Industry.drill_well(st, cfg, 0)["reason"], Industry.R_MAX)
	assert_eq(Industry.wells_count(st), 2)
	assert_almost(st.stat("wells_drilled"), 2.0)
	assert_eq(Industry.check_drill(st, cfg, 5), Industry.R_UNKNOWN)


func test_pumpjack_upgrade_raises_output() -> void:
	_field_with_wells(1)
	assert_almost(Industry.crude_rate(st, cfg), 0.1)
	var costs: Array[float] = []
	for i in 3:
		costs.append(Industry.pumpjack_cost(cfg, st.industry["fields"][0], 0))
		assert_true(Industry.upgrade_pumpjack(st, cfg, 0, 0)["ok"])
	assert_eq(costs, [250.0, 500.0, 1000.0] as Array[float])
	assert_almost(Industry.crude_rate(st, cfg), 0.25, 0.0001, "0.1 x (1 + 0.5 x 3)")
	assert_eq(Industry.upgrade_pumpjack(st, cfg, 0, 0)["reason"], Industry.R_MAX)
	assert_eq(Industry.check_pumpjack(st, cfg, 0, 3), Industry.R_UNKNOWN)


func test_wells_pump_crude_and_pay_running_costs() -> void:
	_field_with_wells(1)
	var cash := st.cash
	for i in 100:
		Industry.step(st, cfg, 0.1)
	assert_almost(st.industry["crude_bbl"], 1.0, 0.0001, "0.1 bbl/s for 10 s")
	assert_almost(cash - st.cash, 1.0, 0.0001, "$0.10/s for 10 s")
	assert_almost(st.stat("crude_produced"), 1.0, 0.0001)
	assert_eq(st.industry["status"]["wells"], Industry.STATUS_OK)


func test_crude_storage_limit_stops_production() -> void:
	_field_with_wells(1)
	Industry.step(st, cfg, 2000.0)
	assert_almost(st.industry["crude_bbl"], 100.0, 0.0001, "never above storage")
	assert_eq(st.industry["status"]["wells"], Industry.STATUS_FULL)
	assert_true(Industry.upgrade_crude_storage(st, cfg)["ok"])
	assert_almost(Industry.crude_capacity(st, cfg), 200.0)
	assert_true(Industry.upgrade_crude_storage(st, cfg)["ok"])
	assert_eq(Industry.upgrade_crude_storage(st, cfg)["reason"], Industry.R_MAX)


func test_no_cash_stops_wells_without_debt() -> void:
	_field_with_wells(1)
	st.cash = 0.05
	Industry.step(st, cfg, 1.0)
	assert_almost(st.cash, 0.05, 0.0001, "cost not paid")
	assert_almost(st.industry["crude_bbl"], 0.0, 0.0001, "nothing pumped for free")
	assert_eq(st.industry["status"]["wells"], Industry.STATUS_NO_CASH)


func test_auto_sell_crude_at_market_price() -> void:
	_field_with_wells(1)
	Industry.set_auto_sell(st, "crude", true)
	var cash := st.cash
	var revenue := 0.0
	for i in 100:
		revenue += Industry.step(st, cfg, 0.1)
	assert_almost(revenue, 50.0, 0.001, "1 bbl x $50")
	assert_almost(st.cash - cash, 49.0, 0.001, "minus $1 running cost")
	assert_almost(st.industry["crude_bbl"], 0.0, 0.0001)
	assert_almost(st.stat("industry_revenue"), 50.0, 0.001)


func test_refinery_needs_stage_4() -> void:
	assert_eq(Industry.build_refinery(st, cfg)["reason"], Industry.R_STAGE)
	st.stage = 4
	st.cash = 1999.0
	assert_eq(Industry.check_build_refinery(st, cfg), Industry.R_NO_CASH)
	st.cash = 2000.0
	assert_true(Industry.build_refinery(st, cfg)["ok"])
	assert_eq(Industry.check_build_refinery(st, cfg), Industry.R_OWNED)


func test_refinery_converts_crude_by_yield() -> void:
	st.stage = 4
	Industry.build_refinery(st, cfg)
	st.industry["crude_bbl"] = 50.0
	var cash := st.cash
	for i in 100:
		Industry.step(st, cfg, 0.1)
	assert_almost(st.industry["crude_bbl"], 48.0, 0.0001, "0.2 bbl/s for 10 s")
	assert_almost(st.industry["gasoline_l"], 2.0 * 159.0 * 0.5, 0.001)
	assert_almost(st.industry["diesel_l"], 2.0 * 159.0 * 0.3, 0.001)
	assert_almost(cash - st.cash, 2.0, 0.0001, "$0.20/s")
	assert_eq(st.industry["status"]["refinery"], Industry.STATUS_OK)


func test_refinery_limited_by_crude_and_product_storage() -> void:
	st.stage = 4
	Industry.build_refinery(st, cfg)
	st.industry["crude_bbl"] = 0.5
	Industry.step(st, cfg, 10.0)
	assert_almost(st.industry["crude_bbl"], 0.0, 0.0001)
	assert_almost(st.industry["gasoline_l"], 0.5 * 159.0 * 0.5, 0.001, "only the crude there was")
	assert_eq(st.industry["status"]["refinery"], Industry.STATUS_NO_CRUDE)
	st.industry["crude_bbl"] = 50.0
	st.industry["gasoline_l"] = 990.0
	Industry.step(st, cfg, 10.0)
	assert_almost(st.industry["gasoline_l"], 1000.0, 0.001, "tank full, not above")
	assert_almost(st.industry["crude_bbl"], 50.0 - 10.0 / (159.0 * 0.5), 0.0001)
	assert_eq(st.industry["status"]["refinery"], Industry.STATUS_FULL)


func test_crude_reserve_kept_for_refinery() -> void:
	st.stage = 4
	Industry.build_refinery(st, cfg)
	Industry.set_auto_sell(st, "crude", true)
	st.industry["crude_bbl"] = 30.0
	Industry.step(st, cfg, 0.001)
	assert_almost(st.industry["crude_bbl"], 2.0, 0.01, "0.2 bbl/s x 10 s reserve")
	assert_almost(Industry.sell_all(st, cfg, "crude"), 0.0, 0.01, "manual sell keeps the reserve too")


func test_efficiency_capped_by_max_total_yield() -> void:
	st.stage = 4
	Industry.build_refinery(st, cfg)
	assert_true(Industry.upgrade_refinery(st, cfg, "efficiency")["ok"])
	var y := Industry.yields(st, cfg)
	assert_almost(y[0] + y[1], 0.85)
	assert_almost(y[0] / y[1], 0.5 / 0.3, 0.0001, "ratio kept")
	assert_true(Industry.upgrade_refinery(st, cfg, "efficiency")["ok"])
	assert_true(Industry.refinery_upgrade_maxed(st, cfg, "efficiency"), "0.9 reached before max level")
	assert_eq(Industry.upgrade_refinery(st, cfg, "efficiency")["reason"], Industry.R_MAX)
	var y2 := Industry.yields(st, cfg)
	assert_almost(y2[0] + y2[1], 0.9)


func test_refinery_upgrades_capacity_and_storage() -> void:
	st.stage = 4
	assert_eq(Industry.upgrade_refinery(st, cfg, "capacity")["reason"], Industry.R_UNKNOWN, "not built")
	Industry.build_refinery(st, cfg)
	var cash := st.cash
	assert_true(Industry.upgrade_refinery(st, cfg, "capacity")["ok"])
	assert_almost(cash - st.cash, 1000.0, 0.001, "2000 x 0.5")
	assert_almost(Industry.refinery_capacity(st, cfg), 0.3)
	assert_true(Industry.upgrade_refinery(st, cfg, "storage")["ok"])
	assert_almost(Industry.gasoline_capacity(st, cfg), 2000.0)


func test_manual_sell_and_nothing_to_sell() -> void:
	st.industry["gasoline_l"] = 100.0
	var cash := st.cash
	assert_almost(Industry.sell_all(st, cfg, "gasoline"), 75.0, 0.001)
	assert_almost(st.cash - cash, 75.0, 0.001)
	assert_almost(Industry.sell_all(st, cfg, "gasoline"), 0.0)
	assert_almost(Industry.sell(st, cfg, "diesel", -5.0), 0.0, 0.0, "negative amounts ignored")
	assert_almost(Industry.sell(st, cfg, "gold", 5.0), 0.0)


func test_profit_per_minute_matches_simulation() -> void:
	st.stage = 4
	_field_with_wells(2)
	Industry.build_refinery(st, cfg)
	for r in Industry.RESOURCES:
		Industry.set_auto_sell(st, r, true)
	var expected := Industry.profit_per_minute(st, cfg)
	# 0.2 bbl/s refined: 0.2 x 159 x (0.5 x 0.75 + 0.3 x 0.8) - $0.20 - $0.20
	assert_almost(expected, (0.2 * 159.0 * 0.615 - 0.4) * 60.0, 0.01)
	Industry.step(st, cfg, 60.0)  # fill the reserve first
	var cash := st.cash
	for i in 600:
		Industry.step(st, cfg, 0.1)
	assert_almost(st.cash - cash, expected, 0.5)


func test_step_size_independent() -> void:
	st.stage = 4
	_field_with_wells(2)
	Industry.build_refinery(st, cfg)
	for r in Industry.RESOURCES:
		Industry.set_auto_sell(st, r, true)
	var coarse := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	for i in 3000:
		Industry.step(st, cfg, 0.1)
	for i in 5:
		Industry.step(coarse, cfg, 60.0)
	assert_almost(coarse.cash, st.cash, st.cash * 0.001)


func test_cash_never_negative_with_random_steps() -> void:
	st.stage = 4
	_field_with_wells(2)
	Industry.build_refinery(st, cfg)
	st.cash = 3.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 2000:
		Industry.step(st, cfg, rng.randf_range(0.0, 3.0))
		assert_ge(st.cash, 0.0)
		for r in Industry.RESOURCES:
			assert_ge(Industry.stock(st, r), 0.0)
	assert_le(st.industry["crude_bbl"], Industry.crude_capacity(st, cfg) + 0.0001)


func test_invalid_dt_ignored() -> void:
	_field_with_wells(1)
	var before := st.to_dict()
	for dt in [0.0, -5.0, INF, NAN]:
		Industry.step(st, cfg, dt)
	assert_eq(st.to_dict(), before)


func test_parse_tolerates_garbage() -> void:
	var p := Industry.parse({"fields": [{"type": "f1", "wells": [2, "x", -4]}, "junk"],
		"crude_bbl": -3, "gasoline_l": NAN, "refinery": {"built": true, "levels": {"capacity": -2}},
		"auto_sell": {"crude": "yes"}})
	assert_eq(p["fields"], [{"type": "f1", "wells": [2, 0, 0]}])
	assert_almost(p["crude_bbl"], 0.0)
	assert_almost(p["gasoline_l"], 0.0)
	assert_eq(p["refinery"]["levels"]["capacity"], 0)
	assert_true(p["auto_sell"]["crude"], "invalid value -> default")
	assert_eq(Industry.parse("x"), Industry.empty())


func test_state_round_trip() -> void:
	st.stage = 4
	_field_with_wells(2)
	Industry.upgrade_pumpjack(st, cfg, 0, 1)
	Industry.build_refinery(st, cfg)
	Industry.set_auto_sell(st, "diesel", true)
	Industry.step(st, cfg, 30.0)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(back.industry["fields"], st.industry["fields"])
	assert_almost(back.industry["crude_bbl"], st.industry["crude_bbl"])
	assert_true(Industry.refinery_built(back))
	assert_true(back.industry["auto_sell"]["diesel"])
	assert_false(back.industry["auto_sell"]["crude"])
