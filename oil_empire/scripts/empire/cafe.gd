class_name Cafe
extends RefCounted
## The cafe by the garage (cafe.json): products with your own prices,
## ingredients that run out, people who serve, a queue, five sizes.
##
## flow() works out one steady minute from the present menu, prices, stock,
## staff and weather; step() books it for dt seconds. Both the screen and
## the simulation use flow(), so the profit shown is the profit earned.

const R_OK := ""
const R_LOCKED := "stage_locked"
const R_MAX := "max_level"
const R_NO_CASH := Economy.R_NO_CASH
const R_FULL := "no_space"
const R_UNKNOWN := "unknown"
const R_NO_PLOT := Land.R_NO_PLOT


static func empty() -> Dictionary:
	return {"level": 0, "prices": {}, "stock": {}, "auto": false, "queue": 0.0, "acc": 0.0}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	out["level"] = maxi(0, out["level"])
	out["queue"] = maxf(0.0, out["queue"])
	for box in ["prices", "stock"]:
		for k in out[box]:
			out[box][k] = SafeParse.num(out[box][k], 0.0, 0.0)
	return out


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("cafe")


static func level(state: GameState) -> int:
	return int(state.cafe.get("level", 0))


static func max_level(cfg: GameConfig) -> int:
	return data(cfg).get("levels", []).size()


static func level_def(cfg: GameConfig, lv: int) -> Dictionary:
	var l: Array = data(cfg).get("levels", [])
	return l[lv - 1] if lv >= 1 and lv <= l.size() else {}


static func products(cfg: GameConfig) -> Array:
	return data(cfg).get("products", [])


static func product(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(products(cfg), id)


static func menu(state: GameState, cfg: GameConfig) -> Array:
	return products(cfg).filter(func(p: Dictionary) -> bool: return int(p["level"]) <= level(state))


static func ingredients(cfg: GameConfig) -> Array:
	return data(cfg).get("ingredients", [])


## Ingredients the present menu uses.
static func used_ingredients(state: GameState, cfg: GameConfig) -> Array:
	var used := {}
	for p in menu(state, cfg):
		for i in p["recipe"]:
			used[i] = true
	return ingredients(cfg).filter(func(i: Dictionary) -> bool: return used.has(i["id"]))


static func unit_cost(cfg: GameConfig, p: Dictionary) -> float:
	var total := 0.0
	for i in p["recipe"]:
		total += float(p["recipe"][i]) * float(cfg.find(ingredients(cfg), i)["price"])
	return total


static func price(state: GameState, p: Dictionary) -> float:
	return float(p["price"]) * float(state.cafe["prices"].get(p["id"], 1.0))


## Sets a product's price as a ratio of the standard price.
static func set_price(state: GameState, cfg: GameConfig, id: String, ratio: float) -> bool:
	if product(cfg, id).is_empty() or not is_finite(ratio):
		return false
	var d := data(cfg)
	state.cafe["prices"][id] = snappedf(clampf(snappedf(ratio, float(d["price_step"])), float(d["price_min"]), float(d["price_max"])), 0.001)
	return true


# --- Building ---------------------------------------------------------------

## Price of the next size, for a new cafe with the land it still needs.
static func next_cost(state: GameState, cfg: GameConfig) -> float:
	return float(level_def(cfg, level(state) + 1).get("cost", 0.0)) + maxf(0.0, Land.land_cost(state, cfg, Land.CAFE))


static func check_upgrade(state: GameState, cfg: GameConfig) -> String:
	if not Progression.has_feature(state, cfg, "cafe"):
		return R_LOCKED
	if level(state) >= max_level(cfg):
		return R_MAX
	if Land.land_cost(state, cfg, Land.CAFE) < 0.0:
		return R_NO_PLOT
	if state.cash + Economy.EPS < next_cost(state, cfg):
		return R_NO_CASH
	return R_OK


## Opens the cafe or makes it one size bigger. New ingredients arrive with
## a first delivery.
static func upgrade(state: GameState, cfg: GameConfig, plot_id: String = "") -> Dictionary:
	var reason := check_upgrade(state, cfg)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, float(level_def(cfg, level(state) + 1)["cost"]))
	Land.settle(state, cfg, Land.CAFE, plot_id)
	state.cafe["level"] = level(state) + 1
	for i in used_ingredients(state, cfg):
		state.cafe["stock"][i["id"]] = maxf(stock(state, i["id"]), stock_capacity(state, cfg) * 0.5)
	if level(state) == 1:
		state.add_stat("cafes_opened", 1.0)
		state.add_stat("objects_opened", 1.0)
	else:
		state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK, "level": level(state)}


