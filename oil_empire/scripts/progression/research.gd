class_name Research
extends RefCounted
## Research tree (data/research/research.json). One project at a time: it
## is paid when started and completes after time_s of game time (offline
## time counts too). Completed projects add their effect to the modifiers
## (GameConfig.mod) that Stations, Industry, Logistics and Economy read.
## Research survives a prestige.

const R_OK := ""
const R_STAGE := "stage_locked"
const R_UNKNOWN := "unknown"
const R_DONE := "already_done"
const R_BUSY := "research_busy"
const R_REQUIRES := "locked"
const R_NO_CASH := Economy.R_NO_CASH


static func empty() -> Dictionary:
	return {"done": [], "current": "", "left_s": 0.0}


static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	if raw.get("done") is Array:
		for id in raw["done"]:
			if id is String and not out["done"].has(id):
				out["done"].append(id)
	if raw.get("current") is String:
		out["current"] = raw["current"]
		var left: Variant = raw.get("left_s")
		out["left_s"] = maxf(0.0, float(left)) if (left is float or left is int) and is_finite(float(left)) else 0.0
	return out


static func is_done(state: GameState, id: String) -> bool:
	return state.research["done"].has(id)


static func current(state: GameState) -> String:
	return str(state.research["current"])


## 0..1 progress of the current project.
static func progress(state: GameState, cfg: GameConfig) -> float:
	var def := cfg.get_research(current(state))
	if def.is_empty():
		return 0.0
	return clampf(1.0 - float(state.research["left_s"]) / float(def["time_s"]), 0.0, 1.0)


static func check_start(state: GameState, cfg: GameConfig, id: String) -> String:
	var def := cfg.get_research(id)
	if def.is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, "research") or state.stage < int(def["stage"]):
		return R_STAGE
	if is_done(state, id):
		return R_DONE
	if not current(state).is_empty():
		return R_BUSY
	for req in def.get("requires", []):
		if not is_done(state, str(req)):
			return R_REQUIRES
	if state.cash + Economy.EPS < float(def["cost"]):
		return R_NO_CASH
	return R_OK


static func start(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_start(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var def := cfg.get_research(id)
	Economy.spend(state, float(def["cost"]))
	state.research["current"] = id
	state.research["left_s"] = float(def["time_s"])
	return {"ok": true, "reason": R_OK}


## Runs the current project for `seconds`. Returns the id completed, or "".
static func advance(state: GameState, cfg: GameConfig, seconds: float) -> String:
	var id := current(state)
	if id.is_empty() or not is_finite(seconds) or seconds <= 0.0:
		return ""
	if cfg.get_research(id).is_empty():
		state.research["current"] = ""  # project removed from the data
		return ""
	state.research["left_s"] = float(state.research["left_s"]) - seconds
	if float(state.research["left_s"]) > Economy.EPS:
		return ""
	state.research["current"] = ""
	state.research["left_s"] = 0.0
	if not is_done(state, id):
		state.research["done"].append(id)
		state.add_stat("research_completed", 1.0)
	return id


## Summed effects of completed projects plus the reputation bonus.
static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for id in state.research.get("done", []):
		var def := cfg.get_research(str(id))
		if def.is_empty():
			continue
		var stat := str(def["effect"]["stat"])
		out[stat] = float(out.get(stat, 0.0)) + float(def["effect"]["value"])
	var rep := Prestige.revenue_bonus(state, cfg)
	if rep > 0.0:
		out["revenue"] = float(out.get("revenue", 0.0)) + rep
	return out
