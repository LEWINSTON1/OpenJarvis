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
		"prestige": {"base_revenue": 10000.0, "points_at_base": 10.0, "bonus_per_point": 0.02},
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


## Phase 3 data in file format: 2 stages, 2 station types, 2 station
## upgrades, 2 daily templates (1 per day), 2 achievements.
static func extra() -> Dictionary:
	return {
		"stages": [
			{"n": 1, "name_key": "STAGE_1_NAME", "cost": 0, "conditions": [], "unlocks": []},
			{"n": 2, "name_key": "STAGE_2_NAME", "cost": 500, "unlocks": ["stations"],
				"conditions": [{"type": "stat", "stat": "lifetime_revenue", "target": 1000}]},
			{"n": 3, "name_key": "STAGE_3_NAME", "cost": 1000, "unlocks": ["industry", "oil"],
				"conditions": [{"type": "stations_owned", "target": 1}]},
			{"n": 4, "name_key": "STAGE_4_NAME", "cost": 2000, "unlocks": ["refinery"],
				"conditions": [{"type": "stat", "stat": "wells_drilled", "target": 1}]},
			{"n": 5, "name_key": "STAGE_5_NAME", "cost": 3000, "unlocks": ["logistics", "research", "company"],
				"conditions": [{"type": "stat", "stat": "gasoline_produced_l", "target": 100}]},
			{"n": 6, "name_key": "STAGE_6_NAME", "cost": 5000, "unlocks": ["prestige"],
				"conditions": [{"type": "stat", "stat": "lifetime_revenue", "target": 10000}]},
		],
		"industry": industry(),
		"logistics": logistics(),
		"research": research(),
		"stations": {
			"service_overhead_s": 2.0, "restock_below_ratio": 0.3, "max_pumps": 4,
			"types": [
				{"id": "small", "name_key": "STATION_ROADSIDE", "desc_key": "STATION_ROADSIDE_DESC",
					"price": 1000, "requires": "", "base_pumps": 2, "pump_rate_lps": 2.0,
					"customer_interval_s": 4.0, "avg_demand_l": 20.0, "retail_price_per_l": 1.5,
					"tank_capacity_l": 1000, "operating_cost_per_min": 6.0, "operating_cost_per_pump_min": 3.0},
				{"id": "big", "name_key": "STATION_HIGHWAY", "desc_key": "STATION_HIGHWAY_DESC",
					"price": 5000, "requires": "small", "base_pumps": 3, "pump_rate_lps": 3.0,
					"customer_interval_s": 3.0, "avg_demand_l": 30.0, "retail_price_per_l": 1.6,
					"tank_capacity_l": 2000, "operating_cost_per_min": 20.0, "operating_cost_per_pump_min": 5.0},
			],
			"upgrades": [
				{"id": "pumps", "name_key": "SUPG_PUMPS", "stat": "extra_pumps", "per_level": 1, "max_level": 4, "cost_factor": 0.5, "growth": 1.5},
				{"id": "traffic", "name_key": "SUPG_TRAFFIC", "stat": "arrival_rate_bonus", "per_level": 0.25, "max_level": 5, "cost_factor": 0.2, "growth": 1.3},
				{"id": "storage", "name_key": "SUPG_STORAGE", "stat": "tank_capacity_bonus", "per_level": 0.5, "max_level": 3, "cost_factor": 0.1, "growth": 1.2},
			],
		},
		"daily": {"count": 1, "templates": [
			{"id": "d_serve", "title_key": "DAILY_SERVE", "stat": "customers_served", "target": [10, 50], "reward": [30, 200]},
			{"id": "d_sell", "title_key": "DAILY_SELL", "stat": "liters_sold", "target": [100, 500], "reward": [40, 300]},
		]},
		"achievements": [
			{"id": "a_stage", "title_key": "ACH_STAGE_2", "condition": {"type": "stage", "target": 2}, "reward": {"cash": 100}},
			{"id": "a_station", "title_key": "ACH_STATION_1", "condition": {"type": "stations_owned", "target": 1}, "reward": {"cash": 50}},
		],
	}


