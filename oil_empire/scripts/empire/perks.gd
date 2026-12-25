class_name Perks
extends RefCounted
## Skill tree bought with development points (perks.json).

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_OWNED := "already_done"
const R_LEVEL := "level_locked"
const R_REQUIRES := "locked"
const R_POINTS := "no_points"


static func all(cfg: GameConfig) -> Array:
	return cfg.emp("perks").get("perks", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(all(cfg), id)


static func owned(state: GameState, id: String) -> bool:
	return state.player["perks"].has(id)


static func check(state: GameState, cfg: GameConfig, id: String) -> String:
	var d := get_def(cfg, id)
	if d.is_empty():
		return R_UNKNOWN
	if owned(state, id):
		return R_OWNED
	if Player.level(state) < int(d["level"]):
		return R_LEVEL
	for q in d["requires"]:
		if not owned(state, q):
			return R_REQUIRES
	if int(state.player["points"]) < int(d["cost"]):
		return R_POINTS
	return R_OK


static func buy(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	state.player["points"] = int(state.player["points"]) - int(get_def(cfg, id)["cost"])
	state.player["perks"].append(id)
	return {"ok": true, "reason": R_OK}


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for id in state.player.get("perks", []):
		var d := get_def(cfg, id)
		if not d.is_empty():
			Bonuses.add(out, d["effect"]["stat"], float(d["effect"]["value"]))
	return out
