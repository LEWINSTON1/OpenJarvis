extends TestCase
## Version 1.0 rules: levels, perks, staff, cafe, service area, on the shipped data.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)
	st.cash = 1e7
	mods()


func mods() -> void:
	cfg.set_modifiers(Bonuses.collect(st, cfg))


func level_to(n: int) -> void:
	st.player["bonus_xp"] = Player.xp_for(cfg, n)
	Player.check_level_up(st, cfg)
	mods()


func test_shipped_config_is_valid() -> void:
	assert_eq(cfg.errors.size(), 0, str(cfg.errors))


# --- Levels -----------------------------------------------------------------

func test_level_up_pays_every_level_once() -> void:
	st.cash = 0.0
	st.player["bonus_xp"] = Player.xp_for(cfg, 6)
	var r := Player.check_level_up(st, cfg)
	assert_eq(r["to"], 6)
	assert_eq(int(st.player["points"]), 6, "one point per level, two for level 5")
	assert_eq(int(st.player["tokens"]), 1)
	assert_almost(st.cash, r["cash"])
	assert_true("cafe" in r["features"] and "employee" in r["features"] and not "map" in r["features"])
	assert_true(Player.check_level_up(st, cfg).is_empty(), "paid once")


func test_xp_comes_from_business_and_grows() -> void:
	var before := Player.xp(st, cfg)
	st.add_stat("lifetime_revenue", 1000.0)
	assert_true(Player.xp(st, cfg) > before + 100.0)
	for lv in range(2, 60):
		assert_true(Player.xp_for(cfg, lv + 1) > Player.xp_for(cfg, lv))


func test_features_open_by_level_or_stage() -> void:
	assert_false(Progression.has_feature(st, cfg, "cafe"))
	level_to(5)
	assert_true(Progression.has_feature(st, cfg, "cafe"))
	level_to(10)
	assert_false(Progression.has_feature(st, cfg, "refinery"), "level alone does not replace the stage")
	st.stage = 4
	assert_true(Progression.has_feature(st, cfg, "refinery"))


func test_old_save_keeps_stage_features_and_gets_level() -> void:
	st.stage = 5
	st.stats["lifetime_revenue"] = 1e6
	var d := st.to_dict()
	for k in ["player", "personnel", "cafe", "sites", "cities", "world", "companies", "finance", "brand", "weekly"]:
		d.erase(k)
	var old := GameState.from_dict(JSON.parse_string(JSON.stringify(d)), cfg)
	assert_true(old.player["intro_done"], "no intro for an existing company")
	assert_true(Progression.has_feature(old, cfg, "logistics"))
	Player.check_level_up(old, cfg)
	assert_true(Player.level(old) > 10, "level from past revenue")
	assert_eq(Personnel.list(old).size(), 1, "Mark joins")
	assert_eq(old.companies["list"].size(), 3)


func test_everything_survives_save_and_load() -> void:
	level_to(20)
	st.stage = 6
	Cafe.upgrade(st, cfg)
	Cafe.set_price(st, cfg, "coffee", 1.2)
	Sites.upgrade(st, cfg, "shop")
	Perks.buy(st, cfg, "profit1")
	Personnel.hire(st, cfg, "engineer", 1)
	Cities.open(st, cfg, "greenhill")
	Cities.buy_land(st, cfg, "greenhill")
	Cities.build(st, cfg, "greenhill", "station")
	Deals.buy_with_loan(st, cfg, "t_bakery")
	Brand.set_look(st, cfg, "My Oil", "star", "#3E86D0")
	Events.start(st, cfg, "breakdown")
	Clockwork.advance(st, cfg, 777.0)
	var text := JSON.stringify(st.to_dict())
	var back := GameState.from_dict(JSON.parse_string(text), cfg)
	assert_eq(JSON.stringify(JSON.parse_string(JSON.stringify(back.to_dict()))), JSON.stringify(JSON.parse_string(text)))


func test_garbage_blocks_fall_back_to_defaults() -> void:
	for junk in [5, "x", [], [1, {}], {"level": "a", "list": 3, "events": [], "loans": [{"left": -4}], "greenhill": 1}]:
		var d := st.to_dict()
		for k in ["player", "personnel", "cafe", "sites", "cities", "world", "companies", "finance", "brand", "weekly"]:
			d[k] = junk
		var s := GameState.from_dict(d, cfg)
		Business.step(s, cfg, 1.0)
		Companies.advance(s, cfg, 500.0)
		assert_true(is_finite(Business.capitalization(s, cfg)), str(junk))