## Round numbers: a level-0 well pumps 0.1 bbl/s, the refinery takes
## 0.2 bbl/s and yields 50 % gasoline + 30 % diesel.
static func industry() -> Dictionary:
	return {
		"liters_per_barrel": 159,
		"market": {"crude_per_bbl": 50.0, "gasoline_per_l": 0.75, "diesel_per_l": 0.80},
		"well_base_bbl_per_s": 0.1,
		"pumpjack": {"per_level": 0.5, "max_level": 3, "cost_factor": 0.5, "growth": 2.0},
		"crude_storage": {"base_bbl": 100, "per_level_bbl": 100, "max_level": 2, "base_cost": 500, "growth": 2.0},
		"fields": [
			{"id": "f1", "name_key": "FIELD_PRAIRIE", "desc_key": "FIELD_PRAIRIE_DESC", "price": 1000, "requires": "",
				"max_wells": 2, "well_cost": 500, "well_growth": 2.0, "output_multiplier": 1.0, "well_cost_per_min": 6.0},
			{"id": "f2", "name_key": "FIELD_DESERT", "desc_key": "FIELD_DESERT_DESC", "price": 3000, "requires": "f1",
				"max_wells": 3, "well_cost": 1000, "well_growth": 1.5, "output_multiplier": 2.0, "well_cost_per_min": 12.0},
		],
		"refinery": {
			"build_cost": 2000, "capacity_bbl_per_s": 0.2, "gasoline_yield": 0.5, "diesel_yield": 0.3,
			"max_total_yield": 0.9, "cost_per_min": 12.0, "gasoline_storage_l": 1000, "diesel_storage_l": 1000,
			"crude_reserve_s": 10,
			"upgrades": [
				{"id": "capacity", "name_key": "RUPG_CAPACITY", "stat": "capacity_bonus", "per_level": 0.5, "max_level": 2, "cost_factor": 0.5, "growth": 2.0},
				{"id": "efficiency", "name_key": "RUPG_EFFICIENCY", "stat": "yield_bonus", "per_level": 0.05, "max_level": 5, "cost_factor": 0.25, "growth": 1.5},
				{"id": "storage", "name_key": "RUPG_STORAGE", "stat": "storage_bonus", "per_level": 1.0, "max_level": 2, "cost_factor": 0.1, "growth": 1.5},
			],
		},
	}


## Trucks: $1,000 (x2 each), 1,000 L, 50 s each way, 10 s loading,
## $6/min. Depot: 2 trucks (+1 per level). Contracts: 2 offers, 1 active.
static func logistics() -> Dictionary:
	return {
		"truck": {"price": 1000, "price_growth": 2.0, "capacity_l": 1000, "trip_s": 50, "load_s": 10,
			"cost_per_min": 6.0, "min_load_l": 100},
		"depot": {"base_trucks": 2, "trucks_per_level": 1, "max_level": 2, "base_cost": 500, "growth": 2.0},
		"upgrades": [
			{"id": "capacity", "name_key": "LUPG_CAPACITY", "stat": "capacity_bonus", "per_level": 0.5, "max_level": 2, "base_cost": 100, "growth": 2.0},
			{"id": "speed", "name_key": "LUPG_SPEED", "stat": "speed_bonus", "per_level": 0.25, "max_level": 2, "base_cost": 100, "growth": 2.0},
		],
		"contracts": {
			"board_size": 2, "max_active": 1, "completion_bonus": 0.1,
			"volume_l": [1000, 3000], "volume_step_l": 500, "duration_s": [600, 1200],
			"base_price": {"gasoline": 1.0, "diesel": 1.2},
			"regions": [{"id": "near", "name_key": "REGION_NORTH", "distance": 1.0, "price_bonus": 0.0},
				{"id": "far", "name_key": "REGION_CAPITAL", "distance": 2.0, "price_bonus": 0.5}],
		},
	}


static func research() -> Array:
	return [
		{"id": "r_a", "name_key": "TECH_MARKETING", "desc_key": "TECH_MARKETING_DESC", "cost": 100, "time_s": 60,
			"requires": [], "stage": 5, "effect": {"stat": "station_traffic", "value": 0.5}},
		{"id": "r_b", "name_key": "TECH_LEAN", "desc_key": "TECH_LEAN_DESC", "cost": 200, "time_s": 120,
			"requires": ["r_a"], "stage": 5, "effect": {"stat": "running_costs", "value": 0.5}},
		{"id": "r_c", "name_key": "TECH_BRAND", "desc_key": "TECH_BRAND_DESC", "cost": 300, "time_s": 60,
			"requires": [], "stage": 6, "effect": {"stat": "offline_hours", "value": 2}},
	]


static func config(overrides: Dictionary = {}) -> GameConfig:
	var g := garage()
	g.merge(overrides, true)
	return GameConfig.from_data(g, upgrades(), missions(), extra())


static func state(cfg: GameConfig) -> GameState:
	return GameState.new_game(cfg)
