class_name Boosts
extends RefCounted
## Temporary bonuses and the daily gift (data/empire/boosts.json).
##
## A boost runs only while the game is open: it is not counted while the
## player is away, and it does not raise offline income. Gifts come once per
## calendar day in a circle of seven; a missed day loses nothing.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NO_TOKENS := "no_tokens"
const R_TAKEN := "gift_taken"


static func empty() -> Dictionary:
	return {"active": {}, "gift_day": -1, "gift_n": 0}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	var clean := {}
	for id in out["active"]:
		var left := SafeParse.num(out["active"][id], 0.0, 0.0, 86400.0)
		if left > 0.0:
			clean[id] = left
	out["active"] = clean
	out["gift_n"] = maxi(0, out["gift_n"])
	return out


static func all(cfg: GameConfig) -> Array:
	return cfg.emp("boosts").get("boosts", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return GameConfig.find(all(cfg), id)


static func left(state: GameState, id: String) -> float:
	return float(state.boosts["active"].get(id, 0.0))


## Starts a boost or makes a running one longer (up to the maximum).
static func start(state: GameState, cfg: GameConfig, id: String) -> bool:
	var d := get_def(cfg, id)
	if d.is_empty():
		return false
	state.boosts["active"][id] = minf(left(state, id) + float(d["seconds"]), float(cfg.emp("boosts")["max_seconds"]))
	return true


static func check_buy(state: GameState, cfg: GameConfig, id: String) -> String:
	var d := get_def(cfg, id)
	if d.is_empty():
		return R_UNKNOWN
	return R_OK if int(state.player["tokens"]) >= int(d["tokens"]) else R_NO_TOKENS


static func buy(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_buy(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	state.player["tokens"] = int(state.player["tokens"]) - int(get_def(cfg, id)["tokens"])
	start(state, cfg, id)
	return {"ok": true, "reason": R_OK}


## Runs the clocks; returns the ids that ended.
static func step(state: GameState, dt: float) -> Array[String]:
	var ended: Array[String] = []
	for id in state.boosts["active"].keys():
		state.boosts["active"][id] = left(state, id) - dt
		if left(state, id) <= 0.0:
			state.boosts["active"].erase(id)
			ended.append(id)
	return ended


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for id in state.boosts["active"]:
		var d := get_def(cfg, id)
		if not d.is_empty():
			Bonuses.add(out, d["stat"], float(d["value"]))
	return out


# --- Daily gift -------------------------------------------------------------------

static func gifts(cfg: GameConfig) -> Array:
	return cfg.emp("boosts").get("gifts", [])


## Today's place in the circle, 0..6.
static func gift_index(state: GameState, cfg: GameConfig) -> int:
	return int(state.boosts["gift_n"]) % maxi(1, gifts(cfg).size())


static func can_take_gift(state: GameState, cfg: GameConfig, today: int) -> bool:
	return not gifts(cfg).is_empty() and today > int(state.boosts["gift_day"])


## What gift number `i` gives at the player's present level.
static func gift_reward(state: GameState, cfg: GameConfig, i: int) -> Dictionary:
	var g: Dictionary = gifts(cfg)[i]
	var base := maxf(60.0, float(Player.reward(cfg, Player.level(state) + 1)["cash"]))
	return {"cash": roundf(base * float(g.get("cash", 0.0))), "xp": float(g.get("xp", 0.0)), "tokens": int(g.get("tokens", 0)), "boost": str(g.get("boost", ""))}


## Returns {ok, reason, cash, xp, tokens, boost, day}.
static func take_gift(state: GameState, cfg: GameConfig, today: int) -> Dictionary:
	if not can_take_gift(state, cfg, today):
		return {"ok": false, "reason": R_TAKEN}
	var i := gift_index(state, cfg)
	var r := gift_reward(state, cfg, i)
	state.boosts["gift_day"] = today
	state.boosts["gift_n"] = int(state.boosts["gift_n"]) + 1
	Economy.add_cash(state, r["cash"])
	Missions.pay_extras(state, r)
	if r["boost"] != "":
		start(state, cfg, r["boost"])
	r.merge({"ok": true, "reason": R_OK, "day": i + 1})
	return r
