class_name OfflineProgress
extends RefCounted
## Closed-form earnings for time the game was not running (app closed,
## backgrounded, or a frozen browser tab). Instead of simulating thousands
## of steps it uses steady-state throughput for each business unit:
##
##   garage:   liters/s = avg_demand / max(arrival_interval, service_time)
##   stations: see Stations (several pumps)
##
## Each unit first sells the fuel in its tank, then (garage with an
## attendant, every station) keeps restocking at wholesale while its running
## costs can be paid. Cash never goes negative. Capped at offline.max_hours.

## Step used to credit the oil industry offline (8 h = 480 steps).
const INDUSTRY_STEP_S := 60.0
## Statistics of the scratch run that are applied from the result totals;
## all others are copied as they are.
const TOTALS: Array[String] = [
	"lifetime_revenue", "lifetime_profit", "operating_costs", "liters_sold", "customers_served",
	"fuel_purchased_l", "fuel_purchase_spent", "station_revenue",
]
## Cities change slowly and are the most work, so they take longer steps.
const CITY_STEP_S := 300.0
## Step used when trucks are involved (8 h = 2,880 steps).
const LOGISTICS_STEP_S := 10.0
## State blocks of the 1.0 systems that run while the game is closed.
const EMPIRE_BLOCKS: Array[String] = ["personnel", "cafe", "sites", "cities", "finance", "brand"]
const R_NONE := "none"          # nothing to apply (too short / no time)
const R_CLOCK_BACK := "clock_back"


## Longest absence credited: offline.max_hours plus research bonuses.
static func max_seconds(cfg: GameConfig) -> float:
	return (cfg.sub("offline", "max_hours") + cfg.mod("offline_hours")) * 3600.0


## Elapsed seconds to credit for an absence, measured from the latest time
## the game has ever seen (so turning the clock back, playing, and turning it
## forward again earns nothing extra). A clock that reads earlier than that
## gives 0; a jump forward is capped. `min_seconds` < 0 uses the config value.
## Returns {seconds, capped, reason}.
static func elapsed(state: GameState, cfg: GameConfig, now_unix: int, min_seconds: float = -1.0) -> Dictionary:
	var cap := max_seconds(cfg)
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


## Computes (does not apply) the result of `seconds` offline for the
## garage and every station. Cash is passed from one business unit to the
## next, so together they never spend money that does not exist.
## Prices change every few minutes (Market); the absence is credited with
## their time-weighted average.
static func compute(state: GameState, cfg: GameConfig, seconds: float) -> Dictionary:
	var saved := cfg.mods.duplicate()
	var t := clampf(seconds if is_finite(seconds) else 0.0, 0.0, max_seconds(cfg))
	if cfg.empire.is_empty():
		var mods := saved.duplicate()
		mods.merge(Market.average_modifiers(state, cfg, t), true)
		cfg.set_modifiers(mods)
	else:
		cfg.set_modifiers(Bonuses.collect(state, cfg, t))
	var result := _compute(state, cfg, seconds)
	cfg.set_modifiers(saved)
	return result


