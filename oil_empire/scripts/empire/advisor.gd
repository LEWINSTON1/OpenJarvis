class_name Advisor
extends RefCounted
## What Mark would say now: first what goes wrong, then what to do next.
## Pure function of the state; returns {key, params, target} (target: screen
## to open, or "").


static func tip(state: GameState, cfg: GameConfig) -> Dictionary:
	if state.fuel_l < 1.0 and not Staff.is_hired(state, cfg):
		return _t("TIP_NO_FUEL")
	for st in state.stations:
		if st.get("status", "ok") == Stations.STATUS_NO_FUEL:
			return _t("TIP_STATION_FUEL", "stations")
	for l in Finance.loans(state):
		if l["late"]:
			return _t("TIP_LOAN_LATE", "company")
	for p in Personnel.list(state):
		if not p["paid"]:
			return _t("TIP_UNPAID", "company")
	if Cafe.level(state) > 0:
		for p in Cafe.menu(state, cfg):
			if not Cafe.in_stock(state, p):
				return _t("TIP_CAFE_STOCK", "cafe")
		var f := Cafe.flow(state, cfg)
		if f["limit"] != "" and Personnel.in_role(state, f["limit"]).size() < Personnel.places(state, cfg, f["limit"]):
			return _t("TIP_CAFE_STAFF", "cafe", {"role": "ROLE_" + str(f["limit"]).to_upper()})
	if float(state.brand["clean"]) < 0.35:
		return _t("TIP_DIRTY", "company")
	if Personnel.can_promote_mark(state, cfg):
		return _t("TIP_PROMOTE", "company")
	if int(state.player["points"]) > 0:
		for p in Perks.all(cfg):
			if Perks.check(state, cfg, p["id"]) == Perks.R_OK:
				return _t("TIP_POINTS", "company", {"n": int(state.player["points"])})
	if Progression.check_unlock(state, cfg) == Progression.R_OK:
		return _t("TIP_STAGE")
	if Cafe.check_upgrade(state, cfg) == Cafe.R_OK:
		return _t("TIP_CAFE_OPEN" if Cafe.level(state) == 0 else "TIP_CAFE_GROW", "cafe")
	for s in Sites.all(cfg):
		if Sites.level(state, s["id"]) == 0 and Sites.check_upgrade(state, cfg, s["id"]) == Sites.R_OK:
			return _t("TIP_SITE", "", {"name": s["name_key"]})
	for r in Personnel.roles(cfg, "company"):
		if Personnel.places(state, cfg, r["id"]) > Personnel.in_role(state, r["id"]).size() and state.cash >= float(r["hire_cost"]) * 1.5:
			return _t("TIP_HIRE", "company", {"role": "ROLE_" + str(r["id"]).to_upper()})
	for c in Cities.all(cfg):
		if Cities.check_open(state, cfg, c["id"]) == Cities.R_OK:
			return _t("TIP_CITY", "map", {"city": c["name_key"]})
	for id in state.cities:
		if Cities.free_plots(state, id) > 0:
			return _t("TIP_PLOT", "map", {"city": Cities.get_def(cfg, id)["name_key"]})
	for n in Business.bottlenecks(state, cfg):
		if float(n["lost"]) > maxf(20.0, Business.total_profit(state, cfg) * 0.08):
			return _t(n["key"], "stations" if n["id"] == "sales" else "industry", n["params"])
	if not cfg.empire.is_empty() and Player.level(state) >= 4:
		for r in Investments.options(state, cfg):
			if r["affordable"]:
				return _t("TIP_INVEST", "invest", {"name": r["name_key"], "m": ceili(r["minutes"])})
	for u in cfg.upgrades:
		if Upgrades.check(state, cfg, u["id"]) == Upgrades.R_OK:
			return _t("TIP_UPGRADE", "", {"name": u["name_key"]})
	var next := cfg.next_feature(Player.level(state))
	if not next.is_empty():
		return _t("TIP_NEXT", "", {"name": next["name_key"], "n": int(next["level"])})
	return _t("TIP_KEEP_GOING")


static func _t(key: String, target: String = "", params: Dictionary = {}) -> Dictionary:
	return {"key": key, "params": params, "target": target}
