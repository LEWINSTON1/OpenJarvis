class_name Corporation
extends RefCounted
## The company as a corporation (corporation.json): its level, its place
## among the rivals, the strategy it follows and the history of its growth.
##
## State (state.corp): strategy, changed_at (play time of the last change),
## history [{t (world clock), worth, profit, n}], last_day.

const R_OK := ""
const R_UNKNOWN := "unknown"
const R_LOCKED := "stage_locked"
const R_WAIT := "strategy_wait"


static func empty() -> Dictionary:
	return {"strategy": "balance", "changed_at": -1.0, "history": [], "last_day": -1}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	var clean: Array = []
	for h in SafeParse.dicts(out["history"]):
		clean.append({"t": SafeParse.num(h.get("t"), 0.0, 0.0), "worth": SafeParse.num(h.get("worth"), 0.0, 0.0),
			"profit": SafeParse.num(h.get("profit")), "n": maxi(0, int(SafeParse.num(h.get("n"))))})
	out["history"] = clean
	return out


static func data(cfg: GameConfig) -> Dictionary:
	return cfg.emp("corporation")


# --- Level and rating ------------------------------------------------------------

static func levels(cfg: GameConfig) -> Array:
	return data(cfg).get("levels", [])


## 1.. : how far the best capitalization so far has brought the company. It
## never falls, also not after a prestige.
static func level(state: GameState, cfg: GameConfig) -> int:
	var n := 1
	for i in levels(cfg).size():
		if state.stat("best_capitalization") + Economy.EPS >= float(levels(cfg)[i]["worth"]):
			n = i + 1
	return n


static func title_key(cfg: GameConfig, lv: int) -> String:
	return str(levels(cfg)[clampi(lv - 1, 0, levels(cfg).size() - 1)]["name_key"])


## {worth, need, ratio}; need 0 at the top.
static func progress(state: GameState, cfg: GameConfig) -> Dictionary:
	var lv := level(state, cfg)
	var worth := state.stat("best_capitalization")
	if lv >= levels(cfg).size():
		return {"worth": worth, "need": 0.0, "ratio": 1.0}
	var a := float(levels(cfg)[lv - 1]["worth"])
	var b := float(levels(cfg)[lv]["worth"])
	return {"worth": worth, "need": b, "ratio": clampf((worth - a) / (b - a), 0.0, 1.0)}


