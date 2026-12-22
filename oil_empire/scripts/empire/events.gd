class_name Events
extends RefCounted
## Random events (events.json): they last a while, change the economy
## through modifiers, and some ask the player to decide. One decision waits
## at a time; without an answer the last option (do nothing) applies.
##
## State (state.world.events): seq, next_in, active [{id, option, left,
## total, city}], pending {} or {id, left, cost, liters, city}.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NO_CASH := Economy.R_NO_CASH
const R_NO_STOCK := "no_stock"


static func empty() -> Dictionary:
	return {"seq": 0, "next_in": -1.0, "active": [], "pending": {}}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	out["active"] = SafeParse.dicts(out["active"]).filter(func(a: Dictionary) -> bool:
		return a.get("id") is String and SafeParse.num(a.get("left")) > 0.0)
	if not out["pending"].is_empty() and not out["pending"].get("id") is String:
		out["pending"] = {}
	return out


static func all(cfg: GameConfig) -> Array:
	return cfg.emp("events").get("events", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return cfg.find(all(cfg), id)


static func active(state: GameState) -> Array:
	return state.world.get("events", {}).get("active", [])


static func pending(state: GameState) -> Dictionary:
	return state.world.get("events", {}).get("pending", {})


static func _mods(cfg: GameConfig, a: Dictionary) -> Dictionary:
	var d := get_def(cfg, a["id"])
	if d.has("options"):
		return cfg.find(d["options"], str(a.get("option", ""))).get("mods", {})
	return d.get("mods", {})


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	var out := {}
	for a in active(state):
		var m := _mods(cfg, a)
		for k in m:
			if k != "city_demand":  # works in one city only, see city_demand()
				Bonuses.add(out, k, float(m[k]))
	return out


static func city_demand(state: GameState, cfg: GameConfig, city: String) -> float:
	var total := 0.0
	for a in active(state):
		if str(a.get("city", "")) == city:
			total += float(_mods(cfg, a).get("city_demand", 0.0))
	return total


## Runs the timers. Returns what happened: [{type: started | ended | asked |
## expired, id}].
static func step(state: GameState, cfg: GameConfig, dt: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := cfg.emp("events")
	if d.is_empty():
		return out
	var ev: Dictionary = state.world["events"]
	for a in active(state).duplicate():
		a["left"] = float(a["left"]) - dt
		if float(a["left"]) <= 0.0:
			active(state).erase(a)
			out.append({"type": "ended", "id": a["id"]})
	if not pending(state).is_empty():
		ev["pending"]["left"] = float(ev["pending"]["left"]) - dt
		if float(ev["pending"]["left"]) <= 0.0:
			var id: String = ev["pending"]["id"]
			var opts: Array = get_def(cfg, id).get("options", [])
			if opts.is_empty():
				ev["pending"] = {}
			else:
				decide(state, cfg, opts[-1]["id"])
			out.append({"type": "expired", "id": id})
	if not Progression.has_feature(state, cfg, "events"):
		return out
	if float(ev["next_in"]) < 0.0:
		ev["next_in"] = float(d["first_s"])
	ev["next_in"] = float(ev["next_in"]) - dt
	if float(ev["next_in"]) <= 0.0 and pending(state).is_empty():
		var id := pick(state, cfg)
		ev["seq"] = int(ev["seq"]) + 1
		var span: Array = d["interval_s"]
		ev["next_in"] = lerpf(span[0], span[1], Market.noise(41, int(ev["seq"])) * 0.5 + 0.5)
		if not id.is_empty():
			out.append({"type": start(state, cfg, id), "id": id})
	return out


## The next event: weighted, only what fits the company, never the same twice
## in a row while it is still running.
static func pick(state: GameState, cfg: GameConfig) -> String:
	var list: Array = []
	var total := 0.0
	for e in all(cfg):
		if Player.level(state) < int(e["level"]) or (e.get("needs", "") == "city" and state.cities.is_empty()):
			continue
		if active(state).any(func(a: Dictionary) -> bool: return a["id"] == e["id"]):
			continue
		list.append(e)
		total += float(e["weight"])
	var x := (Market.noise(67, int(state.world["events"]["seq"]) + 1) * 0.5 + 0.5) * total
	for e in list:
		x -= float(e["weight"])
		if x <= 0.0:
			return e["id"]
	return ""


## Starts event `id`; one with options waits for a decision. Returns "started"
## or "asked".
static func start(state: GameState, cfg: GameConfig, id: String) -> String:
	var d := get_def(cfg, id)
	var city := ""
	if d.get("needs", "") == "city" and not state.cities.is_empty():
		city = state.cities.keys()[int(state.world["events"]["seq"]) % state.cities.size()]
	if not d.has("options"):
		active(state).append({"id": id, "option": "", "left": float(d["duration_s"]), "total": float(d["duration_s"]), "city": city})
		return "started"
	var p := {"id": id, "left": float(cfg.emp("events")["decide_s"]), "cost": 0.0, "liters": 0.0, "city": city}
	for o in d["options"]:
		if o.has("cost_min"):
			p["cost"] = roundf(maxf(float(cfg.emp("events")["cost_floor"]), float(o["cost_min"]) * Business.total_profit(state, cfg)))
		if o.has("fuel_l"):
			p["liters"] = maxf(float(o["fuel_l"]), floorf(Economy.tank_capacity(state, cfg) * 0.05) * 10.0)
	state.world["events"]["pending"] = p
	return "asked"


static func check_decide(state: GameState, cfg: GameConfig, option: String) -> String:
	var p := pending(state)
	if p.is_empty():
		return R_UNKNOWN
	var o := cfg.find(get_def(cfg, p["id"]).get("options", []), option)
	if o.is_empty():
		return R_UNKNOWN
	if o.has("cost_min") and state.cash + Economy.EPS < float(p["cost"]):
		return R_NO_CASH
	if o.has("fuel_l") and state.fuel_l + Economy.EPS < float(p["liters"]):
		return R_NO_STOCK
	return R_OK


## Money a "deliver" option pays.
static func order_pay(cfg: GameConfig, p: Dictionary, o: Dictionary) -> float:
	return roundf(float(p["liters"]) * Economy.retail_price(cfg) * float(o.get("pays", 1.0)))


static func decide(state: GameState, cfg: GameConfig, option: String) -> Dictionary:
	var reason := check_decide(state, cfg, option)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var p := pending(state)
	var d := get_def(cfg, p["id"])
	var o := cfg.find(d["options"], option)
	if o.has("cost_min"):
		Economy.spend(state, float(p["cost"]))
		state.add_stat("operating_costs", float(p["cost"]))
	if o.has("fuel_l"):
		var pay := order_pay(cfg, p, o)
		state.fuel_l -= float(p["liters"])
		Economy.add_cash(state, pay)
		state.add_stat("liters_sold", float(p["liters"]))
		state.add_stat("lifetime_revenue", pay)
		state.add_stat("lifetime_profit", pay - float(p["liters"]) * state.fuel_avg_cost)
	if o.has("mods"):
		active(state).append({"id": p["id"], "option": option, "left": float(d["duration_s"]), "total": float(d["duration_s"]), "city": p["city"]})
	state.add_stat("events_decided", 1.0)
	state.world["events"]["pending"] = {}
	return {"ok": true, "reason": R_OK}


## Time away: running events end, a waiting question is dropped.
static func skip(state: GameState, seconds: float) -> void:
	var ev: Dictionary = state.world["events"]
	for a in active(state).duplicate():
		a["left"] = float(a["left"]) - seconds
		if float(a["left"]) <= 0.0:
			active(state).erase(a)
	if not pending(state).is_empty() and seconds > float(pending(state)["left"]):
		ev["pending"] = {}
