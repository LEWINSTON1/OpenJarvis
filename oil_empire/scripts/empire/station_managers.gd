class_name StationManagers
extends RefCounted
## A manager for a single station (staff.json "station_manager"): brings
## customers, gains experience by working, and - when told to - improves the
## station alone, spending at most a share of the company's cash per step.
## A station dictionary holds manager {} or {name, level, xp} and "auto".

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NO_CASH := Economy.R_NO_CASH
const R_LOCKED := "stage_locked"


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("staff").get("station_manager", {})


static func parse(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not raw.has("level"):
		return {}
	return {"name": maxi(1, int(SafeParse.num(raw.get("name"), 1.0))), "level": clampi(int(SafeParse.num(raw.get("level"), 1.0)), 1, 10),
		"xp": SafeParse.num(raw.get("xp"), 0.0, 0.0)}


static func of(station: Dictionary) -> Dictionary:
	return station.get("manager", {})


static func traffic(cfg: GameConfig, station: Dictionary) -> float:
	var m := of(station)
	if m.is_empty() or data(cfg).is_empty():
		return 0.0
	return float(data(cfg)["traffic"]) + float(data(cfg)["traffic_per_level"]) * (int(m["level"]) - 1)


static func _price(cfg: GameConfig, station: Dictionary) -> float:
	return float(Stations.type_def(cfg, station).get("price", 0.0))


static func hire_cost(cfg: GameConfig, station: Dictionary) -> float:
	return roundf(_price(cfg, station) * float(data(cfg).get("hire_factor", 0.0)))


## Salary per minute, part of the station's running costs.
static func salary(cfg: GameConfig, station: Dictionary) -> float:
	var m := of(station)
	if m.is_empty() or data(cfg).is_empty():
		return 0.0
	return _price(cfg, station) * float(data(cfg)["salary_factor"]) * (1.0 + 0.15 * (int(m["level"]) - 1)) * cfg.cost_factor(["salary_costs"])


static func check_hire(state: GameState, cfg: GameConfig, index: int) -> String:
	if index < 0 or index >= state.stations.size() or data(cfg).is_empty() or not of(state.stations[index]).is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, "staff"):
		return R_LOCKED
	return R_OK if state.cash + Economy.EPS >= hire_cost(cfg, state.stations[index]) else R_NO_CASH


static func hire(state: GameState, cfg: GameConfig, index: int) -> Dictionary:
	var reason := check_hire(state, cfg, index)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var st := state.stations[index]
	Economy.spend(state, hire_cost(cfg, st))
	var names := int(cfg.emp("staff").get("names", 2)) - 1
	st["manager"] = {"name": 1 + (hash(str(st["type"])) + int(state.stat("staff_hired")) * 5) % names, "level": 1, "xp": 0.0}
	state.add_stat("staff_hired", 1.0)
	state.add_stat("station_managers", 1.0)
	return {"ok": true, "reason": R_OK}


static func dismiss(state: GameState, index: int) -> bool:
	if index < 0 or index >= state.stations.size() or of(state.stations[index]).is_empty():
		return false
	state.stations[index]["manager"] = {}
	state.stations[index]["auto"] = false
	return true


static func xp_needed(cfg: GameConfig, m: Dictionary) -> float:
	return float(data(cfg)["xp_per_level"]) * int(m["level"])


## Experience by minutes worked; a closed station teaches nothing.
static func work(state: GameState, cfg: GameConfig, minutes: float) -> void:
	if data(cfg).is_empty():
		return
	for st in state.stations:
		var m := of(st)
		if m.is_empty() or st.get("status", "ok") != Stations.STATUS_OK:
			continue
		m["xp"] = float(m["xp"]) + minutes * (1.0 + cfg.mod("staff_xp"))
		while int(m["level"]) < int(data(cfg)["max_level"]) and float(m["xp"]) >= xp_needed(cfg, m):
			m["xp"] = float(m["xp"]) - xp_needed(cfg, m)
			m["level"] = int(m["level"]) + 1


## The upgrade that pays back soonest: {id, cost, gain} or {}.
static func best_upgrade(cfg: GameConfig, station: Dictionary) -> Dictionary:
	var best := {}
	var now := Stations.profit_per_minute(cfg, station)
	for u in cfg.station_upgrades():
		if Stations.is_maxed(cfg, station, u["id"]):
			continue
		var gain := Stations.profit_per_minute(cfg, station, {"id": u["id"], "level": Stations.level(station, u["id"]) + 1}) - now
		var cost := Stations.upgrade_cost(cfg, station, u["id"])
		if gain > 0.0 and (best.is_empty() or cost / gain < float(best["cost"]) / float(best["gain"])):
			best = {"id": u["id"], "cost": cost, "gain": gain}
	return best


## One round of the managers who may spend. Returns [{index, id, level, cost}].
static func auto_step(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if data(cfg).is_empty():
		return out
	for i in state.stations.size():
		var st := state.stations[i]
		if of(st).is_empty() or not st.get("auto", false):
			continue
		var u := best_upgrade(cfg, st)
		if u.is_empty() or float(u["cost"]) > state.cash * float(data(cfg)["budget"]):
			continue
		var r := Stations.upgrade(state, cfg, i, u["id"])
		if r["ok"]:
			out.append({"index": i, "id": u["id"], "level": r["level"], "cost": r["cost"]})
	return out
