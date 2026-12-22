class_name TestFixtures
extends RefCounted
## Shared deterministic configuration for unit tests (independent of the
## shipped balance in res://data so balance changes don't break rule tests).


static func garage() -> Dictionary:
	return {
		"starting_cash": 100.0,
		"starting_fuel_l": 60.0,
		"base_tank_capacity_l": 150.0,
		"wholesale_price_per_l": 0.80,
		"retail_price_per_l": 1.50,
		"buy_batch_l": 50.0,
		"customer_interval_s": 8.0,
		"customer_demand_pattern_l": [20.0, 30.0],
		"queue_max": 3,
		"base_pump_rate_lps": 2.0,
		"service_overhead_s": 2.0,
		"income_window_s": 60.0,
		"employee": {"wage_per_min": 6.0, "restock_below_ratio": 0.3},
		"offline": {"max_hours": 8.0, "min_seconds": 60.0, "live_gap_seconds": 5.0},
	}


static func upgrades() -> Array:
	return [
		{
			"id": "dispenser_speed", "category": "dispensers",
			"name_key": "UPG_DISPENSER_NAME", "desc_key": "UPG_DISPENSER_DESC",
			"base_cost": 40.0, "growth_rate": 1.18, "max_level": 3,
			"effect": {"stat": "pump_rate_bonus", "per_level": 0.25}, "prerequisites": [],
		},
		{
			"id": "tank_capacity", "category": "fuel_storage",
			"name_key": "UPG_TANK_NAME", "desc_key": "UPG_TANK_DESC",
			"base_cost": 60.0, "growth_rate": 1.22, "max_level": 20,
			"effect": {"stat": "tank_capacity_bonus_l", "per_level": 50.0},
			"prerequisites": [{"upgrade": "dispenser_speed", "level": 1}],
		},
		{
			"id": "customer_traffic", "category": "customer_service",
			"name_key": "UPG_TRAFFIC_NAME", "desc_key": "UPG_TRAFFIC_DESC",
			"base_cost": 100.0, "growth_rate": 1.25, "max_level": 5,
			"effect": {"stat": "arrival_rate_bonus", "per_level": 0.25}, "prerequisites": [],
		},
		{
			"id": "fuel_attendant", "category": "employees",
			"name_key": "UPG_ATTENDANT_NAME", "desc_key": "UPG_ATTENDANT_DESC",
			"base_cost": 50.0, "growth_rate": 1.0, "max_level": 1,
			"effect": {"stat": "auto_restock", "per_level": 1.0}, "prerequisites": [],
		},
	]


static func missions() -> Array:
	return [
		{"id": "m_buy", "title_key": "MIS_BUY_FUEL",
			"condition": {"type": "stat", "stat": "fuel_purchased_l", "target": 1}, "reward": {"cash": 20}},
		{"id": "m_disp", "title_key": "MIS_DISPENSER_1",
			"condition": {"type": "upgrade_level", "upgrade": "dispenser_speed", "target": 1}, "reward": {"cash": 40}},
	]


static func config(overrides: Dictionary = {}) -> GameConfig:
	var g := garage()
	g.merge(overrides, true)
	return GameConfig.from_data(g, upgrades(), missions())


static func state(cfg: GameConfig) -> GameState:
	return GameState.new_game(cfg)