# --- Stock ------------------------------------------------------------------

static func stock(state: GameState, id: String) -> float:
	return float(state.cafe["stock"].get(id, 0.0))


static func stock_capacity(state: GameState, cfg: GameConfig) -> float:
	return float(level_def(cfg, level(state)).get("stock", 0.0))


## Money needed to fill the shelf of one ingredient ("" = all).
static func fill_cost(state: GameState, cfg: GameConfig, id: String = "", fee: float = 0.0) -> float:
	var total := 0.0
	for i in used_ingredients(state, cfg):
		if id.is_empty() or i["id"] == id:
			total += maxf(0.0, stock_capacity(state, cfg) - stock(state, i["id"])) * float(i["price"])
	return total * (1.0 + fee)


## Buys as much of the missing stock as the cash allows. Returns the cost.
static func fill(state: GameState, cfg: GameConfig, id: String = "", fee: float = 0.0) -> float:
	var need := fill_cost(state, cfg, id, fee)
	if need <= 0.0:
		return 0.0
	var part := clampf(state.cash / need, 0.0, 1.0)
	var cost := need * part
	if not Economy.spend(state, minf(cost, state.cash)):
		return 0.0
	for i in used_ingredients(state, cfg):
		if id.is_empty() or i["id"] == id:
			var have := stock(state, i["id"])
			state.cafe["stock"][i["id"]] = have + maxf(0.0, stock_capacity(state, cfg) - have) * part
	state.add_stat("cafe_supplies", cost)
	return cost


static func in_stock(state: GameState, p: Dictionary) -> bool:
	for i in p["recipe"]:
		if stock(state, i) + Economy.EPS < float(p["recipe"][i]):
			return false
	return true


# --- One steady minute ------------------------------------------------------

## Weather factor of a product's popularity.
static func taste(cfg: GameConfig, p: Dictionary) -> float:
	match str(p["temp"]):
		"hot":
			return maxf(0.1, 1.0 + cfg.mod("hot_drinks"))
		"cold":
			return maxf(0.1, 1.0 + cfg.mod("cold_drinks"))
	return 1.0


static func visitors_per_minute(state: GameState, cfg: GameConfig) -> float:
	if level(state) < 1:
		return 0.0
	var from_pumps := float(data(cfg)["garage_share"]) * 60.0 / Economy.arrival_interval(state, cfg)
	return float(level_def(cfg, level(state))["visitors"]) * (1.0 + cfg.mod("demand")) * (1.0 + cfg.mod("cafe_traffic")) + from_pumps


