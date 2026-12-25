extends TestCase

var cfg: GameConfig


func before_each() -> void:
	cfg = TestFixtures.config()


func test_round_trip_preserves_everything() -> void:
	var st := TestFixtures.state(cfg)
	st.cash = 321.5
	Upgrades.purchase(st, cfg, "dispenser_speed")
	for i in 150:
		GarageSim.step(st, cfg, 0.1)
	var json_text := JSON.stringify(st.to_dict())
	var restored := GameState.from_dict(JSON.parse_string(json_text), cfg)
	assert_eq(JSON.stringify(restored.to_dict()), json_text, "identical after JSON round trip")


func test_restored_state_continues_identically() -> void:
	var a := TestFixtures.state(cfg)
	for i in 95:
		GarageSim.step(a, cfg, 0.1)
	var b := GameState.from_dict(JSON.parse_string(JSON.stringify(a.to_dict())), cfg)
	for i in 300:
		GarageSim.step(a, cfg, 0.1)
		GarageSim.step(b, cfg, 0.1)
	assert_almost(a.cash, b.cash, 0.0001)
	assert_almost(a.fuel_l, b.fuel_l, 0.0001)


func test_missing_fields_get_defaults() -> void:
	var st := GameState.from_dict({}, cfg)
	assert_almost(st.cash, 0.0)
	assert_eq((st.sim["queue"] as Array).size(), 0)
	for key in GameState.STAT_KEYS:
		assert_true(st.stats.has(key), "stat %s" % key)


func test_corrupt_field_types_are_repaired() -> void:
	var st := GameState.from_dict({
		"cash": "lots", "fuel_l": -10, "upgrade_levels": {"dispenser_speed": "x"},
		"sim": {"queue": ["bad", {"id": 1, "demand": -3}, {"id": 2, "demand": 10}], "serving": 7},
	}, cfg)
	assert_almost(st.cash, 0.0)
	assert_almost(st.fuel_l, 0.0)
	assert_eq(st.upgrade_levels["dispenser_speed"], 0)
	assert_eq((st.sim["queue"] as Array).size(), 1)
	assert_true((st.sim["serving"] as Dictionary).is_empty())
