class_name Events
extends RefCounted
## Random events (events.json): they last a while, change the economy
## through modifiers, and some ask the player to decide. One decision waits
## at a time; without an answer the last option (do nothing) applies.
##
## State (state.world.events): seq, next_in, active [{id, option, left,
## total, city}], pending {} or {id, left, cost, liters, city, who, base},
## log [{id, option, cash, rep, t}].

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_NO_CASH := Economy.R_NO_CASH
const R_NO_STOCK := "no_stock"
const R_TANKS_FULL := Economy.R_TANK_FULL


static func empty() -> Dictionary:
	return {"seq": 0, "next_in": -1.0, "active": [], "pending": {}, "log": []}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	out["active"] = SafeParse.dicts(out["active"]).filter(func(a: Dictionary) -> bool:
		return a.get("id") is String and SafeParse.num(a.get("left")) > 0.0)
	out["log"] = SafeParse.dicts(out["log"]).filter(func(l: Dictionary) -> bool: return l.get("id") is String).slice(0, LOG_MAX)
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
		var o := cfg.find(d["options"], str(a.get("option", "")))
		if o.has("check"):
			o = o["pass" if a.get("passed", false) else "fail"]
		return o.get("mods", {})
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


## Whether the company has what the event is about.
static func fits(state: GameState, cfg: GameConfig, e: Dictionary) -> bool:
	if Player.level(state) < int(e["level"]):
		return false
	match str(e.get("needs", "")):
		"city":
			return not state.cities.is_empty()
		"land":
			return not _land_city(state, cfg).is_empty()
		"staff":
			return not _asking(state).is_empty()
		"cafe":
			return Cafe.level(state) > 0
		"oil":
			return Industry.wells_count(state) > 0
		"refinery":
			return Industry.refinery_built(state)
	return true


## The open city where one more plot can still be bought, or "".
static func _land_city(state: GameState, cfg: GameConfig) -> String:
	var found: Array[String] = []
	for id in state.cities:
		if Cities.check_land(state, cfg, id) in [Cities.R_OK, Cities.R_NO_CASH]:
			found.append(id)
	return "" if found.is_empty() else found[int(state.world["events"]["seq"]) % found.size()]


## The employee who asks for a raise: the one with the most experience.
static func _asking(state: GameState) -> Dictionary:
	var best := {}
	for p in Personnel.list(state):
		if p["id"] != Personnel.MARK and (best.is_empty() or int(p["level"]) > int(best["level"])):
			best = p
	return best


## The next event: weighted, only what fits the company, never one that is
## still running or came up in the last few.
static func pick(state: GameState, cfg: GameConfig) -> String:
	var list: Array = []
	var total := 0.0
	var recent: Array = log_of(state).slice(0, 3).map(func(l: Dictionary) -> String: return str(l["id"]))
	for e in all(cfg):
		if not fits(state, cfg, e) or e["id"] in recent:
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
	elif d.get("needs", "") == "land":
		city = _land_city(state, cfg)
	if not d.has("options"):
		active(state).append({"id": id, "option": "", "left": float(d["duration_s"]), "total": float(d["duration_s"]), "city": city})
		_log(state, id, "", 0.0, 0.0)
		return "started"
	var p := {"id": id, "left": float(cfg.emp("events")["decide_s"]), "cost": 0.0, "liters": 0.0, "city": city, "who": "",
		"base": maxf(0.0, Business.total_profit(state, cfg))}
	if d.get("needs", "") == "staff":
		p["who"] = str(_asking(state).get("id", ""))
	for o in d["options"]:
		if o.has("cost_min") and float(p["cost"]) <= 0.0:
			p["cost"] = _minutes(cfg, p, float(o["cost_min"]))
		if o.has("fuel_l"):
			p["liters"] = maxf(float(o["fuel_l"]), floorf(Economy.tank_capacity(state, cfg) * 0.05) * 10.0)
		if o.has("product"):
			p["liters"] = floorf(Industry.gasoline_capacity(state, cfg) * float(o["share"]) / 100.0) * 100.0
	state.world["events"]["pending"] = p
	return "asked"


static func _minutes(cfg: GameConfig, p: Dictionary, minutes: float) -> float:
	return roundf(maxf(float(cfg.emp("events")["cost_floor"]), minutes * float(p.get("base", 0.0))))


