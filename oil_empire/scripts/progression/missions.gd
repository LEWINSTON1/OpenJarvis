class_name Missions
extends RefCounted
## Tutorial missions. Progress is read from the game state (stats, upgrade
## levels), never counted separately, so it cannot drift or double count.
## A reward can be claimed exactly once: the id is recorded in
## GameState.claimed_missions before the cash is paid.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NOT_DONE := "not_done"
const R_CLAIMED := "already_claimed"


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	for m in cfg.missions:
		if m["id"] == id:
			return m
	return {}


## Current value towards the target (not clamped).
static func progress(state: GameState, m: Dictionary) -> float:
	var c: Dictionary = m["condition"]
	match str(c["type"]):
		"stat":
			return state.stat(str(c["stat"]))
		"upgrade_level":
			return float(Upgrades.level(state, str(c["upgrade"])))
	return 0.0


static func target(m: Dictionary) -> float:
	return float(m["condition"]["target"])


static func is_complete(state: GameState, m: Dictionary) -> bool:
	return progress(state, m) >= target(m) - Economy.EPS


static func is_claimed(state: GameState, id: String) -> bool:
	return state.claimed_missions.has(id)


static func check_claim(state: GameState, cfg: GameConfig, id: String) -> String:
	var m := get_def(cfg, id)
	if m.is_empty():
		return R_UNKNOWN
	if is_claimed(state, id):
		return R_CLAIMED
	if not is_complete(state, m):
		return R_NOT_DONE
	return R_OK


## Pays the reward once. Returns {ok, reason, cash}.
static func claim(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_claim(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "cash": 0.0}
	var cash := float(get_def(cfg, id)["reward"]["cash"])
	state.claimed_missions.append(id)
	Economy.add_cash(state, cash)
	state.add_stat("missions_claimed", 1.0)
	state.add_stat("mission_rewards", cash)
	return {"ok": true, "reason": R_OK, "cash": cash}


## The first mission whose reward has not been collected, or {} when all are done.
static func current(state: GameState, cfg: GameConfig) -> Dictionary:
	for m in cfg.missions:
		if not is_claimed(state, m["id"]):
			return m
	return {}


static func claimable_count(state: GameState, cfg: GameConfig) -> int:
	var n := 0
	for m in cfg.missions:
		if not is_claimed(state, m["id"]) and is_complete(state, m):
			n += 1
	return n
