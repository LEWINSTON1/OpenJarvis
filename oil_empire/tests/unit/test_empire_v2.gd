extends TestCase
## Version 2.0 rules on the shipped data: corporation, strategies, station
## managers, investments, offers, streak, seasons, events, chain, save v6.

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


func build_all() -> void:
	assert_true(Stations.buy(st, cfg, "roadside")["ok"])
	assert_true(Industry.buy_field(st, cfg, "prairie")["ok"])
	for i in 2:
		assert_true(Industry.drill_well(st, cfg, 0)["ok"])
	assert_true(Industry.build_refinery(st, cfg)["ok"])
	assert_true(Cities.open(st, cfg, "greenhill")["ok"])
	assert_true(Cities.buy_land(st, cfg, "greenhill")["ok"])
	assert_true(Cities.build(st, cfg, "greenhill", "station")["ok"])
	st.stations[0]["fuel_l"] = 1000.0
	st.fuel_l = 100.0
	mods()


# --- Corporation ------------------------------------------------------------

func test_corporation_level_follows_the_best_worth_and_pays() -> void:
	assert_eq(Corporation.level(st, cfg), 1)
	st.stats["best_capitalization"] = 100000.0
	assert_eq(Corporation.level(st, cfg), 3)
	assert_almost(Corporation.modifiers(st, cfg)["revenue"], 0.02)
	assert_almost(Corporation.progress(st, cfg)["ratio"], 0.0)
	st.stats["best_capitalization"] = 1e12
	assert_eq(Corporation.level(st, cfg), 10)
	assert_almost(Corporation.progress(st, cfg)["ratio"], 1.0)


func test_strategy_works_and_needs_a_pause() -> void:
	assert_eq(Corporation.set_strategy(st, cfg, "nonsense")["reason"], Corporation.R_UNKNOWN)
	var was := cfg.mod("revenue")
	assert_true(Corporation.set_strategy(st, cfg, "profit")["ok"])
	mods()
	assert_almost(cfg.mod("revenue") - was, 0.06)
	assert_eq(Corporation.set_strategy(st, cfg, "growth")["reason"], Corporation.R_WAIT)
	st.play_time_s += 601.0
	var before := Cities.land_price(st, cfg, "greenhill")
	assert_true(Corporation.set_strategy(st, cfg, "growth")["ok"])
	mods()
	assert_true(Cities.land_price(st, cfg, "greenhill") < before, "building is cheaper")


func test_history_one_sample_a_day_and_never_too_long() -> void:
	assert_true(Corporation.record(st, cfg))
	assert_false(Corporation.record(st, cfg), "once a day")
	for i in 200:
		st.corp["last_day"] = -1
		Corporation.record(st, cfg)
	assert_true(st.corp["history"].size() <= int(Corporation.data(cfg)["history_max"]))


func test_corporation_figures() -> void:
	build_all()
	var m := Corporation.money(st, cfg)
	assert_almost(m["revenue"] - m["costs"], m["profit"], 0.01)
	assert_almost(m["profit"], Business.total_profit(st, cfg), 0.01)
	assert_true(m["costs"] > 0.0)
	assert_true(Corporation.employees(st, cfg) > 0)
	assert_true(Corporation.rating(st, cfg) in Corporation.GRADES)
	var r := Corporation.ranking(st, cfg)
	for i in r.size() - 1:
		assert_true(r[i]["worth"] >= r[i + 1]["worth"])
	assert_true(Corporation.place(st, cfg) >= 1)


# --- Station managers -------------------------------------------------------

