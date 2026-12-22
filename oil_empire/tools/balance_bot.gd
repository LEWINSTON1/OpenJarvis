extends Node
## Dev tool (not shipped): plays the game with a simple, always active player
## and prints when levels, stages and systems open.
##   godot --headless --path . res://tools/balance_bot.tscn -- [--hours=8] [--step=10] [--seed-stage=1]
## The player claims every reward and buys the cheapest useful thing.

var hours := 8.0
var step := 20.0
var log_lines := {}
var spent := {}
var bought := {}
var last_buy := 0.0
var worst_wait := 0.0
var worst_at := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hours="):
			hours = float(a.substr(8))
		if a.begins_with("--step="):
			step = float(a.substr(7))
	SaveManager.save_dir = "user://bot_saves"
	GameManager.start_new_game()
	GameManager.running = false
	GameManager.finish_intro()
	var st: GameState = GameManager.state
	var cfg: GameConfig = GameManager.config
	var t := 0.0
	var seen_level := 0
	var seen_stage := 0
	var wall := Time.get_ticks_msec()
	var next_report := 0.0
	while t < hours * 3600.0:
		GameManager.advance(step)
		t += step
		_claims(st, cfg)
		for i in 12:
			if not _buy_one(st, cfg, t):
				break
		if st.cash < 0.0 or not is_finite(st.cash):
			print("!! cash ", st.cash, " at ", t)
			break
		if Player.level(st) != seen_level or st.stage != seen_stage:
			seen_level = Player.level(st)
			seen_stage = st.stage
			print("%s  level %2d  stage %d  cash %10.0f  profit/min %9.0f  era %d" % [_clock(t), seen_level, seen_stage, st.cash, Business.total_profit(st, cfg), Player.era(st, cfg)])
		if t >= next_report:
			next_report += 1800.0
			print("%s  -- revenue %.0f  profit/min %.0f  enterprises %d  reputation %.0f" % [_clock(t), st.stat("lifetime_revenue"), Business.total_profit(st, cfg), Business.enterprises(st, cfg).size(), st.brand["reputation"]])
	print("delivered l: ", st.stat("liters_delivered"), "  contracts: ", st.stat("contracts_completed"), "  own supply: ", st.stations.map(func(s: Dictionary) -> bool: return s.get("own_supply", false)))
	print("spent: ", spent)
	print("bought: ", bought)
	print("longest wait between purchases: %.0f s, at %s" % [worst_wait, _clock(worst_at)])
	print("wall ms ", Time.get_ticks_msec() - wall)
	get_tree().quit()


func _clock(t: float) -> String:
	return "%02d:%02d" % [int(t / 3600.0), int(fmod(t, 3600.0) / 60.0)]


func _claims(st: GameState, cfg: GameConfig) -> void:
	for list in [cfg.missions, cfg.achievements]:
		for m in list:
			if Missions.check_claim(st, cfg, m["id"]) == Missions.R_OK:
				GameManager.claim_mission(m["id"])
	for id in st.daily.get("picks", []) + st.weekly.get("picks", []):
		var tpl := Daily.template(cfg, id)
		if not tpl.is_empty() and Daily.is_complete(st, tpl) and not Daily.is_claimed(st, id):
			GameManager.claim_daily(id)
	if not Events.pending(st).is_empty():
		var def := Events.get_def(cfg, Events.pending(st)["id"])
		GameManager.decide_event(def["options"][0]["id"])
	if not Companies.offer(st).is_empty():
		GameManager.answer_offer(true)
	for p in Perks.all(cfg):
		if Perks.check(st, cfg, p["id"]) == Perks.R_OK:
			GameManager.buy_perk(p["id"])
	for r in cfg.research:
		if Research.check_start(st, cfg, r["id"]) == Research.R_OK and st.cash > float(r["cost"]) * 2.0:
			GameManager.start_research(r["id"])
	if Economy.free_tank_space(st, cfg) > 100.0 and st.fuel_l < 100.0:
		GameManager.fill_tank()
	if Cafe.level(st) > 0 and not st.cafe["auto"]:
		GameManager.set_cafe_auto(true)


