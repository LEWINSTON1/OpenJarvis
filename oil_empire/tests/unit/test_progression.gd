extends TestCase

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)


func test_starts_at_stage_1_without_stations() -> void:
	assert_eq(st.stage, 1)
	assert_false(Progression.has_feature(st, cfg, "stations"))
	assert_eq(Progression.next_stage(st, cfg)["n"], 2)


func test_unlock_requires_conditions_then_cash() -> void:
	assert_eq(Progression.unlock_next(st, cfg)["reason"], Progression.R_NOT_READY)
	st.stats["lifetime_revenue"] = 1000.0
	st.cash = 499.0
	assert_eq(Progression.check_unlock(st, cfg), Progression.R_NO_CASH)
	st.cash = 600.0
	var r := Progression.unlock_next(st, cfg)
	assert_true(r["ok"])
	assert_eq(st.stage, 2)
	assert_almost(st.cash, 100.0)
	assert_true(Progression.has_feature(st, cfg, "stations"))
	assert_eq(Progression.check_unlock(st, cfg), Progression.R_NOT_READY, "stage 3 needs a station")
	st.stage = 6
	assert_eq(Progression.check_unlock(st, cfg), Progression.R_MAX)


func test_stage_never_exceeds_data() -> void:
	st.stage = 9
	Progression.sanitize(st, cfg)
	assert_eq(st.stage, 6)
	st.stage = -3
	Progression.sanitize(st, cfg)
	assert_eq(st.stage, 1)


func test_conditions() -> void:
	assert_false(Conditions.is_met(st, {"type": "stage", "target": 2}))
	st.stage = 2
	assert_true(Conditions.is_met(st, {"type": "stage", "target": 2}))
	assert_almost(Conditions.progress(st, {"type": "stations_owned", "target": 1}), 0.0)
	assert_almost(Conditions.progress(st, {"type": "nonsense", "target": 1}), 0.0)


func test_invalid_stage_data_is_reported() -> void:
	var e := TestFixtures.extra()
	e["stages"][1]["conditions"] = [{"type": "stat", "stat": "nope", "target": 1}]
	e["stations"]["types"][1]["requires"] = "missing"
	var bad := GameConfig.from_data(TestFixtures.garage(), TestFixtures.upgrades(), [], e)
	assert_false(bad.is_valid())
	assert_ge(bad.errors.size(), 2.0, "%s" % [bad.errors])


func test_achievements_announced_once_and_claimed_once() -> void:
	assert_eq(Missions.newly_unlocked_achievements(st, cfg).size(), 0)
	st.stage = 2
	assert_eq(Missions.newly_unlocked_achievements(st, cfg), ["a_stage"] as Array[String])
	assert_eq(Missions.newly_unlocked_achievements(st, cfg).size(), 0, "announced once")
	var cash := st.cash
	assert_true(Missions.claim(st, cfg, "a_stage")["ok"])
	assert_almost(st.cash, cash + 100.0)
	assert_false(Missions.claim(st, cfg, "a_stage")["ok"])
	assert_eq(Missions.claimable_count(st, cfg), 0)


func test_shipped_stages_valid() -> void:
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	assert_eq(shipped.max_stage(), 6)
	assert_true("stations" in shipped.get_stage(2)["unlocks"])
	assert_true("oil" in shipped.get_stage(3)["unlocks"])
	assert_true("refinery" in shipped.get_stage(4)["unlocks"])


func test_stage_requirements_count_from_the_current_run() -> void:
	st.stats["lifetime_revenue"] = 5000.0
	st.run_start = {"lifetime_revenue": 4500.0}
	assert_eq(Progression.check_unlock(st, cfg), Progression.R_NOT_READY, "only $500 this run")
	st.stats["lifetime_revenue"] = 5600.0
	st.cash = 1000.0
	assert_true(Progression.unlock_next(st, cfg)["ok"], "$1,100 this run")
	var ach := {"type": "stat", "stat": "lifetime_revenue", "target": 5000}
	assert_true(Conditions.is_met(st, ach), "achievements still use lifetime stats")
