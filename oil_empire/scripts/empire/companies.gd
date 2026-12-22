class_name Companies
extends RefCounted
## Rival companies and businesses for sale (companies.json).
##
## Every tick_s of game time each rival earns its profit and then takes at
## most one decision, by fixed rules in this order:
##  1. Out of money: borrow; with too much debt, close the weakest station.
##  2. Player's price clearly below its own: cut the price one step (price
##     war); otherwise let the price drift back to normal.
##  3. Enough money: open a station where it pays back soonest, cities where
##     the player just built count more; a station must pay back in time.
##  4. Otherwise invest: a truck per 2 stations, a cafe per 2 stations, then
##     the development level.
## State: list {id: {...}}, targets {id: {...}}, timer, ticks, growth {city:
## ticks left}, deals, news [{key, params}].

static func empty() -> Dictionary:
	return {"list": {}, "targets": {}, "timer": 0.0, "ticks": 0, "growth": {}, "deals": {}, "news": [], "offer": {}, "offer_wait": 0}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	for box in ["list", "targets", "deals"]:
		for id in out[box].keys():
			if not out[box][id] is Dictionary:
				out[box].erase(id)
	out["news"] = SafeParse.dicts(out["news"])
	if not out["offer"].get("id") is String or not out["offer"].get("kind") is String:
		out["offer"] = {}
	return out


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("companies")


static func rivals(cfg: GameConfig) -> Array:
	return data(cfg).get("rivals", [])


