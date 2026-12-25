extends TestCase
## Version 1.0 rules: cities, weather, events, rivals, deals, loans,
## reputation, totals and offline time, on the shipped data.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)
	st.cash = 5e7
	st.stage = 6
	st.player["level"] = 25
	mods()


func mods() -> void:
	cfg.set_modifiers(Bonuses.collect(st, cfg))


func city(id: String, kinds: Array) -> void:
	assert_true(Cities.open(st, cfg, id)["ok"], id)
	for k in kinds:
		assert_true(Cities.buy_land(st, cfg, id)["ok"])
		assert_true(Cities.build(st, cfg, id, k)["ok"], k)
	mods()


# --- Cities --------------------------------------------------------------------

func test_city_needs_level_land_and_right_type() -> void:
	st.player["level"] = 6
	assert_eq(Cities.open(st, cfg, "greenhill")["reason"], Cities.R_LOCKED)
	st.player["level"] = 7
	assert_eq(Cities.open(st, cfg, "ironford")["reason"], Cities.R_LEVEL)
	assert_true(Cities.open(st, cfg, "greenhill")["ok"])
	assert_eq(Cities.build(st, cfg, "greenhill", "station")["reason"], Cities.R_NO_LAND)
	assert_true(Cities.buy_land(st, cfg, "greenhill")["ok"])
	assert_eq(Cities.build(st, cfg, "greenhill", "rig")["reason"], Cities.R_UNKNOWN, "no oil in a suburb")
	assert_true(Cities.build(st, cfg, "greenhill", "station")["ok"])
	assert_eq(Cities.check_open(st, cfg, "emirata"), Cities.R_LOCKED, "abroad needs international")


func test_city_profit_shown_is_earned() -> void:
	city("ironford", ["station", "cafe", "depot", "warehouse", "refinery"])
	var f := Cities.flow(st, cfg, "ironford")
	var cash := st.cash
	for i in 60:
		Cities.step(st, cfg, 1.0)
	assert_almost(st.cash - cash, f["profit"], 0.05)
	assert_true(f["profit"] > 0.0)


func test_first_objects_pay_back_in_reasonable_time() -> void:
	for c in Cities.all(cfg):
		Cities.grant_open(st, cfg, c["id"])
		for k in Cities.kinds_for(cfg, c["id"]):
			if k["id"] in ["warehouse", "office"]:
				continue  # they pay through the others
			var gain := Cities.build_gain(st, cfg, c["id"], k["id"])
			var minutes := (Cities.build_cost(cfg, c["id"], k["id"]) + float(c["land_price"])) / gain
			assert_true(gain > 0.0 and minutes < 240.0, "%s/%s pays back in %.0f min" % [c["id"], k["id"], minutes])


func test_share_grows_with_stations_but_never_above_all() -> void:
	city("greenhill", ["station"])
	var one: float = Cities.flow(st, cfg, "greenhill")["share"]
	Cities.buy_land(st, cfg, "greenhill")
	Cities.build(st, cfg, "greenhill", "station")
	var two := Cities.flow(st, cfg, "greenhill")
	assert_true(two["share"] > one and two["share"] < 1.0)
	assert_true(two["liters"] <= two["demand"] + 0.001, "cannot sell more than the city wants")
	var total := 0.0
	for m in Companies.market(st, cfg, "greenhill"):
		total += m["share"]
	assert_almost(total, 1.0, 0.0001)


func test_rig_fills_crude_storage() -> void:
	city("blackwell", ["rig"])
	var before := float(st.industry["crude_bbl"])
	Cities.step(st, cfg, 60.0)
	assert_almost(float(st.industry["crude_bbl"]) - before, Cities.flow(st, cfg, "blackwell")["crude"], 0.01)
	st.industry["crude_bbl"] = Industry.crude_capacity(st, cfg)
	var cash := st.cash
	Cities.step(st, cfg, 60.0)
	assert_true(st.cash > cash, "surplus is sold at once")