## {visitors, buyers, rate (served/min), lost, shares: {id: 0..1}, revenue,
##  goods, wages, upkeep, profit, limit: "" | barista | cook | cashier}
static func flow(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {"visitors": 0.0, "buyers": 0.0, "rate": 0.0, "lost": 0.0, "shares": {}, "revenue": 0.0, "goods": 0.0,
		"wages": 0.0, "upkeep": 0.0, "profit": 0.0, "limit": ""}
	if level(state) < 1:
		return out
	var d := data(cfg)
	var weights := {}
	var total := 0.0
	var standard := 0.0
	for p in menu(state, cfg):
		standard += float(p["popularity"])
		if in_stock(state, p):
			var w := float(p["popularity"]) * pow(float(p["price"]) / maxf(0.01, price(state, p)), float(d["elasticity"])) * taste(cfg, p)
			weights[p["id"]] = w
			total += w
	out["visitors"] = visitors_per_minute(state, cfg)
	out["wages"] = Personnel.salaries_per_minute(state, cfg, "cafe")
	out["upkeep"] = float(level_def(cfg, level(state))["upkeep"]) * cfg.cost_factor(["running_costs"])
	if total > 0.0:
		out["buyers"] = out["visitors"] * clampf(total / standard, 0.0, 1.2)
		# Seconds of work per visitor at each place.
		var drink := 0.0
		var food := 0.0
		for id in weights:
			var share: float = weights[id] / total
			out["shares"][id] = share
			var p := product(cfg, id)
			if p["kind"] == "food":
				food += share * float(p["prep_s"])
			else:
				drink += share * float(p["prep_s"])
			out["revenue"] += share * price(state, p) * (1.0 + cfg.mod("revenue"))
			out["goods"] += share * unit_cost(cfg, p)
		var helper := float(d["helper"])
		var speed := 60.0 * (1.0 + cfg.mod("cafe_speed"))
		var baristas := Personnel.work(state, cfg, "barista")
		var limits := {
			"barista": INF if drink <= 0.0 else (baristas + helper) * speed / drink,
			"cook": INF if food <= 0.0 else (Personnel.work(state, cfg, "cook") + helper) * speed / food,
			"cashier": (Personnel.work(state, cfg, "cashier") * 1.5 + baristas * 0.5 + helper) * speed / float(d["till_s"]),
		}
		out["rate"] = out["buyers"]
		for k in limits:
			if limits[k] < out["rate"]:
				out["rate"] = limits[k]
				out["limit"] = k
	out["lost"] = out["visitors"] - out["rate"]
	out["revenue"] *= out["rate"]
	out["goods"] *= out["rate"] * (1.0 + (float(d["restock_fee"]) if state.cafe["auto"] else 0.0))
	out["lost"] = maxf(0.0, out["lost"])
	out["profit"] = out["revenue"] - out["goods"] - out["wages"] - out["upkeep"]
	return out


## What the next level brings once it has goods and staff: 60 % of the new
## visitors served at the average margin, less upkeep and one more salary.
static func potential_gain(state: GameState, cfg: GameConfig) -> float:
	var next := level_def(cfg, level(state) + 1)
	if next.is_empty():
		return 0.0
	var margin := 0.0
	var weight := 0.0
	for p in data(cfg)["products"]:
		if int(p.get("level", 1)) <= level(state) + 1:
			margin += float(p["popularity"]) * (float(p["price"]) - unit_cost(cfg, p))
			weight += float(p["popularity"])
	var now := level_def(cfg, level(state)) if level(state) > 0 else {}
	var visitors := (float(next["visitors"]) - float(now.get("visitors", 0.0))) * (1.0 + cfg.mod("demand"))
	var upkeep := (float(next["upkeep"]) - float(now.get("upkeep", 0.0))) * cfg.cost_factor(["running_costs"])
	return visitors * 0.6 * margin / maxf(0.01, weight) - upkeep - float(Personnel.role_def(cfg, "barista").get("salary", 0.0))


## 0..1: how well the cafe serves (for reputation).
static func quality(state: GameState, cfg: GameConfig) -> float:
	var f := flow(state, cfg)
	if f["visitors"] <= 0.0:
		return 0.0
	return clampf(f["rate"] / f["visitors"], 0.0, 1.0) * (0.7 + 0.06 * level(state))


## A busy cafe brings people to the pumps too.
static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	return {"garage_traffic": level(state) * float(data(cfg).get("fuel_draw", 0.0))}


# --- Simulation -------------------------------------------------------------

## Advances the cafe by dt seconds. Returns revenue.
static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	if level(state) < 1 or dt <= 0.0:
		return 0.0
	var c := state.cafe
	var d := data(cfg)
	var minutes := dt / 60.0
	if c["auto"]:
		for i in used_ingredients(state, cfg):
			if stock(state, i["id"]) < stock_capacity(state, cfg) * float(d["restock_below"]):
				fill(state, cfg, i["id"], float(d["restock_fee"]))
	var f := flow(state, cfg)
	var upkeep: float = f["upkeep"] * minutes
	if not Economy.spend(state, upkeep):
		return 0.0
	state.add_stat("operating_costs", upkeep)
	# Queue: people wait when it is busy, those above the limit leave.
	var limit_rate: float = f["rate"] if f["limit"] != "" else INF
	var waiting: float = float(c["queue"]) + f["buyers"] * minutes
	var served: float = minf(waiting, limit_rate * minutes)
	var rest := waiting - served
	var room := float(level_def(cfg, level(state))["queue"])
	c["queue"] = minf(rest, room)
	state.add_stat("cafe_lost", maxf(0.0, rest - room) + maxf(0.0, f["visitors"] - f["buyers"]) * minutes)
	if served <= 0.0:
		return 0.0
	var revenue := 0.0
	var goods := 0.0
	var units := 0.0
	for id in f["shares"]:
		var p := product(cfg, id)
		var n: float = served * f["shares"][id]
		for i in p["recipe"]:
			n = minf(n, stock(state, i) / float(p["recipe"][i]))
		for i in p["recipe"]:
			c["stock"][i] = maxf(0.0, stock(state, i) - n * float(p["recipe"][i]))
		revenue += n * price(state, p) * (1.0 + cfg.mod("revenue"))
		goods += n * unit_cost(cfg, p)
		units += n
	Economy.add_cash(state, revenue)
	state.add_stat("cafe_revenue", revenue)
	state.add_stat("cafe_served", units)
	state.add_stat("lifetime_revenue", revenue)
	state.add_stat("lifetime_profit", revenue - goods)
	return revenue
