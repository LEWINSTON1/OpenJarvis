class_name Business
extends RefCounted
## The whole company at a glance: every enterprise with its profit and
## costs, totals, capitalization, the production chain. Also the step that
## runs all systems added in 1.0, live and offline.

const CATEGORIES: Array[String] = ["stations", "service", "fields", "warehouses", "refineries", "transport", "offices"]
const KIND_CATEGORY := {"station": "stations", "cafe": "service", "warehouse": "warehouses", "depot": "transport", "rig": "fields",
	"refinery": "refineries", "terminal": "transport", "office": "offices"}


## Advances staff, cafe, service area, cities, loans, stakes and reputation by
## dt seconds. Returns the revenue.
static func step(state: GameState, cfg: GameConfig, dt: float, with_cities: bool = true) -> float:
	if cfg.empire.is_empty() or not is_finite(dt) or dt <= 0.0:
		return 0.0
	Personnel.step(state, cfg, dt)
	var revenue := Cafe.step(state, cfg, dt) + Sites.step(state, cfg, dt) + Companies.step(state, cfg, dt)
	if with_cities:
		revenue += Cities.step(state, cfg, dt)
	Finance.step(state, dt)
	Brand.step(state, cfg, dt)
	return revenue


## Garage profit per minute with fuel in the tank.
static func garage_profit(state: GameState, cfg: GameConfig) -> float:
	var per_min := 60.0 / maxf(Economy.arrival_interval(state, cfg), Economy.service_time(state, cfg)) * Economy.average_demand(cfg)
	return per_min * (Economy.retail_price(cfg) - cfg.num("wholesale_price_per_l")) - (Staff.wage_per_second(cfg) * 60.0 if Staff.is_hired(state, cfg) else 0.0)