# --- Perks -----------------------------------------------------------------------

func test_perk_needs_points_level_and_parents() -> void:
	assert_eq(Perks.check(st, cfg, "opt2"), Perks.R_LEVEL)
	level_to(10)
	assert_eq(Perks.check(st, cfg, "opt2"), Perks.R_REQUIRES)
	assert_true(Perks.buy(st, cfg, "opt1")["ok"])
	var points: int = st.player["points"]
	assert_true(Perks.buy(st, cfg, "opt2")["ok"])
	assert_eq(int(st.player["points"]), points - 2)
	assert_eq(Perks.buy(st, cfg, "opt2")["reason"], Perks.R_OWNED)
	mods()
	assert_almost(cfg.mod("production_costs"), 0.25)
	st.player["points"] = 0
	assert_eq(Perks.check(st, cfg, "oil1"), Perks.R_POINTS)


func test_every_perk_can_be_reached_and_changes_the_game() -> void:
	level_to(60)
	var spent := 0
	for p in Perks.all(cfg):
		var before := cfg.mods.duplicate()
		assert_true(Perks.buy(st, cfg, p["id"])["ok"], p["id"])
		spent += int(p["cost"])
		mods()
		assert_true(cfg.mod(p["effect"]["stat"]) > float(before.get(p["effect"]["stat"], 0.0)), p["id"])
	assert_true(spent <= 71, "points of 60 levels pay for the tree")


func test_storage_and_truck_mods_reach_the_modules() -> void:
	var tank := Economy.tank_capacity(st, cfg)
	var crude := Industry.crude_capacity(st, cfg)
	var trucks := Logistics.max_trucks(st, cfg)
	var pump := Economy.pump_rate(st, cfg)
	var m := cfg.mods.duplicate()
	m.merge({"storage": 0.5, "extra_trucks": 2.0, "service_speed": 1.0}, true)
	cfg.set_modifiers(m)
	assert_almost(Economy.tank_capacity(st, cfg), tank * 1.5)
	assert_almost(Industry.crude_capacity(st, cfg), crude * 1.5)
	assert_eq(Logistics.max_trucks(st, cfg), trucks + 2)
	assert_true(Economy.pump_rate(st, cfg) > pump * 1.5)


# --- Staff -------------------------------------------------------------------------

func test_every_role_has_an_effect() -> void:
	level_to(20)
	st.stage = 6
	Personnel.find(st, "mark")["role"] = "region_manager"
	mods()
	for r in Personnel.roles(cfg, "company"):
		if Personnel.in_role(st, r["id"]).is_empty():
			var before := cfg.mods.duplicate()
			assert_true(Personnel.hire(st, cfg, r["id"], 0)["ok"], r["id"])
			mods()
			for e in r["effects"]:
				if e["stat"] != "cleaning":
					assert_true(cfg.mod(e["stat"]) > float(before.get(e["stat"], 0.0)), r["id"])
	assert_true(Brand.has_cleaner(st))


func test_hire_limits_salary_and_unpaid() -> void:
	assert_eq(Personnel.hire(st, cfg, "engineer", 0)["reason"], Personnel.R_LOCKED)
	level_to(4)
	assert_true(Personnel.hire(st, cfg, "engineer", 0)["ok"])
	assert_eq(Personnel.hire(st, cfg, "engineer", 0)["reason"], Personnel.R_FULL)
	var p: Dictionary = Personnel.in_role(st, "engineer")[0]
	var cash := st.cash
	Personnel.step(st, cfg, 60.0)
	assert_almost(cash - st.cash, Personnel.salary(cfg, p), 0.001)
	assert_almost(p["xp"], 1.0)
	st.cash = 0.0
	Personnel.step(st, cfg, 60.0)
	assert_false(p["paid"])
	mods()
	assert_almost(cfg.mod("running_costs"), 0.0, 0.0001, "no bonus without pay")
	assert_almost(st.cash, 0.0)


