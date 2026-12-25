class_name Industry
extends RefCounted
## Stages 3-4: oil extraction and refining.
##
## Each second:
##  1. Wells pay their running cost and pump crude into crude storage
##     (bbl/s = base * field multiplier * (1 + pumpjack bonus)); a full
##     storage stops them.
##  2. The refinery (if built) pays its running cost and turns crude into
##     gasoline and diesel (liters = bbl * 159 * yield), limited by its
##     capacity, the crude available and free product storage.
##  3. Auto-sell sells to the bulk market: crude above the refinery's reserve
##     (all crude without a refinery), gasoline and diesel.
## A running cost that cannot be paid stops that part (status "no_cash");
## cash never goes negative and nothing is produced from nothing.
## step() is linear within a step, so offline credit runs the same function
## in one-minute steps (OfflineProgress).

const R_OK := ""
const R_STAGE := "stage_locked"
const R_OWNED := "already_owned"
const R_REQUIRES := "locked"
const R_NO_CASH := Economy.R_NO_CASH
const R_UNKNOWN := "unknown"
const R_MAX := "max_level"
const R_EMPTY := "nothing_to_sell"

const STATUS_IDLE := "idle"
const STATUS_OK := "ok"
const STATUS_NO_CASH := "no_cash"
const STATUS_FULL := "full"
const STATUS_NO_CRUDE := "no_crude"

const RESOURCES: Array[String] = ["crude", "gasoline", "diesel"]


static func empty() -> Dictionary:
	return {
		"fields": [], "crude_bbl": 0.0, "crude_storage_level": 0,
		"refinery": {"built": false, "levels": {}},
		"gasoline_l": 0.0, "diesel_l": 0.0,
		"auto_sell": {"crude": true, "gasoline": true, "diesel": true},
		"status": {"wells": STATUS_IDLE, "refinery": STATUS_IDLE},
	}


## Restores a saved industry block; anything invalid falls back to defaults.
static func parse(raw: Variant) -> Dictionary:
	var out := empty()
	if not raw is Dictionary:
		return out
	if raw.get("fields") is Array:
		for f in raw["fields"]:
			if f is Dictionary and f.get("type") is String:
				var wells: Array = []
				if f.get("wells") is Array:
					for lv in f["wells"]:
						wells.append(maxi(0, int(_f(lv))))
				out["fields"].append({"type": f["type"], "wells": wells})
	out["crude_bbl"] = maxf(0.0, _f(raw.get("crude_bbl")))
	out["crude_storage_level"] = maxi(0, int(_f(raw.get("crude_storage_level"))))
	out["gasoline_l"] = maxf(0.0, _f(raw.get("gasoline_l")))
	out["diesel_l"] = maxf(0.0, _f(raw.get("diesel_l")))
	var ref: Variant = raw.get("refinery", {})
	if ref is Dictionary:
		out["refinery"]["built"] = bool(ref.get("built", false))
		if ref.get("levels") is Dictionary:
			for k in ref["levels"]:
				out["refinery"]["levels"][str(k)] = maxi(0, int(_f(ref["levels"][k])))
	var auto: Variant = raw.get("auto_sell", {})
	if auto is Dictionary:
		for r in RESOURCES:
			if auto.get(r) is bool:
				out["auto_sell"][r] = auto[r]
	return out


static func _f(v: Variant) -> float:
	return float(v) if (v is float or v is int) and is_finite(float(v)) else 0.0


# --- Wells and crude -------------------------------------------------------

static func well_rate(cfg: GameConfig, field_type: Dictionary, level: int) -> float:
	return cfg.ind("well_base_bbl_per_s") * float(field_type.get("output_multiplier", 0.0)) \
		* (1.0 + cfg.ind_sub("pumpjack", "per_level") * level) * (1.0 + cfg.mod("well_output"))


static func crude_rate(state: GameState, cfg: GameConfig) -> float:
	var total := 0.0
	for f in state.industry["fields"]:
		var ft := cfg.get_field_type(f["type"])
		for lv in f["wells"]:
			total += well_rate(cfg, ft, lv)
	return total


static func wells_count(state: GameState) -> int:
	var n := 0
	for f in state.industry["fields"]:
		n += f["wells"].size()
	return n


