class_name Investments
extends RefCounted
## "Where to invest": everything on sale compared by the minutes it takes to
## pay back. Gains are the difference the purchase makes to the company's
## profit now, taken from the same formulas the simulation uses.
##
## A row: {kind, icon, name_key, place (name key or ""), cost, gain, minutes,
## target (screen), act [GameManager method, arguments...], affordable}.

## Rows with a gain below this per minute are left out.
const MIN_GAIN := 0.05


static func options(state: GameState, cfg: GameConfig, limit: int = 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_garage(out, state, cfg)
	_stations(out, state, cfg)
	_service(out, state, cfg)
	_industry(out, state, cfg)
	_cities(out, state, cfg)
	for r in out:
		r["minutes"] = float(r["cost"]) / float(r["gain"])
		r["affordable"] = state.cash + Economy.EPS >= float(r["cost"])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["minutes"] < b["minutes"])
	return out.slice(0, limit) if limit > 0 else out


## The best row of every direction (kind), best first: the choice the player
## faces - one more station, the cafe, the wash or the oil?
static func by_kind(state: GameState, cfg: GameConfig) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	for r in options(state, cfg):
		if not seen.has(r["kind"]):
			seen[r["kind"]] = true
			out.append(r)
	return out


static func _add(out: Array[Dictionary], kind: String, icon: String, name_key: String, place: String, cost: float, gain: float, target: String, act: Array) -> void:
	if gain >= MIN_GAIN and cost > 0.0:
		out.append({"kind": kind, "icon": icon, "name_key": name_key, "place": place, "cost": cost, "gain": gain, "target": target, "act": act})


static func _open(reason: String) -> bool:
	return reason in ["", "no_cash"]


static func _garage(out: Array[Dictionary], state: GameState, cfg: GameConfig) -> void:
	var now := Business.garage_profit(state, cfg)
	for u in cfg.upgrades:
		if not _open(Upgrades.check(state, cfg, u["id"])) or u["id"] == "fuel_attendant":
			continue
		var had: Variant = state.upgrade_levels.get(u["id"])
		state.upgrade_levels[u["id"]] = Upgrades.level(state, u["id"]) + 1
		var gain := Business.garage_profit(state, cfg) - now
		if had == null:
			state.upgrade_levels.erase(u["id"])
		else:
			state.upgrade_levels[u["id"]] = had
		_add(out, "garage", "garage", u["name_key"], "ENT_GARAGE", Upgrades.next_cost(state, cfg, u["id"]), gain, "home", ["purchase_upgrade", u["id"]])


static func _stations(out: Array[Dictionary], state: GameState, cfg: GameConfig) -> void:
	for t in cfg.station_types():
		if _open(Stations.check_buy(state, cfg, t["id"])):
			_add(out, "station", "station", t["name_key"], "INV_NEW", float(t["price"]), Stations.profit_per_minute(cfg, {"type": t["id"], "levels": {}}), "stations", ["buy_station", t["id"]])
	for i in state.stations.size():
		var b := StationManagers.best_upgrade(cfg, state.stations[i])
		if not b.is_empty():
			_add(out, "station_up", "upgrade", str(cfg.get_station_upgrade(b["id"]).get("name_key", "")), str(Stations.type_def(cfg, state.stations[i])["name_key"]),
				b["cost"], b["gain"], "stations", ["upgrade_station", i, b["id"]])


static func _service(out: Array[Dictionary], state: GameState, cfg: GameConfig) -> void:
	if _open(Cafe.check_upgrade(state, cfg)):
		var now: float = Cafe.flow(state, cfg)["profit"] if Cafe.level(state) > 0 else 0.0
		state.cafe["level"] = Cafe.level(state) + 1
		var gain: float = Cafe.flow(state, cfg)["profit"] - now
		state.cafe["level"] = Cafe.level(state) - 1
		# A new cafe has no staff and no goods yet: count what it can sell.
		if gain < MIN_GAIN:
			gain = Cafe.potential_gain(state, cfg)
		_add(out, "cafe", "cafe", "FEAT_CAFE", "INV_NEW" if Cafe.level(state) == 0 else "ENT_GARAGE", float(Cafe.level_def(cfg, Cafe.level(state) + 1)["cost"]), gain, "cafe", ["upgrade_cafe"])
	for s in Sites.all(cfg):
		if not _open(Sites.check_upgrade(state, cfg, s["id"])):
			continue
		var lv := Sites.level(state, s["id"])
		var now: float = Sites.flow(state, cfg, s["id"])["profit"] if lv > 0 else 0.0
		var gain: float = Sites.flow(state, cfg, s["id"], {"level": lv + 1, "workers": maxi(1, Sites.workers(state, s["id"]))})["profit"] - now
		_add(out, "service", s["icon"], s["name_key"], "INV_NEW" if lv == 0 else "ENT_GARAGE", Sites.cost(state, cfg, s["id"]), gain, "site:" + str(s["id"]), ["upgrade_site", s["id"]])


