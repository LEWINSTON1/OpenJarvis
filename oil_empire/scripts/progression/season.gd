class_name Season
extends RefCounted
## Seasons by calendar date (data/missions/season.json): three tasks for a
## few weeks and a chest for all of them. The tasks follow the rules of
## Daily; state.season is a task set with "key" ("winter-2026") and "chest"
## (paid or not). The date is the latest the game has seen, so turning the
## clock back cannot start a season again.

const R_OK := ""
const R_NONE := "unknown"
const R_NOT_DONE := "not_done"
const R_CLAIMED := "already_claimed"


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return GameConfig.find(cfg.seasons, id)


## The season running on local date of `unix`: {def, key, days_left} or {}.
static func at(cfg: GameConfig, unix: int, bias_min: int) -> Dictionary:
	var local := unix + bias_min * 60
	var d := Time.get_datetime_dict_from_unix_time(local)
	for s in cfg.seasons:
		if not LiveEvents.is_on(s, d["month"], d["day"]):
			continue
		# A season over New Year belongs to the year it began in.
		var year: int = d["year"]
		var wraps: bool = LiveEvents._md(s["from"]) > LiveEvents._md(s["to"])
		if wraps and d["month"] * 100 + d["day"] <= LiveEvents._md(s["to"]):
			year -= 1
		var end_year := year + 1 if wraps else year
		var end := int(Time.get_unix_time_from_datetime_string("%04d-%sT00:00:00" % [end_year, s["to"]]))
		return {"def": s, "key": "%s-%d" % [s["id"], year], "days_left": floori(end / 86400.0) - floori(local / 86400.0) + 1}
	return {}


static func current(state: GameState, cfg: GameConfig, bias_min: int) -> Dictionary:
	return at(cfg, maxi(state.max_seen_unix, state.last_active_unix), bias_min)


## Starts the tasks of a new season, or puts an ended one away. Returns true
## when something changed.
static func ensure(state: GameState, cfg: GameConfig, bias_min: int) -> bool:
	var now := current(state, cfg, bias_min)
	if now.is_empty():
		if state.season.is_empty() or state.season.get("over", false):
			return false
		state.season["over"] = true
		return true
	if state.season.get("key", "") == now["key"]:
		return false
	var fresh := Daily._new_tasks(state, cfg, now["def"], {}, 0)
	fresh["key"] = now["key"]
	fresh["id"] = now["def"]["id"]
	fresh["chest"] = false
	fresh["over"] = false
	state.season = fresh
	return true


static func parse(raw: Variant) -> Dictionary:
	var out := GameState._parse_tasks(raw)
	if out.is_empty() or not raw.get("key") is String or not raw.get("id") is String:
		return {}
	out["key"] = raw["key"]
	out["id"] = raw["id"]
	out["chest"] = raw.get("chest") is bool and raw["chest"]
	out["over"] = raw.get("over") is bool and raw["over"]
	return out


static func is_running(state: GameState) -> bool:
	return not state.season.is_empty() and not state.season.get("over", false)


static func tasks(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	return Daily._picked(cfg, state.season) if is_running(state) else ([] as Array[Dictionary])


static func check_chest(state: GameState, cfg: GameConfig) -> String:
	if not is_running(state) or tasks(state, cfg).is_empty():
		return R_NONE
	if state.season["chest"]:
		return R_CLAIMED
	for t in tasks(state, cfg):
		if not Daily.is_complete(state, t):
			return R_NOT_DONE
	return R_OK


## Returns {ok, reason, xp, tokens}.
static func claim_chest(state: GameState, cfg: GameConfig) -> Dictionary:
	var reason := check_chest(state, cfg)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var c: Dictionary = get_def(cfg, state.season["id"])["chest"]
	state.season["chest"] = true
	Missions.pay_extras(state, c)
	return {"ok": true, "reason": R_OK, "xp": float(c["xp"]), "tokens": int(c["tokens"])}