func test_station_manager_hired_paid_learns_and_invests() -> void:
	assert_eq(StationManagers.hire(st, cfg, 0)["reason"], StationManagers.R_UNKNOWN)
	build_all()
	var s := st.stations[0]
	var interval := Stations.arrival_interval(cfg, s)
	var costs := Stations.operating_cost_per_second(cfg, s)
	var cash := st.cash
	assert_true(StationManagers.hire(st, cfg, 0)["ok"])
	assert_almost(cash - st.cash, StationManagers.hire_cost(cfg, s))
	assert_true(Stations.arrival_interval(cfg, s) < interval, "more customers")
	assert_true(Stations.operating_cost_per_second(cfg, s) > costs, "a salary")
	assert_eq(StationManagers.hire(st, cfg, 0)["reason"], StationManagers.R_UNKNOWN, "one per station")
	assert_true(StationManagers.auto_step(st, cfg).is_empty(), "not allowed to spend yet")
	s["auto"] = true
	var done := StationManagers.auto_step(st, cfg)
	assert_eq(done.size(), 1)
	assert_true(done[0]["cost"] <= cash * 0.25)
	st.cash = 1.0
	assert_true(StationManagers.auto_step(st, cfg).is_empty(), "keeps to the budget")
	StationManagers.work(st, cfg, 16.0)
	assert_eq(int(s["manager"]["level"]), 2)
	StationManagers.work(st, cfg, 1e6)
	assert_eq(int(s["manager"]["level"]), 5)
	assert_true(StationManagers.dismiss(st, 0))
	assert_false(StationManagers.dismiss(st, 0))
	assert_false(s["auto"])


func test_closed_station_teaches_nothing() -> void:
	build_all()
	StationManagers.hire(st, cfg, 0)
	st.stations[0]["status"] = Stations.STATUS_NO_FUEL
	StationManagers.work(st, cfg, 100.0)
	assert_almost(st.stations[0]["manager"]["xp"], 0.0)


# --- Investments ------------------------------------------------------------

func test_investments_are_sorted_true_and_leave_the_state_alone() -> void:
	build_all()
	var before := JSON.stringify(st.to_dict())
	var rows := Investments.options(st, cfg)
	assert_eq(JSON.stringify(st.to_dict()), before, "looking changes nothing")
	assert_true(rows.size() > 5)
	for i in rows.size() - 1:
		assert_true(rows[i]["minutes"] <= rows[i + 1]["minutes"])
	for r in Investments.by_kind(st, cfg):
		assert_true(GameManager.has_method(r["act"][0]), str(r["act"]))
	# The promised gain is what the company really earns more.
	for r in rows:
		if r["kind"] == "station_up":
			var was := Business.total_profit(st, cfg)
			assert_true(Stations.upgrade(st, cfg, r["act"][1], r["act"][2])["ok"])
			assert_almost(Business.total_profit(st, cfg) - was, r["gain"], 0.01)
			break


func test_investments_from_the_first_minute() -> void:
	var fresh := GameState.new_game(cfg)
	cfg.set_modifiers(Bonuses.collect(fresh, cfg))
	assert_false(Investments.options(fresh, cfg).is_empty())


# --- Offers, gifts, seasons -------------------------------------------------

func test_offers_change_by_day_and_are_taken_once() -> void:
	var today := Offers.todays(cfg, 20000)
	assert_eq(today.size(), 3)
	assert_eq(JSON.stringify(today), JSON.stringify(Offers.todays(cfg, 20000)))
	for day in range(20000, 20030):
		for o in Offers.todays(cfg, day):
			if Offers.is_taken(st, o["id"], day):
				assert_true(false, "a new day starts fresh")
			st.fuel_l = 0.0
			var cash := st.cash
			assert_true(Offers.take(st, cfg, o["id"], day)["ok"], o["id"])
			assert_true(st.cash < cash)
			assert_eq(Offers.take(st, cfg, o["id"], day)["reason"], Offers.R_TAKEN)
		assert_true(Offers.is_taken(st, st.boosts["offers_taken"][0], day - 1), "turning the clock back does not help")
	st.cash = 0.0
	assert_eq(Offers.take(st, cfg, Offers.todays(cfg, 30000)[0]["id"], 30000)["reason"], Offers.R_NO_CASH)


