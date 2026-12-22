class_name Economy
extends RefCounted
## Pure economic rules. Every function takes the state and config explicitly
## so the rules can be tested without the scene tree.

const EPS := 0.000001

# Reason codes returned by failing actions (mapped to localized text by the UI).
const R_OK := ""
const R_INVALID := "invalid"
const R_NO_CASH := "no_cash"
const R_TANK_FULL := "tank_full"


## cost = base_cost * growth_rate ^ level, rounded to cents.
static func upgrade_cost(base_cost: float, growth_rate: float, level: int) -> float:
	return snappedf(base_cost * pow(growth_rate, maxi(level, 0)), 0.01)


## profit = quantity_sold * (selling_price - unit_cost)
static func profit(quantity: float, selling_price: float, unit_cost: float) -> float:
	return quantity * (selling_price - unit_cost)


static func tank_capacity(state: GameState, cfg: GameConfig) -> float:
	return (cfg.num("base_tank_capacity_l") + Upgrades.effect_total(state, cfg, "tank_capacity_bonus_l")) * (1.0 + cfg.mod("storage"))


## production = base * level multiplier (1 + sum of percentage bonuses).
static func pump_rate(state: GameState, cfg: GameConfig) -> float:
	return cfg.num("base_pump_rate_lps") * (1.0 + Upgrades.effect_total(state, cfg, "pump_rate_bonus")) * maxf(0.1, 1.0 + cfg.mod("service_speed"))


## Seconds a car needs besides pumping (pulling in, paying).
static func service_overhead(state: GameState, cfg: GameConfig) -> float:
	return maxf(0.2, cfg.num("service_overhead_s") - Upgrades.effect_total(state, cfg, "overhead_cut_s"))


## Average seconds per car at the garage pump.
static func service_time(state: GameState, cfg: GameConfig) -> float:
	return service_overhead(state, cfg) + average_demand(cfg) / pump_rate(state, cfg)


## Cars that can wait at the garage.
static func queue_max(state: GameState, cfg: GameConfig) -> int:
	return int(cfg.num("queue_max") + Upgrades.effect_total(state, cfg, "queue_bonus"))


## Seconds between customer arrivals: base interval / (1 + traffic bonus).
static func arrival_interval(state: GameState, cfg: GameConfig) -> float:
	return cfg.num("customer_interval_s") / (1.0 + Upgrades.effect_total(state, cfg, "arrival_rate_bonus")) \
		/ maxf(0.05, 1.0 + cfg.mod("demand")) / (1.0 + cfg.mod("garage_traffic"))


static func average_demand(cfg: GameConfig) -> float:
	var pattern := cfg.demand_pattern()
	var total := 0.0
	for v in pattern:
		total += float(v)
	return total / maxf(1.0, float(pattern.size()))


static func free_tank_space(state: GameState, cfg: GameConfig) -> float:
	return maxf(0.0, tank_capacity(state, cfg) - state.fuel_l)


## Whole liters that can be bought right now, limited by tank space and cash.
static func max_buyable_fuel(state: GameState, cfg: GameConfig) -> float:
	var price := cfg.num("wholesale_price_per_l")
	if price <= 0.0:
		return 0.0
	var by_cash := floorf(state.cash / price + EPS)
	var by_space := floorf(free_tank_space(state, cfg) + EPS)
	return maxf(0.0, minf(by_cash, by_space))