func test_training_needs_experience_or_a_token() -> void:
	var m := Personnel.find(st, "mark")
	assert_eq(Personnel.train(st, cfg, "mark")["reason"], Personnel.R_NOT_READY)
	m["xp"] = 8.0
	var cash := st.cash
	assert_true(Personnel.train(st, cfg, "mark")["ok"])
	assert_eq(int(m["level"]), 2)
	assert_almost(m["xp"], 0.0)
	assert_true(st.cash < cash)
	assert_eq(Personnel.train(st, cfg, "mark", true)["reason"], Personnel.R_NO_TOKENS)
	st.player["tokens"] = 1
	assert_true(Personnel.train(st, cfg, "mark", true)["ok"])
	assert_eq(int(st.player["tokens"]), 0)


func test_mark_becomes_regional_director() -> void:
	level_to(7)
	assert_false(Personnel.promote_mark(st, cfg))
	Personnel.find(st, "mark")["level"] = 5
	assert_true(Personnel.promote_mark(st, cfg))
	mods()
	assert_true(cfg.mod("city_income") > 0.1)
	assert_true(Personnel.hire(st, cfg, "manager", 0)["ok"], "his old place is free")
	assert_false(Personnel.dismiss(st, "mark"), "he stays")


# --- Cafe ---------------------------------------------------------------------------

func open_cafe(lv: int = 1) -> void:
	level_to(5)
	for i in lv:
		assert_true(Cafe.upgrade(st, cfg)["ok"])
	mods()


func test_cafe_locked_until_level() -> void:
	assert_eq(Cafe.upgrade(st, cfg)["reason"], Cafe.R_LOCKED)
	open_cafe()
	assert_eq(Cafe.level(st), 1)
	assert_almost(st.stat("cafes_opened"), 1.0)


func test_cafe_profit_shown_is_profit_earned() -> void:
	open_cafe(3)
	for role in ["barista", "barista", "cashier", "cook", "cook"]:
		assert_true(Personnel.hire(st, cfg, role, 0)["ok"], role)
	mods()
	var f := Cafe.flow(st, cfg)
	var value := func() -> float:
		var v := st.cash
		for i in Cafe.ingredients(cfg):
			v += Cafe.stock(st, i["id"]) * float(i["price"])
		return v
	var before: float = value.call()
	for i in 60:
		Cafe.step(st, cfg, 1.0)
		for p in Personnel.list(st):
			if p["id"] != "mark":
				Economy.spend(st, Personnel.salary(cfg, p) / 60.0)
	assert_almost(value.call() - before, f["profit"], absf(f["profit"]) * 0.01 + 0.01)
	assert_true(f["profit"] > 0.0)


func test_cafe_product_stops_without_ingredient() -> void:
	open_cafe()
	assert_true(Cafe.flow(st, cfg)["shares"].has("coffee"))
	st.cafe["stock"]["beans"] = 0.0
	assert_false(Cafe.flow(st, cfg)["shares"].has("coffee"))
	st.cafe["stock"] = {}
	Cafe.step(st, cfg, 60.0)
	assert_almost(st.stat("cafe_revenue"), 0.0)
	assert_true(Cafe.fill(st, cfg) > 0.0)
	assert_almost(Cafe.stock(st, "beans"), Cafe.stock_capacity(st, cfg))


func test_cafe_never_sells_more_than_stock_and_auto_restock_costs_extra() -> void:
	open_cafe()
	for i in 200:
		Cafe.step(st, cfg, 60.0)
	for i in Cafe.used_ingredients(st, cfg):
		assert_true(Cafe.stock(st, i["id"]) >= 0.0)
	var sold := st.stat("cafe_served")
	for i in 20:
		Cafe.step(st, cfg, 60.0)
	assert_almost(st.stat("cafe_served"), sold, 0.5, "empty shelves")
	st.cafe["auto"] = true
	var plain := Cafe.fill_cost(st, cfg)
	assert_almost(Cafe.fill_cost(st, cfg, "", 0.15), plain * 1.15)
	for i in 20:
		Cafe.step(st, cfg, 60.0)
	assert_true(st.stat("cafe_served") > sold + 50.0)


