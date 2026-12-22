class_name Market
extends RefCounted
## Fuel pricing, rival companies and the crude oil exchange.
##
## * The player sets one price level for the whole network (garage and
##   stations), as a ratio of each outlet's standard price.
## * Three rival companies reprice every `period_s` of game time. Customers
##   compare: demand = (rival average / your price ratio) ^ elasticity,
##   clamped to [demand_min, demand_max]. Cheaper = more cars, less margin.
## * Crude, gasoline and diesel bulk prices move every `commodity_period_s`.
## * Trading companies buy and sell crude at their own quotes, in limited
##   amounts per period.
##
## Every price is a pure function of the game clock `state.market.t`
## (seconds played, offline time included), so live play, offline credit
## and the price history agree. Period 0 is the standard market exactly.
##
## Results reach the rest of the economy as modifiers (see modifiers()):
## price_ratio, demand, market_crude/gasoline/diesel (all "x - 1").

const RESOURCES: Array[String] = ["crude", "gasoline", "diesel"]
const SIDE_BUY := "buy"     # the player buys from a trader
const SIDE_SELL := "sell"   # the player sells to a trader

const R_OK := ""
const R_STAGE := "stage_locked"
const R_UNKNOWN := "unknown"
const R_NO_CASH := Economy.R_NO_CASH
const R_NO_SPACE := "no_space"
const R_NO_STOCK := "no_stock"
const R_SOLD_OUT := "sold_out"


static func empty() -> Dictionary:
	return {"t": 0.0, "price_ratio": 1.0, "deals": {}, "credit": 0.0}


static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	var t: Variant = raw.get("t", 0.0)
	if (t is float or t is int) and is_finite(float(t)):
		out["t"] = maxf(0.0, float(t))
	var r: Variant = raw.get("price_ratio", 1.0)
	if (r is float or r is int) and is_finite(float(r)) and float(r) > 0.0:
		out["price_ratio"] = float(r)
	out["credit"] = maxf(0.0, _num(raw.get("credit")))
	var deals: Variant = raw.get("deals", {})
	if deals is Dictionary:
		for id in deals:
			var d: Variant = deals[id]
			if d is Dictionary:
				out["deals"][str(id)] = {
					"k": int(_num(d.get("k"))),
					"bought": maxf(0.0, _num(d.get("bought"))),
					"sold": maxf(0.0, _num(d.get("sold"))),
				}
	return out


static func _num(v: Variant) -> float:
	return float(v) if (v is float or v is int) and is_finite(float(v)) else 0.0


## Deterministic noise in [-1, 1] for (seed, k); 0 for k = 0 so the game
## starts on the standard market.
static func noise(seed_value: int, k: int) -> float:
	if k == 0:
		return 0.0
	var x := (seed_value * 374761393 + k * 668265263 + 1442695041) & 0xFFFFFFFF
	x = ((x ^ (x >> 13)) * 1274126177) & 0xFFFFFFFF
	x = x ^ (x >> 16)
	return float(x) / 4294967295.0 * 2.0 - 1.0


static func clock(state: GameState) -> float:
	return float(state.market.get("t", 0.0))


## Rival repricing period at game time t.
static func period_at(cfg: GameConfig, t: float) -> int:
	return int(floorf(t / maxf(1.0, cfg.mk("period_s"))))


static func commodity_period_at(cfg: GameConfig, t: float) -> int:
	return int(floorf(t / maxf(1.0, cfg.mk("commodity_period_s"))))


static func period(state: GameState, cfg: GameConfig) -> int:
	return period_at(cfg, clock(state))


static func commodity_period(state: GameState, cfg: GameConfig) -> int:
	return commodity_period_at(cfg, clock(state))


## Seconds until the rivals change their prices.
static func next_reprice_in(state: GameState, cfg: GameConfig) -> float:
	var p := maxf(1.0, cfg.mk("period_s"))
	return p - fmod(clock(state), p)


