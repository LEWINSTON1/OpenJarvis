class_name Cities
extends RefCounted
## The world map (cities.json): cities to open, land to buy, enterprises to
## build in them. State: {city id: {plots, objects: [...]}}; an object is
## {kind, level, condition 0..1, name_key, open}.
##
## Fuel sales compete for the city's demand:
##   my pull    = sum(station strength) * customer demand modifiers * office
##   share      = my pull / (my pull + rivals' pull + locals)
##   liters/min = city demand * share, at most what the stations can pump
## Rivals' pull comes from Companies, so buying a rival or undercutting it
## changes the share, and a rival that grows takes customers away.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_LOCKED := "stage_locked"
const R_LEVEL := "level_locked"
const R_OWNED := "already_owned"
const R_NO_LAND := "no_land"
const R_LAND_MAX := "land_max"
const R_MAX := "max_level"
const R_NO_CASH := Economy.R_NO_CASH


static func empty() -> Dictionary:
	return {}


static func parse(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for id in raw:
			if not raw[id] is Dictionary:
				continue
			var c := {"plots": maxi(0, int(SafeParse.num(raw[id].get("plots")))), "objects": []}
			for o in SafeParse.dicts(raw[id].get("objects")):
				if o.get("kind") is String:
					c["objects"].append(new_object(o["kind"], maxi(1, int(SafeParse.num(o.get("level"), 1.0))),
						SafeParse.num(o.get("condition"), 1.0, 0.1, 1.0), str(o.get("name_key", ""))))
			out[str(id)] = c
	return out


static func new_object(kind: String, level: int = 1, condition: float = 1.0, name_key: String = "") -> Dictionary:
	return {"kind": kind, "level": level, "condition": condition, "name_key": name_key, "open": true}


static func all(cfg: GameConfig) -> Array:
	return cfg.emp("cities").get("cities", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(all(cfg), id)


static func kinds(cfg: GameConfig) -> Array:
	return cfg.emp("cities").get("kinds", [])


static func kind_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(kinds(cfg), id)


static func type_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(cfg.emp("cities").get("types", []), id)


static func is_open(state: GameState, id: String) -> bool:
	return state.cities.has(id)


static func objects(state: GameState, id: String) -> Array:
	return state.cities.get(id, {}).get("objects", [])


static func count(state: GameState, kind: String = "") -> int:
	var n := 0
	for id in state.cities:
		for o in objects(state, id):
			if kind.is_empty() or o["kind"] == kind:
				n += 1
	return n


# --- Opening, land, building -------------------------------------------------

static func check_open(state: GameState, cfg: GameConfig, id: String) -> String:
	var d := get_def(cfg, id)
	if d.is_empty():
		return R_UNKNOWN
	if is_open(state, id):
		return R_OWNED
	if not Progression.has_feature(state, cfg, "map") or (d["country"] != "home" and not Progression.has_feature(state, cfg, "international")):
		return R_LOCKED
	if Player.level(state) < int(d["level"]):
		return R_LEVEL
	return R_OK if state.cash + Economy.EPS >= float(d["open_cost"]) else R_NO_CASH


static func open(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_open(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, float(get_def(cfg, id)["open_cost"]))
	grant_open(state, cfg, id)
	return {"ok": true, "reason": R_OK}


static func grant_open(state: GameState, cfg: GameConfig, id: String) -> void:
	if is_open(state, id):
		return
	state.cities[id] = {"plots": 0, "objects": []}
	state.add_stat("cities_opened", 1.0)
	state.add_stat("objects_opened", 1.0)
	if get_def(cfg, id)["country"] != "home":
		state.add_stat("countries_opened", 1.0)


static func plots(state: GameState, id: String) -> int:
	return int(state.cities.get(id, {}).get("plots", 0))


static func free_plots(state: GameState, id: String) -> int:
	return maxi(0, plots(state, id) - objects(state, id).size())


static func land_price(state: GameState, cfg: GameConfig, id: String) -> float:
	return roundf(float(get_def(cfg, id)["land_price"]) * (1.0 + 0.5 * plots(state, id)) * cfg.cost_factor(["build_costs"]))


static func check_land(state: GameState, cfg: GameConfig, id: String) -> String:
	if not is_open(state, id):
		return R_LOCKED
	if plots(state, id) >= maxi(int(get_def(cfg, id)["plots"]), objects(state, id).size()):
		return R_LAND_MAX
	return R_OK if state.cash + Economy.EPS >= land_price(state, cfg, id) else R_NO_CASH


static func buy_land(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_land(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, land_price(state, cfg, id))
	state.cities[id]["plots"] = plots(state, id) + 1
	return {"ok": true, "reason": R_OK}


## Kinds that can stand in this city.
static func kinds_for(cfg: GameConfig, id: String) -> Array:
	var t: String = get_def(cfg, id).get("type", "")
	return kinds(cfg).filter(func(k: Dictionary) -> bool: return not k.has("types") or t in k["types"])


static func build_cost(cfg: GameConfig, id: String, kind: String) -> float:
	return roundf(float(kind_def(cfg, kind)["cost"]) * float(get_def(cfg, id)["build_mult"]) * cfg.cost_factor(["build_costs"]))


static func check_build(state: GameState, cfg: GameConfig, id: String, kind: String) -> String:
	var k := kind_def(cfg, kind)
	if k.is_empty() or get_def(cfg, id).is_empty() or not k in kinds_for(cfg, id):
		return R_UNKNOWN
	if not is_open(state, id) or (k.has("feature") and not Progression.has_feature(state, cfg, k["feature"])):
		return R_LOCKED
	if free_plots(state, id) < 1:
		return R_NO_LAND
	return R_OK if state.cash + Economy.EPS >= build_cost(cfg, id, kind) else R_NO_CASH


static func build(state: GameState, cfg: GameConfig, id: String, kind: String) -> Dictionary:
	var reason := check_build(state, cfg, id, kind)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, build_cost(cfg, id, kind))
	add_object(state, id, new_object(kind))
	Companies.note_growth(state, id)
	return {"ok": true, "reason": R_OK, "index": objects(state, id).size() - 1}


static func add_object(state: GameState, id: String, o: Dictionary) -> void:
	state.cities[id]["objects"].append(o)
	state.add_stat("objects_built", 1.0)
	state.add_stat("objects_opened", 1.0)
	if o["kind"] == "station":
		state.add_stat("city_stations", 1.0)


static func upgrade_cost(state: GameState, cfg: GameConfig, id: String, index: int) -> float:
	var o: Dictionary = objects(state, id)[index]
	var d := cfg.emp("cities")
	return Economy.upgrade_cost(build_cost(cfg, id, o["kind"]) * float(d["upgrade_factor"]), float(d["upgrade_growth"]), int(o["level"]))


static func check_upgrade(state: GameState, cfg: GameConfig, id: String, index: int) -> String:
	if index < 0 or index >= objects(state, id).size():
		return R_UNKNOWN
	if int(objects(state, id)[index]["level"]) >= int(cfg.emp("cities")["max_level"]):
		return R_MAX
	return R_OK if state.cash + Economy.EPS >= upgrade_cost(state, cfg, id, index) else R_NO_CASH


static func upgrade(state: GameState, cfg: GameConfig, id: String, index: int) -> Dictionary:
	var reason := check_upgrade(state, cfg, id, index)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, upgrade_cost(state, cfg, id, index))
	objects(state, id)[index]["level"] = int(objects(state, id)[index]["level"]) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK}


## Worn equipment (bought companies) can be repaired to 100 %.
static func repair_cost(cfg: GameConfig, id: String, o: Dictionary) -> float:
	return roundf(build_cost(cfg, id, o["kind"]) * size_factor(cfg, o) * (1.0 - float(o["condition"])) * 0.5)


static func repair(state: GameState, cfg: GameConfig, id: String, index: int) -> Dictionary:
	if index < 0 or index >= objects(state, id).size() or float(objects(state, id)[index]["condition"]) >= 0.999:
		return {"ok": false, "reason": R_UNKNOWN}
	if not Economy.spend(state, repair_cost(cfg, id, objects(state, id)[index])):
		return {"ok": false, "reason": R_NO_CASH}
	objects(state, id)[index]["condition"] = 1.0
	return {"ok": true, "reason": R_OK}


## What an object is worth (sale, exchange, capitalization).
static func object_value(cfg: GameConfig, id: String, o: Dictionary) -> float:
	return roundf((build_cost(cfg, id, o["kind"]) * size_factor(cfg, o) + float(get_def(cfg, id)["land_price"])) * (0.4 + 0.6 * float(o["condition"])))


# --- One steady minute --------------------------------------------------------

static func size_factor(cfg: GameConfig, o: Dictionary) -> float:
	return 1.0 + float(cfg.emp("cities")["per_level"]) * (int(o["level"]) - 1)


static func strength(cfg: GameConfig, o: Dictionary) -> float:
	return size_factor(cfg, o) * float(o["condition"])


## Liters a minute a station of this level can pump, in used condition.
static func station_capacity(cfg: GameConfig, id: String, level: int) -> float:
	var o := new_object("station", clampi(level, 1, int(cfg.emp("cities")["max_level"])), 0.8)
	return float(kind_def(cfg, "station")["capacity_l"]) * strength(cfg, o) * float(get_def(cfg, id)["build_mult"])


## Fuel demand of the city now, liters per minute (a local event can raise it).
static func demand(state: GameState, cfg: GameConfig, id: String) -> float:
	return float(get_def(cfg, id)["demand_l_min"]) * (1.0 + Events.city_demand(state, cfg, id))


static func my_pull(state: GameState, cfg: GameConfig, id: String, objs: Array) -> float:
	var stations := 0.0
	var office := 0.0
	for o in objs:
		if o["kind"] == "station" and o["open"]:
			stations += strength(cfg, o)
		elif o["kind"] == "office" and o["open"]:
			office += float(kind_def(cfg, "office")["pull"]) * strength(cfg, o)
	return stations * (1.0 + cfg.mod("demand")) * (1.0 + cfg.mod("city_income")) * (1.0 + office)


static func share(state: GameState, cfg: GameConfig, id: String, objs: Array) -> float:
	var mine := my_pull(state, cfg, id, objs)
	if mine <= 0.0:
		return 0.0
	return mine / (mine + Companies.pull(state, cfg, id) + float(cfg.emp("cities")["locals_pull"]))


## Everything the player's enterprises in a city do in a minute:
## {share, demand, liters, revenue, goods, costs, crude, profit, objects:
##  [{revenue, goods, costs, crude, profit}]}. `objs` previews other objects.
static func flow(state: GameState, cfg: GameConfig, id: String, objs: Variant = null) -> Dictionary:
	var list: Array = objects(state, id) if objs == null else objs
	var out := {"share": 0.0, "demand": demand(state, cfg, id), "liters": 0.0, "revenue": 0.0, "goods": 0.0, "costs": 0.0,
		"crude": 0.0, "profit": 0.0, "objects": []}
	if list.is_empty():
		return out
	var d := get_def(cfg, id)
	var mult := float(d["build_mult"])
	var trade := 1.0 + float(d["trade"])
	var income := (1.0 + cfg.mod("revenue")) * (1.0 + cfg.mod("city_income"))
	out["share"] = share(state, cfg, id, list)
	var total_strength := 0.0
	var discount := 0.0
	for o in list:
		if o["kind"] == "station" and o["open"]:
			total_strength += strength(cfg, o)
		elif o["kind"] == "warehouse" and o["open"]:
			discount += float(kind_def(cfg, "warehouse")["fuel_discount"]) * strength(cfg, o)
	discount = minf(discount, 0.3)
	var pump_price := (float(d["price_per_l"]) + float(d["diesel_share"]) * float(cfg.emp("cities")["diesel_bonus"])) \
		* (1.0 + cfg.mod("price_ratio")) * (1.0 + cfg.mod("revenue"))
	var buy := cfg.wholesale() * (1.0 - discount)
	var size_k := pow(float(d["population_k"]) / 40.0, 0.2)
	for o in list:
		var k := kind_def(cfg, o["kind"])
		var r := {"revenue": 0.0, "goods": 0.0, "costs": 0.0, "crude": 0.0, "liters": 0.0, "profit": 0.0}
		out["objects"].append(r)
		if k.is_empty():
			continue
		var s := strength(cfg, o)
		r["costs"] = float(k["cost_min"]) * size_factor(cfg, o) * mult * cfg.cost_factor(["running_costs"])
		if o["kind"] == "station" and total_strength > 0.0:
			r["liters"] = minf(out["demand"] * out["share"] * s / total_strength, float(k["capacity_l"]) * s * mult * (1.0 + cfg.mod("service_speed")))
			r["revenue"] = r["liters"] * pump_price
			r["goods"] = r["liters"] * buy
		elif o["kind"] == "rig":
			r["crude"] = float(k["crude_bbl"]) * s * float(d["oil"]) * (1.0 + cfg.mod("well_output"))
		elif k.has("income"):
			var local := size_k if o["kind"] == "cafe" else trade
			r["revenue"] = float(k["income"]) * s * mult * local * income
		r["profit"] = r["revenue"] - r["goods"] - r["costs"] + r["crude"] * Industry.price(cfg, "crude")
		for key in ["revenue", "goods", "costs", "crude", "liters", "profit"]:
			out[key] += r[key]
	return out


## Extra profit per minute if one more object of `kind` stood in the city.
static func build_gain(state: GameState, cfg: GameConfig, id: String, kind: String) -> float:
	var more := objects(state, id).duplicate()
	more.append(new_object(kind))
	return flow(state, cfg, id, more)["profit"] - flow(state, cfg, id)["profit"]


static func upgrade_gain(state: GameState, cfg: GameConfig, id: String, index: int) -> float:
	var other := objects(state, id).duplicate(true)
	other[index]["level"] = int(other[index]["level"]) + 1
	return flow(state, cfg, id, other)["profit"] - flow(state, cfg, id)["profit"]


## Company-wide effects of warehouses, offices and terminals.
static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for id in state.cities:
		for o in objects(state, id):
			var k := kind_def(cfg, o["kind"])
			if k.is_empty() or not o["open"]:
				continue
			var s := strength(cfg, o)
			if k.has("storage"):
				Bonuses.add(out, "storage", float(k["storage"]) * s)
			if k.has("contract"):
				Bonuses.add(out, "contract_price", float(k["contract"]) * s)
			if k.has("export"):
				Bonuses.add(out, "market_gasoline", float(k["export"]) * s)
				Bonuses.add(out, "market_diesel", float(k["export"]) * s)
	return out


# --- Simulation ----------------------------------------------------------------

## Advances all cities by dt seconds. Returns revenue.
static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	var total := 0.0
	var minutes := dt / 60.0
	for id in state.cities:
		if objects(state, id).is_empty() or get_def(cfg, id).is_empty():
			continue
		var f := flow(state, cfg, id)
		var spend: float = (f["costs"] + f["goods"]) * minutes
		# The day's takings pay the day's bills; only a loss needs cash.
		var earned: float = f["revenue"] * minutes
		var ok := state.cash + earned + Economy.EPS >= spend
		for o in objects(state, id):
			o["open"] = ok
		if not ok:
			continue
		Economy.add_cash(state, earned)
		Economy.spend(state, minf(spend, state.cash))
		var revenue := earned
		if f["crude"] > 0.0:
			# Rigs fill the crude storage; what does not fit is sold at once.
			var bbl: float = f["crude"] * minutes
			var fits := clampf(Industry.crude_capacity(state, cfg) - float(state.industry["crude_bbl"]), 0.0, bbl)
			state.industry["crude_bbl"] = float(state.industry["crude_bbl"]) + fits
			state.add_stat("crude_produced", bbl)
			var direct := (bbl - fits) * Industry.price(cfg, "crude")
			Economy.add_cash(state, direct)
			revenue += direct
		state.add_stat("operating_costs", f["costs"] * minutes)
		state.add_stat("lifetime_revenue", revenue)
		state.add_stat("lifetime_profit", revenue - f["goods"] * minutes)
		state.add_stat("city_revenue", revenue)
		state.add_stat("liters_sold", f["liters"] * minutes)
		state.add_stat("customers_served", f["liters"] * minutes / 30.0)
		total += revenue
	return total