## What option `o` of the waiting question costs now (0 = nothing).
static func option_cost(state: GameState, cfg: GameConfig, p: Dictionary, o: Dictionary) -> float:
	if o.has("land"):
		return roundf(Cities.land_price(state, cfg, str(p["city"])) * float(o["land"]))
	if o.has("fill"):
		return minf(state.cash, fill_cost(state, cfg))
	if not o.has("cost_min"):
		return 0.0
	return _minutes(cfg, p, float(o["cost_min"])) if p.has("base") else float(p["cost"])


## Money for filling the garage tank and the tanks of all bought-in stations.
static func fill_cost(state: GameState, cfg: GameConfig) -> float:
	var liters := floorf(Economy.free_tank_space(state, cfg))
	for st in state.stations:
		if not Stations.own_supply(st):
			liters += floorf(maxf(0.0, Stations.tank_capacity(cfg, st) - float(st["fuel_l"])))
	return snappedf(liters * cfg.wholesale(), 0.01)


## Fills the tanks as far as `money` goes.
static func fill_all(state: GameState, cfg: GameConfig, money: float, price: float) -> float:
	var left := minf(money, state.cash)
	var got := 0.0
	var free := floorf(minf(Economy.free_tank_space(state, cfg), left / price))
	if free > 0.0 and Economy.spend(state, free * price):
		state.fuel_avg_cost = (state.fuel_l * state.fuel_avg_cost + free * price) / (state.fuel_l + free)
		state.fuel_l += free
		left -= free * price
		got += free
	for st in state.stations:
		if Stations.own_supply(st):
			continue
		var more := floorf(minf(maxf(0.0, Stations.tank_capacity(cfg, st) - float(st["fuel_l"])), left / price))
		if more > 0.0 and Economy.spend(state, more * price):
			st["fuel_l"] = float(st["fuel_l"]) + more
			left -= more * price
			got += more
	state.add_stat("fuel_purchased_l", got)
	state.add_stat("fuel_purchase_spent", got * price)
	return got


static func check_decide(state: GameState, cfg: GameConfig, option: String) -> String:
	var p := pending(state)
	if p.is_empty():
		return R_UNKNOWN
	var o := cfg.find(get_def(cfg, p["id"]).get("options", []), option)
	if o.is_empty():
		return R_UNKNOWN
	if o.has("land") and not Cities.check_land(state, cfg, str(p["city"])) in [Cities.R_OK, Cities.R_NO_CASH]:
		return R_UNKNOWN
	if state.cash + Economy.EPS < option_cost(state, cfg, p, o):
		return R_NO_CASH
	if o.has("fill") and (fill_cost(state, cfg) < 1.0 or state.cash < 1.0):
		return R_NO_CASH if state.cash < 1.0 else R_TANKS_FULL
	if o.has("fuel_l") and state.fuel_l + Economy.EPS < float(p["liters"]):
		return R_NO_STOCK
	if o.has("product") and Industry.stock(state, o["product"]) + Economy.EPS < float(p["liters"]):
		return R_NO_STOCK
	return R_OK


## Money a "deliver" option pays.
static func order_pay(cfg: GameConfig, p: Dictionary, o: Dictionary) -> float:
	if o.has("product"):
		return roundf(float(p["liters"]) * Industry.price(cfg, o["product"]) * float(o["pays"]))
	return roundf(float(p["liters"]) * Economy.retail_price(cfg) * float(o.get("pays", 1.0)))


## Whether the check of an option would pass now.
static func passes(state: GameState, cfg: GameConfig, o: Dictionary) -> bool:
	return not o.has("check") or float(state.brand["clean"]) >= float(cfg.emp("events")["clean_pass"])