static func _compute(state: GameState, cfg: GameConfig, seconds: float) -> Dictionary:
	var result := {
		"seconds": 0.0, "liters_sold": 0.0, "revenue": 0.0, "profit": 0.0,
		"fuel_bought_l": 0.0, "fuel_cost": 0.0, "wages": 0.0, "operating_costs": 0.0,
		"customers_served": 0.0, "customers_lost": 0.0, "net_cash": 0.0,
		"garage": {}, "stations": [], "station_revenue": 0.0, "industry": {},
		"cafe_revenue": 0.0, "site_revenue": 0.0, "city_revenue": 0.0, "industry_revenue": 0.0, "salaries": 0.0,
		"deliveries": 0.0, "contracts": 0.0, "dividends": 0.0, "problems": [], "events": [], "news": [],
	}
	var cap := max_seconds(cfg)
	var t := clampf(seconds if is_finite(seconds) else 0.0, 0.0, cap)
	if t <= 0.0:
		return result
	result["seconds"] = t
	var retail := Economy.retail_price(cfg)
	var wholesale := cfg.wholesale()

	# Garage
	var demand := Economy.average_demand(cfg)
	var interval := Economy.arrival_interval(state, cfg)
	var service := Economy.service_time(state, cfg)
	var lps := demand / maxf(interval, service)
	var hired := Staff.is_hired(state, cfg)
	var g := two_phase(state.cash, state.fuel_l, lps, retail, wholesale,
		Staff.wage_per_second(cfg) if hired else 0.0, hired, t, demand)
	var g_sold: float = g["sold"]
	var from_stock := minf(g_sold, state.fuel_l)
	var g_cogs: float = from_stock * state.fuel_avg_cost + (g_sold - from_stock) * wholesale
	g["served"] = floorf(g_sold / demand + Economy.EPS)
	g["lost"] = maxf(0.0, floorf(t / interval) - g["served"])
	result["garage"] = g
	result["liters_sold"] = g["sold"]
	result["revenue"] = g["sold"] * retail
	result["profit"] = g["sold"] * retail - g_cogs
	result["fuel_bought_l"] = g["bought"]
	result["wages"] = g["costs"]
	result["customers_served"] = g["served"]
	result["customers_lost"] = g["lost"]
	var cash: float = g["cash_end"]

	# With trucks or contracts, stations depend on deliveries: they are run
	# step by step together with the industry and the fleet (below).
	var stepped := Logistics.is_active(state)
	# Stations (steady-state model, always restocking)
	for st in ([] if stepped else state.stations):
		var td := Stations.type_def(cfg, st)
		if td.is_empty():
			result["stations"].append({})
			continue
		var s_retail := Stations.retail_price(cfg, st)
		var u := two_phase(cash, float(st["fuel_l"]), Stations.liters_per_second(cfg, st), s_retail, wholesale,
			Stations.operating_cost_per_second(cfg, st), true, t, float(td["avg_demand_l"]))
		u["capacity"] = Stations.tank_capacity(cfg, st)
		result["stations"].append(u)
		result["liters_sold"] += u["sold"]
		result["revenue"] += u["sold"] * s_retail
		result["station_revenue"] += u["sold"] * s_retail
		result["profit"] += u["sold"] * (s_retail - wholesale)
		result["fuel_bought_l"] += u["bought"]
		result["operating_costs"] += u["costs"]
		result["customers_served"] += floorf(u["sold"] / float(td["avg_demand_l"]) + Economy.EPS)
		cash = u["cash_end"]

	# Oil industry (and, with trucks, stations + fleet): the same step
	# functions as live play on a scratch copy. Industry alone is linear
	# within a step (one-minute steps); trucks need shorter ones. Staff, cafe,
	# service area, cities and loans (1.0) run along in one-minute steps.
	var empire := not cfg.empire.is_empty()
	if empire or stepped or (not cfg.industry.is_empty() and _industry_active(state)):
		var scratch := GameState.new()
		scratch.cash = cash
		scratch.stage = state.stage
		scratch.industry = state.industry.duplicate(true)
		scratch.logistics = state.logistics.duplicate(true)
		if stepped:
			scratch.stations.assign(state.stations.duplicate(true))
		if empire:
			scratch.upgrade_levels = state.upgrade_levels
			scratch.fuel_l = g["fuel_end"]
			scratch.player = state.player
			scratch.companies = state.companies
			scratch.market = state.market
			scratch.world = {"t": Clockwork.now(state), "speed": state.world["speed"], "events": Events.empty()}
			for key in EMPIRE_BLOCKS:
				scratch.set(key, state.get(key).duplicate(true))
		var step_s := LOGISTICS_STEP_S if stepped else INDUSTRY_STEP_S
		var left := t
		var biz := 0.0
		var city := 0.0
		while left > Economy.EPS:
			var dt := minf(step_s, left)
			if stepped:
				Stations.step(scratch, cfg, dt)
			Industry.step(scratch, cfg, dt)
			if stepped:
				Logistics.step(scratch, cfg, dt)
			left -= dt
			if empire:
				biz += dt
				city += dt
				if biz >= INDUSTRY_STEP_S - Economy.EPS or left <= Economy.EPS:
					Business.step(scratch, cfg, biz, false)
					biz = 0.0
				if city >= CITY_STEP_S - Economy.EPS or left <= Economy.EPS:
					Cities.step(scratch, cfg, city)
					city = 0.0
		scratch.logistics["events"] = []
		result["industry"] = {"state": scratch.industry, "logistics": scratch.logistics,
			"stations": scratch.stations if stepped else [], "stats": scratch.stats}
		result["revenue"] += scratch.stat("lifetime_revenue")
		result["profit"] += scratch.stat("lifetime_profit")
		result["operating_costs"] += scratch.stat("operating_costs")
		result["liters_sold"] += scratch.stat("liters_sold")
		result["customers_served"] += scratch.stat("customers_served")
		result["fuel_bought_l"] += scratch.stat("fuel_purchased_l")
		result["station_revenue"] += scratch.stat("station_revenue")
		cash = scratch.cash
		if empire:
			result["empire"] = {}
			for key in EMPIRE_BLOCKS:
				result["empire"][key] = scratch.get(key)
			for key in ["cafe_revenue", "site_revenue", "city_revenue", "industry_revenue", "deliveries", "dividends"]:
				result[key] = scratch.stat(key)
			result["contracts"] = scratch.stat("contracts_completed")
			result["salaries"] = scratch.stat("salaries_paid")
			result["problems"] = _problems(state, cfg, scratch, g)

	if empire:
		# The manager dealt with a few events; their money is part of the report.
		for ev in Events.while_away(state, cfg, t, (cash - state.cash) / (t / 60.0)):
			result["events"].append(ev)
			var sum := float(ev["cash"])
			result["revenue" if sum > 0.0 else "operating_costs"] += absf(sum)
			result["profit"] += maxf(0.0, sum)
			cash = maxf(0.0, cash + sum)

	result["fuel_cost"] = result["fuel_bought_l"] * wholesale
	result["net_cash"] = cash - state.cash
	return result