func test_condition_and_repair() -> void:
	city("greenhill", ["station"])
	var good: float = Cities.flow(st, cfg, "greenhill")["liters"]
	st.cities["greenhill"]["objects"][0]["condition"] = 0.5
	assert_true(Cities.flow(st, cfg, "greenhill")["liters"] < good)
	assert_true(Cities.repair(st, cfg, "greenhill", 0)["ok"])
	assert_almost(Cities.flow(st, cfg, "greenhill")["liters"], good, 0.001)
	assert_false(Cities.repair(st, cfg, "greenhill", 0)["ok"])


# --- Day, weather, events ---------------------------------------------------------

func test_first_day_is_neutral_then_weather_matters() -> void:
	assert_true(Clockwork.modifiers(st, cfg).is_empty())
	var seen := {}
	for i in 400:
		seen[Clockwork.weather_at(cfg, 480.0 + i * 160.0)["id"]] = true
	assert_eq(seen.size(), cfg.emp("world")["weather"].size(), "every weather happens: %s" % [seen.keys()])
	assert_eq(Clockwork.time_text(cfg, 0.0), "06:00")
	assert_eq(Clockwork.part_at(cfg, 400.0)["id"], "night")


func test_average_weather_equals_step_by_step() -> void:
	st.world["t"] = 1000.0
	var avg := Clockwork.average_modifiers(st, cfg, 3600.0)
	var sum := {}
	for i in 3600:
		var m := Clockwork.modifiers_at(cfg, 1000.5 + i)
		for k in m:
			sum[k] = float(sum.get(k, 0.0)) + float(m[k]) / 3600.0
	for k in sum:
		assert_almost(avg[k], sum[k], 0.002, k)


func test_day_parts_even_out() -> void:
	var total := 0.0
	for p in cfg.emp("world")["parts"]:
		total += float(p["mods"].get("demand", 0.0))
	assert_almost(total, 0.0, 0.001, "night loses what the day wins")


func test_events_run_and_end() -> void:
	var asked := 0
	var started := 0
	for i in 3600 * 3:
		for e in Events.step(st, cfg, 1.0):
			asked += int(e["type"] == "asked")
			started += int(e["type"] == "started")
	assert_true(asked >= 3 and started >= 3, "%d asked, %d started" % [asked, started])
	assert_true(Events.active(st).size() <= 3)


func test_breakdown_decisions() -> void:
	assert_eq(Events.start(st, cfg, "breakdown"), "asked")
	var cost := float(Events.pending(st)["cost"])
	assert_true(cost >= 40.0)
	var cash := st.cash
	assert_true(Events.decide(st, cfg, "repair")["ok"])
	assert_almost(cash - st.cash, cost)
	assert_true(Events.modifiers(st, cfg).is_empty(), "repaired")
	Events.start(st, cfg, "breakdown")
	st.world["events"]["pending"]["left"] = 0.5
	Events.step(st, cfg, 1.0)
	assert_almost(Events.modifiers(st, cfg)["service_speed"], -0.35, 0.0001, "no answer: it stays broken")


func test_special_order_takes_fuel_and_pays() -> void:
	Events.start(st, cfg, "special_order")
	var liters := float(Events.pending(st)["liters"])
	st.fuel_l = liters - 1.0
	assert_eq(Events.decide(st, cfg, "deliver")["reason"], Events.R_NO_STOCK)
	st.fuel_l = liters
	var cash := st.cash
	assert_true(Events.decide(st, cfg, "deliver")["ok"])
	assert_almost(st.fuel_l, 0.0)
	assert_true(st.cash > cash + liters * Economy.retail_price(cfg) * 1.5)


# --- Rivals ---------------------------------------------------------------------------

