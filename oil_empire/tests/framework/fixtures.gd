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
	]


static func config(overrides: Dictionary = {}) -> GameConfig:
	var g := garage()
	g.merge(overrides, true)
	return GameConfig.from_data(g, upgrades())


static func state(cfg: GameConfig) -> GameState:
	return GameState.new_game(cfg)
