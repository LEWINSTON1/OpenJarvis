class_name Ledger
extends RefCounted
## The financial report: where the money of a minute comes from and where it
## goes, by line of business, plus what each source brought in so far.
## Everything is taken from the same functions that pay the player.

const GROUPS: Array = [["stations", "station", "CAT_STATIONS"], ["service", "cafe", "CAT_SERVICE"], ["fields", "pumpjack", "CAT_FIELDS"],
	["refineries", "refinery", "CAT_REFINERIES"], ["warehouses", "warehouse", "CAT_WAREHOUSES"], ["transport", "truck", "CAT_TRANSPORT"], ["offices", "bank", "CAT_OFFICES"]]


## {rows: [{id, icon, name_key, income, costs, profit}], income, costs,
## profit}, per minute. Income is after the goods sold were paid for.
static func per_minute(state: GameState, cfg: GameConfig) -> Dictionary:
	var by := {}
	for e in Business.enterprises(state, cfg):
		var c: String = e["category"]
		if not by.has(c):
			by[c] = [0.0, 0.0]
		by[c][0] += float(e["profit"]) + float(e["costs"])
		by[c][1] += float(e["costs"])
	var rows: Array[Dictionary] = []
	for g in GROUPS:
		if by.has(g[0]):
			rows.append(_row(g[0], g[1], g[2], by[g[0]][0], by[g[0]][1]))
	if not cfg.empire.is_empty():
		for extra in [["dividends", "handshake", "FIN_DIVIDENDS", Companies.dividends_per_minute(state, cfg), 0.0],
				["salaries", "staff", "FIN_SALARIES", 0.0, Personnel.salaries_per_minute(state, cfg, "company")],
				["loans", "bank", "FIN_LOANS", 0.0, Finance.payments_per_minute(state)]]:
			if extra[3] > 0.0 or extra[4] > 0.0:
				rows.append(_row(extra[0], extra[1], extra[2], extra[3], extra[4]))
	var out := {"rows": rows, "income": 0.0, "costs": 0.0, "profit": 0.0}
	for r in rows:
		for k in ["income", "costs", "profit"]:
			out[k] += r[k]
	return out


static func _row(id: String, icon: String, name_key: String, income: float, costs: float) -> Dictionary:
	return {"id": id, "icon": icon, "name_key": name_key, "income": income, "costs": costs, "profit": income - costs}


## Money received and paid since the start: [[name_key, amount (- = paid)]].
static func totals(state: GameState) -> Array:
	var s := func(k: String) -> float: return state.stat(k)
	var other: float = s.call("station_revenue") + s.call("industry_revenue") + s.call("contract_revenue") + s.call("cafe_revenue") + s.call("site_revenue") + s.call("city_revenue") + s.call("dividends")
	var out := []
	for row in [["FIN_T_GARAGE", maxf(0.0, s.call("lifetime_revenue") - other)], ["FIN_T_STATIONS", s.call("station_revenue")], ["FIN_T_OIL", s.call("industry_revenue")],
			["FIN_T_CONTRACTS", s.call("contract_revenue")], ["FIN_T_CAFE", s.call("cafe_revenue")], ["FIN_T_SITES", s.call("site_revenue")], ["FIN_T_CITIES", s.call("city_revenue")],
			["FIN_DIVIDENDS", s.call("dividends")], ["FIN_T_REWARDS", s.call("mission_rewards")],
			["FIN_T_FUEL", -s.call("fuel_purchase_spent")], ["FIN_T_WAGES", -s.call("wages_paid")], ["FIN_SALARIES", -s.call("salaries_paid")],
			["FIN_T_SUPPLIES", -s.call("cafe_supplies")], ["FIN_T_OPERATING", -maxf(0.0, s.call("operating_costs") - s.call("salaries_paid"))], ["FIN_LOANS", -s.call("loans_paid")]]:
		if absf(row[1]) >= 0.01:
			out.append(row)
	return out