## Buys up to `requested_l` liters (whole liters). Returns
## {ok, reason, liters, cost}. Partial fills are allowed when cash or tank
## space is the limit; ok=false only when nothing could be bought.
static func buy_fuel(state: GameState, cfg: GameConfig, requested_l: float) -> Dictionary:
	if not is_finite(requested_l) or requested_l < 1.0 - EPS:
		return {"ok": false, "reason": R_INVALID, "liters": 0.0, "cost": 0.0}
	if floorf(free_tank_space(state, cfg) + EPS) < 1.0:
		return {"ok": false, "reason": R_TANK_FULL, "liters": 0.0, "cost": 0.0}
	var liters := minf(floorf(requested_l + EPS), max_buyable_fuel(state, cfg))
	if liters < 1.0:
		return {"ok": false, "reason": R_NO_CASH, "liters": 0.0, "cost": 0.0}
	var price := cfg.num("wholesale_price_per_l")
	var cost := snappedf(liters * price, 0.01)
	if not spend(state, cost):
		return {"ok": false, "reason": R_NO_CASH, "liters": 0.0, "cost": 0.0}
	var total := state.fuel_l + liters
	state.fuel_avg_cost = (state.fuel_l * state.fuel_avg_cost + liters * price) / total
	state.fuel_l = total
	state.add_stat("fuel_purchased_l", liters)
	state.add_stat("fuel_purchase_spent", cost)
	return {"ok": true, "reason": R_OK, "liters": liters, "cost": cost}


## Cost to fill the tank completely (whole liters), ignoring available cash.
static func fill_tank_cost(state: GameState, cfg: GameConfig) -> float:
	return snappedf(floorf(free_tank_space(state, cfg) + EPS) * cfg.num("wholesale_price_per_l"), 0.01)


## Garage retail price: standard price x your price level (Market) x the
## reputation bonus.
static func retail_price(cfg: GameConfig) -> float:
	return cfg.num("retail_price_per_l") * (1.0 + cfg.mod("price_ratio")) * (1.0 + cfg.mod("revenue"))


## Books a completed sale of `liters` from the tank. The caller has already
## removed the fuel. Returns {revenue, profit}.
static func record_sale(state: GameState, cfg: GameConfig, liters: float) -> Dictionary:
	if liters <= 0.0 or not is_finite(liters):
		return {"revenue": 0.0, "profit": 0.0}
	var price := retail_price(cfg)
	var revenue := liters * price
	var p := profit(liters, price, state.fuel_avg_cost)
	add_cash(state, revenue)
	state.add_stat("lifetime_revenue", revenue)
	state.add_stat("lifetime_profit", p)
	state.add_stat("liters_sold", liters)
	return {"revenue": revenue, "profit": p}


static func add_cash(state: GameState, amount: float) -> void:
	if is_finite(amount) and amount > 0.0:
		state.cash += amount


## Deducts `amount` if affordable. Never lets cash go negative.
static func spend(state: GameState, amount: float) -> bool:
	if not is_finite(amount) or amount < 0.0:
		return false
	if state.cash + EPS < amount:
		return false
	state.cash = maxf(0.0, state.cash - amount)
	return true


## Repairs invalid values (NaN/INF, negatives, overfilled tank, bad levels).
## Called after loading and safe to call at any time.
static func sanitize(state: GameState, cfg: GameConfig) -> void:
	state.cash = _finite_non_negative(state.cash)
	state.fuel_l = _finite_non_negative(state.fuel_l)
	state.fuel_avg_cost = _finite_non_negative(state.fuel_avg_cost)
	state.play_time_s = _finite_non_negative(state.play_time_s)
	for key in state.stats.keys():
		state.stats[key] = _finite_non_negative(float(state.stats[key]))
	for id in state.upgrade_levels.keys():
		var level := maxi(0, int(state.upgrade_levels[id]))
		var def := cfg.get_upgrade(id)
		if not def.is_empty():
			level = mini(level, int(def["max_level"]))
		state.upgrade_levels[id] = level
	# Capacity depends on upgrade levels, so clamp fuel after fixing levels.
	state.fuel_l = minf(state.fuel_l, tank_capacity(state, cfg))
	var queue: Array = state.sim.get("queue", [])
	var max_queue := queue_max(state, cfg)
	while queue.size() > max_queue:
		queue.pop_back()


static func _finite_non_negative(v: float) -> float:
	return v if is_finite(v) and v > 0.0 else 0.0