static func _industry(out: Array[Dictionary], state: GameState, cfg: GameConfig) -> void:
	if not Progression.has_feature(state, cfg, "oil"):
		return
	var bbl := Industry.price(cfg, "crude")
	var fields: Array = state.industry["fields"]
	for i in fields.size():
		var ft := cfg.get_field_type(fields[i]["type"])
		var keep := cfg.cost_factor(["running_costs", "production_costs"])
		if _open(Industry.check_drill(state, cfg, i)):
			_add(out, "wells", "pumpjack", "INV_WELL", ft["name_key"], Industry.next_well_cost(cfg, fields[i]),
				Industry.well_rate(cfg, ft, 0) * 60.0 * bbl - float(ft["well_cost_per_min"]) * keep, "industry", ["drill_well", i])
		for w in fields[i]["wells"].size():
			if _open(Industry.check_pumpjack(state, cfg, i, w)):
				var lv := int(fields[i]["wells"][w])
				_add(out, "wells", "pumpjack", "INV_PUMPJACK", ft["name_key"], Industry.pumpjack_cost(cfg, fields[i], w),
					(Industry.well_rate(cfg, ft, lv + 1) - Industry.well_rate(cfg, ft, lv)) * 60.0 * bbl, "industry", ["upgrade_pumpjack", i, w])
	if _open(Industry.check_build_refinery(state, cfg)):
		var flow := minf(Industry.crude_rate(state, cfg), Industry.refinery_capacity(state, cfg)) * 60.0
		_add(out, "refinery", "refinery", "FEAT_REFINERY", "INV_NEW", cfg.ind_sub("refinery", "build_cost"),
			flow * (Industry.refined_value_per_bbl(state, cfg) - bbl) - Industry.refinery_cost_per_second(cfg) * 60.0, "industry", ["build_refinery"])
	elif Industry.refinery_built(state):
		var now := Industry.profit_per_minute(state, cfg)
		for u in cfg.refinery_upgrades():
			if Industry.refinery_upgrade_maxed(state, cfg, u["id"]):
				continue
			var lv := int(state.industry["refinery"]["levels"].get(u["id"], 0))
			var gain := Industry.profit_per_minute(state, cfg, {"id": u["id"], "level": lv + 1}) - now
			_add(out, "refinery", "refinery", str(u.get("name_key", "FEAT_REFINERY")), "FEAT_REFINERY", Industry.refinery_upgrade_cost(state, cfg, u["id"]), gain, "industry", ["upgrade_refinery", u["id"]])


static func _cities(out: Array[Dictionary], state: GameState, cfg: GameConfig) -> void:
	if not Progression.has_feature(state, cfg, "map"):
		return
	for c in Cities.all(cfg):
		var id: String = c["id"]
		var best := best_building(state, cfg, id)
		if best.is_empty():
			pass
		elif not Cities.is_open(state, id):
			if _open(Cities.check_open(state, cfg, id)):
				# Opening, the first plot and the building together.
				_add(out, "city", "map", c["name_key"], "INV_NEW", float(c["open_cost"]) + Cities.land_price(state, cfg, id) + float(best["cost"]), best["gain"], "map:" + id, ["open_city", id])
				out[-1]["pay_now"] = float(c["open_cost"])
		elif Cities.free_plots(state, id) > 0:
			_add(out, "build", Cities.kind_def(cfg, best["kind"])["icon"], "KIND_" + str(best["kind"]).to_upper(), c["name_key"], best["cost"], best["gain"], "map:" + id, ["build_in_city", id, best["kind"]])
		elif _open(Cities.check_land(state, cfg, id)):
			var land := Cities.land_price(state, cfg, id)
			_add(out, "build", Cities.kind_def(cfg, best["kind"])["icon"], "KIND_" + str(best["kind"]).to_upper(), c["name_key"], land + float(best["cost"]), best["gain"], "map:" + id, ["buy_land", id])
			if not out.is_empty() and out[-1]["act"][0] == "buy_land":
				out[-1]["pay_now"] = land
		var top := {}
		for i in Cities.objects(state, id).size():
			if _open(Cities.check_upgrade(state, cfg, id, i)):
				var cost := Cities.upgrade_cost(state, cfg, id, i)
				var gain := Cities.upgrade_gain(state, cfg, id, i)
				if gain >= MIN_GAIN and (top.is_empty() or cost / gain < float(top["cost"]) / float(top["gain"])):
					top = {"i": i, "cost": cost, "gain": gain}
		if not top.is_empty():
			var o: Dictionary = Cities.objects(state, id)[top["i"]]
			_add(out, "city_up", Cities.kind_def(cfg, o["kind"])["icon"], "KIND_" + str(o["kind"]).to_upper(), c["name_key"], top["cost"], top["gain"], "map:" + id, ["upgrade_city_object", id, top["i"]])


## The building that pays back soonest in a city: {kind, cost, gain} or {}.
static func best_building(state: GameState, cfg: GameConfig, id: String) -> Dictionary:
	var best := {}
	for k in Cities.kinds_for(cfg, id):
		if k.has("feature") and not Progression.has_feature(state, cfg, k["feature"]):
			continue
		var cost := Cities.build_cost(cfg, id, k["id"])
		var gain := Cities.build_gain(state, cfg, id, k["id"])
		if gain >= MIN_GAIN and (best.is_empty() or cost / gain < float(best["cost"]) / float(best["gain"])):
			best = {"kind": k["id"], "cost": cost, "gain": gain}
	return best
