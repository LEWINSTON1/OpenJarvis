class_name Deals
extends RefCounted
## Buying companies: what they are worth, what their owners accept, and the
## three ways to pay (in full, with a loan, share by share).
##
## Every owner has a lowest price ("reserve"): the market value times the
## floor of their character, lower when the company is in trouble (debts,
## losses), when the player leads the market, or is well respected. An offer
## at or above it is accepted; from 80 % of it they name their own price;
## below that they refuse, and after too many bad offers they break off the
## talks for a while. Buying a company brings its enterprises (with their
## worn equipment), staff costs and debts.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_LOCKED := "stage_locked"
const R_LEVEL := "level_locked"
const R_OWNED := "already_owned"
const R_NO_CASH := Economy.R_NO_CASH
const R_COOLDOWN := "talks_broken"
const ACCEPT := "accept"
const COUNTER := "counter"
const REJECT := "reject"


## Companies the player can see on the deals page.
static func available(state: GameState, cfg: GameConfig) -> Array[String]:
	var out: Array[String] = []
	for d in Companies.targets(cfg) + Companies.rivals(cfg):
		if not Companies.is_owned(state, d["id"]):
			out.append(d["id"])
	return out


static func required_level(cfg: GameConfig, id: String) -> int:
	if Companies.is_rival(cfg, id):
		return int(cfg.get_feature("corporations").get("level", 1))
	return int(Companies.get_def(cfg, id).get("level", 1))


