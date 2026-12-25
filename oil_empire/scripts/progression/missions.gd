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

## Where a mission or an achievement stands. This is the only place that
## decides it: cards, badges, notices and claim() all ask status().
enum State {
	LOCKED,      ## the level is missing and other requirements are open too
	IN_PROGRESS, ## the level is there, something else is not done yet
	WAIT_LEVEL,  ## everything is done except the player level
	READY,       ## every requirement is met, the reward can be taken
	CLAIMED,     ## the reward was taken
}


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


## Every requirement: the player level (if any), the condition and "also".
static func requirements(m: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if int(m.get("level", 1)) > 1:
		out.append({"type": "level", "target": int(m["level"])})
	out.append(m["condition"])
	for c in m.get("also", []):
		out.append(c)
	return out


## {state, parts: [{cond, value, target, met}], ratio 0..1}. `ratio` is the
## average of the parts and reaches 1 only when all of them are met.
static func status(state: GameState, m: Dictionary) -> Dictionary:
	var parts: Array[Dictionary] = []
	var level_met := true
	var rest_met := true
	var ratio := 0.0
	for c in requirements(m):
		var met := Conditions.is_met(state, c)
		var need := Conditions.target(c)
		var have := Conditions.progress(state, c)
		parts.append({"cond": c, "value": have, "target": need, "met": met})
		ratio += 1.0 if met else clampf(have / maxf(need, Economy.EPS), 0.0, 0.99)
		if not met:
			if c["type"] == "level":
				level_met = false
			else:
				rest_met = false
	var s := State.READY
	if is_claimed(state, str(m["id"])):
		s = State.CLAIMED
	elif not level_met:
		s = State.WAIT_LEVEL if rest_met else State.LOCKED
	elif not rest_met:
		s = State.IN_PROGRESS
	return {"state": s, "parts": parts, "ratio": ratio / parts.size()}


## Every requirement is met (whether or not the reward was taken).
static func is_complete(state: GameState, m: Dictionary) -> bool:
	return Conditions.all_met(state, requirements(m))


## Achievements earned: finished now, or finished and paid before.
static func earned_count(state: GameState, cfg: GameConfig) -> int:
	return cfg.achievements.filter(func(a: Dictionary) -> bool: return is_claimed(state, a["id"]) or is_complete(state, a)).size()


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


## Achievements that became ready since they were last announced; marks them
## seen. One that was announced but is not ready (its requirements changed, or
## a prestige took the stage back) is announced again when it really is.
static func newly_unlocked_achievements(state: GameState, cfg: GameConfig) -> Array[String]:
	var out: Array[String] = []
	for a in cfg.achievements:
		var id: String = a["id"]
		var done := is_complete(state, a)
		if state.seen_achievements.has(id):
			if not done and not is_claimed(state, id):
				state.seen_achievements.erase(id)
		elif done:
			state.seen_achievements.append(id)
			out.append(id)
	return out
