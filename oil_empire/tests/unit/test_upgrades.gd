extends TestCase

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)


func test_purchase_deducts_cost_and_levels_up() -> void:
	var r := Upgrades.purchase(st, cfg, "dispenser_speed")
	assert_true(r["ok"])
	assert_eq(r["level"], 1)
	assert_almost(r["cost"], 40.0)
	assert_almost(st.cash, 60.0)
	assert_eq(Upgrades.level(st, "dispenser_speed"), 1)
	assert_almost(Upgrades.next_cost(st, cfg, "dispenser_speed"), 47.2)
	assert_almost(st.stat("upgrades_bought"), 1.0)


func test_effect_changes_pump_rate() -> void:
	assert_almost(Economy.pump_rate(st, cfg), 2.0)
	Upgrades.purchase(st, cfg, "dispenser_speed")
	assert_almost(Economy.pump_rate(st, cfg), 2.5)
	st.cash = 1000.0
	Upgrades.purchase(st, cfg, "dispenser_speed")
	assert_almost(Economy.pump_rate(st, cfg), 3.0)


func test_not_enough_cash() -> void:
	st.cash = 39.99
	assert_eq(Upgrades.check(st, cfg, "dispenser_speed"), Upgrades.R_NO_CASH)
	var r := Upgrades.purchase(st, cfg, "dispenser_speed")
	assert_false(r["ok"])
	assert_almost(st.cash, 39.99)
	assert_eq(Upgrades.level(st, "dispenser_speed"), 0)


func test_prerequisites_lock_then_unlock() -> void:
	st.cash = 1000.0
	assert_eq(Upgrades.check(st, cfg, "tank_capacity"), Upgrades.R_LOCKED)
	assert_false(Upgrades.purchase(st, cfg, "tank_capacity")["ok"])
	assert_almost(st.cash, 1000.0)
	Upgrades.purchase(st, cfg, "dispenser_speed")
	assert_eq(Upgrades.check(st, cfg, "tank_capacity"), Upgrades.R_OK)
	assert_true(Upgrades.purchase(st, cfg, "tank_capacity")["ok"])
	assert_almost(Economy.tank_capacity(st, cfg), 200.0)


func test_max_level_is_enforced() -> void:
	st.cash = 100000.0
	for i in 3:
		assert_true(Upgrades.purchase(st, cfg, "dispenser_speed")["ok"])
	var cash_before := st.cash
	assert_eq(Upgrades.check(st, cfg, "dispenser_speed"), Upgrades.R_MAX_LEVEL)
	assert_false(Upgrades.purchase(st, cfg, "dispenser_speed")["ok"])
	assert_eq(Upgrades.level(st, "dispenser_speed"), 3)
	assert_almost(st.cash, cash_before)


func test_unknown_upgrade() -> void:
	assert_eq(Upgrades.check(st, cfg, "nope"), Upgrades.R_UNKNOWN)
	assert_false(Upgrades.purchase(st, cfg, "nope")["ok"])


func test_effect_preview_override() -> void:
	var preview := Upgrades.effect_total(st, cfg, "tank_capacity_bonus_l", {"id": "tank_capacity", "level": 2})
	assert_almost(preview, 100.0)
	assert_almost(Upgrades.effect_total(st, cfg, "tank_capacity_bonus_l"), 0.0, 0.0001, "preview must not mutate state")


func test_shipped_upgrade_data_is_valid() -> void:
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "shipped config errors: %s" % [shipped.errors])
	assert_true(shipped.upgrades.size() >= 1, "at least one upgrade")