## Objects a purchase brings: [{city, object}].
static func assets(state: GameState, cfg: GameConfig, id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := Companies.get_def(cfg, id)
	if not Companies.is_rival(cfg, id):
		for a in d["assets"]:
			out.append({"city": d["city"], "object": Cities.new_object(a["kind"], int(a["level"]), float(d["condition"]), d["name_key"])})
		return out
	var r := Companies.rec(state, id)
	var cafes := int(r["cafes"])
	var trucks := int(r["trucks"])
	var level := clampi(int(r["level"]), 1, int(cfg.emp("cities")["max_level"]))
	for city in r["stations"]:
		for i in int(r["stations"][city]):
			out.append({"city": city, "object": Cities.new_object("station", level, 0.8, d["name_key"])})
			if cafes > 0:
				cafes -= 1
				out.append({"city": city, "object": Cities.new_object("cafe", 1, 0.8, d["name_key"])})
			elif trucks >= 3:
				trucks -= 3
				out.append({"city": city, "object": Cities.new_object("depot", 1, 0.8, d["name_key"])})
	return out


## Everything shown before a purchase: {value, ask, profit, costs, debt, staff,
## objects, reputation, condition, stake, price (what is left to pay)}.
static func info(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var d := Companies.get_def(cfg, id)
	var dc := Companies.data(cfg)
	var out := {"debt": float(d.get("debt", 0.0)), "staff": Companies.staff_count(state, cfg, id),
		"reputation": float(d["reputation"]), "condition": float(d.get("condition", 0.8)), "profit": 0.0, "costs": 0.0}
	var list := assets(state, cfg, id)
	out["objects"] = list.size()
	var value := 0.0
	if Companies.is_rival(cfg, id):
		var r := Companies.rec(state, id)
		out["debt"] = float(r["debt"])
		out["reputation"] = float(r["reputation"])
		for city in r["stations"]:
			value += int(r["stations"][city]) * float(dc["value_per_station"]) * float(Cities.get_def(cfg, city)["build_mult"])
		value += (int(r["cafes"]) + int(r["trucks"])) * 20000.0
	else:
		for a in list:
			value += Cities.object_value(cfg, d["city"], a["object"]) * 0.7
	var extra := gain(state, cfg, id, list)
	out["profit"] = extra["profit"]
	out["costs"] = extra["costs"]
	out["debt_pay"] = out["debt"] / float(dc["loan"]["minutes"])
	value += maxf(0.0, out["profit"]) * float(dc["value_minutes"]) * 0.4
	out["value"] = roundf(maxf(value * 0.25, value - out["debt"]))
	out["ask"] = roundf(out["value"] * (1.25 if d["owner"] == "tough" else 1.15)
		* (0.85 if int(Companies.rec(state, id).get("sale", 0)) > 0 else 1.0))
	out["stake"] = float(Companies.rec(state, id).get("stake", 0.0))
	out["price"] = roundf(out["ask"] * (1.0 - out["stake"]))
	return out


## What the objects would add to the player's profit and costs a minute, next
## to what the player already has in those cities and without the seller there.
static func gain(state: GameState, cfg: GameConfig, id: String, list: Array[Dictionary]) -> Dictionary:
	var out := {"profit": 0.0, "costs": 0.0}
	var by_city := {}
	for a in list:
		by_city.get_or_add(a["city"], []).append(a["object"])
	var r := Companies.rec(state, id)
	var was: bool = r["owned"]
	for city in by_city:
		var without := Cities.flow(state, cfg, city)
		r["owned"] = true
		var with_it := Cities.flow(state, cfg, city, Cities.objects(state, city) + by_city[city])
		r["owned"] = was
		for k in out:
			out[k] += with_it[k] - without[k]
	return out


## The owner's lowest price for what is still to be bought.
static func reserve(state: GameState, cfg: GameConfig, id: String) -> float:
	var i := info(state, cfg, id)
	var o: Dictionary = Companies.data(cfg)["owners"][Companies.get_def(cfg, id)["owner"]]
	var k := float(o["floor"])
	if i["debt"] > i["value"] * 0.4:
		k -= 0.08
	if i["profit"] <= 0.0:
		k -= 0.10
	if Brand.reputation(state) >= 65.0:
		k -= 0.03
	if Companies.total_share(state, cfg) > 0.35:
		k -= 0.05
	return minf(i["price"], roundf(i["value"] * k * (1.0 - i["stake"])))


static func talks(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	if not state.companies["deals"].has(id):
		state.companies["deals"][id] = {"left": int(Companies.data(cfg)["owners"][Companies.get_def(cfg, id)["owner"]]["patience"]), "counter": 0.0, "until": 0.0}
	var t: Dictionary = state.companies["deals"][id]
	if float(t["until"]) > 0.0 and Market.clock(state) >= float(t["until"]):
		state.companies["deals"].erase(id)
		return talks(state, cfg, id)
	return t


static func check(state: GameState, cfg: GameConfig, id: String) -> String:
	if Companies.get_def(cfg, id).is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, "deals"):
		return R_LOCKED
	if Companies.is_owned(state, id):
		return R_OWNED
	if Player.level(state) < required_level(cfg, id):
		return R_LEVEL
	if float(talks(state, cfg, id)["until"]) > 0.0:
		return R_COOLDOWN
	return R_OK


## Value counted for one of your own city objects offered in exchange.
static func trade_in_value(state: GameState, cfg: GameConfig, trade: Dictionary) -> float:
	var list := Cities.objects(state, str(trade.get("city", "")))
	var i := int(trade.get("index", -1))
	return roundf(Cities.object_value(cfg, trade["city"], list[i]) * 0.8) if i >= 0 and i < list.size() else 0.0


## Makes an offer of `cash` plus optionally one of your enterprises.
## Returns {ok, reason, answer: accept | counter | reject, counter}. On accept
## the deal is done.
static func propose(state: GameState, cfg: GameConfig, id: String, cash: float, trade: Dictionary = {}) -> Dictionary:
	var reason := check(state, cfg, id)
	if reason == R_OK and (not is_finite(cash) or cash < 0.0):
		reason = R_UNKNOWN
	if reason == R_OK and state.cash + Economy.EPS < cash:
		reason = R_NO_CASH
	if reason != R_OK:
		return {"ok": false, "reason": reason, "answer": REJECT, "counter": 0.0}
	var offer := cash + trade_in_value(state, cfg, trade)
	var low := reserve(state, cfg, id)
	var t := talks(state, cfg, id)
	if offer + Economy.EPS >= low or (float(t["counter"]) > 0.0 and offer + Economy.EPS >= float(t["counter"])):
		_close(state, cfg, id, cash, trade)
		return {"ok": true, "reason": R_OK, "answer": ACCEPT, "counter": 0.0}
	if offer >= low * 0.8:
		var ask: float = float(t["counter"]) if float(t["counter"]) > 0.0 else info(state, cfg, id)["price"]
		t["counter"] = roundf(maxf(low, (ask + low) * 0.5))
		return {"ok": true, "reason": R_OK, "answer": COUNTER, "counter": t["counter"]}
	t["left"] = int(t["left"]) - 1
	if int(t["left"]) <= 0:
		t["until"] = Market.clock(state) + float(Companies.data(cfg)["cooldown_s"])
	return {"ok": true, "reason": R_OK, "answer": REJECT, "counter": 0.0}


static func _close(state: GameState, cfg: GameConfig, id: String, cash: float, trade: Dictionary) -> void:
	Economy.spend(state, cash)
	if not trade.is_empty():
		var o: Dictionary = Cities.objects(state, trade["city"])[int(trade["index"])]
		Cities.objects(state, trade["city"]).erase(o)
		state.cities[trade["city"]]["plots"] = maxi(Cities.objects(state, trade["city"]).size(), Cities.plots(state, trade["city"]) - 1)
	take_over(state, cfg, id)


## Buys at the owner's asking price, no talk needed.
static func buy_full(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check(state, cfg, id)
	if reason == R_OK and state.cash + Economy.EPS < info(state, cfg, id)["price"]:
		reason = R_NO_CASH
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	_close(state, cfg, id, info(state, cfg, id)["price"], {})
	return {"ok": true, "reason": R_OK}


## {down, loan, per_min} of a purchase with a loan.
static func loan_terms(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var l: Dictionary = Companies.data(cfg)["loan"]
	var price: float = info(state, cfg, id)["price"]
	var amount := roundf(price * (1.0 - float(l["down"])) * (1.0 + float(l["interest"])))
	return {"down": roundf(price * float(l["down"])), "loan": amount, "per_min": amount / float(l["minutes"])}


static func buy_with_loan(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var t := {}
	var reason := check(state, cfg, id)
	if reason == R_OK:
		t = loan_terms(state, cfg, id)
		if state.cash + Economy.EPS < t["down"]:
			reason = R_NO_CASH
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Finance.add_loan(state, t["loan"], float(Companies.data(cfg)["loan"]["minutes"]), Companies.get_def(cfg, id)["name_key"])
	_close(state, cfg, id, t["down"], {})
	return {"ok": true, "reason": R_OK}


static func stake_price(state: GameState, cfg: GameConfig, id: String) -> float:
	return roundf(info(state, cfg, id)["ask"] * float(Companies.data(cfg)["stake_step"]))


## Buys one more share (25 %). Rivals sell shares from the "deals" level on;
## the last share, which takes a rival over, needs the corporation level.
static func check_stake(state: GameState, cfg: GameConfig, id: String) -> String:
	if Companies.get_def(cfg, id).is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, "deals"):
		return R_LOCKED
	if Companies.is_owned(state, id):
		return R_OWNED
	var last := float(Companies.rec(state, id)["stake"]) + float(Companies.data(cfg)["stake_step"]) >= 0.999
	if (last or not Companies.is_rival(cfg, id)) and Player.level(state) < required_level(cfg, id):
		return R_LEVEL
	return R_OK if state.cash + Economy.EPS >= stake_price(state, cfg, id) else R_NO_CASH


static func buy_stake(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_stake(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, stake_price(state, cfg, id))
	var r := Companies.rec(state, id)
	r["stake"] = float(r["stake"]) + float(Companies.data(cfg)["stake_step"])
	if float(r["stake"]) >= 0.999:
		take_over(state, cfg, id)
	return {"ok": true, "reason": R_OK, "stake": r["stake"]}


## The company is the player's: its objects move into their cities (opened
## for the player if needed), its debt becomes the player's loan.
static func take_over(state: GameState, cfg: GameConfig, id: String) -> void:
	var r := Companies.rec(state, id)
	var debt: float = info(state, cfg, id)["debt"]
	for a in assets(state, cfg, id):
		Cities.grant_open(state, cfg, a["city"])
		Cities.add_object(state, a["city"], a["object"])
		var c: Dictionary = state.cities[a["city"]]
		c["plots"] = maxi(int(c["plots"]) + 1, c["objects"].size())
	r["owned"] = true
	r["stake"] = 1.0
	state.companies["deals"].erase(id)
	Finance.add_loan(state, debt, float(Companies.data(cfg)["loan"]["minutes"]), Companies.get_def(cfg, id)["name_key"])
	state.add_stat("companies_bought", 1.0)
	if Companies.is_rival(cfg, id):
		state.add_stat("rivals_bought", 1.0)
