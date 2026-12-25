extends TestCase
## Research (r_a -> r_b, r_c needs stage 6) and prestige (fixture:
## 10 Reputation at $10,000 run revenue, +2 % prices per point).

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)
	st.stage = 5
	st.cash = 10_000.0


func test_shipped_research_valid() -> void:
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	assert_ge(shipped.research.size(), 10)


func test_invalid_research_reported() -> void:
	var e := TestFixtures.extra()
	e["research"][1]["requires"] = ["missing"]
	e["research"][0]["effect"] = {"stat": "magic", "value": 1}
	var bad := GameConfig.from_data(TestFixtures.garage(), TestFixtures.upgrades(), [], e)
	assert_eq(bad.errors.size(), 2, "%s" % [bad.errors])


func test_start_rules() -> void:
	st.stage = 4
	assert_eq(Research.check_start(st, cfg, "r_a"), Research.R_STAGE)
	st.stage = 5
	assert_eq(Research.check_start(st, cfg, "r_b"), Research.R_REQUIRES)
	assert_eq(Research.check_start(st, cfg, "r_c"), Research.R_STAGE, "needs stage 6")
	assert_eq(Research.check_start(st, cfg, "zzz"), Research.R_UNKNOWN)
	st.cash = 99.0
	assert_eq(Research.check_start(st, cfg, "r_a"), Research.R_NO_CASH)
	st.cash = 100.0
	assert_true(Research.start(st, cfg, "r_a")["ok"])
	assert_almost(st.cash, 0.0)
	st.cash = 1000.0
	st.stage = 6
	assert_eq(Research.check_start(st, cfg, "r_c"), Research.R_BUSY, "one at a time")


func test_completes_after_its_time_once() -> void:
	Research.start(st, cfg, "r_a")
	assert_eq(Research.advance(st, cfg, 59.0), "")
	assert_almost(Research.progress(st, cfg), 59.0 / 60.0, 0.001)
	assert_eq(Research.advance(st, cfg, 5.0), "r_a")
	assert_true(Research.is_done(st, "r_a"))
	assert_eq(Research.current(st), "")
	assert_eq(Research.advance(st, cfg, 100.0), "")
	assert_almost(st.stat("research_completed"), 1.0)
	assert_eq(Research.check_start(st, cfg, "r_a"), Research.R_DONE)
	assert_eq(Research.check_start(st, cfg, "r_b"), Research.R_OK)


func test_modifiers_change_the_modules() -> void:
	Stations.buy(st, cfg, "small")
	var s: Dictionary = st.stations[0]
	var interval := Stations.arrival_interval(cfg, s)
	var cost := Stations.operating_cost_per_second(cfg, s)
	st.research["done"] = ["r_a", "r_b"]
	cfg.set_modifiers(Research.modifiers(st, cfg))
	assert_almost(Stations.arrival_interval(cfg, s), interval / 1.5, 0.0001, "+50 % customers")
	assert_almost(Stations.operating_cost_per_second(cfg, s), cost * 0.5, 0.0001, "-50 % costs")
	st.research["done"] = ["r_c"]
	cfg.set_modifiers(Research.modifiers(st, cfg))
	assert_almost(OfflineProgress.max_seconds(cfg), 10.0 * 3600.0, 0.001, "8 h + 2 h")
	cfg.set_modifiers({})


func test_research_runs_offline() -> void:
	Research.start(st, cfg, "r_a")
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	OfflineProgress.apply(st, cfg, r)
	assert_true(Research.is_done(st, "r_a"))


func test_research_parse() -> void:
	var p := Research.parse({"done": ["r_a", "r_a", 5], "current": "r_b", "left_s": NAN})
	assert_eq(p["done"], ["r_a"])
	assert_eq(p["current"], "r_b")
	assert_almost(p["left_s"], 0.0)
	assert_eq(Research.parse(null), Research.empty())