func test_rivals_develop_and_stay_solvent() -> void:
	var before := {}
	for d in Companies.rivals(cfg):
		before[d["id"]] = Business.capitalization(st, cfg)
	var news := Companies.advance(st, cfg, 3600.0 * 10)
	assert_true(news.size() > 3)
	for d in Companies.rivals(cfg):
		var r := Companies.rec(st, d["id"])
		assert_true(Companies.station_count(st, d["id"]) >= 1)
		assert_true(is_finite(r["cash"]) and float(r["cash"]) > -50000.0, "%s cash %s" % [d["id"], r["cash"]])
		assert_true(int(r["level"]) > int(d["level"]) or Companies.station_count(st, d["id"]) > _sum(d["cities"]), "%s grows" % d["id"])


func _sum(d: Dictionary) -> int:
	var n := 0
	for v in d.values():
		n += int(v)
	return n


func test_rivals_answer_low_prices() -> void:
	Market.set_price_ratio(st, cfg, 0.8)
	Companies.advance(st, cfg, 1200.0)
	var cut := 0
	for d in Companies.rivals(cfg):
		cut += int(Companies.price_adj(st, d["id"]) < -0.02)
	assert_true(cut >= 2, "price war")
	Market.set_price_ratio(st, cfg, 1.2)
	Companies.advance(st, cfg, 3600.0)
	for d in Companies.rivals(cfg):
		assert_almost(Companies.price_adj(st, d["id"]), 0.0, 0.001, "prices recover")


func test_rivals_watch_where_you_build() -> void:
	city("greenhill", ["station"])
	assert_true(st.companies["growth"].has("greenhill"))


# --- Deals ---------------------------------------------------------------------------------

func test_offers_accept_counter_reject() -> void:
	var low := Deals.reserve(st, cfg, "t_ironstore")
	var r := Deals.propose(st, cfg, "t_ironstore", low * 0.3)
	assert_eq(r["answer"], Deals.REJECT)
	r = Deals.propose(st, cfg, "t_ironstore", low * 0.9)
	assert_eq(r["answer"], Deals.COUNTER)
	assert_true(r["counter"] >= low)
	assert_true(r["counter"] <= Deals.info(st, cfg, "t_ironstore")["ask"])
	var cash := st.cash
	r = Deals.propose(st, cfg, "t_ironstore", r["counter"])
	assert_eq(r["answer"], Deals.ACCEPT)
	assert_true(st.cash < cash)
	assert_true(Companies.is_owned(st, "t_ironstore"))
	assert_eq(Cities.objects(st, "ironford")[0]["kind"], "warehouse")
	assert_almost(Finance.debt(st), 8000.0, 0.01, "its debt is ours")


func test_talks_break_off_after_bad_offers() -> void:
	for i in 4:
		Deals.propose(st, cfg, "t_oldpump", 1.0)
	assert_eq(Deals.propose(st, cfg, "t_oldpump", 1e6)["reason"], Deals.R_COOLDOWN)
	st.market["t"] = Market.clock(st) + 700.0
	assert_eq(Deals.check(st, cfg, "t_oldpump"), Deals.R_OK)


func test_exchange_with_own_enterprise() -> void:
	city("greenhill", ["station", "cafe"])
	var worth := Deals.trade_in_value(st, cfg, {"city": "greenhill", "index": 0})
	assert_true(worth > 0.0)
	var n := Cities.count(st)
	var need := Deals.reserve(st, cfg, "t_ironstore")
	assert_eq(Deals.propose(st, cfg, "t_ironstore", maxf(0.0, need - worth + 1.0), {"city": "greenhill", "index": 0})["answer"], Deals.ACCEPT)
	assert_eq(Cities.count(st), n, "one away, one came")
	assert_eq(Cities.objects(st, "greenhill").size(), 1)


func test_loan_purchase_is_paid_back() -> void:
	var t := Deals.loan_terms(st, cfg, "t_bakery")
	st.cash = t["down"]
	assert_true(Deals.buy_with_loan(st, cfg, "t_bakery")["ok"])
	assert_almost(st.cash, 0.0, 0.01)
	assert_almost(Finance.debt(st), t["loan"], 0.01)
	Finance.step(st, 60.0)
	assert_true(Finance.loans(st)[0]["late"])
	assert_almost(st.cash, 0.0, 0.01, "no negative cash")
	st.cash = 1e7
	for i in 80:
		Finance.step(st, 60.0)
	assert_almost(Finance.debt(st), 0.0, 0.01)