static func targets(cfg: GameConfig) -> Array:
	return data(cfg).get("targets", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	var d := cfg.find(rivals(cfg), id)
	return d if not d.is_empty() else cfg.find(targets(cfg), id)


static func is_rival(cfg: GameConfig, id: String) -> bool:
	return not cfg.find(rivals(cfg), id).is_empty()


## Fills in companies missing from the state (new game, older save, new data).
static func ensure(state: GameState, cfg: GameConfig) -> void:
	for d in rivals(cfg):
		var base := {"cash": float(d["capital"]), "level": int(d["level"]), "trucks": int(d["trucks"]), "cafes": int(d["cafes"]),
			"debt": float(d["debt"]), "reputation": float(d["reputation"]), "price_adj": 0.0, "stations": d["cities"].duplicate(),
			"stake": 0.0, "owned": false, "profit": 0.0, "contracts": 0, "truce": 0, "sale": 0}
		state.companies["list"][d["id"]] = SafeParse.like(base, state.companies["list"].get(d["id"], {})) \
			if state.companies["list"].has(d["id"]) else base
	for d in targets(cfg):
		var base := {"owned": false, "stake": 0.0}
		state.companies["targets"][d["id"]] = SafeParse.like(base, state.companies["targets"].get(d["id"], {}))


static func rec(state: GameState, id: String) -> Dictionary:
	return state.companies["list"].get(id, state.companies["targets"].get(id, {}))


static func is_owned(state: GameState, id: String) -> bool:
	return bool(rec(state, id).get("owned", false))


static func stations_in(state: GameState, id: String, city: String) -> int:
	return int(state.companies["list"].get(id, {}).get("stations", {}).get(city, 0))


static func station_count(state: GameState, id: String) -> int:
	var n := 0
	for c in state.companies["list"].get(id, {}).get("stations", {}).values():
		n += int(c)
	return n


static func staff_count(state: GameState, cfg: GameConfig, id: String) -> int:
	if is_rival(cfg, id):
		var r := rec(state, id)
		return station_count(state, id) * 4 + int(r["trucks"]) * 2 + int(r["cafes"]) * 3 + 6
	return int(get_def(cfg, id).get("staff", 0))


## How far the rival's own price decisions move it off its list price.
static func price_adj(state: GameState, id: String) -> float:
	return float(state.companies.get("list", {}).get(id, {}).get("price_adj", 0.0))


# --- Competition in a city -----------------------------------------------------

static func pull_per_station(cfg: GameConfig, city: String) -> float:
	var n := 0
	for d in rivals(cfg):
		n += int(d["cities"].get(city, 0))
	return float(Cities.get_def(cfg, city)["rivals_weight"]) / maxf(1.0, n)


## One rival's pull on the customers of a city.
static func rival_pull(state: GameState, cfg: GameConfig, id: String, city: String) -> float:
	var r := rec(state, id)
	if r.is_empty() or r["owned"]:
		return 0.0
	var dev := 1.0 + 0.08 * (int(r["level"]) - int(get_def(cfg, id)["level"]))
	return stations_in(state, id, city) * pull_per_station(cfg, city) * dev * (1.0 - 2.0 * float(r["price_adj"]))


static func pull(state: GameState, cfg: GameConfig, city: String) -> float:
	var total := 0.0
	for d in rivals(cfg):
		total += rival_pull(state, cfg, d["id"], city)
	return total


## Market shares of a city: [{id, name_key, share, stations, price}], the
## player first (id "you"), then rivals, then local stations (id "locals").
static func market(state: GameState, cfg: GameConfig, city: String) -> Array[Dictionary]:
	var mine := Cities.my_pull(state, cfg, city, Cities.objects(state, city))
	var locals := float(cfg.emp("cities")["locals_pull"])
	var total := mine + pull(state, cfg, city) + locals
	var price := float(Cities.get_def(cfg, city)["price_per_l"])
	var own := 0
	for o in Cities.objects(state, city):
		if o["kind"] == "station":
			own += 1
	var out: Array[Dictionary] = [{"id": "you", "name_key": "MAP_YOU", "share": mine / total, "stations": own,
		"price": price * (1.0 + cfg.mod("price_ratio"))}]
	for i in rivals(cfg).size():
		var d: Dictionary = rivals(cfg)[i]
		if stations_in(state, d["id"], city) > 0 and not is_owned(state, d["id"]):
			out.append({"id": d["id"], "name_key": d["name_key"], "share": rival_pull(state, cfg, d["id"], city) / total,
				"stations": stations_in(state, d["id"], city),
				"price": price * Market.rival_index(cfg, i, Market.period(state, cfg)) * (1.0 + price_adj(state, d["id"]))})
	out.append({"id": "locals", "name_key": "MAP_LOCALS", "share": locals / total, "stations": 0, "price": price})
	return out


## Fuel market share over all cities on the map, by liters (0..1). `id` is a
## rival or "you".
static func total_share(state: GameState, cfg: GameConfig, id: String = "you") -> float:
	var liters := 0.0
	var mine := 0.0
	for c in Cities.all(cfg):
		if c["country"] != "home" and not Cities.is_open(state, c["id"]):
			continue
		liters += float(c["demand_l_min"])
		for m in market(state, cfg, c["id"]):
			if m["id"] == id:
				mine += float(m["share"]) * float(c["demand_l_min"])
	return mine / maxf(1.0, liters)


static func leader(state: GameState, cfg: GameConfig, city: String) -> String:
	var best := {}
	for m in market(state, cfg, city):
		if m["id"] != "locals" and (best.is_empty() or float(m["share"]) > float(best["share"])):
			best = m
	return best.get("id", "")


# --- A rival's money -------------------------------------------------------------

## {revenue, costs, profit} per minute. `more` adds stations: {city: n}.
static func rival_flow(state: GameState, cfg: GameConfig, id: String, more: Dictionary = {}) -> Dictionary:
	var r := rec(state, id)
	var d := data(cfg)
	var revenue := 0.0
	var costs := int(r["trucks"]) * 20.0 + int(r["cafes"]) * 40.0 + float(r["debt"]) * 0.0004
	revenue += int(r["trucks"]) * 60.0 + int(r["cafes"]) * 130.0
	for city in r["stations"]:
		var n := int(r["stations"][city])
		if n <= 0:
			continue
		var cd := Cities.get_def(cfg, city)
		var own := rival_pull(state, cfg, id, city) if not r["owned"] else 0.0
		var extra := int(more.get(city, 0))
		var plus := own / n * extra
		var total := Cities.my_pull(state, cfg, city, Cities.objects(state, city)) + pull(state, cfg, city) + float(cfg.emp("cities")["locals_pull"]) + plus
		# Pumps set a limit, as they do for the player's stations.
		var liters := minf(float(cd["demand_l_min"]) * (own + plus) / total, (n + extra) * Cities.station_capacity(cfg, city, int(r["level"])))
		revenue += liters * (float(d["margin_per_l"]) + float(r["price_adj"]))
		costs += float(d["station_running"]) * float(cd["build_mult"]) * (n + extra) * (1.0 + 0.1 * int(r["level"]))
	return {"revenue": revenue, "costs": costs, "profit": revenue - costs}


## Runs the companies for `seconds`; returns the news of that time.
static func advance(state: GameState, cfg: GameConfig, seconds: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if data(cfg).is_empty() or not Progression.has_feature(state, cfg, "map"):
		return out
	var tick_s := float(data(cfg)["tick_s"])
	state.companies["timer"] = float(state.companies["timer"]) + seconds
	while float(state.companies["timer"]) >= tick_s:
		state.companies["timer"] = float(state.companies["timer"]) - tick_s
		out.append_array(tick(state, cfg))
	return out


static func tick(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	state.companies["ticks"] = int(state.companies["ticks"]) + 1
	for d in rivals(cfg):
		var r := rec(state, d["id"])
		if r["owned"]:
			continue
		r["truce"] = maxi(0, int(r["truce"]) - 1)
		r["sale"] = maxi(0, int(r["sale"]) - 1)
		var f := rival_flow(state, cfg, d["id"])
		r["profit"] = f["profit"]
		r["cash"] = float(r["cash"]) + f["profit"] * float(data(cfg)["tick_s"]) / 60.0
		var news := _decide(state, cfg, d, r)
		if not news.is_empty():
			news["company"] = d["name_key"]
			out.append(news)
	for city in state.companies["growth"].keys():
		state.companies["growth"][city] = int(state.companies["growth"][city]) - 1
		if int(state.companies["growth"][city]) <= 0:
			state.companies["growth"].erase(city)
	var offered := _offer(state, cfg)
	if not offered.is_empty():
		out.append(offered)
	for n in out:
		state.companies["news"].push_front(n)
	while state.companies["news"].size() > 8:
		state.companies["news"].pop_back()
	return out


static func _decide(state: GameState, cfg: GameConfig, d: Dictionary, r: Dictionary) -> Dictionary:
	var dc := data(cfg)
	var id: String = d["id"]
	if float(r["cash"]) < 0.0:
		if float(r["debt"]) < station_count(state, id) * 25000.0:
			r["debt"] = float(r["debt"]) + 30000.0
			r["cash"] = float(r["cash"]) + 30000.0
			return {"key": "NEWS_LOAN"}
		var worst := ""
		for city in r["stations"]:
			if int(r["stations"][city]) > 0 and (worst.is_empty() or float(Cities.get_def(cfg, city)["demand_l_min"]) < float(Cities.get_def(cfg, worst)["demand_l_min"])):
				worst = city
		if not worst.is_empty() and station_count(state, id) > 1:
			r["stations"][worst] = int(r["stations"][worst]) - 1
			r["cash"] = float(r["cash"]) + 20000.0
			return {"key": "NEWS_CLOSED", "city": Cities.get_def(cfg, worst)["name_key"]}
	# Prices: answer a player who is clearly cheaper, unless we own half of it.
	var index := rivals(cfg).find(d)
	var own_price := Market.rival_index(cfg, index, Market.period(state, cfg)) * (1.0 + float(r["price_adj"]))
	var gap := own_price - Market.price_ratio(state)
	var step := float(dc["war_step"])
	if gap > 0.06 and float(r["price_adj"]) > -float(dc["war_max"]) and float(r["profit"]) > 0.0 and float(r["stake"]) < 0.5 \
			and int(r["truce"]) <= 0:
		r["price_adj"] = maxf(-float(dc["war_max"]), float(r["price_adj"]) - step)
		return {"key": "NEWS_PRICE_CUT"}
	if gap <= 0.0 or float(r["profit"]) <= 0.0 or int(r["truce"]) > 0:
		r["price_adj"] = move_toward(float(r["price_adj"]), 0.0, step)
	# Debts first when rich, then growth.
	if float(r["debt"]) > 0.0 and float(r["cash"]) > float(r["debt"]) + 60000.0:
		r["cash"] = float(r["cash"]) - float(r["debt"])
		r["debt"] = 0.0
		return {}
	var best := ""
	var best_score := 0.0
	for c in Cities.all(cfg):
		var city: String = c["id"]
		var have := int(r["stations"].get(city, 0))
		if have <= 0 or have >= int(d["cities"].get(city, 0)) + 2:
			continue
		if int(r["truce"]) > 0 and Cities.is_open(state, city):
			continue  # partners stay out of each other's way
		var cost := float(dc["station_cost"]) * float(c["build_mult"]) * (1.0 + 0.3 * have)
		if float(r["cash"]) < cost * 1.2:
			continue
		var gain: float = rival_flow(state, cfg, id, {city: 1})["profit"] - rival_flow(state, cfg, id)["profit"]
		var score := gain * 120.0 / cost * (1.5 if state.companies["growth"].has(city) else 1.0)
		if score > maxf(1.0, best_score):
			best = city
			best_score = score
	if not best.is_empty():
		var cd := Cities.get_def(cfg, best)
		r["cash"] = float(r["cash"]) - float(dc["station_cost"]) * float(cd["build_mult"]) * (1.0 + 0.3 * int(r["stations"][best]))
		r["stations"][best] = int(r["stations"][best]) + 1
		return {"key": "NEWS_STATION", "city": cd["name_key"]}
	var n := station_count(state, id)
	if float(r["cash"]) > 45000.0:
		if int(r["trucks"]) * 2 < n:
			r["cash"] = float(r["cash"]) - 25000.0
			r["trucks"] = int(r["trucks"]) + 1
			return {"key": "NEWS_TRUCK"}
		if int(r["cafes"]) * 2 < n:
			r["cash"] = float(r["cash"]) - 30000.0
			r["cafes"] = int(r["cafes"]) + 1
			return {"key": "NEWS_CAFE"}
	var dev_cost := 90000.0 * pow(1.8, int(r["level"]))
	if int(r["level"]) < 10 and float(r["cash"]) > dev_cost * 1.3:
		r["cash"] = float(r["cash"]) - dev_cost
		r["level"] = int(r["level"]) + 1
		r["reputation"] = minf(95.0, float(r["reputation"]) + 3.0)
		return {"key": "NEWS_LEVEL", "n": r["level"]}
	# A rival with trucks takes the contract that has waited longest.
	if int(r["trucks"]) >= 3 and int(state.companies["ticks"]) % 7 == index * 2 and not Logistics.board(state).is_empty():
		Logistics.decline(state, cfg, Logistics.board(state)[0]["id"])
		r["contracts"] = int(r["contracts"]) + 1
		r["cash"] = float(r["cash"]) + 8000.0
		return {"key": "NEWS_CONTRACT"}
	return {}


# --- Offers from rivals ----------------------------------------------------------

## Ticks an offer waits for an answer, how long an agreement or a sale price
## lasts, and the least time between two offers.
const OFFER_TICKS := 4
const AGREEMENT_TICKS := 15
const OFFER_PAUSE := 10


## When the player holds at least half of a city a rival works in, that rival
## comes with an offer: its business for sale at 15 % off if it is losing or
## the player dominates everywhere, otherwise a partnership.
static func _offer(state: GameState, cfg: GameConfig) -> Dictionary:
	var c := state.companies
	if not c["offer"].is_empty():
		c["offer"]["left"] = int(c["offer"].get("left", 0)) - 1
		if int(c["offer"]["left"]) <= 0:
			answer_offer(state, false)
		return {}
	c["offer_wait"] = maxi(0, int(c["offer_wait"]) - 1)
	if int(c["offer_wait"]) > 0 or not Progression.has_feature(state, cfg, "deals"):
		return {}
	for d in rivals(cfg):
		var r := rec(state, d["id"])
		if r["owned"] or int(r["truce"]) > 0 or int(r["sale"]) > 0:
			continue
		var pressed := false
		for city in r["stations"]:
			if int(r["stations"][city]) > 0 and Cities.is_open(state, city) \
					and Cities.share(state, cfg, city, Cities.objects(state, city)) >= 0.5:
				pressed = true
		if not pressed:
			continue
		var can_buy := Player.level(state) >= Deals.required_level(cfg, d["id"])
		var sell := can_buy and (float(r["profit"]) <= 0.0 or float(r["cash"]) < 0.0 or total_share(state, cfg) >= 0.4)
		c["offer"] = {"id": d["id"], "kind": "sale" if sell else "truce", "left": OFFER_TICKS}
		return {"key": "NEWS_OFFER_SALE" if sell else "NEWS_OFFER_TRUCE", "company": d["name_key"]}
	return {}


static func offer(state: GameState) -> Dictionary:
	return state.companies["offer"]


## Accepts or refuses the waiting offer. Returns whether there was one.
static func answer_offer(state: GameState, yes: bool) -> bool:
	var o := offer(state)
	if o.is_empty():
		return false
	var r := rec(state, o["id"])
	if yes and not r.is_empty():
		r[o["kind"]] = AGREEMENT_TICKS
		if o["kind"] == "sale":
			state.companies["deals"].erase(o["id"])  # talks start afresh
	state.companies["offer"] = {}
	state.companies["offer_wait"] = OFFER_PAUSE
	return true


## Partners share contracts: better prices for each partnership.
static func modifiers(state: GameState) -> Dictionary:
	var out := {}
	for id in state.companies["list"]:
		if int(state.companies["list"][id].get("truce", 0)) > 0 and not is_owned(state, id):
			Bonuses.add(out, "contract_price", 0.04)
	return out


## The player built in `city`: rivals look at it first for a while.
static func note_growth(state: GameState, city: String) -> void:
	state.companies["growth"][city] = 8


# --- Money for the player ------------------------------------------------------

## Dividends per minute from stakes in companies that are not fully owned.
static func dividends_per_minute(state: GameState, cfg: GameConfig) -> float:
	var total := 0.0
	for id in state.companies["list"].keys() + state.companies["targets"].keys():
		var r := rec(state, id)
		if r["owned"] or float(r["stake"]) <= 0.0:
			continue
		total += maxf(0.0, Deals.info(state, cfg, id)["profit"]) * float(r["stake"]) * float(data(cfg)["dividend"])
	return total


static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	var pay := dividends_per_minute(state, cfg) * dt / 60.0
	if pay > 0.0:
		Economy.add_cash(state, pay)
		state.add_stat("dividends", pay)
		state.add_stat("lifetime_profit", pay)
		state.add_stat("lifetime_revenue", pay)
	return pay
