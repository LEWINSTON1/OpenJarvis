extends TestCase

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)


func test_progress_from_state() -> void:
	var m := Missions.get_def(cfg, "m_buy")
	assert_almost(Missions.progress(st, m), 0.0)
	Economy.buy_fuel(st, cfg, 10.0)
	assert_almost(Missions.progress(st, m), 10.0)
	assert_true(Missions.is_complete(st, m))


func test_cannot_claim_unfinished() -> void:
	var r := Missions.claim(st, cfg, "m_disp")
	assert_false(r["ok"])
	assert_eq(r["reason"], Missions.R_NOT_DONE)
	assert_almost(st.cash, 100.0)


func test_claim_pays_once() -> void:
	Economy.buy_fuel(st, cfg, 10.0)
	var cash := st.cash
	var r := Missions.claim(st, cfg, "m_buy")
	assert_true(r["ok"])
	assert_almost(st.cash, cash + 20.0)
	var again := Missions.claim(st, cfg, "m_buy")
	assert_false(again["ok"])
	assert_eq(again["reason"], Missions.R_CLAIMED)
	assert_almost(st.cash, cash + 20.0, 0.0001, "no double reward")


func test_unknown_mission() -> void:
	assert_eq(Missions.claim(st, cfg, "nope")["reason"], Missions.R_UNKNOWN)


func test_current_and_claimable_count() -> void:
	assert_eq(Missions.current(st, cfg)["id"], "m_buy")
	assert_eq(Missions.claimable_count(st, cfg), 0)
	Economy.buy_fuel(st, cfg, 10.0)
	st.upgrade_levels["dispenser_speed"] = 1
	assert_eq(Missions.claimable_count(st, cfg), 2)
	Missions.claim(st, cfg, "m_buy")
	assert_eq(Missions.current(st, cfg)["id"], "m_disp")
	Missions.claim(st, cfg, "m_disp")
	assert_true(Missions.current(st, cfg).is_empty())


func test_claimed_survives_save_roundtrip() -> void:
	Economy.buy_fuel(st, cfg, 10.0)
	Missions.claim(st, cfg, "m_buy")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_true(Missions.is_claimed(restored, "m_buy"))
	assert_false(Missions.claim(restored, cfg, "m_buy")["ok"], "still not claimable after reload")


func test_invalid_mission_config_is_reported() -> void:
	var bad := GameConfig.from_data(TestFixtures.garage(), TestFixtures.upgrades(), [
		{"id": "a", "title_key": "X", "condition": {"type": "stat", "stat": "nope", "target": 1}, "reward": {"cash": 1}},
		{"id": "a", "title_key": "X", "condition": {"type": "upgrade_level", "upgrade": "dispenser_speed", "target": 1}, "reward": {"cash": -1}},
	])
	assert_false(bad.is_valid())
	assert_ge(bad.errors.size(), 3.0, "unknown stat, duplicate id, negative reward: %s" % [bad.errors])


func test_shipped_missions_are_valid_and_reachable() -> void:
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	assert_ge(shipped.missions.size(), 5.0)
	for m in shipped.missions:
		if m["condition"]["type"] == "upgrade_level":
			var def := shipped.get_upgrade(m["condition"]["upgrade"])
			assert_le(float(m["condition"]["target"]), float(def["max_level"]), "%s reachable" % m["id"])