func test_cafe_staff_shortens_the_queue() -> void:
	open_cafe(3)
	var alone := Cafe.flow(st, cfg)
	assert_true(alone["limit"] != "", "one person cannot serve them all")
	for i in 5:
		Cafe.step(st, cfg, 60.0)
	assert_almost(st.cafe["queue"], 14.0, 0.001, "queue is full")
	assert_true(st.stat("cafe_lost") > 0.0)
	for role in ["barista", "barista", "cashier", "cook", "cook"]:
		Personnel.hire(st, cfg, role, 0)
	var staffed := Cafe.flow(st, cfg)
	assert_true(staffed["rate"] > alone["rate"] * 1.8)
	assert_true(staffed["profit"] > alone["profit"])


func test_cafe_price_and_weather_change_demand() -> void:
	open_cafe(2)
	var base: float = Cafe.flow(st, cfg)["shares"]["coffee"]
	Cafe.set_price(st, cfg, "coffee", 1.8)
	assert_true(Cafe.flow(st, cfg)["shares"]["coffee"] < base * 0.6)
	assert_almost(Cafe.price(st, Cafe.product(cfg, "coffee")), 3.5 * 1.8, 0.001)
	Cafe.set_price(st, cfg, "coffee", 99.0)
	assert_almost(st.cafe["prices"]["coffee"], 2.0, 0.001, "clamped")
	var cold: float = Cafe.flow(st, cfg)["shares"]["cold"]
	var m := cfg.mods.duplicate()
	m["hot_drinks"] = 0.5
	m["cold_drinks"] = -0.4
	cfg.set_modifiers(m)
	assert_true(Cafe.flow(st, cfg)["shares"]["cold"] < cold)


func test_cafe_brings_cars() -> void:
	var before := Economy.arrival_interval(st, cfg)
	open_cafe(5)
	assert_true(Economy.arrival_interval(st, cfg) < before)


# --- Service area ------------------------------------------------------------------

func test_sites_earn_what_they_show() -> void:
	level_to(20)
	for s in Sites.all(cfg):
		st.brand["reputation"] = 80.0
		assert_true(Sites.upgrade(st, cfg, s["id"])["ok"], s["id"])
		var f := Sites.flow(st, cfg, s["id"])
		if s.has("mods"):  # serves the company: costs a little, helps everywhere
			assert_true(not Sites.modifiers(st, cfg).is_empty(), s["id"])
			continue
		assert_true(f["profit"] > 0.0, "%s earns with its first worker" % s["id"])
		assert_true(float(s["build_cost"]) / f["profit"] < 600.0, "%s pays back" % s["id"])
	var expected := 0.0
	for s in Sites.all(cfg):
		expected += Sites.flow(st, cfg, s["id"])["profit"]
	var cash := st.cash
	for i in 60:
		Sites.step(st, cfg, 1.0)
	assert_almost(st.cash - cash, expected, 0.01)


func test_site_workers_limit_and_reputation_gate() -> void:
	level_to(20)
	st.brand["reputation"] = 40.0
	assert_eq(Sites.upgrade(st, cfg, "hotel")["reason"], Sites.R_REPUTATION)
	Sites.upgrade(st, cfg, "shop")
	assert_true(Sites.hire(st, cfg, "shop")["ok"])
	assert_eq(Sites.hire(st, cfg, "shop")["reason"], Sites.R_FULL)
	Sites.dismiss(st, "shop")
	Sites.dismiss(st, "shop")
	assert_almost(Sites.flow(st, cfg, "shop")["served"], 0.0, 0.0001, "nobody there")
	st.cash = 0.0
	Sites.step(st, cfg, 10.0)
	assert_false(st.sites["shop"]["open"])
	assert_almost(st.cash, 0.0)


func test_every_condition_shown_to_the_player_has_a_text() -> void:
	var all := []
	for list in [cfg.missions, cfg.achievements]:
		for m in list:
			all.append(m["condition"])
	for s in cfg.stages:
		all.append_array(s["conditions"])
	for e in Player.eras(cfg):
		all.append_array(e.get("conditions", []))
	assert_gt(all.size(), 40)
	for lang in ["en", "ru"]:
		TranslationServer.set_locale(lang)
		for c in all:
			assert_false(ConditionText.label(c).begins_with("COND_"), str(c))
	TranslationServer.set_locale("en")