func test_streak_grows_breaks_and_pays_at_the_marks() -> void:
	for day in range(100, 103):
		assert_true(Boosts.take_gift(st, cfg, day)["ok"])
		assert_eq(int(st.boosts["streak"]), day - 99)
	assert_eq(Boosts.streak_tokens(cfg, 3), 1)
	assert_almost(Boosts.streak_bonus(cfg, 3), 0.2)
	assert_almost(Boosts.streak_bonus(cfg, 500), 1.0)
	assert_false(Boosts.take_gift(st, cfg, 102)["ok"], "one a day")
	assert_false(Boosts.take_gift(st, cfg, 50)["ok"], "not in the past")
	assert_true(Boosts.take_gift(st, cfg, 110)["ok"])
	assert_eq(int(st.boosts["streak"]), 1)
	assert_eq(int(st.boosts["best_streak"]), 3)


func _unix(date: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(date + "T12:00:00"))


func test_season_starts_ends_and_pays_the_chest_once() -> void:
	assert_eq(Season.at(cfg, _unix("2026-12-24"), 0)["key"], "winter-2026")
	assert_eq(Season.at(cfg, _unix("2027-01-10"), 0)["key"], "winter-2026", "over New Year")
	assert_eq(Season.at(cfg, _unix("2027-01-15"), 0)["days_left"], 1)
	assert_true(Season.at(cfg, _unix("2026-11-10"), 0).is_empty())
	st.max_seen_unix = _unix("2026-12-24")
	assert_true(Season.ensure(st, cfg, 0))
	assert_false(Season.ensure(st, cfg, 0))
	assert_eq(Season.tasks(st, cfg).size(), 3)
	assert_eq(Season.claim_chest(st, cfg)["reason"], Season.R_NOT_DONE)
	for t in Season.tasks(st, cfg):
		st.add_stat(t["stat"], 1e9)
	assert_true(Daily.claim(st, cfg, Season.tasks(st, cfg)[0]["id"])["ok"])
	assert_false(Daily.claim(st, cfg, Season.tasks(st, cfg)[0]["id"])["ok"])
	var tokens := int(st.player["tokens"])
	assert_true(Season.claim_chest(st, cfg)["ok"])
	assert_eq(int(st.player["tokens"]), tokens + 3)
	assert_eq(Season.claim_chest(st, cfg)["reason"], Season.R_CLAIMED)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(Season.claim_chest(back, cfg)["reason"], Season.R_CLAIMED, "survives a restart")
	st.max_seen_unix = _unix("2027-02-01")
	assert_true(Season.ensure(st, cfg, 0))
	assert_true(Season.tasks(st, cfg).is_empty())
	assert_false(Daily.claim(st, cfg, "s_winter_up")["ok"], "too late")


# --- Events -----------------------------------------------------------------

func test_every_event_every_answer() -> void:
	build_all()
	assert_true(Cafe.upgrade(st, cfg)["ok"])
	Personnel.hire(st, cfg, "engineer", 0)
	st.industry["gasoline_l"] = 5000.0
	for e in Events.all(cfg):
		for o in e.get("options", []):
			st.cash = 5e6
			st.fuel_l = 0.0 if o.has("fill") else Economy.tank_capacity(st, cfg)
			st.brand["reputation"] = 50.0
			assert_eq(Events.start(st, cfg, e["id"]), "asked")
			var r := Events.decide(st, cfg, o["id"])
			if o.has("product") and not r["ok"]:
				assert_eq(r["reason"], Events.R_NO_STOCK)
				st.world["events"]["pending"] = {}
				continue
			assert_true(r["ok"], "%s %s: %s" % [e["id"], o["id"], r.get("reason", "")])
			assert_true(st.cash >= 0.0)
			assert_true(Events.pending(st).is_empty())
			mods()
	assert_true(Events.log_of(st).size() <= Events.LOG_MAX)


## No answer never costs money: the last option is free.
func test_ignoring_an_event_is_free() -> void:
	for e in Events.all(cfg):
		if e.has("options"):
			var last: Dictionary = e["options"][-1]
			assert_false(last.has("cost_min") or last.has("land") or last.has("fill"), e["id"])