func test_prestige_points_formula() -> void:
	assert_eq(Prestige.points_for(cfg, 0.0), 0)
	assert_eq(Prestige.points_for(cfg, 9_999.0), 9)
	assert_eq(Prestige.points_for(cfg, 10_000.0), 10)
	assert_eq(Prestige.points_for(cfg, 40_000.0), 20, "square root: 4x revenue, 2x points")


func test_prestige_needs_stage_6_and_revenue() -> void:
	st.stats["lifetime_revenue"] = 20_000.0
	assert_eq(Prestige.check(st, cfg), Prestige.R_STAGE)
	st.stage = 6
	st.run_start = {"lifetime_revenue": 20_000.0}
	assert_eq(Prestige.check(st, cfg), Prestige.R_TOO_LOW, "nothing earned this run")
	st.run_start = {}
	assert_eq(Prestige.check(st, cfg), Prestige.R_OK)


func test_prestige_resets_the_run_and_keeps_the_rest() -> void:
	st.stage = 6
	st.cash = 50_000.0
	st.upgrade_levels["dispenser_speed"] = 3
	Stations.buy(st, cfg, "small")
	Industry.buy_field(st, cfg, "f1")
	Logistics.buy_truck(st, cfg)
	st.research["done"] = ["r_a"]
	st.claimed_missions.append("m_first")
	st.seen_achievements.append("a_stage")
	st.stats["lifetime_revenue"] = 40_000.0
	st.daily = {"day": 3, "picks": ["d_serve"], "baseline": {}, "stage": 6, "claimed": ["d_serve"]}
	var r := Prestige.activate(st, cfg)
	assert_true(r["ok"])
	assert_eq(r["points"], 20)
	# reset
	assert_almost(st.cash, cfg.num("starting_cash"))
	assert_almost(st.fuel_l, cfg.num("starting_fuel_l"))
	assert_eq(st.stage, 1)
	assert_eq(st.upgrade_levels, {})
	assert_eq(st.stations.size(), 0)
	assert_eq(st.industry, Industry.empty())
	assert_eq(st.logistics, Logistics.empty())
	# kept
	assert_almost(st.reputation, 20.0)
	assert_eq(st.research["done"], ["r_a"])
	assert_true(st.claimed_missions.has("m_first"), "rewards are never paid twice")
	assert_true(st.seen_achievements.has("a_stage"))
	assert_almost(st.stat("lifetime_revenue"), 40_000.0, 0.001, "statistics kept")
	assert_eq(st.daily["claimed"], ["d_serve"])
	assert_almost(st.stat("prestiges"), 1.0)
	# the new run starts at zero for stage requirements and the next sale
	assert_eq(Prestige.pending_points(st, cfg), 0)
	assert_eq(Progression.check_unlock(st, cfg), Progression.R_NOT_READY)
	assert_eq(Prestige.activate(st, cfg)["reason"], Prestige.R_STAGE, "no second sale right away")


func test_reputation_raises_every_sales_price() -> void:
	st.reputation = 10.0
	cfg.set_modifiers(Research.modifiers(st, cfg))
	assert_almost(cfg.mod("revenue"), 0.2)
	assert_almost(Economy.retail_price(cfg), 1.5 * 1.2, 0.0001)
	Stations.buy(st, cfg, "small")
	assert_almost(Stations.retail_price(cfg, st.stations[0]), 1.5 * 1.2, 0.0001)
	assert_almost(Industry.price(cfg, "crude"), 50.0 * 1.2, 0.0001)
	var c := {"price": 1.0}
	assert_almost(Logistics.pay_price(cfg, c), 1.2, 0.0001)
	cfg.set_modifiers({})


func test_state_round_trip() -> void:
	st.reputation = 7.0
	st.run_start = {"lifetime_revenue": 123.0}
	Research.start(st, cfg, "r_a")
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_almost(back.reputation, 7.0)
	assert_almost(back.run_start["lifetime_revenue"], 123.0)
	assert_eq(back.research["current"], "r_a")
	assert_almost(back.research["left_s"], 60.0)