static func wells_cost_per_second(state: GameState, cfg: GameConfig) -> float:
	var total := 0.0
	for f in state.industry["fields"]:
		total += f["wells"].size() * float(cfg.get_field_type(f["type"]).get("well_cost_per_min", 0.0))
	return total / 60.0 * cfg.cost_factor(["running_costs", "production_costs"])


static func crude_capacity(state: GameState, cfg: GameConfig, level_override: int = -1) -> float:
	var lv: int = state.industry["crude_storage_level"] if level_override < 0 else level_override
	return (cfg.ind_sub("crude_storage", "base_bbl") + cfg.ind_sub("crude_storage", "per_level_bbl") * lv) * (1.0 + cfg.mod("storage"))


static func owns_field(state: GameState, type_id: String) -> bool:
	for f in state.industry["fields"]:
		if f["type"] == type_id:
			return true
	return false


static func next_well_cost(cfg: GameConfig, field: Dictionary) -> float:
	var ft := cfg.get_field_type(field["type"])
	return Economy.upgrade_cost(float(ft["well_cost"]), float(ft["well_growth"]), field["wells"].size())


static func pumpjack_cost(cfg: GameConfig, field: Dictionary, well_index: int) -> float:
	var ft := cfg.get_field_type(field["type"])
	return Economy.upgrade_cost(float(ft["well_cost"]) * cfg.ind_sub("pumpjack", "cost_factor"),
		cfg.ind_sub("pumpjack", "growth"), int(field["wells"][well_index]))


static func crude_storage_cost(state: GameState, cfg: GameConfig) -> float:
	return Economy.upgrade_cost(cfg.ind_sub("crude_storage", "base_cost"), cfg.ind_sub("crude_storage", "growth"),
		int(state.industry["crude_storage_level"]))


# --- Refinery ---------------------------------------------------------------

static func refinery_built(state: GameState) -> bool:
	return bool(state.industry["refinery"]["built"])


static func refinery_level(state: GameState, id: String) -> int:
	return int(state.industry["refinery"]["levels"].get(id, 0))


static func _ref_effect(state: GameState, cfg: GameConfig, stat: String, override: Dictionary) -> float:
	var total := 0.0
	for u in cfg.refinery_upgrades():
		if u["stat"] == stat:
			var lv := refinery_level(state, u["id"])
			if override.get("id", "") == u["id"]:
				lv = int(override["level"])
			total += float(u["per_level"]) * lv
	return total


static func refinery_capacity(state: GameState, cfg: GameConfig, override: Dictionary = {}) -> float:
	return cfg.ind_sub("refinery", "capacity_bbl_per_s") \
		* (1.0 + _ref_effect(state, cfg, "capacity_bonus", override) + cfg.mod("refinery_capacity"))


## [gasoline share, diesel share] of each barrel's liters. Efficiency raises
## both in proportion, up to max_total_yield.
static func yields(state: GameState, cfg: GameConfig, override: Dictionary = {}) -> Array[float]:
	var g := cfg.ind_sub("refinery", "gasoline_yield")
	var d := cfg.ind_sub("refinery", "diesel_yield")
	var total := minf(g + d + _ref_effect(state, cfg, "yield_bonus", override) + cfg.mod("refinery_yield"), cfg.ind_sub("refinery", "max_total_yield"))
	var k := total / (g + d)
	return [g * k, d * k]


static func gasoline_capacity(state: GameState, cfg: GameConfig, override: Dictionary = {}) -> float:
	return cfg.ind_sub("refinery", "gasoline_storage_l") * (1.0 + _ref_effect(state, cfg, "storage_bonus", override) + cfg.mod("storage"))


static func diesel_capacity(state: GameState, cfg: GameConfig, override: Dictionary = {}) -> float:
	return cfg.ind_sub("refinery", "diesel_storage_l") * (1.0 + _ref_effect(state, cfg, "storage_bonus", override) + cfg.mod("storage"))


static func refinery_cost_per_second(cfg: GameConfig) -> float:
	return cfg.ind_sub("refinery", "cost_per_min") / 60.0 * cfg.cost_factor(["running_costs", "production_costs"])


static func refinery_upgrade_cost(state: GameState, cfg: GameConfig, id: String) -> float:
	var u := cfg.get_refinery_upgrade(id)
	return Economy.upgrade_cost(cfg.ind_sub("refinery", "build_cost") * float(u.get("cost_factor", 0.0)),
		float(u.get("growth", 1.0)), refinery_level(state, id))