## Applies the chosen option. Returns {ok, reason, id, option, cash (change),
## rep (points), passed}.
static func decide(state: GameState, cfg: GameConfig, option: String) -> Dictionary:
	var reason := check_decide(state, cfg, option)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var p := pending(state)
	var d := get_def(cfg, p["id"])
	var o := cfg.find(d["options"], option)
	var before := state.cash
	var passed := passes(state, cfg, o)
	var effect: Dictionary = o
	if o.has("check"):
		effect = o["pass" if passed else "fail"]
	if o.has("land"):
		Economy.spend(state, option_cost(state, cfg, p, o))
		state.cities[p["city"]]["plots"] = Cities.plots(state, p["city"]) + 1
	elif o.has("fill"):
		fill_all(state, cfg, state.cash, cfg.wholesale())
	elif o.has("cost_min"):
		var cost := option_cost(state, cfg, p, o)
		Economy.spend(state, cost)
		state.add_stat("operating_costs", cost)
	if o.has("fuel_l"):
		var pay := order_pay(cfg, p, o)
		state.fuel_l -= float(p["liters"])
		Economy.add_cash(state, pay)
		state.add_stat("liters_sold", float(p["liters"]))
		state.add_stat("lifetime_revenue", pay)
		state.add_stat("lifetime_profit", pay - float(p["liters"]) * state.fuel_avg_cost)
	if o.has("product"):
		var pay := order_pay(cfg, p, o)
		state.industry[str(o["product"]) + "_l"] = Industry.stock(state, o["product"]) - float(p["liters"])
		Economy.add_cash(state, pay)
		for key in ["industry_revenue", "lifetime_revenue", "lifetime_profit"]:
			state.add_stat(key, pay)
	if o.has("raise"):
		var who := Personnel.find(state, str(p.get("who", "")))
		if not who.is_empty():
			who["raise"] = float(who.get("raise", 0.0)) + float(o["raise"])
			who["talent"] = minf(2.0, float(who["talent"]) + float(o.get("talent", 0.0)))
	var rep := float(effect.get("rep", 0.0))
	if rep != 0.0:
		state.brand["reputation"] = clampf(Brand.reputation(state) + rep, 0.0, 100.0)
	if effect.has("mods"):
		active(state).append({"id": p["id"], "option": option, "left": float(d["duration_s"]), "total": float(d["duration_s"]), "city": p["city"], "passed": passed})
	state.add_stat("events_decided", 1.0)
	state.world["events"]["pending"] = {}
	_log(state, p["id"], option, state.cash - before, rep)
	return {"ok": true, "reason": R_OK, "id": p["id"], "option": option, "cash": state.cash - before, "rep": rep, "passed": passed}


# --- History --------------------------------------------------------------------

const LOG_MAX := 12


## The latest events first: [{id, option, cash, rep, t (world clock)}].
static func log_of(state: GameState) -> Array:
	return state.world.get("events", {}).get("log", [])


static func _log(state: GameState, id: String, option: String, cash: float, rep: float) -> void:
	log_of(state).push_front({"id": id, "option": option, "cash": roundf(cash), "rep": rep, "t": Clockwork.now(state)})
	while log_of(state).size() > LOG_MAX:
		log_of(state).pop_back()


## What happens while the game is closed: [{id, cash}]. One event per
## away_every_s, from those with a fixed result (away_min minutes of profit);
## the manager deals with them. Does not change the state.
static func while_away(state: GameState, cfg: GameConfig, seconds: float, profit_per_min: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := cfg.emp("events")
	if d.is_empty() or profit_per_min <= 0.0 or not Progression.has_feature(state, cfg, "events"):
		return out
	var list := all(cfg).filter(func(e: Dictionary) -> bool: return e.has("away_min") and fits(state, cfg, e))
	for i in mini(int(d["away_max"]), int(seconds / float(d["away_every_s"]))):
		if list.is_empty():
			break
		var k := mini(list.size() - 1, int((Market.noise(83, int(state.world["events"]["seq"]) + 1 + i) * 0.5 + 0.5) * list.size()))
		out.append({"id": list[k]["id"], "cash": roundf(float(list[k]["away_min"]) * profit_per_min)})
		list.remove_at(k)
	return out


## Time away: running events end, a waiting question is dropped.
static func skip(state: GameState, seconds: float) -> void:
	var ev: Dictionary = state.world["events"]
	for a in active(state).duplicate():
		a["left"] = float(a["left"]) - seconds
		if float(a["left"]) <= 0.0:
			active(state).erase(a)
	if not pending(state).is_empty() and seconds > float(pending(state)["left"]):
		ev["pending"] = {}
