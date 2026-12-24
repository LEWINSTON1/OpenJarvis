class_name Stations
extends RefCounted
## Stage 2 gas stations. Unlike the garage (simulated car by car), stations
## run on the steady-state model, which keeps live play and offline credit
## identical:
##
##   service_time = overhead + avg_demand / pump_rate
##   customers/s  = min(1 / arrival_interval, pumps / service_time)
##   liters/s     = customers/s * avg_demand
##
## Every second a station pays its operating cost (staff, power), restocks
## fuel at wholesale when the tank drops below `restock_below_ratio`, and
## sells as fuel allows. If the operating cost cannot be paid the station
## closes for that tick (status "no_cash"); cash never goes negative.

const R_OK := ""
const R_STAGE := "stage_locked"
const R_OWNED := "already_owned"
const R_REQUIRES := "locked"
const R_NO_CASH := Economy.R_NO_CASH
const R_UNKNOWN := "unknown"
const R_MAX := "max_level"

const STATUS_OK := "ok"
const STATUS_NO_CASH := "no_cash"
const STATUS_NO_FUEL := "no_fuel"
## Share of the tank filled for free when a station opens (opening stock).
const OPENING_STOCK := 0.3


# --- Queries ---------------------------------------------------------------

static func level(station: Dictionary, upgrade_id: String) -> int:
	return int(station.get("levels", {}).get(upgrade_id, 0))


static func type_def(cfg: GameConfig, station: Dictionary) -> Dictionary:
	return cfg.get_station_type(str(station.get("type", "")))


## Total effect of all station upgrades with this stat.
static func effect(cfg: GameConfig, station: Dictionary, stat: String, override: Dictionary = {}) -> float:
	var total := 0.0
	for u in cfg.station_upgrades():
		if u["stat"] == stat:
			var lv := level(station, u["id"])
			if override.get("id", "") == u["id"]:
				lv = int(override["level"])
			total += float(u["per_level"]) * lv
	return total


