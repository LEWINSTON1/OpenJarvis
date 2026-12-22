class_name Upgrades
extends RefCounted
## Upgrade rules: pricing, prerequisites, purchase, and effect aggregation.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_MAX_LEVEL := "max_level"
const R_LOCKED := "locked"
const R_NO_CASH := "no_cash"
const R_LEVEL := "level_locked"


static func level(state: GameState, id: String) -> int:
	return int(state.upgrade_levels.get(id, 0))


static func max_level(cfg: GameConfig, id: String) -> int:
	return int(cfg.get_upgrade(id).get("max_level", 0))


## Player level the upgrade opens at.
static func min_level(cfg: GameConfig, id: String) -> int:
	return int(cfg.get_upgrade(id).get("min_level", 1)) if not cfg.empire.is_empty() else 1


static func is_maxed(state: GameState, cfg: GameConfig, id: String) -> bool:
	return level(state, id) >= max_level(cfg, id)


static func next_cost(state: GameState, cfg: GameConfig, id: String) -> float:
	var def := cfg.get_upgrade(id)
	if def.is_empty():
		return INF
	return Economy.upgrade_cost(float(def["base_cost"]), float(def["growth_rate"]), level(state, id))


## Returns the first unmet prerequisite as {upgrade, level}, or {} if all met.
static func unmet_prerequisite(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	for p in cfg.get_upgrade(id).get("prerequisites", []):
		if level(state, str(p["upgrade"])) < int(p["level"]):
			return p
	return {}


## Reason code why `id` cannot be bought now, or R_OK.
static func check(state: GameState, cfg: GameConfig, id: String) -> String:
	if not cfg.has_upgrade(id):
		return R_UNKNOWN
	if is_maxed(state, cfg, id):
		return R_MAX_LEVEL
	if Player.level(state) < min_level(cfg, id):
		return R_LEVEL
	if not unmet_prerequisite(state, cfg, id).is_empty():
		return R_LOCKED
	if state.cash + Economy.EPS < next_cost(state, cfg, id):
		return R_NO_CASH
	return R_OK


## Buys one level. Returns {ok, reason, level, cost}.
static func purchase(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "level": level(state, id), "cost": 0.0}
	var cost := next_cost(state, cfg, id)
	if not Economy.spend(state, cost):
		return {"ok": false, "reason": R_NO_CASH, "level": level(state, id), "cost": 0.0}
	var new_level := level(state, id) + 1
	state.upgrade_levels[id] = new_level
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK, "level": new_level, "cost": cost}


## Sum of per_level * level for every upgrade affecting `stat`.
## `level_override` lets the UI preview the value at another level:
## {"id": String, "level": int}.
static func effect_total(state: GameState, cfg: GameConfig, stat: String, level_override: Dictionary = {}) -> float:
	var total := 0.0
	for def in cfg.upgrades:
		var effect: Dictionary = def["effect"]
		if str(effect["stat"]) != stat:
			continue
		var id := str(def["id"])
		var lvl := level(state, id)
		if level_override.get("id", "") == id:
			lvl = int(level_override["level"])
		total += float(effect["per_level"]) * lvl
	return total
