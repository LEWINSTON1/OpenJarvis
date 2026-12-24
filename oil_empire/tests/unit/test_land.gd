extends TestCase
## 2.1: the land beside the motorway: buying plots, what fits where, moving,
## saving, the move of old saves, and that nothing on the map overlaps.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)
	st.cash = 1e8
	st.brand["reputation"] = 80.0


func _level(n: int) -> void:
	st.player["level"] = n
	st.player["bonus_xp"] = Player.xp_for(cfg, n)
	cfg.set_modifiers(Bonuses.collect(st, cfg))


func test_a_new_company_has_no_land_and_no_buildings() -> void:
	assert_eq(st.land, Land.empty())
	assert_eq(Land.buildings(cfg).size(), 14)


func test_plots_open_by_level_neighbour_and_money() -> void:
	assert_eq(Land.check_buy(st, cfg, "a2"), Land.R_LEVEL)
	_level(20)
	assert_eq(Land.check_buy(st, cfg, "b2"), Land.R_FAR, "the plot at the road first")
	st.cash = 599.0
	assert_eq(Land.buy(st, cfg, "a2")["reason"], Land.R_NO_CASH)
	assert_almost(st.cash, 599.0)
	st.cash = 700.0
	assert_true(Land.buy(st, cfg, "a2")["ok"])
	assert_almost(st.cash, 100.0)
	assert_false(Land.buy(st, cfg, "a2")["ok"], "not twice")
	assert_almost(st.cash, 100.0)
	st.cash = 1e6
	assert_eq(Land.check_buy(st, cfg, "b2"), Land.R_OK)
	assert_eq(Land.buy(st, cfg, "nowhere")["reason"], Land.R_UNKNOWN)


func test_every_plot_can_be_reached() -> void:
	_level(30)
	for round in 16:
		for p in Land.plots(cfg):
			if not Land.owned(st, p["id"]):
				Land.buy(st, cfg, p["id"])
	assert_eq(st.land["owned"].size(), Land.plots(cfg).size())


func test_building_pays_for_house_and_land_and_takes_a_plot() -> void:
	_level(20)
	var land := Land.land_cost(st, cfg, "cafe")
	assert_almost(land, 600.0, 0.01, "the cheapest plot")
	var cash := st.cash
	var cost := Cafe.next_cost(st, cfg)
	assert_true(Cafe.upgrade(st, cfg)["ok"])
	assert_almost(cash - st.cash, cost)
	assert_eq(Land.plot_of(st, "cafe"), "a2")
	var up := Cafe.next_cost(st, cfg)
	cash = st.cash
	Cafe.upgrade(st, cfg)
	assert_almost(cash - st.cash, up, 0.01, "an extension needs no new land")


func test_only_fitting_free_plots_are_used() -> void:
	_level(20)
	for id in ["a2", "a3", "a4"]:
		assert_true(Land.buy(st, cfg, id)["ok"], id)
	assert_eq(Land.check_place(st, cfg, "warehouse", "a2"), Land.R_SMALL)
	assert_eq(Land.check_place(st, cfg, "warehouse", "d4"), Land.R_TAKEN, "not ours")
	assert_true(Sites.upgrade(st, cfg, "shop", "a3")["ok"])
	assert_eq(Land.plot_of(st, "shop"), "a3")
	assert_eq(Land.check_place(st, cfg, "wash", "a3"), Land.R_TAKEN)
	Sites.upgrade(st, cfg, "wash", "a3")
	assert_eq(Land.plot_of(st, "wash"), "a2", "a taken plot is never shared")
	assert_true(Land.move(st, cfg, "shop", "a4")["ok"])
	assert_eq(Land.plot_of(st, "shop"), "a4")
	assert_true(Land.is_free(st, "a3"))
	assert_false(Land.move(st, cfg, "wash", "a4")["ok"])


func test_everything_has_room_at_once() -> void:
	_level(30)
	assert_true(Cafe.upgrade(st, cfg)["ok"])
	for s in Sites.all(cfg):
		var r := Sites.upgrade(st, cfg, s["id"])
		if not r["ok"] and r["reason"] == Sites.R_NO_PLOT:
			for p in Land.plots(cfg):
				Land.buy(st, cfg, p["id"])
			for b in st.land["on"].keys():  # small ones make room
				if Land.size_of(cfg, b) == "M":
					for p in Land.plots(cfg):
						if p["size"] == "M" and Land.is_free(st, p["id"]):
							Land.move(st, cfg, b, p["id"])
			r = Sites.upgrade(st, cfg, s["id"])
		assert_true(r["ok"], "%s %s" % [s["id"], r["reason"]])
	var used := {}
	for b in Land.buildings(cfg):
		var p := Land.plot_of(st, b)
		assert_false(p.is_empty() or used.has(p), b)
		used[p] = true


