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


## Seconds until the next Monday, local time.
static func seconds_to_week_reset(now_unix: int, bias_min: int) -> int:
	return seconds_to_reset(now_unix, bias_min) + (6 - posmod(day_number(now_unix, bias_min) + 3, 7)) * 86400


## Weeks start on Monday (day 0 of unix time was a Thursday).
static func week_number(day: int) -> int:
	return floori((day + 3) / 7.0)


## Makes sure today's missions exist; returns true if a new day started.
static func ensure_today(state: GameState, cfg: GameConfig, bias_min: int) -> bool:
	var day := day_number(maxi(state.max_seen_unix, state.last_active_unix), bias_min)
	var fresh := _new_tasks(state, cfg, cfg.daily, state.daily, day)
	if not fresh.is_empty():
		state.daily = fresh
	return not fresh.is_empty()


## The same for this week's tasks.
static func ensure_week(state: GameState, cfg: GameConfig, bias_min: int) -> bool:
	var week := week_number(day_number(maxi(state.max_seen_unix, state.last_active_unix), bias_min))
	var fresh := _new_tasks(state, cfg, cfg.weekly, state.weekly, week)
	if not fresh.is_empty():
		state.weekly = fresh
	return not fresh.is_empty()


## A new task set for period `n`, or {} while the current one lasts.
static func _new_tasks(state: GameState, cfg: GameConfig, data: Dictionary, current: Dictionary, n: int) -> Dictionary:
	if data.is_empty() or (not current.is_empty() and int(current.get("day", -1)) >= n):
		return {}
	var templates: Array = data["templates"].filter(func(t: Dictionary) -> bool:
		return not t.has("feature") or Progression.has_feature(state, cfg, t["feature"]))
	var ids: Array = []
	for t in templates:
		ids.append(t["id"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(n)
	for i in range(ids.size() - 1, 0, -1):  # Fisher-Yates, seeded by the period
		var j := rng.randi_range(0, i)
		var tmp: Variant = ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	var picks := ids.slice(0, int(data["count"]))
	var baseline := {}
	for t in templates:
		if picks.has(t["id"]):
			baseline[t["stat"]] = state.stat(t["stat"])
	return {"day": n, "picks": picks, "baseline": baseline, "stage": state.stage, "claimed": []}


## The task set a template belongs to: weekly ids start with "w_", those of
## a season with "s_".
static func box(state: GameState, id: String) -> Dictionary:
	if id.begins_with("s_"):
		return state.season
	return state.weekly if id.begins_with("w_") else state.daily


static func template(cfg: GameConfig, id: String) -> Dictionary:
	for t in cfg.daily.get("templates", []) + cfg.weekly.get("templates", []):
		if t["id"] == id:
			return t
	if id.begins_with("s_"):
		for s in cfg.seasons:
			for t in s["templates"]:
				if t["id"] == id:
					return t
	return {}


static func _by_stage(values: Array, stage: int) -> float:
	return float(values[clampi(stage - 1, 0, values.size() - 1)])


## Target and reward are fixed for the day by the stage when it started.
static func target(state: GameState, t: Dictionary) -> float:
	return _by_stage(t["target"], int(box(state, t["id"]).get("stage", 1)))


static func reward(state: GameState, t: Dictionary) -> float:
	return _by_stage(t["reward"], int(box(state, t["id"]).get("stage", 1)))


static func progress(state: GameState, t: Dictionary) -> float:
	var base := float(box(state, t["id"]).get("baseline", {}).get(t["stat"], state.stat(t["stat"])))
	return maxf(0.0, state.stat(t["stat"]) - base)


static func is_complete(state: GameState, t: Dictionary) -> bool:
	return progress(state, t) >= target(state, t) - Economy.EPS


static func is_claimed(state: GameState, id: String) -> bool:
	return id in box(state, id).get("claimed", [])


static func todays(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	return _picked(cfg, state.daily)


static func this_week(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	return _picked(cfg, state.weekly)


static func _picked(cfg: GameConfig, tasks: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in tasks.get("picks", []):
		var t := template(cfg, id)
		if not t.is_empty():
			out.append(t)
	return out


static func claimable_count(state: GameState, cfg: GameConfig) -> int:
	var n := 0
	for t in todays(state, cfg) + this_week(state, cfg) + Season.tasks(state, cfg):
		if not is_claimed(state, t["id"]) and is_complete(state, t):
			n += 1
	return n + int(Season.check_chest(state, cfg) == Season.R_OK)


## Returns {ok, reason, cash}.
static func claim(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	if (id.begins_with("s_") and not Season.is_running(state)) or not id in box(state, id).get("picks", []) or template(cfg, id).is_empty():
		return {"ok": false, "reason": R_UNKNOWN, "cash": 0.0}
	if is_claimed(state, id):
		return {"ok": false, "reason": R_CLAIMED, "cash": 0.0}
	var t := template(cfg, id)
	if not is_complete(state, t):
		return {"ok": false, "reason": R_NOT_DONE, "cash": 0.0}
	var cash := reward(state, t)
	box(state, id)["claimed"].append(id)
	Economy.add_cash(state, cash)
	state.add_stat({"w_": "weekly_claimed", "s_": "season_claimed"}.get(id.left(2), "daily_claimed"), 1.0)
	Missions.pay_extras(state, t)
	state.add_stat("mission_rewards", cash)
	return {"ok": true, "reason": R_OK, "cash": cash}