static func pumps(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> int:
	var t := type_def(cfg, station)
	return mini(int(cfg.station_num("max_pumps")),
		int(t.get("base_pumps", 1)) + int(effect(cfg, station, "extra_pumps", override)))


static func pump_rate(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return float(type_def(cfg, station).get("pump_rate_lps", 1.0)) * (1.0 + effect(cfg, station, "pump_rate_bonus", override)) \
		* maxf(0.1, 1.0 + cfg.mod("service_speed"))


static func arrival_interval(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return float(type_def(cfg, station).get("customer_interval_s", 1.0)) \
		/ (1.0 + effect(cfg, station, "arrival_rate_bonus", override) + cfg.mod("station_traffic") + StationManagers.traffic(cfg, station)) \
		/ maxf(0.05, 1.0 + cfg.mod("demand"))


static func tank_capacity(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return float(type_def(cfg, station).get("tank_capacity_l", 0.0)) * (1.0 + effect(cfg, station, "tank_capacity_bonus", override) + cfg.mod("storage"))


static func service_time(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return cfg.station_num("service_overhead_s") + float(type_def(cfg, station).get("avg_demand_l", 1.0)) / pump_rate(cfg, station, override)


static func customers_per_second(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return minf(1.0 / arrival_interval(cfg, station, override), pumps(cfg, station, override) / service_time(cfg, station, override))


static func liters_per_second(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return customers_per_second(cfg, station, override) * float(type_def(cfg, station).get("avg_demand_l", 0.0))


static func operating_cost_per_second(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	var t := type_def(cfg, station)
	return (float(t.get("operating_cost_per_min", 0.0))
		+ float(t.get("operating_cost_per_pump_min", 0.0)) * pumps(cfg, station, override)) / 60.0 \
		* cfg.cost_factor(["running_costs"]) + StationManagers.salary(cfg, station) / 60.0


## Retail price with research and reputation bonuses.
static func retail_price(cfg: GameConfig, station: Dictionary) -> float:
	return float(type_def(cfg, station).get("retail_price_per_l", 0.0)) \
		* (1.0 + cfg.mod("station_price")) * (1.0 + cfg.mod("price_ratio")) * (1.0 + cfg.mod("revenue"))


## Margin per liter. A station supplied by your own trucks pays no
## wholesale price (the fuel's market value is shown by the Industry tab).
static func margin_per_liter(cfg: GameConfig, station: Dictionary) -> float:
	if own_supply(station):
		return retail_price(cfg, station)
	return retail_price(cfg, station) - cfg.wholesale()


static func own_supply(station: Dictionary) -> bool:
	return bool(station.get("own_supply", false))


## Switches a station between buying fuel and own-truck deliveries.
static func set_own_supply(state: GameState, cfg: GameConfig, index: int, on: bool) -> String:
	if index < 0 or index >= state.stations.size():
		return R_UNKNOWN
	if on and not Progression.has_feature(state, cfg, "logistics"):
		return R_STAGE
	state.stations[index]["own_supply"] = on
	return R_OK


## Expected net profit per minute with a supplied tank (for the UI).
static func profit_per_minute(cfg: GameConfig, station: Dictionary, override: Dictionary = {}) -> float:
	return (liters_per_second(cfg, station, override) * margin_per_liter(cfg, station)
		- operating_cost_per_second(cfg, station, override)) * 60.0


static func owns(state: GameState, type_id: String) -> bool:
	for st in state.stations:
		if st["type"] == type_id:
			return true
	return false


static func upgrade_max(cfg: GameConfig, upgrade_id: String) -> int:
	return int(cfg.get_station_upgrade(upgrade_id).get("max_level", 0))


static func upgrade_cost(cfg: GameConfig, station: Dictionary, upgrade_id: String) -> float:
	var u := cfg.get_station_upgrade(upgrade_id)
	var price := float(type_def(cfg, station).get("price", 0.0))
	return Economy.upgrade_cost(price * float(u.get("cost_factor", 0.0)), float(u.get("growth", 1.0)), level(station, upgrade_id))


# --- Purchases -------------------------------------------------------------

static func check_buy(state: GameState, cfg: GameConfig, type_id: String) -> String:
	var t := cfg.get_station_type(type_id)
	if t.is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, "stations"):
		return R_STAGE
	if owns(state, type_id):
		return R_OWNED
	var req := str(t.get("requires", ""))
	if not req.is_empty() and not owns(state, req):
		return R_REQUIRES
	if state.cash + Economy.EPS < float(t["price"]):
		return R_NO_CASH
	return R_OK


## Returns {ok, reason, index}.
static func buy(state: GameState, cfg: GameConfig, type_id: String) -> Dictionary:
	var reason := check_buy(state, cfg, type_id)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "index": -1}
	Economy.spend(state, float(cfg.get_station_type(type_id)["price"]))
	var st := {"type": type_id, "levels": {}, "fuel_l": 0.0, "cust_acc": 0.0, "status": STATUS_OK, "own_supply": false, "manager": {}, "auto": false}
	st["fuel_l"] = floorf(tank_capacity(cfg, st) * OPENING_STOCK)
	state.stations.append(st)
	return {"ok": true, "reason": R_OK, "index": state.stations.size() - 1}


static func check_upgrade(state: GameState, cfg: GameConfig, index: int, upgrade_id: String) -> String:
	if index < 0 or index >= state.stations.size() or cfg.get_station_upgrade(upgrade_id).is_empty():
		return R_UNKNOWN
	var st := state.stations[index]
	if is_maxed(cfg, st, upgrade_id):
		return R_MAX
	if state.cash + Economy.EPS < upgrade_cost(cfg, st, upgrade_id):
		return R_NO_CASH
	return R_OK


static func is_maxed(cfg: GameConfig, station: Dictionary, upgrade_id: String) -> bool:
	if level(station, upgrade_id) >= upgrade_max(cfg, upgrade_id):
		return true
	# Extra pumps also stop at the global pump limit.
	if cfg.get_station_upgrade(upgrade_id).get("stat") == "extra_pumps":
		return pumps(cfg, station) >= int(cfg.station_num("max_pumps"))
	return false


## Returns {ok, reason, level, cost}.
static func upgrade(state: GameState, cfg: GameConfig, index: int, upgrade_id: String) -> Dictionary:
	var reason := check_upgrade(state, cfg, index, upgrade_id)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "level": -1, "cost": 0.0}
	var st := state.stations[index]
	var cost := upgrade_cost(cfg, st, upgrade_id)
	Economy.spend(state, cost)
	st["levels"][upgrade_id] = level(st, upgrade_id) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK, "level": level(st, upgrade_id), "cost": cost}


# --- Simulation ------------------------------------------------------------

## Advances all stations by dt seconds. Returns revenue earned.
static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	if not is_finite(dt) or dt <= 0.0:
		return 0.0
	var revenue := 0.0
	var wholesale := cfg.wholesale()
	for st in state.stations:
		var t := type_def(cfg, st)
		if t.is_empty():
			continue
		var cost := operating_cost_per_second(cfg, st) * dt
		if not Economy.spend(state, cost):
			st["status"] = STATUS_NO_CASH
			continue
		state.add_stat("operating_costs", cost)
		var capacity := tank_capacity(cfg, st)
		if not own_supply(st) and float(st["fuel_l"]) < capacity * cfg.station_num("restock_below_ratio"):
			var liters := floorf(minf(capacity - float(st["fuel_l"]), state.cash / wholesale) + Economy.EPS)
			if liters >= 1.0 and Economy.spend(state, liters * wholesale):
				st["fuel_l"] = float(st["fuel_l"]) + liters
				state.add_stat("fuel_purchased_l", liters)
				state.add_stat("fuel_purchase_spent", liters * wholesale)
		var sold := minf(liters_per_second(cfg, st) * dt, float(st["fuel_l"]))
		st["status"] = STATUS_OK if sold > 0.0 else STATUS_NO_FUEL
		if sold <= 0.0:
			continue
		st["fuel_l"] = maxf(0.0, float(st["fuel_l"]) - sold)
		revenue += record_sales(state, cfg, st, sold)
	return revenue


## Books `liters` sold by a station (live or offline). Returns revenue.
static func record_sales(state: GameState, cfg: GameConfig, station: Dictionary, liters: float) -> float:
	var t := type_def(cfg, station)
	var revenue := liters * retail_price(cfg, station)
	Economy.add_cash(state, revenue)
	state.add_stat("lifetime_revenue", revenue)
	state.add_stat("station_revenue", revenue)
	state.add_stat("lifetime_profit", liters * margin_per_liter(cfg, station))
	state.add_stat("liters_sold", liters)
	var acc := float(station.get("cust_acc", 0.0)) + liters / float(t["avg_demand_l"])
	var whole := floorf(acc + Economy.EPS)
	station["cust_acc"] = maxf(0.0, acc - whole)
	state.add_stat("customers_served", whole)
	return revenue