## Market value of the products of one barrel.
static func refined_value_per_bbl(state: GameState, cfg: GameConfig, override: Dictionary = {}) -> float:
	var y := yields(state, cfg, override)
	var lpb := cfg.ind("liters_per_barrel")
	return lpb * (y[0] * price(cfg, "gasoline") + y[1] * price(cfg, "diesel"))


## Expected net profit per minute of the oil business at full auto-sell
## (for the UI): crude sold or refined, minus running costs.
static func profit_per_minute(state: GameState, cfg: GameConfig, override: Dictionary = {}) -> float:
	var crude := crude_rate(state, cfg)
	var crude_price := price(cfg, "crude")
	var per_s := crude * crude_price - wells_cost_per_second(state, cfg)
	if refinery_built(state):
		var refined := minf(crude, refinery_capacity(state, cfg, override))
		per_s += refined * (refined_value_per_bbl(state, cfg, override) - crude_price) - refinery_cost_per_second(cfg)
	return per_s * 60.0


## Profit/min with one well's pumpjack (or a new well) changed: for UI hints.
static func profit_with_well(state: GameState, cfg: GameConfig, field_index: int, well_index: int, new_level: int) -> float:
	var copy := GameState.new()
	copy.industry = state.industry.duplicate(true)
	var wells: Array = copy.industry["fields"][field_index]["wells"]
	if well_index >= wells.size():
		wells.append(new_level)
	else:
		wells[well_index] = new_level
	return profit_per_minute(copy, cfg)


# --- Purchases --------------------------------------------------------------

static func check_buy_field(state: GameState, cfg: GameConfig, type_id: String) -> String:
	var ft := cfg.get_field_type(type_id)
	if ft.is_empty():
		return R_UNKNOWN
	if not Progression.has_feature(state, cfg, "oil"):
		return R_STAGE
	if owns_field(state, type_id):
		return R_OWNED
	var req := str(ft.get("requires", ""))
	if not req.is_empty() and not owns_field(state, req):
		return R_REQUIRES
	if state.cash + Economy.EPS < float(ft["price"]):
		return R_NO_CASH
	return R_OK


static func buy_field(state: GameState, cfg: GameConfig, type_id: String) -> Dictionary:
	var reason := check_buy_field(state, cfg, type_id)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, float(cfg.get_field_type(type_id)["price"]))
	state.industry["fields"].append({"type": type_id, "wells": []})
	return {"ok": true, "reason": R_OK, "index": state.industry["fields"].size() - 1}


static func check_drill(state: GameState, cfg: GameConfig, field_index: int) -> String:
	if field_index < 0 or field_index >= state.industry["fields"].size():
		return R_UNKNOWN
	var f: Dictionary = state.industry["fields"][field_index]
	if f["wells"].size() >= int(cfg.get_field_type(f["type"]).get("max_wells", 0)):
		return R_MAX
	if state.cash + Economy.EPS < next_well_cost(cfg, f):
		return R_NO_CASH
	return R_OK


static func drill_well(state: GameState, cfg: GameConfig, field_index: int) -> Dictionary:
	var reason := check_drill(state, cfg, field_index)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var f: Dictionary = state.industry["fields"][field_index]
	Economy.spend(state, next_well_cost(cfg, f))
	f["wells"].append(0)
	state.add_stat("wells_drilled", 1.0)
	return {"ok": true, "reason": R_OK, "count": f["wells"].size()}


static func check_pumpjack(state: GameState, cfg: GameConfig, field_index: int, well_index: int) -> String:
	if field_index < 0 or field_index >= state.industry["fields"].size():
		return R_UNKNOWN
	var f: Dictionary = state.industry["fields"][field_index]
	if well_index < 0 or well_index >= f["wells"].size():
		return R_UNKNOWN
	if int(f["wells"][well_index]) >= int(cfg.ind_sub("pumpjack", "max_level")):
		return R_MAX
	if state.cash + Economy.EPS < pumpjack_cost(cfg, f, well_index):
		return R_NO_CASH
	return R_OK


static func upgrade_pumpjack(state: GameState, cfg: GameConfig, field_index: int, well_index: int) -> Dictionary:
	var reason := check_pumpjack(state, cfg, field_index, well_index)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	var f: Dictionary = state.industry["fields"][field_index]
	Economy.spend(state, pumpjack_cost(cfg, f, well_index))
	f["wells"][well_index] = int(f["wells"][well_index]) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK, "level": f["wells"][well_index]}


