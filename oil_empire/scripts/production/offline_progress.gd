class_name OfflineProgress
extends RefCounted
## Closed-form earnings for time the game was not running (app closed,
## backgrounded, or a frozen browser tab). Instead of simulating thousands
## of steps it uses the garage's steady-state throughput:
##
##   service_time   = overhead + average_demand / pump_rate
##   customers/s    = 1 / max(arrival_interval, service_time)
##   liters/s       = customers/s * average_demand
##
## Phase 1 sells the fuel already in the tank. Without an attendant sales
## stop there. With one, phase 2 keeps the tank supplied (bought at
## wholesale) while wages can be paid; cash never goes negative. Everything is capped at offline.max_hours.

const R_NONE := "none"          # nothing to apply (too short / no time)
const R_CLOCK_BACK := "clock_back"


## Elapsed seconds to credit for an absence, measured from the latest time
## the game has ever seen (so turning the clock back, playing, and turning it
## forward again earns nothing extra). A clock that reads earlier than that
## gives 0; a jump forward is capped. `min_seconds` < 0 uses the config value.
## Returns {seconds, capped, reason}.
static func elapsed(state: GameState, cfg: GameConfig, now_unix: int, min_seconds: float = -1.0) -> Dictionary:
	var cap := cfg.sub("offline", "max_hours") * 3600.0
	var since := maxi(state.last_active_unix, state.max_seen_unix)
	if since <= 0:
		return {"seconds": 0.0, "capped": false, "reason": R_NONE}
	if now_unix < since:
		return {"seconds": 0.0, "capped": false, "reason": R_CLOCK_BACK}
	var raw := float(now_unix - since)
	var minimum := cfg.sub("offline", "min_seconds") if min_seconds < 0.0 else min_seconds
	if raw < minimum or raw <= 0.0:
		return {"seconds": 0.0, "capped": false, "reason": R_NONE}
	return {"seconds": minf(raw, cap), "capped": raw > cap, "reason": ""}


## Records that the game is running at `now_unix`.
static func mark_active(state: GameState, now_unix: int) -> void:
	state.last_active_unix = now_unix
	state.max_seen_unix = maxi(state.max_seen_unix, now_unix)


## Computes (does not apply) the result of `seconds` offline.
static func compute(state: GameState, cfg: GameConfig, seconds: float) -> Dictionary:
	var result := {
		"seconds": 0.0, "liters_sold": 0.0, "revenue": 0.0, "profit": 0.0,
		"fuel_bought_l": 0.0, "fuel_cost": 0.0, "wages": 0.0,
		"customers_served": 0.0, "customers_lost": 0.0, "net_cash": 0.0,
	}
	var cap := cfg.sub("offline", "max_hours") * 3600.0
	var t := clampf(seconds if is_finite(seconds) else 0.0, 0.0, cap)
	if t <= 0.0:
		return result
	result["seconds"] = t
	var demand := Economy.average_demand(cfg)
	var interval := Economy.arrival_interval(state, cfg)
	var service := cfg.num("service_overhead_s") + demand / Economy.pump_rate(state, cfg)
	var cps := 1.0 / maxf(interval, service)
	var lps := cps * demand
	var retail := cfg.num("retail_price_per_l")
	var wholesale := cfg.num("wholesale_price_per_l")
	var arrivals := t / interval

	# Phase 1: sell what is in the tank (already paid for).
	var t1 := minf(t, state.fuel_l / lps) if lps > 0.0 else t
	var sold := lps * t1 if lps > 0.0 else 0.0
	sold = minf(sold, state.fuel_l)
	var bought := 0.0
	var wages := 0.0
	if Staff.is_hired(state, cfg):
		var wage_ps := Staff.wage_per_second(cfg)
		# Wages are paid only while cash allows (sales keep coming in).
		wages = minf(wage_ps * t1, state.cash + sold * retail)
		var cash1 := state.cash + sold * retail - wages
		var t2 := t - t1
		# Phase 2: the attendant restocks at wholesale. It needs money for the
		# first delivery, and stops once wages can no longer be paid.
		if t2 > 0.0 and lps > 0.0 and cash1 >= demand * wholesale:
			var rate2 := lps * (retail - wholesale) - wage_ps
			var active := t2 if rate2 >= 0.0 else minf(t2, cash1 / -rate2)
			var sold2 := lps * active
			sold += sold2
			bought = ceilf(sold2 - Economy.EPS)
			wages += wage_ps * active
		elif t2 > 0.0:
			# No sales and no money: wages run until the cash is gone.
			wages += minf(wage_ps * t2, cash1)
	var revenue := sold * retail
	var from_stock := minf(sold, state.fuel_l)
	var cost_of_goods := from_stock * state.fuel_avg_cost + (sold - from_stock) * wholesale
	result["liters_sold"] = sold
	result["revenue"] = revenue
	result["profit"] = revenue - cost_of_goods
	result["fuel_bought_l"] = bought
	result["fuel_cost"] = bought * wholesale
	result["wages"] = wages
	result["customers_served"] = floorf(sold / demand + Economy.EPS)
	result["customers_lost"] = maxf(0.0, floorf(arrivals) - result["customers_served"])
	result["net_cash"] = revenue - bought * wholesale - wages
	return result


## Applies a computed result to the state. Cash and fuel stay valid.
static func apply(state: GameState, cfg: GameConfig, r: Dictionary, multiplier: float = 1.0) -> void:
	if float(r.get("seconds", 0.0)) <= 0.0:
		return
	var m := maxf(1.0, multiplier)  # bonus multipliers (e.g. a rewarded ad) only scale revenue
	var revenue := float(r["revenue"]) * m
	state.cash = maxf(0.0, state.cash + revenue - float(r["fuel_cost"]) - float(r["wages"]))
	var fuel_end := state.fuel_l + float(r["fuel_bought_l"]) - float(r["liters_sold"])
	if float(r["fuel_bought_l"]) > 0.0:
		state.fuel_avg_cost = cfg.num("wholesale_price_per_l")
	state.fuel_l = clampf(fuel_end, 0.0, Economy.tank_capacity(state, cfg))
	state.add_stat("lifetime_revenue", revenue)
	state.add_stat("lifetime_profit", float(r["profit"]) + revenue - float(r["revenue"]))
	state.add_stat("liters_sold", float(r["liters_sold"]))
	state.add_stat("customers_served", float(r["customers_served"]))
	state.add_stat("customers_lost", float(r["customers_lost"]))
	state.add_stat("fuel_purchased_l", float(r["fuel_bought_l"]))
	state.add_stat("fuel_purchase_spent", float(r["fuel_cost"]))
	state.add_stat("wages_paid", float(r["wages"]))
	state.add_stat("offline_revenue", revenue)
	state.add_stat("offline_seconds", float(r["seconds"]))
	# Cars that were waiting have long gone.
	state.sim["queue"] = []
	state.sim["serving"] = {}
