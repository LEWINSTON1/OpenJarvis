extends TestCase
## 2.0: visitors of the service area, Mark's money advice and its cost.


func test_visit_interval_follows_customers() -> void:
	assert_true(ServiceLot.visit_interval(6.0) < ServiceLot.visit_interval(2.0), "more customers, more cars")
	assert_true(ServiceLot.visit_interval(1000.0) >= 3.0, "never a flood of cars")
	assert_true(ServiceLot.visit_interval(0.0) <= 14.0)


func test_every_site_has_a_road_to_it() -> void:
	for id in ServiceLot.PLACES:
		assert_true(ServiceLot.GATES.has(id), id)
		for i in 3:
			assert_true(absf(ServiceLot._spot(id, i).x - ServiceLot.PLACES[id].x) < 8.0, id)


## Mark compares the purchases himself: at level 4 with spare money he names
## the one that pays back soonest among those the player can afford.
func test_advice_names_the_best_affordable_purchase() -> void:
	var cfg := GameConfig.load_default()
	var st := GameState.new_game(cfg)
	st.player["level"] = 4
	st.player["points"] = 0
	st.fuel_l = 100.0
	st.cash = 300.0
	cfg.set_modifiers(Bonuses.collect(st, cfg))
	var best := {}
	for r in Investments.options(st, cfg):
		if r["affordable"]:
			best = r
			break
	assert_false(best.is_empty(), "something is affordable")
	var tip := {}
	for i in 5:  # hiring and the like come first; satisfy nothing, just look
		tip = Advisor.tip(st, cfg)
	assert_true(tip["key"] in ["TIP_INVEST", "TIP_HIRE", "TIP_PROMOTE", "NECK_SALES"], tip["key"])
	if tip["key"] == "TIP_INVEST":
		assert_eq(tip["params"]["name"], best["name_key"])
		assert_eq(tip["target"], "invest")


## The advice is refreshed every second on the home screen, so it must be cheap
## even for a large company.
func test_advice_is_cheap_in_a_large_company() -> void:
	var cfg := GameConfig.load_default()
	var st := GameState.new_game(cfg)
	st.cash = 5e7
	st.stage = 6
	st.player["level"] = 25
	cfg.set_modifiers(Bonuses.collect(st, cfg))
	for c in Cities.all(cfg):
		Cities.open(st, cfg, c["id"])
	var t0 := Time.get_ticks_usec()
	for i in 20:
		Investments.options(st, cfg)
		Business.bottlenecks(st, cfg)
	var each := (Time.get_ticks_usec() - t0) / 20
	print("  advice costs %d us" % each)
	assert_true(each < 30000, "%d us" % each)
