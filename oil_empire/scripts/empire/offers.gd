class_name Offers
extends RefCounted
## Offers of the day (offers.json): a few useful things for game money,
## chosen by the calendar day, each once per day.
## State (state.boosts): offer_day, offers_taken [ids].

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_TAKEN := "offer_taken"
const R_NO_CASH := Economy.R_NO_CASH


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("offers")


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return GameConfig.find(data(cfg).get("offers", []), id)


## The offers of day `today`: the same whenever the game is opened that day.
static func todays(cfg: GameConfig, today: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var list: Array = data(cfg).get("offers", [])
	if list.is_empty():
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("offers:%d" % today)
	var left := range(list.size())
	while out.size() < mini(int(data(cfg)["count"]), list.size()):
		var i := rng.randi_range(0, left.size() - 1)
		out.append(list[left[i]])
		left.remove_at(i)
	return out


static func is_taken(state: GameState, id: String, today: int) -> bool:
	return today <= int(state.boosts["offer_day"]) and id in state.boosts["offers_taken"]


## Liters and price of the discounted fuel delivery.
static func fuel_price(cfg: GameConfig, o: Dictionary) -> float:
	return cfg.wholesale() * (1.0 - float(o["discount"]))


static func cost(state: GameState, cfg: GameConfig, o: Dictionary) -> float:
	if o["kind"] == "fuel":
		return snappedf(Events.fill_cost(state, cfg) * (1.0 - float(o["discount"])), 0.01)
	return roundf(maxf(float(data(cfg)["floor"]), float(o["cost_min"]) * Business.total_profit(state, cfg)))


static func check(state: GameState, cfg: GameConfig, id: String, today: int) -> String:
	if not todays(cfg, today).any(func(o: Dictionary) -> bool: return o["id"] == id):
		return R_UNKNOWN
	if is_taken(state, id, today):
		return R_TAKEN
	var o := get_def(cfg, id)
	var price := cost(state, cfg, o)
	if o["kind"] == "fuel":
		if price < 1.0:
			return Economy.R_TANK_FULL
		return R_OK if state.cash >= minf(price, 10.0) else R_NO_CASH
	return R_OK if state.cash + Economy.EPS >= price else R_NO_CASH


## Returns {ok, reason, xp, tokens}.
static func take(state: GameState, cfg: GameConfig, id: String, today: int) -> Dictionary:
	var reason := check(state, cfg, id, today)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var o := get_def(cfg, id)
	if today > int(state.boosts["offer_day"]):
		state.boosts["offer_day"] = today
		state.boosts["offers_taken"] = []
	state.boosts["offers_taken"].append(id)
	state.add_stat("offers_taken", 1.0)
	var out := {"ok": true, "reason": R_OK, "xp": 0.0, "tokens": 0}
	if o["kind"] == "fuel":
		Events.fill_all(state, cfg, state.cash, fuel_price(cfg, o))
		return out
	var price := cost(state, cfg, o)
	Economy.spend(state, price)
	state.add_stat("operating_costs", price)
	match str(o["kind"]):
		"boost":
			Boosts.start(state, cfg, o["boost"])
		"xp":
			out["xp"] = float(o["xp"])
		"token":
			out["tokens"] = int(o["tokens"])
		"clean":
			state.brand["clean"] = 1.0
			state.brand["reputation"] = minf(100.0, Brand.reputation(state) + float(o["rep"]))
	Missions.pay_extras(state, out)
	return out