## What went wrong meanwhile: translation keys for the summary.
static func _problems(state: GameState, cfg: GameConfig, scratch: GameState, g: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if g["fuel_end"] < 1.0:
		out.append("OFF_PROBLEM_FUEL")
	for st in scratch.stations:
		if st.get("status", "ok") != Stations.STATUS_OK and not "OFF_PROBLEM_STATION" in out:
			out.append("OFF_PROBLEM_STATION")
	if Cafe.level(state) > 0 and Cafe.menu(scratch, cfg).any(func(p: Dictionary) -> bool: return not Cafe.in_stock(scratch, p)):
		out.append("OFF_PROBLEM_CAFE")
	if Personnel.list(scratch).any(func(p: Dictionary) -> bool: return not p["paid"]):
		out.append("OFF_PROBLEM_UNPAID")
	if Finance.loans(scratch).any(func(l: Dictionary) -> bool: return l["late"]):
		out.append("OFF_PROBLEM_LOAN")
	if scratch.stat("contracts_expired") > 0.0:
		out.append("OFF_PROBLEM_CONTRACT")
	if float(scratch.brand["clean"]) < 0.35:
		out.append("OFF_PROBLEM_DIRTY")
	return out


static func _industry_active(state: GameState) -> bool:
	var ind := state.industry
	return Industry.wells_count(state) > 0 or Industry.refinery_built(state) \
		or float(ind.get("crude_bbl", 0.0)) > 0.0 or float(ind.get("gasoline_l", 0.0)) > 0.0 \
		or float(ind.get("diesel_l", 0.0)) > 0.0


## One business unit over `t` seconds, in two phases:
## 1. sell the fuel already in the tank (paid for earlier);
## 2. if `restock`, keep buying at wholesale while the running cost can be
##    paid; it needs money for a first delivery of `min_buy_l` liters.
## Running costs (wages / operating cost) are paid only while cash allows.
## Returns {sold, bought, costs, fuel_end, cash_end}; cash_end >= 0.
static func two_phase(cash: float, fuel: float, lps: float, retail: float, wholesale: float,
		cost_ps: float, restock: bool, t: float, min_buy_l: float) -> Dictionary:
	var t1 := minf(t, fuel / lps) if lps > 0.0 else t
	var sold := minf(lps * t1, fuel) if lps > 0.0 else 0.0
	var costs := minf(cost_ps * t1, cash + sold * retail)
	var cash1 := cash + sold * retail - costs
	var bought := 0.0
	var t2 := t - t1
	if t2 > 0.0 and restock and lps > 0.0 and cash1 >= min_buy_l * wholesale:
		var rate2 := lps * (retail - wholesale) - cost_ps
		var active := t2 if rate2 >= 0.0 else minf(t2, cash1 / -rate2)
		var sold2 := lps * active
		sold += sold2
		bought = ceilf(sold2 - Economy.EPS)
		costs += cost_ps * active
		cash1 += sold2 * retail - bought * wholesale - cost_ps * active
	elif t2 > 0.0:
		var idle := minf(cost_ps * t2, cash1)  # nothing to sell: costs run until cash is gone
		costs += idle
		cash1 -= idle
	return {
		"sold": sold, "bought": bought, "costs": costs,
		"fuel_end": maxf(0.0, fuel + bought - sold), "cash_end": maxf(0.0, cash1),
	}


## Applies a computed result to the state. Cash and fuel stay valid.
## `multiplier` (e.g. a rewarded ad) scales revenue only.
static func apply(state: GameState, cfg: GameConfig, r: Dictionary, multiplier: float = 1.0) -> void:
	if float(r.get("seconds", 0.0)) <= 0.0:
		return
	var m := maxf(1.0, multiplier)
	var bonus := float(r["revenue"]) * (m - 1.0)
	state.cash = maxf(0.0, state.cash + float(r["net_cash"]) + bonus)
	var g: Dictionary = r.get("garage", {})
	if not g.is_empty():
		if float(g["bought"]) > 0.0:
			state.fuel_avg_cost = cfg.wholesale()
		state.fuel_l = clampf(float(g["fuel_end"]), 0.0, Economy.tank_capacity(state, cfg))
		state.add_stat("wages_paid", float(g["costs"]))
	var units: Array = r.get("stations", [])
	for i in mini(units.size(), state.stations.size()):
		var u: Dictionary = units[i]
		if u.is_empty():
			continue
		state.stations[i]["fuel_l"] = clampf(float(u["fuel_end"]), 0.0, float(u["capacity"]))
	state.add_stat("operating_costs", float(r["operating_costs"]))
	state.add_stat("station_revenue", float(r.get("station_revenue", 0.0)))
	var ind: Dictionary = r.get("industry", {})
	if not ind.is_empty():
		state.industry = ind["state"]
		if not ind.get("logistics", {}).is_empty():
			state.logistics = ind["logistics"]
		if not ind.get("stations", []).is_empty():
			state.stations.assign(ind["stations"])
		for key in ind["stats"]:
			if not key in TOTALS:
				state.add_stat(key, float(ind["stats"][key]))
	for key in r.get("empire", {}):
		state.set(key, r["empire"][key])
	state.add_stat("lifetime_revenue", float(r["revenue"]) + bonus)
	state.add_stat("lifetime_profit", float(r["profit"]) + bonus)
	state.add_stat("liters_sold", float(r["liters_sold"]))
	state.add_stat("customers_served", float(r["customers_served"]))
	state.add_stat("customers_lost", float(r["customers_lost"]))
	state.add_stat("fuel_purchased_l", float(r["fuel_bought_l"]))
	state.add_stat("fuel_purchase_spent", float(r["fuel_cost"]))
	state.add_stat("offline_revenue", float(r["revenue"]) + bonus)
	state.add_stat("offline_seconds", float(r["seconds"]))
	Research.advance(state, cfg, float(r["seconds"]))
	Market.advance(state, cfg, float(r["seconds"]))
	if not cfg.empire.is_empty():
		Clockwork.advance(state, cfg, float(r["seconds"]))
		Events.skip(state, float(r["seconds"]))
		r["news"] = Companies.advance(state, cfg, float(r["seconds"]))
		state.world["events"]["seq"] = int(state.world["events"]["seq"]) + r.get("events", []).size()
		StationManagers.work(state, cfg, float(r["seconds"]) / 60.0)
	# Cars that were waiting at the garage have long gone.
	state.sim["queue"] = []
	state.sim["serving"] = {}