## All companies by value, the richest first: [{id ("you" or a rival), worth}].
static func ranking(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"id": "you", "worth": Business.capitalization(state, cfg)}]
	for d in Companies.rivals(cfg):
		if not Companies.is_owned(state, d["id"]):
			out.append({"id": d["id"], "worth": rival_worth(state, cfg, d["id"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["worth"] > b["worth"])
	return out


## A rival's value: its stations, vehicles and cash less debts, plus two hours
## of its profit - the same measure as the player's capitalization.
static func rival_worth(state: GameState, cfg: GameConfig, id: String) -> float:
	var r := Companies.rec(state, id)
	var v := float(r["cash"]) - float(r["debt"]) + (int(r["cafes"]) + int(r["trucks"])) * 20000.0
	for city in r["stations"]:
		v += int(r["stations"][city]) * float(Companies.data(cfg)["value_per_station"]) * float(Cities.get_def(cfg, city)["build_mult"])
	return maxf(0.0, v + maxf(0.0, float(r["profit"])) * 120.0)


static func place(state: GameState, cfg: GameConfig) -> int:
	var list := ranking(state, cfg)
	for i in list.size():
		if list[i]["id"] == "you":
			return i + 1
	return list.size()


const GRADES: Array[String] = ["C", "B", "BB", "BBB", "A", "AA", "AAA"]


## Credit rating "C".."AAA" from reputation, debts and profit margin.
static func rating(state: GameState, cfg: GameConfig) -> String:
	var worth := maxf(1.0, Business.capitalization(state, cfg))
	var debt := Finance.debt(state)
	var profit := Business.total_profit(state, cfg)
	var s := 0.45 * Brand.reputation(state) / 100.0 + 0.3 * (1.0 - clampf(debt / (worth + debt), 0.0, 1.0)) \
		+ 0.25 * clampf(float(level(state, cfg)) / 8.0, 0.0, 1.0)
	if profit <= 0.0:
		s -= 0.2
	return GRADES[clampi(int(s * GRADES.size()), 0, GRADES.size() - 1)]


# --- Figures ----------------------------------------------------------------------

## People in every enterprise, station managers included.
static func employees(state: GameState, cfg: GameConfig) -> int:
	var n := Personnel.list(state).filter(func(p: Dictionary) -> bool: return Personnel.role_def(cfg, p["role"]).get("scope", "") == "company").size()
	for e in Business.enterprises(state, cfg):
		n += int(e["staff"])
	return n


## {revenue, costs, profit} per minute over all enterprises: costs include the
## goods, salaries and loan payments.
static func money(state: GameState, cfg: GameConfig) -> Dictionary:
	var profit := Business.total_profit(state, cfg)
	var revenue := 0.0
	var garage_l := 60.0 / maxf(Economy.arrival_interval(state, cfg), Economy.service_time(state, cfg)) * Economy.average_demand(cfg)
	revenue += garage_l * Economy.retail_price(cfg)
	for st in state.stations:
		revenue += Stations.liters_per_second(cfg, st) * 60.0 * Stations.retail_price(cfg, st)
	if Cafe.level(state) > 0:
		revenue += Cafe.flow(state, cfg)["revenue"]
	for id in state.sites:
		if not Sites.get_def(cfg, id).is_empty():
			revenue += Sites.flow(state, cfg, id)["revenue"]
	for id in state.cities:
		var f := Cities.flow(state, cfg, id)
		revenue += f["revenue"] + f["crude"] * Industry.price(cfg, "crude")
	var crude := Industry.crude_rate(state, cfg) * 60.0
	var refined := minf(crude, Industry.refinery_capacity(state, cfg) * 60.0) if Industry.refinery_built(state) else 0.0
	revenue += (crude - refined) * Industry.price(cfg, "crude") + refined * Industry.refined_value_per_bbl(state, cfg)
	revenue += Companies.dividends_per_minute(state, cfg)
	return {"revenue": revenue, "costs": maxf(0.0, revenue - profit), "profit": profit}


# --- Strategy ----------------------------------------------------------------------

static func strategies(cfg: GameConfig) -> Array:
	return data(cfg).get("strategies", [])


static func strategy(state: GameState) -> String:
	return str(state.corp.get("strategy", "balance"))


## Seconds of play until the strategy may be changed again.
static func wait_left(state: GameState, cfg: GameConfig) -> float:
	var at := float(state.corp["changed_at"])
	return 0.0 if at < 0.0 else clampf(at + float(data(cfg)["cooldown_s"]) - state.play_time_s, 0.0, float(data(cfg)["cooldown_s"]))


static func check_strategy(state: GameState, cfg: GameConfig, id: String) -> String:
	if GameConfig.find(strategies(cfg), id).is_empty() or id == strategy(state):
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, str(data(cfg)["feature"])):
		return R_LOCKED
	return R_WAIT if wait_left(state, cfg) > 0.0 else R_OK


static func set_strategy(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var reason := check_strategy(state, cfg, id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	state.corp["strategy"] = id
	state.corp["changed_at"] = state.play_time_s
	return {"ok": true, "reason": R_OK}


static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	if data(cfg).is_empty():
		return {}
	var out: Dictionary = GameConfig.find(strategies(cfg), strategy(state)).get("mods", {}).duplicate()
	Bonuses.add(out, "revenue", (level(state, cfg) - 1) * float(data(cfg)["bonus_revenue"]))
	return out


# --- History -----------------------------------------------------------------------

## Writes one sample per day of the game clock. When the list is full every
## second old sample goes, so the whole way stays visible.
static func record(state: GameState, cfg: GameConfig) -> bool:
	var day := Clockwork.day(cfg, Clockwork.now(state))
	if data(cfg).is_empty() or day <= int(state.corp["last_day"]):
		return false
	state.corp["last_day"] = day
	var list: Array = state.corp["history"]
	list.append({"t": Clockwork.now(state), "worth": roundf(Business.capitalization(state, cfg)),
		"profit": roundf(Business.total_profit(state, cfg)), "n": Business.enterprise_count(state, cfg)})
	if list.size() > int(data(cfg)["history_max"]):
		var kept: Array = []
		for i in list.size():
			if i % 2 == 0 or i == list.size() - 1:
				kept.append(list[i])
		state.corp["history"] = kept
	return true