## Every enterprise: {category, icon, name_key, city (name key or ""), level,
## profit, costs, staff, condition, status, target: [screen, ...]}.
static func enterprises(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append(_row("stations", "garage", "ENT_GARAGE", garage_profit(state, cfg), Staff.wage_per_second(cfg) * 60.0 if Staff.is_hired(state, cfg) else 0.0,
		Upgrades.level(state, "dispenser_speed") + 1, 1 + Upgrades.level(state, "fuel_attendant"), "ok" if state.fuel_l >= 1.0 else "no_fuel", ["home"]))
	for i in state.stations.size():
		var st := state.stations[i]
		var lv := 1
		for u in st["levels"]:
			lv += int(st["levels"][u])
		out.append(_row("stations", "station", Stations.type_def(cfg, st).get("name_key", ""), Stations.profit_per_minute(cfg, st),
			Stations.operating_cost_per_second(cfg, st) * 60.0, lv, Stations.pumps(cfg, st) + 1, st.get("status", "ok"), ["stations"]))
	if Cafe.level(state) > 0:
		var f := Cafe.flow(state, cfg)
		out.append(_row("service", "cafe", "FEAT_CAFE", f["profit"], f["wages"] + f["upkeep"], Cafe.level(state),
			Personnel.list(state).filter(func(p: Dictionary) -> bool: return Personnel.role_def(cfg, p["role"]).get("scope", "") == "cafe").size(),
			"ok" if f["rate"] > 0.0 else "no_goods", ["cafe"]))
	for s in Sites.all(cfg):
		if Sites.level(state, s["id"]) > 0:
			var f := Sites.flow(state, cfg, s["id"])
			out.append(_row("service", s["icon"], s["name_key"], f["profit"], f["costs"], Sites.level(state, s["id"]), Sites.workers(state, s["id"]),
				"ok" if state.sites[s["id"]]["open"] else "no_cash", ["home", s["id"]]))
	var ind := state.industry
	for f in ind["fields"]:
		var ft := cfg.get_field_type(f["type"])
		var rate := 0.0
		var lv := 1
		for w in f["wells"]:
			rate += Industry.well_rate(cfg, ft, w)
			lv += int(w)
		var costs: float = f["wells"].size() * float(ft.get("well_cost_per_min", 0.0)) * cfg.cost_factor(["running_costs", "production_costs"])
		out.append(_row("fields", "pumpjack", ft.get("name_key", ""), rate * 60.0 * Industry.price(cfg, "crude") - costs, costs, lv, f["wells"].size() * 2,
			ind["status"]["wells"] if not f["wells"].is_empty() else "idle", ["industry"]))
	if Industry.refinery_built(state):
		var refined := minf(Industry.crude_rate(state, cfg), Industry.refinery_capacity(state, cfg)) * 60.0
		var costs := Industry.refinery_cost_per_second(cfg) * 60.0
		var lv := 1
		for u in ind["refinery"]["levels"]:
			lv += int(ind["refinery"]["levels"][u])
		out.append(_row("refineries", "refinery", "FEAT_REFINERY", refined * (Industry.refined_value_per_bbl(state, cfg) - Industry.price(cfg, "crude")) - costs,
			costs, lv, 10, ind["status"]["refinery"], ["industry"]))
	if not Logistics.trucks(state).is_empty():
		var costs := Logistics.cost_per_second(state, cfg) * 60.0
		out.append(_row("transport", "truck", "ENT_FLEET", -costs, costs, int(state.logistics["depot_level"]) + 1, Logistics.trucks(state).size(),
			state.logistics["status"], ["industry"]))
	for id in state.cities:
		var f := Cities.flow(state, cfg, id)
		var list := Cities.objects(state, id)
		for i in list.size():
			var o: Dictionary = list[i]
			var k := Cities.kind_def(cfg, o["kind"])
			if k.is_empty():
				continue
			var r := _row(KIND_CATEGORY.get(o["kind"], "offices"), k["icon"], "KIND_" + str(o["kind"]).to_upper(), f["objects"][i]["profit"], f["objects"][i]["costs"],
				int(o["level"]), int(k["staff"]) + int(o["level"]) - 1, "ok" if o["open"] else "no_cash", ["map", id, i])
			r["city"] = Cities.get_def(cfg, id)["name_key"]
			r["condition"] = float(o["condition"])
			out.append(r)
	return out


static func _row(category: String, icon: String, name_key: String, profit: float, costs: float, level: int, staff: int, status: String, target: Array) -> Dictionary:
	return {"category": category, "icon": icon, "name_key": name_key, "city": "", "profit": profit, "costs": costs, "level": level,
		"staff": staff, "condition": 1.0, "status": status, "target": target}


static func enterprise_count(state: GameState, _cfg: GameConfig = null) -> int:
	return 1 + state.stations.size() + mini(1, Cafe.level(state)) + state.sites.size() + state.industry["fields"].size() \
		+ int(Industry.refinery_built(state)) + int(not Logistics.trucks(state).is_empty()) + Cities.count(state)


## Expected profit per minute of everything, after salaries of the company's
## staff, loan payments and with dividends.
static func total_profit(state: GameState, cfg: GameConfig) -> float:
	var total := garage_profit(state, cfg)
	for st in state.stations:
		total += Stations.profit_per_minute(cfg, st)
	if not cfg.industry.is_empty():
		total += Industry.profit_per_minute(state, cfg)
	if not cfg.logistics.is_empty():
		total -= Logistics.cost_per_second(state, cfg) * 60.0
	if cfg.empire.is_empty():
		return total
	if Cafe.level(state) > 0:
		total += Cafe.flow(state, cfg)["profit"]
	for id in state.sites:
		if not Sites.get_def(cfg, id).is_empty():
			total += Sites.flow(state, cfg, id)["profit"]
	for id in state.cities:
		total += Cities.flow(state, cfg, id)["profit"]
	return total - Personnel.salaries_per_minute(state, cfg, "company") - Finance.payments_per_minute(state) + Companies.dividends_per_minute(state, cfg)


## Records the best results so far (long-term goals read them).
static func record_bests(state: GameState, cfg: GameConfig) -> void:
	_best(state, "best_capitalization", capitalization(state, cfg))
	if state.cities.is_empty():
		return
	_best(state, "best_total_share", Companies.total_share(state, cfg))
	var led := 0
	for id in state.cities:
		_best(state, "best_city_share", Cities.share(state, cfg, id, Cities.objects(state, id)))
		led += int(Companies.leader(state, cfg, id) == "you")
	_best(state, "cities_led", float(led))


static func _best(state: GameState, key: String, value: float) -> void:
	state.stats[key] = maxf(state.stat(key), value)


## What the company is worth: cash, land and buildings, an hour of profit,
## less its debts.
static func capitalization(state: GameState, cfg: GameConfig) -> float:
	var v := state.cash
	for st in state.stations:
		v += float(Stations.type_def(cfg, st).get("price", 0.0)) * 1.5
	for i in range(1, Cafe.level(state) + 1):
		v += float(Cafe.level_def(cfg, i)["cost"]) * 0.7
	for id in state.sites:
		v += float(Sites.get_def(cfg, id).get("build_cost", 0.0)) * Sites.level(state, id)
	for f in state.industry["fields"]:
		v += float(cfg.get_field_type(f["type"]).get("price", 0.0)) + float(cfg.get_field_type(f["type"]).get("well_cost", 0.0)) * f["wells"].size()
	if Industry.refinery_built(state):
		v += cfg.ind_sub("refinery", "build_cost") * 2.0
	v += Logistics.trucks(state).size() * cfg.log_sub("truck", "price")
	for id in state.cities:
		for o in Cities.objects(state, id):
			v += Cities.object_value(cfg, id, o)
	for id in state.companies["list"].keys() + state.companies["targets"].keys():
		var r := Companies.rec(state, id)
		if not r["owned"] and float(r["stake"]) > 0.0:
			v += Deals.info(state, cfg, id)["value"] * float(r["stake"])
	return maxf(0.0, v + maxf(0.0, total_profit(state, cfg)) * 120.0 - Finance.debt(state))


## The way of the fuel, step by step, with amounts per minute:
## [{id, icon, name_key, value, unit: bbl|l|usd, open}]. The Industry screen
## draws it; new steps (1.2) only need to be added here.
static func chain(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var oil := Progression.has_feature(state, cfg, "oil")
	var ref := Industry.refinery_built(state)
	var fleet := not Logistics.trucks(state).is_empty()
	var rigs := 0.0
	var city_l := 0.0
	for id in state.cities:
		var f := Cities.flow(state, cfg, id)
		rigs += f["crude"]
		city_l += f["liters"]
	var crude := Industry.crude_rate(state, cfg) * 60.0 + rigs
	var refined := minf(crude, Industry.refinery_capacity(state, cfg) * 60.0) if ref else 0.0
	var y := Industry.yields(state, cfg)
	var station_l := 0.0
	var own_l := 0.0
	for st in state.stations:
		var l := Stations.liters_per_second(cfg, st) * 60.0
		station_l += l
		if Stations.own_supply(st):
			own_l += l
	var garage_l := 60.0 / maxf(Economy.arrival_interval(state, cfg), Economy.service_time(state, cfg)) * Economy.average_demand(cfg)
	out.append({"id": "buy", "icon": "cash", "name_key": "CHAIN_BUY", "value": garage_l + station_l - own_l + city_l, "unit": "l", "open": true})
	out.append({"id": "wells", "icon": "pumpjack", "name_key": "CHAIN_WELLS", "value": crude, "unit": "bbl", "open": oil})
	out.append({"id": "crude", "icon": "barrel", "name_key": "CHAIN_CRUDE", "value": float(state.industry["crude_bbl"]), "unit": "bbl_stock", "open": oil})
	out.append({"id": "refine", "icon": "refinery", "name_key": "CHAIN_REFINE", "value": refined, "unit": "bbl", "open": ref})
	out.append({"id": "products", "icon": "gasoline", "name_key": "CHAIN_PRODUCTS", "value": refined * cfg.ind("liters_per_barrel") * (y[0] + y[1]), "unit": "l", "open": ref})
	out.append({"id": "trucks", "icon": "truck", "name_key": "CHAIN_TRUCKS", "value": Logistics.fleet_capacity(state, cfg), "unit": "l_stock", "open": fleet})
	out.append({"id": "own", "icon": "station", "name_key": "CHAIN_OWN", "value": own_l, "unit": "l", "open": fleet and own_l > 0.0, "off": fleet})
	out.append({"id": "sales", "icon": "car", "name_key": "CHAIN_SALES", "value": garage_l + station_l + city_l, "unit": "l", "open": true})
	return out