func test_stakes_pay_dividends_then_take_over() -> void:
	assert_true(Deals.buy_stake(st, cfg, "sunny")["ok"])
	assert_true(Companies.dividends_per_minute(st, cfg) > 0.0)
	var stations := Companies.station_count(st, "sunny")
	for i in 3:
		assert_true(Deals.buy_stake(st, cfg, "sunny")["ok"])
	assert_true(Companies.is_owned(st, "sunny"))
	assert_eq(Cities.count(st, "station"), stations, "its stations are ours")
	assert_almost(st.stat("rivals_bought"), 1.0)
	for p in Market.rival_prices(st, cfg):
		assert_true(p["id"] != "sunny", "no longer a rival")


func test_buying_all_rivals_keeps_the_market_working() -> void:
	for id in ["blue", "rocket", "sunny"]:
		assert_true(Deals.buy_full(st, cfg, id)["ok"], id)
	mods()
	assert_true(is_finite(cfg.mod("demand")))
	assert_true(Business.total_profit(st, cfg) > 0.0)
	Companies.advance(st, cfg, 3600.0)


# --- Reputation -----------------------------------------------------------------------------

func test_reputation_follows_service() -> void:
	st.brand["clean"] = 0.0
	Market.set_price_ratio(st, cfg, 1.5)
	st.fuel_l = 0.0
	mods()
	for i in 60:
		Brand.step(st, cfg, 60.0)
	var bad := Brand.reputation(st)
	assert_true(bad < 45.0, "bad: %s" % bad)
	assert_true(Brand.modifiers(st, cfg)["demand"] < 0.0)
	Market.set_price_ratio(st, cfg, 0.9)
	st.fuel_l = 100.0
	st.upgrade_levels["dispenser_speed"] = 10
	mods()
	for i in 60:
		Brand.clean_up(st, cfg)
		Brand.step(st, cfg, 60.0)
	assert_true(Brand.reputation(st) > 75.0, "good: %s" % Brand.reputation(st))


# --- Whole company -----------------------------------------------------------------------

func build_company() -> void:
	Stations.buy(st, cfg, cfg.station_types()[0]["id"])
	for i in 3:
		Cafe.upgrade(st, cfg)
	st.cafe["auto"] = true
	for role in ["barista", "barista", "cashier", "cook", "cook", "engineer", "accountant"]:
		Personnel.hire(st, cfg, role, 0)
	Sites.upgrade(st, cfg, "shop")
	Sites.upgrade(st, cfg, "wash")
	city("greenhill", ["station", "cafe"])
	city("ironford", ["station", "depot"])
	st.upgrade_levels["fuel_attendant"] = 1
	st.upgrade_levels["dispenser_speed"] = 6
	mods()


func test_total_profit_equals_cash_earned() -> void:
	build_company()
	st.fuel_l = 0.0
	st.cash = 1e6
	var expected := 0.0
	for e in Business.enterprises(st, cfg):
		expected += e["profit"]
	expected -= Personnel.salaries_per_minute(st, cfg, "company")
	assert_almost(Business.total_profit(st, cfg), expected, 0.01, "sum of the parts")
	var r := OfflineProgress.compute(st, cfg, 3600.0)
	# Average weather differs from the present, so compare on the present.
	var frozen := cfg.mods.duplicate()
	var fixed := OfflineProgress._compute(st, cfg, 3600.0)
	cfg.set_modifiers(frozen)
	assert_almost(fixed["net_cash"] / 60.0, expected, absf(expected) * 0.06, "an hour earns what is shown")
	assert_true(r["net_cash"] > 0.0)


