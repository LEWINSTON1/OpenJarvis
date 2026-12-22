class_name Daily
extends RefCounted
## Daily missions. Each calendar day (device local time) `count` templates
## are chosen deterministically from the day number; progress is how much a
## stat grew since the day's missions were created; each reward can be
## claimed once per day.
##
## Clock safety: the day is taken from the latest time the game has seen
## (GameState.max_seen_unix), so setting the clock back never starts a
## "new" day or repeats one. Moving it forward can only bring the next set
## early, and offline credit for that jump is still capped.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NOT_DONE := "not_done"
const R_CLAIMED := "already_claimed"


## Local calendar day number for a unix time. `bias_min` = minutes east of UTC.
static func day_number(unix: int, bias_min: int) -> int:
	return floori(float(unix + bias_min * 60) / 86400.0)


static func local_bias_minutes() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0))


## Seconds until the next local midnight (for the "resets in" label).
static func seconds_to_reset(now_unix: int, bias_min: int) -> int:
	var local := now_unix + bias_min * 60
	return 86400 - posmod(local, 86400)


## Makes sure today's missions exist; returns true if a new day started.
static func ensure_today(state: GameState, cfg: GameConfig, bias_min: int) -> bool:
	if cfg.daily.is_empty():
		return false
	var day := day_number(maxi(state.max_seen_unix, state.last_active_unix), bias_min)
	if not state.daily.is_empty() and int(state.daily.get("day", -1)) >= day:
		return false
	var templates: Array = cfg.daily["templates"]
	var ids: Array = []
	for t in templates:
		ids.append(t["id"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(day)
	for i in range(ids.size() - 1, 0, -1):  # Fisher-Yates, seeded by the day
		var j := rng.randi_range(0, i)
		var tmp: Variant = ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	var picks := ids.slice(0, int(cfg.daily["count"]))
	var baseline := {}
	for t in templates:
		if picks.has(t["id"]):
			baseline[t["stat"]] = state.stat(t["stat"])
	state.daily = {"day": day, "picks": picks, "baseline": baseline, "stage": state.stage, "claimed": []}
	return true


static func template(cfg: GameConfig, id: String) -> Dictionary:
	for t in cfg.daily.get("templates", []):
		if t["id"] == id:
			return t
	return {}


static func _by_stage(values: Array, stage: int) -> float:
	return float(values[clampi(stage - 1, 0, values.size() - 1)])


## Target and reward are fixed for the day by the stage when it started.
static func target(state: GameState, t: Dictionary) -> float:
	return _by_stage(t["target"], int(state.daily.get("stage", 1)))


static func reward(state: GameState, t: Dictionary) -> float:
	return _by_stage(t["reward"], int(state.daily.get("stage", 1)))


static func progress(state: GameState, t: Dictionary) -> float:
	var base := float(state.daily.get("baseline", {}).get(t["stat"], state.stat(t["stat"])))
	return maxf(0.0, state.stat(t["stat"]) - base)


static func is_complete(state: GameState, t: Dictionary) -> bool:
	return progress(state, t) >= target(state, t) - Economy.EPS


static func is_claimed(state: GameState, id: String) -> bool:
	return id in state.daily.get("claimed", [])


static func todays(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in state.daily.get("picks", []):
		var t := template(cfg, id)
		if not t.is_empty():
			out.append(t)
	return out


static func claimable_count(state: GameState, cfg: GameConfig) -> int:
	var n := 0
	for t in todays(state, cfg):
		if not is_claimed(state, t["id"]) and is_complete(state, t):
			n += 1
	return n


## Returns {ok, reason, cash}.
static func claim(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	if not id in state.daily.get("picks", []) or template(cfg, id).is_empty():
		return {"ok": false, "reason": R_UNKNOWN, "cash": 0.0}
	if is_claimed(state, id):
		return {"ok": false, "reason": R_CLAIMED, "cash": 0.0}
	var t := template(cfg, id)
	if not is_complete(state, t):
		return {"ok": false, "reason": R_NOT_DONE, "cash": 0.0}
	var cash := reward(state, t)
	state.daily["claimed"].append(id)
	Economy.add_cash(state, cash)
	state.add_stat("daily_claimed", 1.0)
	state.add_stat("mission_rewards", cash)
	return {"ok": true, "reason": R_OK, "cash": cash}