func test_company_buildings_help_only_while_staffed() -> void:
	_level(20)
	assert_eq(Sites.upgrade(st, cfg, "warehouse")["reason"], Sites.R_NO_PLOT, "no large plot within reach yet")
	Land.buy(st, cfg, "a2")
	assert_true(Sites.upgrade(st, cfg, "warehouse")["ok"])
	assert_false(Sites.modifiers(st, cfg).is_empty())
	while Sites.workers(st, "warehouse") > 0:
		Sites.dismiss(st, "warehouse")
	assert_true(Sites.modifiers(st, cfg).is_empty())


func test_land_is_saved_and_repaired() -> void:
	_level(20)
	Cafe.upgrade(st, cfg)
	Sites.upgrade(st, cfg, "wash")
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(back.land, st.land)
	var raw := st.to_dict()
	raw["land"] = {"owned": ["a2", "a2", "zz", 7], "on": {"cafe": "zz", "wash": 3, "hotel": "a2"}}
	back = GameState.from_dict(raw, cfg)
	assert_false(back.land["owned"].has("zz"))
	assert_false(back.land["on"].has("hotel"), "no plot for what does not stand")
	assert_false(Land.plot_of(back, "cafe").is_empty() or Land.plot_of(back, "wash").is_empty())


## A 1.3.0 save (format 5) and a 2.0 save (format 6) keep all they had and
## get the land under their buildings for free.
func test_old_saves_get_their_land_for_free() -> void:
	_level(20)
	Cafe.upgrade(st, cfg)
	for id in ["shop", "wash", "truckpark", "service", "hotel", "ev"]:
		assert_true(Sites.upgrade(st, cfg, id)["ok"], id)
	for version in [5, 6]:
		var old := st.to_dict()
		old.erase("land")
		var r := SaveCodec.decode(SaveCodec.encode({"state": old}, 1, version))
		assert_true(r["ok"], str(r["error"]))
		var gs := GameState.from_dict(r["data"]["state"], cfg)
		assert_almost(gs.cash, st.cash, 0.01, "same money")
		assert_eq(gs.sites, st.sites)
		assert_eq(gs.cafe["level"], st.cafe["level"])
		assert_eq(Player.level(gs), Player.level(st))
		assert_eq(gs.land["on"].size(), 7)
		assert_eq(gs.land["owned"].size(), 7)
		for b in gs.land["on"]:
			assert_true(Land.fits(cfg, b, gs.land["on"][b]), b)


# --- The map ------------------------------------------------------------------

func _rect(plot: String) -> Rect2:
	var c := ServiceLot.center(plot)
	var s := ServiceLot.plot_size(plot)
	return Rect2(c.x - s.x / 2.0, c.z - s.y / 2.0, s.x, s.y)


func test_plots_do_not_overlap_each_other_or_roads() -> void:
	var list := Land.plots(cfg)
	for a in list:
		var ra := _rect(a["id"])
		for b in list:
			assert_true(a == b or not ra.intersects(_rect(b["id"])), a["id"] + b["id"])
		assert_true(ra.position.y > 9.0, "south of the access road")
		assert_true(absf(ServiceLot.center(a["id"]).x - ServiceLot.AVENUE) > ra.size.x / 2.0 + 2.5, "beside the avenue")
		assert_eq(ServiceLot.plot_at(ServiceLot.center(a["id"])), a["id"])
		for b in list:
			var lane := ServiceLot.lane_z(ServiceLot.center(a["id"]))
			var rb := _rect(b["id"])
			assert_false(lane > rb.position.y - 1.0 and lane < rb.end.y + 1.0, "lane of %s clear of %s" % [a["id"], b["id"]])


func test_ways_join_the_motorway_and_stay_off_the_land() -> void:
	for way in [Highway.way_in(false), Highway.way_in(true), Highway.way_out()]:
		assert_true(way.size() > 5)
		for p in way:
			assert_true(p.z < 9.0, "no way crosses a plot")
	assert_true(Highway.way_in(true).any(func(p: Vector3) -> bool: return p.y > 4.0), "over the bridge")