func test_inspection_depends_on_cleanliness() -> void:
	for clean in [0.9, 0.2]:
		st.brand["clean"] = clean
		st.brand["reputation"] = 50.0
		Events.start(st, cfg, "inspection")
		var r := Events.decide(st, cfg, "as_is")
		assert_eq(r["passed"], clean > 0.6)
		assert_true(st.brand["reputation"] > 50.0 if clean > 0.6 else st.brand["reputation"] < 50.0)


# --- Chain ------------------------------------------------------------------

func test_chain_profit_adds_up_and_finds_the_weak_link() -> void:
	build_all()
	var p := Business.chain_profit(st, cfg)
	assert_true(p["wells"] > 0.0)
	var necks := Business.bottlenecks(st, cfg)
	for i in necks.size() - 1:
		assert_true(necks[i]["lost"] >= necks[i + 1]["lost"])
	assert_true(necks.any(func(n: Dictionary) -> bool: return n["id"] in ["wells", "refine"]))
	st.stations[0]["status"] = Stations.STATUS_NO_FUEL
	assert_true(Business.bottlenecks(st, cfg).any(func(n: Dictionary) -> bool: return n["id"] == "buy"))


# --- Offline ----------------------------------------------------------------

func test_offline_report_adds_up_with_events() -> void:
	build_all()
	for i in 6:
		st.world["events"]["seq"] = i
		var r := OfflineProgress.compute(st, cfg, 8 * 3600.0)
		assert_eq(r["events"].size(), 4)
		var cash := st.cash
		var copy := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
		OfflineProgress.apply(copy, cfg, r)
		assert_almost(copy.cash - cash, r["net_cash"], 1.0)
		assert_eq(int(copy.world["events"]["seq"]), i + 4, "other events next time")
	assert_true(OfflineProgress.compute(st, cfg, 600.0)["events"].is_empty(), "nothing in ten minutes")


# --- Saves ------------------------------------------------------------------

func test_old_save_gets_the_new_blocks_and_keeps_everything() -> void:
	build_all()
	var d := st.to_dict()
	for k in ["season", "corp"]:
		d.erase(k)
	for s in d["stations"]:
		s.erase("manager")
		s.erase("auto")
	d["boosts"] = {"active": {}, "gift_day": 100, "gift_n": 5}
	var old := {"version": 5, "state": d}
	var up := SaveCodec.migrate_v5_to_v6(JSON.parse_string(JSON.stringify(old)))
	var back := GameState.from_dict(up["state"], cfg)
	assert_almost(back.cash, st.cash)
	assert_eq(back.stations.size(), 1)
	assert_eq(back.cities.keys(), ["greenhill"])
	assert_eq(int(back.boosts["streak"]), 1)
	assert_eq(int(back.boosts["gift_n"]), 5)
	assert_eq(Corporation.strategy(back), "balance")
	assert_true(StationManagers.of(back.stations[0]).is_empty())


func test_broken_new_blocks_do_not_break_loading() -> void:
	var d := st.to_dict()
	d["corp"] = {"strategy": 5, "history": ["x", {"t": "a"}], "changed_at": null}
	d["season"] = "winter"
	d["stations"] = [{"type": "roadside", "levels": {}, "fuel_l": 5.0, "manager": "Bob", "auto": 3}]
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(d)), cfg)
	assert_eq(Corporation.strategy(back), "balance")
	assert_true(back.season.is_empty())
	assert_true(back.stations[0]["manager"].is_empty())


func test_logo_look() -> void:
	assert_true(Brand.set_logo(st, cfg, "shield", "#1F4E9C"))
	assert_false(Brand.set_logo(st, cfg, "blob", "#1F4E9C"))
	assert_eq(st.brand["shape"], "shield")
	for s in Brand.data(cfg)["shapes"]:
		assert_true(LogoBadge.outline(s).size() >= 4)
