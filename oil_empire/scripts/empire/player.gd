class_name Player
extends RefCounted
## The player's level, experience, tokens and the story flags.
##
## XP is not counted: it is derived from lifetime statistics (levels.json,
## "sources") plus XP rewards. So it cannot be counted twice, offline time
## earns it like live play, and saves from before levels get a fair level.
## `level` is the highest level whose reward was paid.

static func empty() -> Dictionary:
	return {"level": 1, "bonus_xp": 0.0, "points": 0, "tokens": 0, "perks": [], "intro_done": false,
		"mark_promoted": false, "seen_features": [], "best_stage": 1}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	out["level"] = maxi(1, out["level"])
	for k in ["points", "tokens"]:
		out[k] = maxi(0, out[k])
	out["bonus_xp"] = maxf(0.0, out["bonus_xp"])
	out["best_stage"] = maxi(1, out["best_stage"])
	for k in ["perks", "seen_features"]:
		var clean := []
		for id in out[k]:
			if id is String and not clean.has(id):
				clean.append(id)
		out[k] = clean
	return out


static func level(state: GameState) -> int:
	return int(state.player.get("level", 1))


static func max_level(cfg: GameConfig) -> int:
	return int(cfg.emp("levels").get("max_level", 1))


## Total XP needed to reach level `lv`.
static func xp_for(cfg: GameConfig, lv: int) -> float:
	var d := cfg.emp("levels")
	var n := float(maxi(0, lv - 1))
	return float(d.get("quad", 0.0)) * n * n + float(d.get("lin", 0.0)) * n


static func xp(state: GameState, cfg: GameConfig) -> float:
	var total := float(state.player.get("bonus_xp", 0.0))
	for s in cfg.emp("levels").get("sources", []):
		total += float(s["weight"]) * pow(state.stat(s["stat"]), float(s["power"]))
	return total


static func add_xp(state: GameState, amount: float) -> void:
	if is_finite(amount) and amount > 0.0:
		state.player["bonus_xp"] = float(state.player["bonus_xp"]) + amount


## {current, needed, ratio} inside the present level.
static func progress(state: GameState, cfg: GameConfig) -> Dictionary:
	var lv := level(state)
	var from := xp_for(cfg, lv)
	var span := maxf(1.0, xp_for(cfg, lv + 1) - from)
	var have := clampf(xp(state, cfg) - from, 0.0, span)
	return {"current": have, "needed": span, "ratio": have / span if lv < max_level(cfg) else 1.0}


static func title_key(cfg: GameConfig, lv: int) -> String:
	var key := ""
	for t in cfg.emp("levels").get("titles", []):
		if int(t["level"]) <= lv:
			key = t["name_key"]
	return key


## Reward for reaching level `lv`: {cash, points, tokens}.
static func reward(cfg: GameConfig, lv: int) -> Dictionary:
	var r: Dictionary = cfg.emp("levels").get("reward", {})
	var every := int(r.get("tokens_every", 5))
	var fifth := every > 0 and lv % every == 0
	return {
		"cash": roundf(minf(float(r.get("cash", 0.0)) * pow(float(r.get("growth", 1.0)), lv - 2), float(r.get("cash_max", 0.0)))),
		"points": 2 if fifth else 1, "tokens": 1 if fifth else 0,
	}


## Raises the level as far as the XP allows and pays every level's reward.
## Returns {} or {from, to, cash, points, tokens, features: [ids]}.
static func check_level_up(state: GameState, cfg: GameConfig) -> Dictionary:
	if cfg.emp("levels").is_empty():
		return {}
	var from := level(state)
	var to := from
	var have := xp(state, cfg)
	while to < max_level(cfg) and have + Economy.EPS >= xp_for(cfg, to + 1):
		to += 1
	if to == from:
		return {}
	var out := {"from": from, "to": to, "cash": 0.0, "points": 0, "tokens": 0, "features": []}
	for lv in range(from + 1, to + 1):
		var r := reward(cfg, lv)
		for k in ["cash", "points", "tokens"]:
			out[k] += r[k]
	state.player["level"] = to
	state.player["points"] = int(state.player["points"]) + int(out["points"])
	state.player["tokens"] = int(state.player["tokens"]) + int(out["tokens"])
	Economy.add_cash(state, float(out["cash"]))
	for f in cfg.features():
		if int(f["level"]) > from and int(f["level"]) <= to:
			out["features"].append(f["id"])
	return out


static func spend_token(state: GameState) -> bool:
	if int(state.player["tokens"]) < 1:
		return false
	state.player["tokens"] = int(state.player["tokens"]) - 1
	return true


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	return {"revenue": (level(state) - 1) * float(cfg.emp("levels").get("reward", {}).get("bonus_revenue", 0.0))}


# --- Eras: the five big stages of the company -------------------------------

static func eras(cfg: GameConfig) -> Array:
	return cfg.emp("levels").get("eras", [])


static func era(state: GameState, cfg: GameConfig) -> int:
	var n := 1
	for e in eras(cfg):
		if not Conditions.all_met(state, e["conditions"]):
			break
		n = int(e["n"])
	return n


## Definition of era n, or {}.
static func era_def(cfg: GameConfig, n: int) -> Dictionary:
	for e in eras(cfg):
		if int(e["n"]) == n:
			return e
	return {}