static func next_quote_in(state: GameState, cfg: GameConfig) -> float:
	var p := maxf(1.0, cfg.mk("commodity_period_s"))
	return p - fmod(clock(state), p)


# --- Rivals and your price -------------------------------------------------

static func rivals(cfg: GameConfig) -> Array:
	var r: Variant = cfg.market.get("rivals", [])
	return r if r is Array else []


## A rival's price as a ratio of the standard price, in period k.
static func rival_index(cfg: GameConfig, i: int, k: int) -> float:
	var r: Dictionary = rivals(cfg)[i]
	var trend := cfg.mk("trend_swing") * sin(TAU * k / maxf(1.0, cfg.mk("trend_periods")))
	return float(r.get("base", 1.0)) * (1.0 + trend + float(r.get("swing", 0.0)) * noise(int(r.get("seed", 0)), k))


static func rival_average(cfg: GameConfig, k: int) -> float:
	var list := rivals(cfg)
	if list.is_empty():
		return 1.0
	var total := 0.0
	for i in list.size():
		total += rival_index(cfg, i, k)
	return total / list.size()


## The same with the rivals' own decisions (price wars, see Companies);
## companies you bought are no longer rivals.
static func rival_average_for(state: GameState, cfg: GameConfig, k: int = -1) -> float:
	var at := period(state, cfg) if k < 0 else k
	var list := rivals(cfg)
	var total := 0.0
	var n := 0
	for i in list.size():
		var id := str(list[i].get("id", ""))
		if not Companies.is_owned(state, id):
			total += rival_index(cfg, i, at) * (1.0 + Companies.price_adj(state, id))
			n += 1
	return total / n if n > 0 else 1.0


static func price_ratio(state: GameState) -> float:
	return float(state.market.get("price_ratio", 1.0))


## Sets your price level (clamped to the allowed range, snapped to the
## step). Returns the value applied.
static func set_price_ratio(state: GameState, cfg: GameConfig, ratio: float) -> float:
	var step := maxf(0.001, cfg.mk("price_step"))
	var lo := cfg.mk("price_ratio_min") if cfg.mk("price_ratio_min") > 0.0 else 0.7
	var hi := cfg.mk("price_ratio_max") if cfg.mk("price_ratio_max") > 0.0 else 1.5
	var r := clampf(roundf((ratio if is_finite(ratio) else 1.0) / step) * step, lo, hi)
	state.market["price_ratio"] = snappedf(r, 0.0001)
	return r


static func demand_for(cfg: GameConfig, ratio: float, rival_avg: float) -> float:
	var e := cfg.mk("elasticity")
	var lo := cfg.mk("demand_min") if cfg.mk("demand_min") > 0.0 else 0.25
	var hi := cfg.mk("demand_max") if cfg.mk("demand_max") > 0.0 else 2.0
	return clampf(pow(rival_average_safe(rival_avg) / maxf(0.01, ratio), e), lo, hi)


static func rival_average_safe(v: float) -> float:
	return v if is_finite(v) and v > 0.0 else 1.0


## Customer multiplier right now (1 = as many as at the standard price).
static func demand(state: GameState, cfg: GameConfig) -> float:
	return demand_for(cfg, price_ratio(state), rival_average_for(state, cfg))


