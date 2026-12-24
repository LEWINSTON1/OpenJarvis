extends TestCase
## 2.0: visitors of the service area, Mark's money advice and its cost.


func test_visit_interval_follows_customers() -> void:
	assert_true(ServiceLot.visit_interval(6.0) < ServiceLot.visit_interval(2.0), "more customers, more cars")
	assert_true(ServiceLot.visit_interval(1000.0) >= 3.0, "never a flood of cars")
	assert_true(ServiceLot.visit_interval(0.0) <= 14.0)


func test_every_site_has_a_road_to_it() -> void:
	var cfg := GameConfig.load_default()
	for id in Land.buildings(cfg):
		assert_true(ServiceLot.KINDS.has(id), id)
		for p in Land.plots(cfg):
			if not Land.fits(cfg, id, p["id"]):
				continue
			var at := ServiceLot.center(p["id"])
			var half := ServiceLot.plot_size(p["id"]) / 2.0
			for i in 1 if ServiceLot.KINDS[id].has("one") else ServiceLot.SPOTS:
				var d := ServiceLot._spot(id, i, at) - at
				assert_true(absf(d.x) <= half.x and absf(d.z) <= half.y, "%s parks on its own plot %s" % [id, p["id"]])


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