## [cost, what, action] of everything on sale; buys the cheapest.
func _buy_one(st: GameState, cfg: GameConfig, t: float) -> bool:
	if Progression.check_unlock(st, cfg) == Progression.R_OK:
		_note("stage", 0.0, t)
		return GameManager.unlock_next_stage()
	if Progression.check_unlock(st, cfg) == Progression.R_NO_CASH:
		return false  # saves up for the next stage
	var o: Array = []
	for u in cfg.upgrades:
		if Upgrades.check(st, cfg, u["id"]) in [Upgrades.R_OK, Upgrades.R_NO_CASH]:
			o.append([Upgrades.next_cost(st, cfg, u["id"]), "garage", GameManager.purchase_upgrade.bind(u["id"]), _gain(st, cfg, st.upgrade_levels, u["id"])])
	if Progression.has_feature(st, cfg, "stations"):
		for d in cfg.stations["types"]:
			if Stations.check_buy(st, cfg, d["id"]) in [Stations.R_OK, Stations.R_NO_CASH]:
				o.append([float(d["price"]), "stations", GameManager.buy_station.bind(d["id"]), Stations.profit_per_minute(cfg, {"type": d["id"], "levels": {}})])
		for i in st.stations.size():
			for u in cfg.stations["upgrades"]:
				if Stations.check_upgrade(st, cfg, i, u["id"]) in [Stations.R_OK, Stations.R_NO_CASH]:
					var gain := Stations.profit_per_minute(cfg, st.stations[i], {u["id"]: Stations.level(st.stations[i], u["id"]) + 1}) - Stations.profit_per_minute(cfg, st.stations[i])
					if gain > 0.0:
						o.append([Stations.upgrade_cost(cfg, st.stations[i], u["id"]), "station_upg", GameManager.upgrade_station.bind(i, u["id"]), gain])
	if Progression.has_feature(st, cfg, "oil"):
		for d in cfg.industry["fields"]:
			if Industry.check_buy_field(st, cfg, d["id"]) in ["", "no_cash"]:
				o.append([float(d["price"]), "fields", GameManager.buy_field.bind(d["id"]), 1.5 * Industry.well_rate(cfg, d, 0) * 60.0 * Industry.price(cfg, "crude")])
		var fields: Array = st.industry["fields"]
		for i in fields.size():
			if Industry.check_drill(st, cfg, i) in ["", "no_cash"]:
				o.append([Industry.next_well_cost(cfg, fields[i]), "wells", GameManager.drill_well.bind(i), Industry.well_rate(cfg, cfg.get_field_type(fields[i]["type"]), 0) * 60.0 * Industry.price(cfg, "crude")])
			for w in fields[i]["wells"].size():
				if Industry.check_pumpjack(st, cfg, i, w) in ["", "no_cash"]:
					o.append([Industry.pumpjack_cost(cfg, fields[i], w), "pumpjacks", GameManager.upgrade_pumpjack.bind(i, w), 0.5 * Industry.well_rate(cfg, cfg.get_field_type(fields[i]["type"]), 0) * 60.0 * Industry.price(cfg, "crude")])
		for u in cfg.industry["refinery"]["upgrades"]:
			if Industry.refinery_built(st) and not Industry.refinery_upgrade_maxed(st, cfg, u["id"]):
				o.append([Industry.refinery_upgrade_cost(st, cfg, u["id"]), "ref_upg", GameManager.upgrade_refinery.bind(u["id"]), 0.04 * Business.total_profit(st, cfg)])
		if Industry.check_build_refinery(st, cfg) in ["", "no_cash"]:
			o.append([float(cfg.industry["refinery"]["build_cost"]), "refinery", GameManager.build_refinery, 0.15 * Business.total_profit(st, cfg)])
	if Cafe.check_upgrade(st, cfg) in ["", "no_cash"]:
		o.append([float(Cafe.level_def(cfg, Cafe.level(st) + 1)["cost"]), "cafe", GameManager.upgrade_cafe, _gain(st, cfg, st.cafe, "level")])
	for s in Sites.all(cfg):
		if Sites.check_upgrade(st, cfg, s["id"]) in ["", "no_cash"]:
			o.append([Sites.cost(st, cfg, s["id"]), "sites", GameManager.upgrade_site.bind(s["id"]), _site_gain(st, cfg, s["id"])])
	for s in Sites.all(cfg):
		if Sites.check_hire(st, cfg, s["id"]) == "" and st.cash > Sites.hire_cost(cfg, s["id"]) * 3.0:
			GameManager.hire_site_worker(s["id"])
	for i in st.stations.size():
		if Progression.has_feature(st, cfg, "logistics") and not st.stations[i].get("own_supply", false) and not Logistics.trucks(st).is_empty():
			GameManager.set_own_supply(i, true)
	for role in Personnel.roles(cfg):
		var c := Personnel.check_hire(st, cfg, role["id"], 0)
		if c in ["", "no_cash"]:
			o.append([Personnel.hire_cost(cfg, Personnel.candidates(st, cfg, role["id"])[0]) * 3.0, "staff", GameManager.hire_staff.bind(role["id"], 0), 0.06 * maxf(1.0, Business.total_profit(st, cfg))])
	for p in Personnel.list(st):
		if Personnel.check_train(st, cfg, p["id"], false) == "":
			o.append([Personnel.train_cost(cfg, p) * 2.0, "train", GameManager.train_staff.bind(p["id"])])
	if Progression.has_feature(st, cfg, "map"):
		for c in Cities.all(cfg):
			if Cities.check_open(st, cfg, c["id"]) in ["", "no_cash"]:
				o.append([float(c["open_cost"]) * 1.5, "cities", GameManager.open_city.bind(c["id"])])
			if Cities.check_land(st, cfg, c["id"]) in ["", "no_cash"] and Cities.free_plots(st, c["id"]) == 0:
				o.append([Cities.land_price(st, cfg, c["id"]) + Cities.build_cost(cfg, c["id"], "station"), "land", GameManager.buy_land.bind(c["id"])])
			var best := ""
			var best_gain := 0.0
			for k in Cities.kinds(cfg):
				if Cities.check_build(st, cfg, c["id"], k["id"]) in ["", "no_cash"]:
					var objs: Array = Cities.objects(st, c["id"])
					var g: float = Cities.flow(st, cfg, c["id"], objs + [Cities.new_object(k["id"])])["profit"] - Cities.flow(st, cfg, c["id"])["profit"]
					g /= Cities.build_cost(cfg, c["id"], k["id"])
					if g > best_gain:
						best_gain = g
						best = k["id"]
			if best != "":
				o.append([Cities.build_cost(cfg, c["id"], best), "build_" + best, GameManager.build_in_city.bind(c["id"], best), best_gain * Cities.build_cost(cfg, c["id"], best)])
			for i in Cities.objects(st, c["id"]).size():
				if Cities.check_upgrade(st, cfg, c["id"], i) in ["", "no_cash"]:
					o.append([Cities.upgrade_cost(st, cfg, c["id"], i), "city_upg", GameManager.upgrade_city_object.bind(c["id"], i), Cities.flow(st, cfg, c["id"])["objects"][i]["profit"] * 0.4])
	if Progression.has_feature(st, cfg, "deals"):
		for d in Companies.rivals(cfg) + Companies.targets(cfg):
			if Deals.check(st, cfg, d["id"]) in ["", "no_cash"]:
				o.append([Deals.info(st, cfg, d["id"])["price"], "companies", GameManager.buy_company.bind(d["id"], "full"), Deals.info(st, cfg, d["id"])["profit"]])
	if Progression.has_feature(st, cfg, "logistics"):
		if Logistics.check_buy_truck(st, cfg) in ["", "no_cash"]:
			o.append([Logistics.truck_price(st, cfg), "trucks", GameManager.buy_truck, 0.04 * Business.total_profit(st, cfg)])
		for c in Logistics.board(st):
			if Logistics.check_accept(st, cfg, c["id"]) == "" and Industry.stock(st, c["product"]) > float(c["volume"]) * 0.5:
				GameManager.accept_contract(c["id"])
	# Best payback among what a quarter of an hour of profit can reach; things
	# without a direct gain count as 1 % of the profit.
	var profit := maxf(10.0, Business.total_profit(st, cfg))
	o = o.filter(func(a: Array) -> bool: return a[0] <= st.cash + profit * 15.0)
	if o.is_empty():
		return false
	for a in o:
		var gain: float = a[3] if a.size() > 3 else 0.0
		a.append(a[0] / maxf(gain, profit * 0.01))
	o.sort_custom(func(a: Array, b: Array) -> bool: return a[-1] < b[-1])
	# Never spend the last money: fuel has to be bought as well.
	if o[0][0] + minf(60.0, o[0][0]) > st.cash:
		return false
	var before := st.cash
	var ok: Variant = o[0][2].call()
	if ok is bool and not ok:
		print("!! refused: ", o[0][1])
		return false
	_note(o[0][1], before - st.cash, t)
	if "--log" in OS.get_cmdline_user_args():
		print("   %s buys %s for %.0f" % [_clock(t), o[0][1], before - st.cash])
	return true


## Profit gained by one more level of `key` in `levels`.
func _gain(st: GameState, cfg: GameConfig, levels: Dictionary, key: String) -> float:
	var before := Business.total_profit(st, cfg)
	var had: bool = levels.has(key)
	levels[key] = int(levels.get(key, 0)) + 1
	var after := Business.total_profit(st, cfg)
	levels[key] = int(levels[key]) - 1
	if not had:
		levels.erase(key)
	return after - before


func _site_gain(st: GameState, cfg: GameConfig, id: String) -> float:
	var old: Dictionary = st.sites.get(id, {}).duplicate()
	var before := Business.total_profit(st, cfg)
	var lv := int(old.get("level", 0)) + 1
	st.sites[id] = {"level": lv, "workers": maxi(1, int(old.get("workers", 0))), "open": true}
	var after := Business.total_profit(st, cfg)
	if old.is_empty():
		st.sites.erase(id)
	else:
		st.sites[id] = old
	return after - before


func _note(what: String, cost: float, t: float) -> void:
	spent[what] = roundf(float(spent.get(what, 0.0)) + cost)
	bought[what] = int(bought.get(what, 0)) + 1
	if t - last_buy > worst_wait:
		worst_wait = t - last_buy
		worst_at = t
	last_buy = t