func test_offline_matches_live_play() -> void:
	build_company()
	st.cash = 1e6
	st.world["events"]["next_in"] = 1e9
	var copy := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	var r := OfflineProgress.compute(copy, cfg, 3600.0)
	OfflineProgress.apply(copy, cfg, r)
	for i in 3600:
		if Market.advance(st, cfg, 1.0) or i % 5 == 0:
			mods()
		Business.step(st, cfg, 1.0)
		Clockwork.advance(st, cfg, 1.0)
		Stations.step(st, cfg, 1.0)
		Staff.step(st, cfg, 1.0)
		GarageSim.step(st, cfg, 1.0)
	assert_almost((copy.cash - 1e6) / (st.cash - 1e6), 1.0, 0.05, "offline %s, live %s" % [copy.cash - 1e6, st.cash - 1e6])
	for key in ["cafe_revenue", "city_revenue", "site_revenue", "salaries_paid"]:
		assert_almost(copy.stat(key) / st.stat(key), 1.0, 0.05, key)
	assert_almost(copy.world["t"], st.world["t"], 1.0)


func test_poor_company_never_goes_negative() -> void:
	build_company()
	st.cash = 5.0
	st.fuel_l = 0.0
	Finance.add_loan(st, 1e6, 60.0, "X")
	for i in 600:
		Business.step(st, cfg, 1.0)
		Staff.step(st, cfg, 1.0)
		Stations.step(st, cfg, 1.0)
		assert_true(st.cash >= 0.0)
	var r := OfflineProgress.compute(st, cfg, 28800.0)
	OfflineProgress.apply(st, cfg, r)
	assert_true(st.cash >= 0.0)


func test_prestige_keeps_level_and_mark_resets_empire() -> void:
	build_company()
	st.stats["lifetime_revenue"] = 6e6
	Personnel.find(st, "mark")["level"] = 6
	Perks.buy(st, cfg, "profit1")
	st.player["points"] = 3
	assert_true(Prestige.activate(st, cfg)["ok"])
	assert_eq(Cafe.level(st), 0)
	assert_true(st.cities.is_empty() and st.sites.is_empty())
	assert_eq(Personnel.list(st).size(), 1)
	assert_eq(int(Personnel.find(st, "mark")["level"]), 6)
	assert_eq(int(st.player["points"]), 3)
	assert_eq(Player.level(st), 25)
	assert_eq(st.companies["list"].size(), 3)


func test_goal_bonus_is_permanent() -> void:
	assert_almost(Bonuses.goal_modifiers(st, cfg).get("demand", 0.0), 0.0)
	st.stats["city_stations"] = 10.0
	var tokens := int(st.player["tokens"])
	assert_true(Missions.claim(st, cfg, "g_stations_10")["ok"])
	assert_almost(Bonuses.goal_modifiers(st, cfg)["demand"], 0.05)
	assert_eq(int(st.player["tokens"]), tokens + 2)
	assert_false(Missions.claim(st, cfg, "g_stations_10")["ok"])


func test_chain_and_advice_always_answer() -> void:
	assert_eq(Business.chain(st, cfg).size(), 8)
	assert_false(Advisor.tip(st, cfg)["key"].is_empty())
	build_company()
	assert_eq(Business.enterprises(st, cfg).size(), Business.enterprise_count(st, cfg))
	assert_false(Advisor.tip(st, cfg)["key"].is_empty())
	assert_true(Business.capitalization(st, cfg) > st.cash)


func test_eras_follow_in_order() -> void:
	var fresh := GameState.new_game(cfg)
	assert_eq(Player.era(fresh, cfg), 1)
	fresh.stage = 6
	fresh.add_stat("countries_opened", 1.0)
	assert_eq(Player.era(fresh, cfg), 1, "no skipping")
	fresh.add_stat("cafes_opened", 1.0)
	assert_eq(Player.era(fresh, cfg), 2)
	fresh.add_stat("cities_opened", 3.0)
	fresh.add_stat("objects_built", 3.0)
	fresh.add_stat("wells_drilled", 6.0)
	assert_eq(Player.era(fresh, cfg), 5)


