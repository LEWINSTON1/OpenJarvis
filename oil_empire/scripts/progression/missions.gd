class_name Missions
extends RefCounted
## Tutorial missions and achievements. Progress is read from the game state (stats, upgrade
## levels), never counted separately, so it cannot drift or double count.
## A reward can be claimed exactly once: the id is recorded in
## GameState.claimed_missions before the cash is paid.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NOT_DONE := "not_done"
const R_CLAIMED := "already_claimed"


## Tutorial mission or achievement by id (they share one id space).
static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	for m in cfg.missions:
		if m["id"] == id:
			return m
	return cfg.get_achievement(id)


## Current value towards the target (not clamped).
static func progress(state: GameState, m: Dictionary) -> float:
	return Conditions.progress(state, m["condition"])


static func target(m: Dictionary) -> float:
	return Conditions.target(m["condition"])


static func is_complete(state: GameState, m: Dictionary) -> bool:
	return Conditions.is_met(state, m["condition"])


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
	pay_extras(state, get_def(cfg, id)["reward"])
	return {"ok": true, "reason": R_OK, "cash": cash}


## XP and tokens of a reward. (A permanent "bonus" needs no payment: Bonuses
## reads it from the claimed goals.)
static func pay_extras(state: GameState, reward: Dictionary) -> void:
	Player.add_xp(state, float(reward.get("xp", 0.0)))
	state.player["tokens"] = int(state.player["tokens"]) + int(reward.get("tokens", 0))


## The first mission whose reward has not been collected, or {} when all are done.
static func current(state: GameState, cfg: GameConfig) -> Dictionary:
	for m in cfg.missions:
		if not is_claimed(state, m["id"]):
			return m
	return {}


static func claimable_count(state: GameState, cfg: GameConfig) -> int:
	var n := 0
	for m in cfg.missions + cfg.achievements:
		if not is_claimed(state, m["id"]) and is_complete(state, m):
			n += 1
	return n


## Achievements completed since they were last announced; marks them seen.
static func newly_unlocked_achievements(state: GameState, cfg: GameConfig) -> Array[String]:
	var out: Array[String] = []
	for a in cfg.achievements:
		var id: String = a["id"]
		if not state.seen_achievements.has(id) and is_complete(state, a):
			state.seen_achievements.append(id)
			out.append(id)
	return out