static func upgrade_crude_storage(state: GameState, cfg: GameConfig) -> Dictionary:
	if not Progression.has_feature(state, cfg, "oil"):
		return {"ok": false, "reason": R_STAGE}
	if int(state.industry["crude_storage_level"]) >= int(cfg.ind_sub("crude_storage", "max_level")):
		return {"ok": false, "reason": R_MAX}
	if not Economy.spend(state, crude_storage_cost(state, cfg)):
		return {"ok": false, "reason": R_NO_CASH}
	state.industry["crude_storage_level"] = int(state.industry["crude_storage_level"]) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK}


static func check_build_refinery(state: GameState, cfg: GameConfig) -> String:
	if not Progression.has_feature(state, cfg, "refinery"):
		return R_STAGE
	if refinery_built(state):
		return R_OWNED
	if state.cash + Economy.EPS < cfg.ind_sub("refinery", "build_cost"):
		return R_NO_CASH
	return R_OK


static func build_refinery(state: GameState, cfg: GameConfig) -> Dictionary:
	var reason := check_build_refinery(state, cfg)
	if reason != R_OK:
		return {"ok": false, "reason": reason}
	Economy.spend(state, cfg.ind_sub("refinery", "build_cost"))
	state.industry["refinery"]["built"] = true
	return {"ok": true, "reason": R_OK}


static func refinery_upgrade_maxed(state: GameState, cfg: GameConfig, id: String) -> bool:
	var u := cfg.get_refinery_upgrade(id)
	if refinery_level(state, id) >= int(u.get("max_level", 0)):
		return true
	if u.get("stat") == "yield_bonus":
		var y := yields(state, cfg)
		return y[0] + y[1] >= cfg.ind_sub("refinery", "max_total_yield") - Economy.EPS
	return false