func test_weekly_tasks() -> void:
	st.last_active_unix = 0
	st.max_seen_unix = 86400 * 100
	assert_true(Daily.ensure_week(st, cfg, 0))
	assert_eq(st.weekly["picks"].size(), 3)
	st.max_seen_unix += 86400
	var id: String = st.weekly["picks"][0]
	var t := Daily.template(cfg, id)
	st.add_stat(t["stat"], Daily.target(st, t))
	var xp := Player.xp(st, cfg)
	assert_true(Daily.claim(st, cfg, id)["ok"])
	assert_true(Player.xp(st, cfg) >= xp + 40.0)
	assert_false(Daily.claim(st, cfg, id)["ok"])
	st.max_seen_unix += 86400 * 7
	assert_true(Daily.ensure_week(st, cfg, 0), "next week")
	assert_eq(Daily.week_number(4), 1, "Monday 5 Jan 1970")
	assert_eq(Daily.week_number(3), 0)


# --- Offers from rivals ---------------------------------------------------------

func _dominate() -> void:
	city("greenhill", ["station", "station", "station"])
	for id in ["blue", "rocket", "sunny"]:
		Companies.rec(st, id)["stations"]["greenhill"] = 0
	Companies.rec(st, "blue")["stations"]["greenhill"] = 1
	for i in 12:
		for o in Cities.objects(st, "greenhill"):
			o["level"] = 5
	assert_ge(Cities.share(st, cfg, "greenhill", Cities.objects(st, "greenhill")), 0.5)


func test_dominated_rival_offers_a_partnership_with_real_effect() -> void:
	_dominate()
	Companies.rec(st, "blue")["profit"] = 500.0
	var news := Companies._offer(st, cfg)
	assert_eq(news.get("key", ""), "NEWS_OFFER_TRUCE")
	assert_true(Companies.modifiers(st).is_empty(), "nothing before the answer")
	assert_true(Companies.answer_offer(st, true))
	assert_eq(int(Companies.rec(st, "blue")["truce"]), Companies.AGREEMENT_TICKS)
	assert_almost(Companies.modifiers(st)["contract_price"], 0.04, 0.0001)
	assert_false(Companies.answer_offer(st, true), "answered once")
	assert_true(Companies._offer(st, cfg).is_empty(), "a pause before the next offer")


func test_losing_rival_offers_itself_cheaper() -> void:
	_dominate()
	Companies.rec(st, "blue")["profit"] = -10.0
	var before: float = Deals.info(st, cfg, "blue")["price"]
	assert_eq(Companies._offer(st, cfg).get("key", ""), "NEWS_OFFER_SALE")
	Companies.answer_offer(st, true)
	assert_almost(Deals.info(st, cfg, "blue")["price"] / before, 0.85, 0.01)


func test_unanswered_offer_expires_as_refused() -> void:
	_dominate()
	Companies._offer(st, cfg)
	for i in Companies.OFFER_TICKS:
		Companies._offer(st, cfg)
	assert_true(Companies.offer(st).is_empty())
	assert_eq(int(Companies.rec(st, "blue")["truce"]), 0)


func test_shown_profit_of_a_company_is_what_the_player_gets() -> void:
	for id in ["greenhill", "ironford", "blackwell", "riverton", "northgate", "seaport", "goldbridge"]:
		Cities.open(st, cfg, id)
	mods()
	for d in Companies.rivals(cfg) + Companies.targets(cfg):
		var shown: float = Deals.info(st, cfg, d["id"])["profit"]
		var pay: float = Deals.info(st, cfg, d["id"])["debt_pay"]
		var before := Business.total_profit(st, cfg)
		assert_true(Deals.buy_full(st, cfg, d["id"])["ok"], d["id"])
		mods()
		var got := Business.total_profit(st, cfg) - before
		assert_almost(got, shown - pay, maxf(60.0, absf(shown) * 0.06), d["id"])
