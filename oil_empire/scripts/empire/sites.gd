class_name Sites
extends RefCounted
## Objects of the service area by the garage (sites.json): shop, car wash,
## truck parking, service centre, hotel, EV chargers. Each has its own
## level, workers, customers, income and costs.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_LOCKED := "stage_locked"
const R_REPUTATION := "low_reputation"
const R_MAX := "max_level"
const R_FULL := "staff_full"
const R_NO_CASH := Economy.R_NO_CASH


static func empty() -> Dictionary:
	return {}


static func parse(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for id in raw:
			if raw[id] is Dictionary:
				var lv := maxi(0, int(SafeParse.num(raw[id].get("level"))))
				if lv > 0:
					out[str(id)] = {"level": lv, "workers": clampi(int(SafeParse.num(raw[id].get("workers"))), 0, lv + 1), "open": true}
	return out


static func all(cfg: GameConfig) -> Array:
	return cfg.emp("sites").get("sites", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(all(cfg), id)


static func level(state: GameState, id: String) -> int:
	return int(state.sites.get(id, {}).get("level", 0))


static func workers(state: GameState, id: String) -> int:
	return int(state.sites.get(id, {}).get("workers", 0))


static func places(state: GameState, id: String) -> int:
	return level(state, id) + 1 if level(state, id) > 0 else 0


static func cost(state: GameState, cfg: GameConfig, id: String) -> float:
	var d := get_def(cfg, id)
	return Economy.upgrade_cost(float(d["build_cost"]), float(d["growth"]), level(state, id))


## Hiring costs half an hour of the wage in advance.
static func hire_cost(cfg: GameConfig, id: String) -> float:
	return float(get_def(cfg, id)["wage"]) * 30.0


static func check_upgrade(state: GameState, cfg: GameConfig, id: String) -> String:
	var d := get_def(cfg, id)
	if d.is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, d["feature"]):
		return R_LOCKED
	if level(state, id) == 0 and Brand.reputation(state) < float(d["min_reputation"]):
		return R_REPUTATION
	if level(state, id) >= int(cfg.emp("sites")["max_level"]):
		return R_MAX
	return R_OK if state.cash + Economy.EPS >= cost(state, cfg, id) else R_NO_CASH


## Builds the object (with its first worker) or raises its level.
static func upgrade(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_upgrade(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, cost(state, cfg, id))
	if level(state, id) == 0:
		state.sites[id] = {"level": 1, "workers": 1, "open": true}
		state.add_stat("objects_opened", 1.0)
	else:
		state.sites[id]["level"] = level(state, id) + 1
		state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK, "level": level(state, id)}


static func check_hire(state: GameState, cfg: GameConfig, id: String) -> String:
	if level(state, id) < 1:
		return R_UNKNOWN
	if workers(state, id) >= places(state, id):
		return R_FULL
	return R_OK if state.cash + Economy.EPS >= hire_cost(cfg, id) else R_NO_CASH


static func hire(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_hire(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, hire_cost(cfg, id))
	state.sites[id]["workers"] = workers(state, id) + 1
	return {"ok": true, "reason": R_OK}


static func dismiss(state: GameState, id: String) -> bool:
	if workers(state, id) < 1:
		return false
	state.sites[id]["workers"] = workers(state, id) - 1
	return true


## One steady minute: {demand, capacity, served, revenue, goods, costs, profit}.
## `over` previews other values: {"level": n, "workers": n}.
static func flow(state: GameState, cfg: GameConfig, id: String, over: Dictionary = {}) -> Dictionary:
	var d := get_def(cfg, id)
	var lv := int(over.get("level", level(state, id)))
	var men := int(over.get("workers", workers(state, id)))
	var out := {"demand": 0.0, "capacity": 0.0, "served": 0.0, "revenue": 0.0, "goods": 0.0, "costs": 0.0, "profit": 0.0}
	if lv < 1:
		return out
	out["demand"] = float(d["customers"]) * (1.0 + float(cfg.emp("sites")["per_level"]) * (lv - 1)) * (1.0 + cfg.mod("demand"))
	out["capacity"] = men * float(d["per_worker"])
	out["served"] = minf(out["demand"], out["capacity"])
	out["revenue"] = out["served"] * float(d["ticket"]) * (1.0 + cfg.mod("revenue"))
	out["goods"] = out["served"] * float(d["unit_cost"])
	out["costs"] = (men * float(d["wage"]) + float(d["upkeep"]) * lv) * cfg.cost_factor(["running_costs"])
	out["profit"] = out["revenue"] - out["goods"] - out["costs"]
	return out


static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	var revenue := 0.0
	var minutes := dt / 60.0
	for id in state.sites:
		if get_def(cfg, id).is_empty():
			continue
		var f := flow(state, cfg, id)
		var out_of_pocket: float = (f["costs"] + f["goods"]) * minutes
		state.sites[id]["open"] = Economy.spend(state, out_of_pocket)
		if not state.sites[id]["open"]:
			continue
		state.add_stat("operating_costs", f["costs"] * minutes)
		Economy.add_cash(state, f["revenue"] * minutes)
		state.add_stat("lifetime_revenue", f["revenue"] * minutes)
		state.add_stat("lifetime_profit", (f["revenue"] - f["goods"]) * minutes)
		state.add_stat("site_revenue", f["revenue"] * minutes)
		state.add_stat("site_served", f["served"] * minutes)
		revenue += f["revenue"] * minutes
	return revenue