## Garage price per liter of each rival now (and in the previous period, to
## show whether it went up or down). [{id, name_key, price, before}]
static func rival_prices(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var base := cfg.num("retail_price_per_l")
	var k := period(state, cfg)
	var list := rivals(cfg)
	for i in list.size():
		var id := str(list[i].get("id", ""))
		if Companies.is_owned(state, id):
			continue
		var adj := 1.0 + Companies.price_adj(state, id)
		out.append({
			"id": id, "name_key": str(list[i].get("name_key", "")),
			"price": base * rival_index(cfg, i, k) * adj,
			"before": base * rival_index(cfg, i, maxi(0, k - 1)) * adj,
		})
	return out


## The price at which garage profit per minute is highest when customers
## (not the pump) are the limit: p* = e / (e - 1) * cost. Shown as a hint.
static func best_ratio_hint(state: GameState, cfg: GameConfig) -> float:
	var e := cfg.mk("elasticity")
	var base := cfg.num("retail_price_per_l")
	if e <= 1.0 or base <= 0.0:
		return 1.0
	var p := e / (e - 1.0) * maxf(state.fuel_avg_cost, cfg.num("wholesale_price_per_l"))
	return clampf(p / base, cfg.mk("price_ratio_min"), cfg.mk("price_ratio_max"))


# --- Commodities -----------------------------------------------------------

static func commodity_mult(cfg: GameConfig, resource: String, k: int) -> float:
	var c: Variant = cfg.market.get("commodities", {}).get(resource, {})
	if not c is Dictionary or c.is_empty():
		return 1.0
	var swing := float(c.get("swing", 0.0))
	var wave := sin(TAU * k / maxf(1.0, float(c.get("cycle", 1.0))))
	return maxf(0.2, 1.0 + swing * (0.65 * wave + 0.35 * noise(int(c.get("seed", 0)), k)))


## The last `count` market prices of a resource (oldest first), including
## the current one; earlier than the start of the game they are standard.
static func history(state: GameState, cfg: GameConfig, resource: String, count: int = -1) -> PackedFloat32Array:
	var n := count if count > 0 else int(cfg.mk("history_points"))
	var k := commodity_period(state, cfg)
	var out := PackedFloat32Array()
	for j in range(k - n + 1, k + 1):
		out.append(_standard_price(cfg, resource) * commodity_mult(cfg, resource, maxi(0, j)))
	return out


static func _standard_price(cfg: GameConfig, resource: String) -> float:
	match resource:
		"crude":
			return cfg.ind_sub("market", "crude_per_bbl")
		"gasoline":
			return cfg.ind_sub("market", "gasoline_per_l")
		"diesel":
			return cfg.ind_sub("market", "diesel_per_l")
	return 0.0


# --- Modifiers -------------------------------------------------------------

static func modifiers(state: GameState, cfg: GameConfig) -> Dictionary:
	if cfg.market.is_empty():
		return {}
	var k := commodity_period(state, cfg)
	return {
		"price_ratio": price_ratio(state) - 1.0,
		"demand": demand(state, cfg) - 1.0,
		"market_crude": commodity_mult(cfg, "crude", k) - 1.0,
		"market_gasoline": commodity_mult(cfg, "gasoline", k) - 1.0,
		"market_diesel": commodity_mult(cfg, "diesel", k) - 1.0,
	}


## Time-weighted average of the market modifiers over the next `seconds`
## (used for offline credit, which covers many periods at once).
static func average_modifiers(state: GameState, cfg: GameConfig, seconds: float) -> Dictionary:
	if cfg.market.is_empty() or seconds <= 0.0:
		return modifiers(state, cfg)
	var t0 := clock(state)
	var t1 := t0 + seconds
	var ratio := price_ratio(state)
	var out := {"price_ratio": ratio - 1.0, "demand": 0.0, "market_crude": 0.0, "market_gasoline": 0.0, "market_diesel": 0.0}
	# Rivals
	var p := maxf(1.0, cfg.mk("period_s"))
	var t := t0
	var guard := 0
	while t < t1 - Economy.EPS and guard < 2000:
		guard += 1
		var k := period_at(cfg, t)
		var end := minf(t1, (k + 1) * p)
		out["demand"] += demand_for(cfg, ratio, rival_average_for(state, cfg, k)) * (end - t)
		t = end
	out["demand"] = out["demand"] / seconds - 1.0
	# Commodities
	var cp := maxf(1.0, cfg.mk("commodity_period_s"))
	for res in RESOURCES:
		t = t0
		guard = 0
		var acc := 0.0
		while t < t1 - Economy.EPS and guard < 2000:
			guard += 1
			var k := commodity_period_at(cfg, t)
			var end := minf(t1, (k + 1) * cp)
			acc += commodity_mult(cfg, res, k) * (end - t)
			t = end
		out["market_" + res] = acc / seconds - 1.0
	return out


## Advances the market clock. Returns true when prices changed (a rival
## or commodity period boundary was crossed).
static func advance(state: GameState, cfg: GameConfig, dt: float) -> bool:
	if not is_finite(dt) or dt <= 0.0:
		return false
	var before_r := period(state, cfg)
	var before_c := commodity_period(state, cfg)
	state.market["t"] = clock(state) + dt
	return period(state, cfg) != before_r or commodity_period(state, cfg) != before_c


# --- Crude exchange --------------------------------------------------------

static func traders(cfg: GameConfig) -> Array:
	var t: Variant = cfg.market.get("traders", [])
	return t if t is Array else []


## Market crude price per barrel now, before the reputation bonus.
static func crude_market(state: GameState, cfg: GameConfig) -> float:
	return _standard_price(cfg, "crude") * commodity_mult(cfg, "crude", commodity_period(state, cfg))


## {id, name_key, bid, ask, buy_left, sell_left}: `bid` is what the trader
## pays you per barrel (with your reputation bonus), `ask` what you pay;
## `buy_left` barrels you can still buy from them this period, `sell_left`
## barrels they still take from you.
static func quote(state: GameState, cfg: GameConfig, i: int) -> Dictionary:
	var tr: Dictionary = traders(cfg)[i]
	var k := commodity_period(state, cfg)
	var seed_value := int(tr.get("seed", 0))
	var mkt := crude_market(state, cfg)
	var bid := mkt * (1.0 + float(tr.get("bid_bias", 0.0)) + float(tr.get("bid_swing", 0.0)) * noise(seed_value + 1, k + 1)) \
		* (1.0 + cfg.mod("revenue"))
	var ask := mkt * (1.0 + float(tr.get("ask_bias", 0.0)) + float(tr.get("ask_swing", 0.0)) * noise(seed_value + 2, k + 1))
	var deal := _deal(state, str(tr.get("id", "")), k)
	return {
		"id": str(tr.get("id", "")), "name_key": str(tr.get("name_key", "")),
		"bid": snappedf(bid, 0.01), "ask": snappedf(ask, 0.01),
		"buy_left": maxf(0.0, float(tr.get("sells_bbl", 0.0)) - float(deal["bought"])),
		"sell_left": maxf(0.0, float(tr.get("buys_bbl", 0.0)) - float(deal["sold"])),
	}


static func _deal(state: GameState, id: String, k: int) -> Dictionary:
	var deals: Dictionary = state.market["deals"]
	var d: Dictionary = deals.get(id, {})
	if d.is_empty() or int(d.get("k", -1)) != k:
		d = {"k": k, "bought": 0.0, "sold": 0.0}
		deals[id] = d
	return d


## Barrels a buy/sell of up to `qty` with trader i would actually move now.
static func tradable(state: GameState, cfg: GameConfig, i: int, side: String, qty: float) -> float:
	if i < 0 or i >= traders(cfg).size() or not is_finite(qty) or qty <= 0.0:
		return 0.0
	var q := quote(state, cfg, i)
	var crude := float(state.industry.get("crude_bbl", 0.0))
	if side == SIDE_BUY:
		var space := maxf(0.0, Industry.crude_capacity(state, cfg) - crude)
		var by_cash := state.cash / maxf(0.01, float(q["ask"]))
		return floorf(minf(minf(qty, float(q["buy_left"])), minf(space, by_cash)) + Economy.EPS)
	return floorf(minf(minf(qty, float(q["sell_left"])), crude) + Economy.EPS)


static func check_trade(state: GameState, cfg: GameConfig, i: int, side: String) -> String:
	if not Progression.has_feature(state, cfg, "oil"):
		return R_STAGE
	if i < 0 or i >= traders(cfg).size() or not side in [SIDE_BUY, SIDE_SELL]:
		return R_UNKNOWN
	var q := quote(state, cfg, i)
	var crude := float(state.industry.get("crude_bbl", 0.0))
	if side == SIDE_BUY:
		if float(q["buy_left"]) < 1.0:
			return R_SOLD_OUT
		if Industry.crude_capacity(state, cfg) - crude < 1.0:
			return R_NO_SPACE
		if state.cash + Economy.EPS < float(q["ask"]):
			return R_NO_CASH
	else:
		if float(q["sell_left"]) < 1.0:
			return R_SOLD_OUT
		if crude < 1.0:
			return R_NO_STOCK
	return R_OK


## Buys from / sells to trader i up to `qty` whole barrels (less when cash,
## storage, stock or the trader's limit is short).
## Returns {ok, reason, bbl, cash} (cash: spent when buying, earned when selling).
static func trade(state: GameState, cfg: GameConfig, i: int, side: String, qty: float) -> Dictionary:
	var reason := check_trade(state, cfg, i, side)
	if reason != R_OK:
		return {"ok": false, "reason": reason, "bbl": 0.0, "cash": 0.0}
	var bbl := tradable(state, cfg, i, side, qty)
	if bbl < 1.0:
		return {"ok": false, "reason": R_NO_CASH if side == SIDE_BUY else R_NO_STOCK, "bbl": 0.0, "cash": 0.0}
	var q := quote(state, cfg, i)
	var deal := _deal(state, str(q["id"]), commodity_period(state, cfg))
	if side == SIDE_BUY:
		var cost := snappedf(bbl * float(q["ask"]), 0.01)
		if not Economy.spend(state, cost):
			return {"ok": false, "reason": R_NO_CASH, "bbl": 0.0, "cash": 0.0}
		state.industry["crude_bbl"] = float(state.industry["crude_bbl"]) + bbl
		deal["bought"] = float(deal["bought"]) + bbl
		state.add_stat("crude_bought", bbl)
		state.add_stat("crude_purchase_spent", cost)
		state.market["credit"] = float(state.market.get("credit", 0.0)) + cost
		return {"ok": true, "reason": R_OK, "bbl": bbl, "cash": cost}
	var revenue := snappedf(bbl * float(q["bid"]), 0.01)
	state.industry["crude_bbl"] = maxf(0.0, float(state.industry["crude_bbl"]) - bbl)
	deal["sold"] = float(deal["sold"]) + bbl
	Economy.add_cash(state, revenue)
	state.add_stat("crude_sold", bbl)
	var counted := book_crude_sale(state, cfg, bbl, revenue)
	state.add_stat("industry_revenue", counted)
	state.add_stat("lifetime_revenue", counted)
	state.add_stat("lifetime_profit", counted)
	return {"ok": true, "reason": R_OK, "bbl": bbl, "cash": revenue}


## Reselling crude that was bought from traders is not new revenue: only
## the part above what it cost counts toward revenue goals and Reputation
## (so buying and reselling cannot farm them). Call after removing `bbl`
## from stock. Returns the revenue to count.
static func book_crude_sale(state: GameState, cfg: GameConfig, bbl: float, revenue: float) -> float:
	var credit := float(state.market.get("credit", 0.0))
	if credit <= 0.0:
		return revenue
	# Bought crude that was refined is no longer in stock: its cost no
	# longer offsets anything.
	var held := (float(state.industry.get("crude_bbl", 0.0)) + bbl) * crude_market(state, cfg) * 1.5
	credit = minf(credit, held)
	var offset := minf(credit, revenue)
	state.market["credit"] = credit - offset
	return revenue - offset