static func upgrade_refinery(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	if not refinery_built(state) or cfg.get_refinery_upgrade(id).is_empty():
		return {"ok": false, "reason": R_UNKNOWN}
	if refinery_upgrade_maxed(state, cfg, id):
		return {"ok": false, "reason": R_MAX}
	if not Economy.spend(state, refinery_upgrade_cost(state, cfg, id)):
		return {"ok": false, "reason": R_NO_CASH}
	state.industry["refinery"]["levels"][id] = refinery_level(state, id) + 1
	state.add_stat("upgrades_bought", 1.0)
	return {"ok": true, "reason": R_OK, "level": refinery_level(state, id)}


static func set_auto_sell(state: GameState, resource: String, on: bool) -> void:
	if resource in RESOURCES:
		state.industry["auto_sell"][resource] = on


# --- Selling ----------------------------------------------------------------

static func stock(state: GameState, resource: String) -> float:
	match resource:
		"crude":
			return float(state.industry["crude_bbl"])
		"gasoline":
			return float(state.industry["gasoline_l"])
		"diesel":
			return float(state.industry["diesel_l"])
	return 0.0


static func price(cfg: GameConfig, resource: String) -> float:
	var base := 0.0
	match resource:
		"crude":
			base = cfg.ind_sub("market", "crude_per_bbl")
		"gasoline":
			base = cfg.ind_sub("market", "gasoline_per_l")
		"diesel":
			base = cfg.ind_sub("market", "diesel_per_l")
	return base * (1.0 + cfg.mod("market_" + resource)) * (1.0 + cfg.mod("revenue"))


## Sells `amount` (clamped to stock) at the bulk market price. Returns revenue.
static func sell(state: GameState, cfg: GameConfig, resource: String, amount: float) -> float:
	var qty := clampf(amount, 0.0, stock(state, resource))
	if qty <= 0.0 or not resource in RESOURCES:
		return 0.0
	match resource:
		"crude":
			state.industry["crude_bbl"] = float(state.industry["crude_bbl"]) - qty
			state.add_stat("crude_sold", qty)
		"gasoline":
			state.industry["gasoline_l"] = float(state.industry["gasoline_l"]) - qty
		"diesel":
			state.industry["diesel_l"] = float(state.industry["diesel_l"]) - qty
	var revenue := qty * price(cfg, resource)
	Economy.add_cash(state, revenue)
	var counted := Market.book_crude_sale(state, cfg, qty, revenue) if resource == "crude" else revenue
	state.add_stat("industry_revenue", counted)
	state.add_stat("lifetime_revenue", counted)
	state.add_stat("lifetime_profit", counted)  # running costs are booked as operating costs
	return revenue


## Manual "Sell all" (keeps the refinery's crude reserve).
static func sell_all(state: GameState, cfg: GameConfig, resource: String) -> float:
	return sell(state, cfg, resource, stock(state, resource) - product_reserve(state, cfg, resource))


## Fuel that auto-sell (and "Sell") leaves in the tank for the trucks:
## one full load per truck, at most the tank.
static func product_reserve(state: GameState, cfg: GameConfig, resource: String) -> float:
	if resource == "crude":
		return crude_reserve(state, cfg)
	var fleet := Logistics.fleet_capacity(state, cfg)
	if fleet <= 0.0:
		return 0.0
	var cap := gasoline_capacity(state, cfg) if resource == "gasoline" else diesel_capacity(state, cfg)
	return minf(fleet, cap)


static func crude_reserve(state: GameState, cfg: GameConfig) -> float:
	if not refinery_built(state):
		return 0.0
	return minf(refinery_capacity(state, cfg) * cfg.ind_sub("refinery", "crude_reserve_s"), crude_capacity(state, cfg))


# --- Simulation -------------------------------------------------------------

## Advances wells, refinery and auto-sell by dt seconds. Returns revenue.
static func step(state: GameState, cfg: GameConfig, dt: float) -> float:
	if cfg.industry.is_empty() or not is_finite(dt) or dt <= 0.0:
		return 0.0
	var ind := state.industry
	var status: Dictionary = ind["status"]
	var revenue := 0.0
	# 1. Wells
	if wells_count(state) > 0:
		var cost := wells_cost_per_second(state, cfg) * dt
		if not Economy.spend(state, cost):
			status["wells"] = STATUS_NO_CASH
		else:
			state.add_stat("operating_costs", cost)
			var want := crude_rate(state, cfg) * dt
			var produced := clampf(crude_capacity(state, cfg) - float(ind["crude_bbl"]), 0.0, want)
			ind["crude_bbl"] = float(ind["crude_bbl"]) + produced
			state.add_stat("crude_produced", produced)
			status["wells"] = STATUS_OK if produced >= want - Economy.EPS else STATUS_FULL
	# 2. Refinery
	if refinery_built(state):
		var cost := refinery_cost_per_second(cfg) * dt
		if not Economy.spend(state, cost):
			status["refinery"] = STATUS_NO_CASH
		else:
			state.add_stat("operating_costs", cost)
			var y := yields(state, cfg)
			var lpb := cfg.ind("liters_per_barrel")
			var bbl := minf(refinery_capacity(state, cfg) * dt, float(ind["crude_bbl"]))
			bbl = minf(bbl, (gasoline_capacity(state, cfg) - float(ind["gasoline_l"])) / (lpb * y[0]))
			bbl = minf(bbl, (diesel_capacity(state, cfg) - float(ind["diesel_l"])) / (lpb * y[1]))
			bbl = maxf(0.0, bbl)
			ind["crude_bbl"] = float(ind["crude_bbl"]) - bbl
			ind["gasoline_l"] = float(ind["gasoline_l"]) + bbl * lpb * y[0]
			ind["diesel_l"] = float(ind["diesel_l"]) + bbl * lpb * y[1]
			state.add_stat("crude_refined", bbl)
			state.add_stat("gasoline_produced_l", bbl * lpb * y[0])
			state.add_stat("diesel_produced_l", bbl * lpb * y[1])
			if bbl >= refinery_capacity(state, cfg) * dt - Economy.EPS:
				status["refinery"] = STATUS_OK
			elif float(ind["crude_bbl"]) <= Economy.EPS:
				status["refinery"] = STATUS_NO_CRUDE
			else:
				status["refinery"] = STATUS_FULL
	# 3. Auto-sell
	var auto: Dictionary = ind["auto_sell"]
	if auto["crude"]:
		revenue += sell(state, cfg, "crude", stock(state, "crude") - crude_reserve(state, cfg))
	if auto["gasoline"]:
		revenue += sell(state, cfg, "gasoline", stock(state, "gasoline") - product_reserve(state, cfg, "gasoline"))
	if auto["diesel"]:
		revenue += sell(state, cfg, "diesel", stock(state, "diesel") - product_reserve(state, cfg, "diesel"))
	return revenue
